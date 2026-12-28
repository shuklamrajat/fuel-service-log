// The walkthrough recorded for Apple App Review (Guideline 2.1): a first-time
// user opens Wrenchnote, adds a car, logs two fill-ups and a service, reads
// the costs, buys Pro and adds a second vehicle (a Pro feature). tool/record_review.sh
// films the simulator while this runs.
//
// What could go wrong, written down before the code:
//   1. The video starts after the app has opened, so it doesn't show launch.
//      (The recorder starts as soon as the app's process exists, and the
//      first screen is held for a few seconds.)
//   2. It moves too fast for a reviewer to follow: every step is held.
//   3. Decorative loops keep the screen busy and the run never settles.
//   4. The data looks like test junk instead of a real week of work.
//   5. Pro is bought but never shown in use, which is what Apple asked for.
//   6. A step silently fails and the video shows something else: every step
//      is checked, and the run fails rather than recording a wrong video.
//
// The App Store's own purchase sheet can't appear on a simulator without a
// signed-in sandbox account, so the store answers here as a test store would.
import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:app_core/testing.dart';
import 'package:drift/native.dart';
import 'package:e2e_driver/e2e_driver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fuel_log/src/app.dart';
import 'package:fuel_log/src/data/repository.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const artifactRoot = String.fromEnvironment('ARTIFACT_DIR', defaultValue: 'test-artifacts/manual-walkthrough');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Wrenchnote walkthrough for App Review', (tester) async {
    Motion.ambient = false;
    addTearDown(() => Motion.ambient = true);
    final log = E2eLog('fuel_log: App Review walkthrough', artifactRoot);
    final tmp = await Directory.systemTemp.createTemp('fuel_log_walkthrough');
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    final db = FuelDb(NativeDatabase(File('${tmp.path}/app.sqlite')));
    final store = FakeStoreGateway();
    final d = E2eDriver(tester);

    Future<void> hold([double seconds = 1.6]) async {
      final end = DateTime.now().add(Duration(milliseconds: (seconds * 1000).round()));
      while (DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await tester.pump();
      }
    }

    Future<void> step(String key) async {
      await d.tapKey(key);
      await hold(1.0);
    }

    Future<void> slowType(String key, String text) async {
      await d.type(key, text);
      await hold(0.6);
    }

    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        appConfigProvider.overrideWithValue(fuelConfig),
        fuelDbProvider.overrideWithValue(db),
        // On iPhone the real share sheet shows in the video; elsewhere none.
        if (!Platform.isIOS) fileSharerProvider.overrideWithValue(RecordingFileSharer()),
        exportDirProvider.overrideWithValue(() async => tmp),
        reviewRequesterProvider.overrideWithValue(RecordingReviewRequester()),
        linkOpenerProvider.overrideWithValue(RecordingLinkOpener()),
        storeGatewayProvider.overrideWithValue(store),
      ],
      child: const FuelApp(),
    ));
    await tester.pumpAndSettle();
    try {
      // 1. Launch: the welcome pages.
      await hold(3);
      log.check('opens on the welcome pages', true, d.exists('onboarding'));
      await step('onboarding-next');
      await hold(0.8);
      await step('onboarding-skip');

      // 2. The first vehicle.
      await step('add-first-vehicle');
      await slowType('vehicle-name', 'Civic');
      await step('save-vehicle');
      await d.waitFor(find.byKey(const Key('add-fill')));
      await hold(1.2);
      await d.skipTour();

      // 3. Two full tanks, then an oil change.
      String daysAgo(int n) => DateTime.now().subtract(Duration(days: n)).toIso8601String().substring(0, 10);
      Future<void> fill(String date, String km, String litres, String paid) async {
        await step('add-fill');
        await slowType('fill-date', date);
        await slowType('fill-odometer', km);
        await slowType('fill-volume', litres);
        await slowType('fill-cost', paid);
        await step('save-fill');
        await d.waitFor(find.byKey(const Key('add-fill')));
        await hold(1.5);
      }

      await fill(daysAgo(20), '10000', '35', '52.50');
      await fill(daysAgo(6), '10500', '40', '60.00');
      log.check('economy from two full tanks', '8.00 L/100 km', await d.textOf('last-economy'));
      await hold(2);
      await step('tab-service');
      await step('add-service');
      await slowType('service-title', 'Oil change');
      await slowType('service-date', daysAgo(5));
      await slowType('service-odometer', '10550');
      await slowType('service-cost', '79.99');
      await step('save-service');
      await d.waitFor(find.byKey(const Key('add-service')));
      await hold(2);

      // 4. What the car costs.
      await step('tab-costs');
      await hold(3);

      // 5. Pro: the paywall with the price and terms, then buying it.
      await step('open-settings');
      await hold(1.5);
      await step('settings-pro');
      await d.waitFor(find.byKey(const Key('offer-pro_annual')));
      await hold(3);
      await d.reveal(find.byKey(const Key('paywall-terms')));
      await hold(3);
      await step('offer-pro_annual');
      await d.waitUntil(() => container(tester).read(entitlementServiceProvider).isPro, 'Pro turned on');
      await hold(2);
      log.check('Pro is on after buying', true, container(tester).read(entitlementServiceProvider).isPro);
      if (find.byKey(const Key('paywall')).evaluate().isNotEmpty) {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      await hold(2);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await hold(1);

      // 6. A Pro feature in use: a second vehicle.
      await step('tab-fuel');
      await step('vehicle-switcher');
      await d.pick('+ Add vehicle');
      await hold(1);
      await d.waitFor(find.byKey(const Key('vehicle-name')));
      log.check('second vehicle opens with no paywall', false, d.exists('paywall'));
      await slowType('vehicle-name', 'F-150');
      await step('save-vehicle');
      await d.waitFor(find.byKey(const Key('add-fill')));
      await hold(3);
      log.check('two vehicles saved', 2, (await db.select(db.vehicles).get()).length);
    } finally {
      log.write();
    }
    expect(log.failures, isEmpty, reason: 'see $artifactRoot/result.json');
    await tester.pumpWidget(const SizedBox.shrink());
    await db.close().timeout(const Duration(seconds: 5), onTimeout: () {});
  }, timeout: const Timeout(Duration(minutes: 6)));
}

ProviderContainer container(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(FuelApp)));
