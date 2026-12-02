import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite/sqflite.dart';

/// One cached attendance-site row (P0: storage only, not wired anywhere).
///
/// Minimal validation snapshot: identity, coordinates, radius, and
/// activity flag plus when the row was cached. Historical fields that
/// never affect validation (`createdBy`, server `createdAt`) are
/// intentionally NOT cached (data minimization).
class CachedSite extends Equatable {
  final String siteId;
  final String name;
  final double latitude;
  final double longitude;
  final double radiusMeters;
  final bool isActive;
  final int cachedAtMs;

  /// Serialized polygon ring (JSON array of {"lat":..,"lng":..}) when the
  /// source site is a polygon zone, null otherwise. Presence alone decides
  /// the zone type — a parsed list with fewer than 3 vertices means the
  /// cached row degrades to circle mode (mirroring SiteModel.isPolygonZone).
  final String? polygon;

  const CachedSite({
    required this.siteId,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.radiusMeters,
    required this.isActive,
    required this.cachedAtMs,
    this.polygon,
  });

  /// Vertices parsed from [polygon], or null when absent/unusable.
  List<LatLng>? get polygonVertices {
    if (polygon == null || polygon!.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(polygon!);
      if (decoded is! List) return null;
      final out = <LatLng>[];
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final lat = entry['lat'];
        final lng = entry['lng'];
        if (lat is num && lng is num) {
          final la = lat.toDouble();
          final lo = lng.toDouble();
          if (la >= -90 && la <= 90 && lo >= -180 && lo <= 180) {
            out.add(LatLng(la, lo));
          }
        }
      }
      return out.length >= 3 ? out : null;
    } catch (_) {
      return null;
    }
  }

  bool get isPolygonZone => polygonVertices != null;

  Map<String, Object?> toMap() {
    return {
      'siteId': siteId,
      'name': name,
      'latitude': latitude,
      'longitude': longitude,
      'radiusMeters': radiusMeters,
      'isActive': isActive ? 1 : 0,
      'cachedAtMs': cachedAtMs,
      'polygon': polygon,
    };
  }

  factory CachedSite.fromMap(Map<String, Object?> map) {
    return CachedSite(
      siteId: map['siteId'] as String,
      name: map['name'] as String,
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      radiusMeters: (map['radiusMeters'] as num).toDouble(),
      isActive: ((map['isActive'] as num?) ?? 1).toInt() == 1,
      cachedAtMs: (map['cachedAtMs'] as num).toInt(),
      polygon: map['polygon'] as String?,
    );
  }

  @override
  List<Object?> get props => [
    siteId,
    name,
    latitude,
    longitude,
    radiusMeters,
    isActive,
    cachedAtMs,
    polygon,
  ];
}

/// Versioned local cache of attendance-site configuration (P0 only).
///
/// Replace-all semantics: a refresh writes the fresh server list in one
/// transaction (insert-or-replace + delete rows absent from the refresh),
/// so readers never observe a half-refreshed catalog. Every successful
/// refresh also stamps `cache_meta.sitesRefreshedAtMs`, which survives
/// even an explicitly empty list (unlike MAX(cachedAtMs), which is null
/// when zero rows exist).
class SiteCacheStore {
  /// Meta key holding the last successful refresh instant.
  static const String refreshedAtKey = 'sitesRefreshedAtMs';

  final Database _db;

  SiteCacheStore(this._db);

  Future<void> replaceAll(List<CachedSite> sites, {int? refreshedAtMs}) async {
    final stamp =
        refreshedAtMs ?? DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      final keep = sites.map((s) => s.siteId).toList();
      final batch = txn.batch();
      for (final site in sites) {
        batch.insert(
          'cached_sites',
          site.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      if (keep.isEmpty) {
        await txn.delete('cached_sites');
      } else {
        final placeholders = List.filled(keep.length, '?').join(',');
        await txn.delete(
          'cached_sites',
          where: 'siteId NOT IN ($placeholders)',
          whereArgs: keep,
        );
      }
      await batch.commit(noResult: true);
      await txn.insert('cache_meta', {
        'key': refreshedAtKey,
        'valueMs': stamp,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<List<CachedSite>> activeSites() async {
    final rows = await _db.query(
      'cached_sites',
      where: 'isActive = ?',
      whereArgs: [1],
      orderBy: 'name ASC',
    );
    return rows.map(CachedSite.fromMap).toList();
  }

  /// Newest cache write, or null when nothing was ever cached.
  Future<int?> lastCachedAtMs() async {
    final rows = await _db.rawQuery(
      'SELECT MAX(cachedAtMs) AS m FROM cached_sites',
    );
    if (rows.isEmpty) return null;
    return (rows.first['m'] as num?)?.toInt();
  }

  /// Last successful refresh instant, or null when never refreshed.
  /// Preferred over [lastCachedAtMs] for freshness decisions: it also
  /// covers the valid "server said zero active sites" state. Falls back
  /// to the row max for databases refreshed before v2 existed.
  Future<int?> lastRefreshMs() async {
    try {
      final rows = await _db.query(
        'cache_meta',
        columns: ['valueMs'],
        where: 'key = ?',
        whereArgs: [refreshedAtKey],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        return (rows.first['valueMs'] as num?)?.toInt();
      }
    } catch (_) {
      // Pre-v2 database without cache_meta: fall through to row max.
    }
    return lastCachedAtMs();
  }

  Future<void> clear() async {
    await _db.transaction((txn) async {
      await txn.delete('cached_sites');
      await txn.delete(
        'cache_meta',
        where: 'key = ?',
        whereArgs: [refreshedAtKey],
      );
    });
  }
}
