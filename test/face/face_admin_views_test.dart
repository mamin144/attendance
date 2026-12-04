import 'package:attendance/features/face/core/face_policy.dart';
import 'package:attendance/features/face/data/face_profile_repository.dart';
import 'package:attendance/features/face/view/face_settings_view.dart';
import 'package:attendance/features/face/view/my_face_view.dart';
import 'package:attendance/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repo extends FaceProfileRepository {
  _Repo({this.policy = const FacePolicy(), this.template});
  FacePolicy policy;
  FaceTemplate? template;
  FacePolicy? saved;
  final deleted = <String>[];

  @override
  Future<FacePolicy> loadPolicy() async => policy;

  @override
  Future<void> savePolicy(FacePolicy p) async => saved = p;

  @override
  Future<FaceTemplate?> load(String uid) async => template;

  @override
  Future<void> delete(String uid) async {
    deleted.add(uid);
    template = null;
  }
}

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

void main() {
  group('company face settings', () {
    testWidgets('shows the saved settings', (tester) async {
      final repo = _Repo(
        policy: const FacePolicy(
          required: true,
          threshold: 0.7,
          failMode: FaceFailMode.block,
        ),
      );
      await tester.pumpWidget(_app(FaceSettingsView(repo: repo)));
      await tester.pumpAndSettle();
      final sw = tester.widget<SwitchListTile>(
        find.byKey(const Key('faceRequiredSwitch')),
      );
      expect(sw.value, isTrue);
      expect(find.text('0.70'), findsOneWidget);
    });

    testWidgets('turning it on and saving writes the policy', (tester) async {
      final repo = _Repo();
      await tester.pumpWidget(_app(FaceSettingsView(repo: repo)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('faceRequiredSwitch')));
      await tester.tap(find.byKey(const Key('faceFailBlock')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('faceSettingsSave')));
      await tester.pumpAndSettle();
      expect(repo.saved!.required, isTrue);
      expect(repo.saved!.failMode, FaceFailMode.block);
      expect(repo.saved!.threshold, FacePolicy.defaultThreshold);
    });
  });

  group('my face', () {
    testWidgets('not enrolled: offers to enroll', (tester) async {
      await tester.pumpWidget(
        _app(MyFaceView(uid: 'u1', isAdmin: false, repo: _Repo())),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('myFaceEnroll')), findsOneWidget);
      expect(find.byKey(const Key('myFaceDelete')), findsNothing);
    });

    testWidgets('enrolled employee: can test, cannot delete', (tester) async {
      final repo = _Repo(
        template: FaceTemplate(
          embedding: List.filled(128, 0.1),
          model: FaceProfileRepository.modelId,
        ),
      );
      await tester.pumpWidget(
        _app(MyFaceView(uid: 'u1', isAdmin: false, repo: repo)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('myFaceVerify')), findsOneWidget);
      expect(find.byKey(const Key('myFaceEnroll')), findsNothing);
      expect(find.byKey(const Key('myFaceDelete')), findsNothing);
    });

    testWidgets('enrolled admin: can delete to enroll again', (tester) async {
      final repo = _Repo(
        template: FaceTemplate(
          embedding: List.filled(128, 0.1),
          model: FaceProfileRepository.modelId,
        ),
      );
      await tester.pumpWidget(
        _app(MyFaceView(uid: 'u1', isAdmin: true, repo: repo)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('myFaceDelete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('myFaceDeleteConfirm')));
      await tester.pumpAndSettle();
      expect(repo.deleted, ['u1']);
      expect(find.byKey(const Key('myFaceEnroll')), findsOneWidget);
    });
  });
}
