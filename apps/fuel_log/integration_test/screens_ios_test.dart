// iPhone and iPad: pictures of the main screens at the device's real size.
//
// The iOS simulator shows only a "Test starting..." placeholder while a test
// drives the app, so the gate's own stills can't show the screens. This test
// renders each screen to a PNG from inside the app instead, at whatever size
// the device is (no phone-size override), so iPad layouts are seen as iPad.
//
// What could go wrong, written down before the code:
//   1. A screen overflows or squashes on the iPad's wide screen, or the
//      iPhone's notch hides the top of it.
//   2. A screen throws while drawing at a size the desktop tests never use.
// Each picture is a check: the screen drew with no Flutter error.
// Saved under ARTIFACT_DIR/screens/<n>_<name>.png. Skipped off iOS.
import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:app_core/testing.dart';
import 'package:drift/native.dart';
import 'package:e2e_driver/e2e_driver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fuel_log/src/app.dart';
import 'package:fuel_log/src/data/repository.dart';

const artifactRoot = String.fromEnvironment('ARTIFACT_DIR', defaultValue: 'test-artifacts/manual-screens');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('main screens at the real device size', skip: !Platform.isIOS && !const bool.fromEnvironment('FORCE_SCREENS'), (
    tester,
  ) async {
    Motion.ambient = false;
    addTearDown(() => Motion.ambient = true);
    final log = E2eLog('fuel_log: main screens at device size', '$artifactRoot/screens');
    final tmp = await Directory.systemTemp.createTemp('screens');
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    final d = E2eDriver(tester);
    final errors = <String>[];
    final oldOnError = FlutterError.onError;
    FlutterError.onError = (e) => errors.add(e.exceptionAsString());
    addTearDown(() => FlutterError.onError = oldOnError);
    var n = 0;
    Future<void> shot(String name) async {
      await tester.pumpAndSettle();
      n++;
      final file = '$artifactRoot/screens/${n.toString().padLeft(2, '0')}_$name.png';
      await saveScreen(tester, file);
      log.check(
        '$name: drawn at ${tester.view.physicalSize.width.round()}x${tester.view.physicalSize.height.round()} with no error',
        <String>[],
        [...errors],
      );
      errors.clear();
    }

    Future<void> back() async {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    final db = FuelDb(NativeDatabase(File('${tmp.path}/fuel.sqlite')));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          appConfigProvider.overrideWithValue(fuelConfig),
          fuelDbProvider.overrideWithValue(db),
          reviewRequesterProvider.overrideWithValue(RecordingReviewRequester()),
          coreBackupDirProvider.overrideWithValue(() async => Directory('${tmp.path}/b').create()),
          fuelBackupOverride,
        ],
        child: const FuelApp(),
      ),
    );
    await tester.pumpAndSettle();
    try {
      await shot('welcome');
      await d.tapKey('onboarding-skip');
      await d.tapKey('add-first-vehicle');
      await d.type('vehicle-name', 'Civic');
      await d.tapKey('save-vehicle');
      await d.waitFor(find.byKey(const Key('add-fill')));
      await d.skipTour();
      for (final f in [
        ('2026-10-01', '10000', '35', '52.50'),
        ('2026-10-15', '10500', '40', '60.00'),
        ('2026-10-29', '11050', '42', '64.00'),
      ]) {
        await d.tapKey('add-fill');
        await d.type('fill-date', f.$1);
        await d.type('fill-odometer', f.$2);
        await d.type('fill-volume', f.$3);
        await d.type('fill-cost', f.$4);
        await d.tapKey('save-fill');
        await d.waitUntil(() => !d.exists('save-fill'), 'fill-up saved');
      }
      await shot('fuel');
      await d.tapKey('tab-service');
      await shot('service');
      await d.tapKey('tab-costs');
      await shot('costs');
      await d.tapKey('tab-fuel');
      await d.tapKey('add-fill');
      await shot('add_fill');
      await d.tap(find.byType(BackButton).first);
      await d.tapKey('open-settings');
      await shot('settings');
      await d.tapKey('settings-backup');
      await shot('backup');
      await back();
      await back();
    } catch (e, st) {
      log.check('no exception', 'none', '$e\n$st');
    }
    log.write();
    expect(log.failures, isEmpty, reason: 'see $artifactRoot/screens/result.json');
  });
}
