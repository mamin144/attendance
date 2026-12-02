import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../config/constants.dart';

/// The company the app is currently working in.
///
/// Every company-owned document lives under `companies/{companyId}/...`.
/// The session sets this after sign-in (employees: their own company;
/// the owner: the company picked on the picker screen) and clears it on
/// sign-out. Services build their paths from it through
/// [CompanyFirestore]; reading it before it is set throws instead of
/// silently writing to the database root.
class CompanyScope {
  CompanyScope._();

  static String? _id;
  static String? _name;
  static final StreamController<String?> _changes =
      StreamController<String?>.broadcast();

  static String? get currentId => _id;
  static String? get currentName => _name;

  /// The active company id; throws [StateError] when none is set.
  static String get requireId {
    final id = _id;
    if (id == null) throw StateError('No active company');
    return id;
  }

  static void set({required String id, required String name}) {
    _validateId(id);
    _id = id;
    _name = name;
    _changes.add(id);
  }

  static void clear() {
    final hadValue = _id != null;
    _id = null;
    _name = null;
    if (hadValue) _changes.add(null);
  }

  /// Emits the new id on [set] and `null` on [clear].
  static Stream<String?> get changes => _changes.stream;
}

void _validateId(String companyId) {
  if (companyId.isEmpty || companyId.contains('/')) {
    throw ArgumentError.value(companyId, 'companyId', 'invalid company id');
  }
}

/// `companies/{companyId}/{collection}`.
String companyPath(String companyId, String collection) {
  _validateId(companyId);
  return '${AppConstants.companiesCollection}/$companyId/$collection';
}

/// Storage object path inside the company's folder.
String companyStoragePath(String companyId, String rest) {
  _validateId(companyId);
  return '${AppConstants.companiesCollection}/$companyId/$rest';
}

extension CompanyFirestore on FirebaseFirestore {
  DocumentReference<Map<String, dynamic>> companyDocFor(String companyId) {
    _validateId(companyId);
    return collection(AppConstants.companiesCollection).doc(companyId);
  }

  DocumentReference<Map<String, dynamic>> get companyDoc =>
      companyDocFor(CompanyScope.requireId);

  CollectionReference<Map<String, dynamic>> companyCollection(String name) =>
      collection(companyPath(CompanyScope.requireId, name));

  CollectionReference<Map<String, dynamic>> companyCollectionFor(
    String companyId,
    String name,
  ) =>
      collection(companyPath(companyId, name));
}
