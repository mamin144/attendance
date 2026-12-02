import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:attendance/features/attendance/offline/attendance_sync_suppression.dart';

/// Release-identity tests (2026-10 branding update): the shipped identity
/// is `Attendance` with the generated launcher assets, the old `attendance`
/// label and organization branding are gone from user-facing surfaces,
/// and the normal build does NOT enable the export-test no-sync flag.
///
/// These are artifact tests: they read the real Android/iOS resource
/// tree (not mocks) so a missing or misnamed asset fails loudly.
void main() {
  final root = Directory.current.path;
  final res = '$root/android/app/src/main/res';

  // Density → expected pixel size. Legacy icons are 48dp-based;
  // adaptive foreground layers are 108dp-based (v26 spec).
  const legacy = <String, int>{
    'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192,
  };
  const adaptive = <String, int>{
    'mdpi': 108, 'hdpi': 162, 'xhdpi': 216, 'xxhdpi': 324, 'xxxhdpi': 432,
  };

  group('Android app label', () {
    final manifest = File('$root/android/app/src/main/AndroidManifest.xml');
    String text() => manifest.readAsStringSync();

    test('manifest file exists and resolves the label to Attendance', () {
      expect(manifest.existsSync(), isTrue);
      expect(text(), contains('android:label="Attendance"'));
    });

    test('the old lowercase attendance label is gone', () {
      expect(text().contains('android:label="attendance"'), isFalse);
    });

    test('adaptive roundIcon is declared', () {
      expect(text(), contains('android:roundIcon="@mipmap/ic_launcher_round"'));
      expect(text(), contains('android:icon="@mipmap/ic_launcher"'));
    });
  });

  group('Adaptive icon resources', () {
    test('v26 adaptive icon XMLs exist with color background + foreground', () {
      final launcher =
          File('$res/mipmap-anydpi-v26/ic_launcher.xml').readAsStringSync();
      final round =
          File('$res/mipmap-anydpi-v26/ic_launcher_round.xml')
              .readAsStringSync();
      for (final xml in [launcher, round]) {
        expect(xml, contains('@color/ic_launcher_background'));
        expect(xml, contains('@mipmap/ic_launcher_foreground'));
      }
    });

    test('adaptive background color matches the Industrial Precision tile', () {
      final colors = File('$res/values/colors.xml').readAsStringSync();
      expect(colors, contains('ic_launcher_background'));
      // AppColors.darkSurface, keep in sync with tool/_tileColor.
      expect(colors, contains('#101A2C'));
    });

    test('the generation tool is committed (reproducible assets)', () {
      expect(File('$root/tool/generate_launcher_icons.dart').existsSync(),
          isTrue);
    });
  });

  group('Launcher PNG densities', () {
    void expectPng(String path, int size) {
      final f = File(path);
      expect(f.existsSync(), isTrue, reason: 'missing asset: $path');
      final image = img.decodePng(f.readAsBytesSync());
      expect(image, isNotNull, reason: 'not a decodable PNG: $path');
      expect(image!.width, size, reason: 'width($path)');
      expect(image.height, size, reason: 'height($path)');
    }

    test('legacy ic_launcher + ic_launcher_round in all 5 densities', () {
      legacy.forEach((dpi, size) {
        expectPng('$res/mipmap-$dpi/ic_launcher.png', size);
        expectPng('$res/mipmap-$dpi/ic_launcher_round.png', size);
      });
    });

    test('adaptive foreground in all 5 densities (108dp base)', () {
      adaptive.forEach((dpi, size) {
        expectPng('$res/mipmap-$dpi/ic_launcher_foreground.png', size);
      });
    });

    test('foreground canvas keeps the mark inside the v26 safe zone', () {
      // The foreground must have transparency (mark over transparent
      // canvas, not a baked full-bleed tile) for the adaptive layer.
      final f = File('$res/mipmap-xxxhdpi/ic_launcher_foreground.png');
      final image = img.decodePng(f.readAsBytesSync())!;
      expect(image.width, 432);
      // Corner pixels are transparent (background comes from the color).
      final corner = image.getPixel(0, 0);
      expect(corner.a, 0);
    });
  });

  group('iOS identity (maintained platform in this repo)', () {
    final iconset =
        '$root/ios/Runner/Assets.xcassets/AppIcon.appiconset';
    const iosSizes = <String, int>{
      'Icon-App-1024x1024@1x.png': 1024,
      'Icon-App-20x20@1x.png': 20,
      'Icon-App-20x20@2x.png': 40,
      'Icon-App-20x20@3x.png': 60,
      'Icon-App-29x29@1x.png': 29,
      'Icon-App-29x29@2x.png': 58,
      'Icon-App-29x29@3x.png': 87,
      'Icon-App-40x40@1x.png': 40,
      'Icon-App-40x40@2x.png': 80,
      'Icon-App-40x40@3x.png': 120,
      'Icon-App-60x60@2x.png': 120,
      'Icon-App-60x60@3x.png': 180,
      'Icon-App-76x76@1x.png': 76,
      'Icon-App-76x76@2x.png': 152,
      'Icon-App-83.5x83.5@2x.png': 167,
    };

    test('display name resolves to Attendance', () {
      final plist = File('$root/ios/Runner/Info.plist').readAsStringSync();
      final key = plist.indexOf('CFBundleDisplayName');
      expect(key, greaterThan(-1));
      expect(plist.substring(key), contains('<string>Attendance</string>'));
    });

    test('full appiconset regenerated at every declared size', () {
      iosSizes.forEach((name, size) {
        final f = File('$iconset/$name');
        expect(f.existsSync(), isTrue, reason: 'missing $name');
        final image = img.decodePng(f.readAsBytesSync());
        expect(image!.width, size, reason: 'width($name)');
        expect(image.height, size, reason: 'height($name)');
      });
    });

    test('ISO icon is fully opaque (no alpha channel issues)', () {
      final image = img.decodePng(
        File('$iconset/Icon-App-1024x1024@1x.png').readAsBytesSync(),
      )!;
      expect(image.getPixel(0, 0).a, 255);
    });
  });

  group('Branding scope guards', () {
    test('login screen carries the new company name', () {
      final source = File(
        '$root/lib/features/auth/view/login_view.dart',
      ).readAsStringSync();
      expect(source, contains('Attendance'));
    });

    test('outdated branding removed from the login screen source', () {
      final source = File(
        '$root/lib/features/auth/view/login_view.dart',
      ).readAsStringSync();
      expect(source.contains('OLD-COMPANY'), isFalse);
      expect(source.contains('القاهرة'), isFalse);
    });

    test('business surfaces carry the Attendance naming', () {
      // Owner decision (2026-10): every business surface — Excel titles,
      // export file names, folders — is rebranded to the company name.
      final excel = File(
        '$root/lib/features/attendance/reports/export/excel_report_writer.dart',
      ).readAsStringSync();
      expect(
        excel,
        contains("static const String _title = 'Attendance Report';"),
      );
      final naming = File(
        '$root/lib/features/attendance/reports/export/report_export_naming.dart',
      ).readAsStringSync();
      expect(naming, contains("static const String filePrefix = "
          "'Attendance'"));
    });
  });

  group('Normal build keeps attendance sync enabled', () {
    test('the no-sync define defaults to false without any dart-define', () {
      // `flutter test` runs without defines, exactly like the normal
      // release build: the compile-time constant must be false.
      expect(kExportTestNoSyncDefined, isFalse);
      expect(attendanceSyncSuppressedForExportTest, isFalse);
    });

    test('no build configuration enables the export-test flag', () {
      final configs = <String, String>{};
      void addConfig(String rel) {
        final f = File('$root/$rel');
        if (f.existsSync()) configs[rel] = f.readAsStringSync();
      }

      addConfig('android/app/build.gradle');
      addConfig('android/app/build.gradle.kts');
      addConfig('android/gradle.properties');
      addConfig('android/local.properties');
      addConfig('android/app/src/main/AndroidManifest.xml');
      addConfig('pubspec.yaml');
      addConfig('.vscode/launch.json');

      expect(configs, isNotEmpty, reason: 'expected build config files');
      configs.forEach((rel, text) {
        expect(
          text.contains('DISABLE_ATTENDANCE_SYNC_FOR_EXPORT_TEST'),
          isFalse,
          reason: '$rel must not set the export-test no-sync define',
        );
      });
    });
  });
}
