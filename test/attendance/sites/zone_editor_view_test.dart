import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:attendance/features/attendance/sites/service/polygon_geometry.dart';
import 'package:attendance/features/attendance/sites/view/zone_editor_view.dart';
import 'package:attendance/l10n/app_localizations.dart';
import 'package:latlong2/latlong.dart';

void main() {
  testWidgets('ZoneEditorView renders vertices, area and toolbar', (tester) async {
    final vertices = const [
      LatLng(30.05045, 31.24860),
      LatLng(30.05045, 31.24920),
      LatLng(30.05095, 31.24920),
      LatLng(30.05095, 31.24860),
    ];

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: ZoneEditorView(initial: vertices),
      ),
    );
    await tester.pump();

    final l = AppLocalizations.of(
      tester.element(find.byType(ZoneEditorView)),
    )!;

    // Numbered markers: one per vertex.
    for (var i = 1; i <= vertices.length; i++) {
      expect(find.text('$i'), findsOneWidget);
    }
    // Vertex count + area labels.
    expect(find.text(l.zoneEditorVertexCount(vertices.length)), findsOneWidget);
    final area = PolygonGeometry.areaMeters2(vertices);
    expect(
      find.text(l.zoneEditorArea(area.toStringAsFixed(0))),
      findsOneWidget,
    );
    // Toolbar buttons.
    expect(find.text(l.zoneEditorUndo), findsOneWidget);
    expect(find.text(l.zoneEditorClear), findsOneWidget);
    expect(find.text(l.zoneEditorSave), findsOneWidget);
  });

  testWidgets('ZoneEditorView disables save when ring invalid', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const ZoneEditorView(initial: [
          LatLng(30.05045, 31.24860),
          LatLng(30.05045, 31.24920),
        ]),
      ),
    );
    await tester.pump();

    final l = AppLocalizations.of(
      tester.element(find.byType(ZoneEditorView)),
    )!;

    // Save TextButton should be disabled (onPressed null).
    final saveButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, l.zoneEditorSave),
    );
    expect(saveButton.onPressed, isNull);
    // Validation message visible.
    expect(find.text(l.zoneEditorNeedThreePoints), findsOneWidget);
  });
}
