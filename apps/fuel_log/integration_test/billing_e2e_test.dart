// End-to-end: Wrenchnote Pro sold through the store ($9.99 a year, 7-day free
// trial), on the shipped entitlement service with only the store faked.
//
// What could go wrong, written down before the code:
//   1. The paywall is a dead end: the store is unreachable and the screen
//      still offers a buy button, or says nothing.
//   2. The price shown is a hardcoded $9.99 instead of the store's own
//      localised price, or the trial and renewal terms Apple and Google
//      require are missing, or Terms of Use / Privacy Policy open nothing.
//   3. Cancel or a store error unlocks Pro, or loses the person's place.
//   4. A pending purchase (Ask to Buy, cash payment on Play) is shown as a
//      failure, or never unlocks Pro when it is approved later with the
//      paywall closed.
//   5. A purchase is never completed, so Play refunds it after three days.
//   6. Pro is lost after a restart, or lost when the phone is offline.
//   7. An expired, cancelled or refunded subscription keeps Pro forever.
//   8. Losing Pro hides or deletes the second vehicle made while subscribed.
//   9. Restore with nothing to restore is silent, or a subscription bought
//      on another phone cannot be restored.
//  10. Ads stay on screen for someone who pays.
//
// Run: tool/run_e2e.sh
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

const artifactRoot = String.fromEnvironment('ARTIFACT_DIR', defaultValue: 'test-artifacts/manual-billing');
const policyUrl = 'https://shuklamrajat.github.io/widdle-privacy/wrenchnote/';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Wrenchnote Pro: trial, cancel, pending, restart, offline, expiry, restore', (tester) async {
    WidgetController.hitTestWarningShouldBeFatal = true;
    Motion.ambient = false;
    addTearDown(() => Motion.ambient = true);
    final semantics = tester.ensureSemantics();
    final log = E2eLog('fuel_log: Pro through the store', artifactRoot);
    final tmp = await Directory.systemTemp.createTemp('fuel_log_billing');
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    final db = FuelDb(NativeDatabase(File('${tmp.path}/app.sqlite')));
    final clock = TestClock(DateTime(2026, 11, 11, 9));
    final sharer = RecordingFileSharer();
    final links = RecordingLinkOpener();
    final store = FakeStoreGateway(price: '₹849.00');
    final d = E2eDriver(tester);

    // Only the store is faked: entitlementServiceProvider is the shipped one.
    Widget app() => ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        appConfigProvider.overrideWithValue(fuelConfig),
        fuelDbProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(clock.call),
        fileSharerProvider.overrideWithValue(sharer),
        exportDirProvider.overrideWithValue(() async => tmp),
        reviewRequesterProvider.overrideWithValue(RecordingReviewRequester()),
        linkOpenerProvider.overrideWithValue(links),
        storeGatewayProvider.overrideWithValue(store),
      ],
      child: const FuelApp(),
    );
    ProviderContainer container() => ProviderScope.containerOf(tester.element(find.byType(FuelApp)));
    Future<void> settleFor(Duration t) async {
      final end = DateTime.now().add(t);
      while (DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    }

    // Close and reopen the app. With [storeAnswers] the start-up store check
    // must finish (it stamps core.pro.checkedAt); without it the store is
    // unreachable, so give the check the same time and expect no stamp.
    Future<void> restart({bool storeAnswers = true}) async {
      final before = prefs.getInt('core.pro.checkedAt');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(app());
      await d.waitFor(find.byKey(const Key('add-fill')));
      if (storeAnswers) {
        await d.waitUntil(() => prefs.getInt('core.pro.checkedAt') != before, 'start-up store check');
      } else {
        await settleFor(const Duration(seconds: 3));
        log.check('store unreachable: no check was recorded', before, prefs.getInt('core.pro.checkedAt'));
      }
      await tester.pumpAndSettle();
    }

    Future<void> openPaywallForSecondJob() async {
      await d.tapKey('tab-fuel');
      await d.tapKey('vehicle-switcher');
      await d.pick('+ Add vehicle');
      await d.waitFor(find.byKey(const Key('paywall')));
    }

    Future<String> paywallText() async => d.textsIn('paywall');

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    try {
      Future<void> addFill(String date, String km, String litres, String paid) async {
        await d.tapKey('add-fill');
        await d.type('fill-date', date);
        await d.type('fill-odometer', km);
        await d.type('fill-volume', litres);
        await d.type('fill-cost', paid);
        await d.tapKey('save-fill');
        await d.waitFor(find.byKey(const Key('add-fill')));
      }

      await d.tapKey('onboarding-skip');
      await d.tapKey('add-first-vehicle');
      await d.type('vehicle-name', 'Civic');
      await d.tapKey('save-vehicle');
      await d.waitFor(find.byKey(const Key('add-fill')));
      await d.skipTour();
      await addFill('2026-10-01', '10000', '35', '52.50');
      await addFill('2026-10-12', '10500', '40', '60.00');
      log.check('a new install is not Pro', false, container().read(entitlementServiceProvider).isPro);
      log.check('a new install shows ads', false, container().read(adsRemovedProvider));

      // 1. Store unreachable: an honest message, nothing to tap.
      store.available = false;
      await openPaywallForSecondJob();
      await d.waitFor(find.textContaining("The store can't be reached"));
      log.check('store down: no buy button', false, d.exists('offer-pro_annual'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      log.check('store down: no second vehicle was added', 1, (await db.select(db.vehicles).get()).length);
      store.available = true;

      // 2. The store's own price, the trial, the renewal terms, the links.
      await openPaywallForSecondJob();
      await d.waitFor(find.byKey(const Key('offer-pro_annual')));
      log.check('summary uses the store price', '7 days free, then ₹849.00 a year.', await d.textOf('paywall-summary'));
      log.check('button starts the trial', 'Start 7-day free trial', await d.textsIn('offer-pro_annual'));
      final terms = await d.textOf('paywall-terms');
      log.check('terms name the price, the yearly renewal and how to cancel', true,
          terms.contains('₹849.00 a year') && terms.contains('renews every year') && terms.contains('Cancel any time'));
      log.check('nothing says lifetime any more', false, (await paywallText()).toLowerCase().contains('lifetime'));
      await d.tapKey('paywall-terms-link');
      await d.tapKey('paywall-privacy-link');
      log.check('Terms of Use and Privacy Policy open their pages', [
        'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/',
        policyUrl,
      ], [for (final u in links.opened) '$u']);

      // 3. Cancel, then a store error: no Pro, still on the paywall.
      store.nextBuy = StoreEventStatus.cancelled;
      await d.tapKey('offer-pro_annual');
      await tester.pumpAndSettle();
      log.check('cancelled: still on the paywall', true, d.exists('paywall'));
      log.check('cancelled: not Pro', false, container().read(entitlementServiceProvider).isPro);
      store.nextBuy = StoreEventStatus.error;
      await d.tapKey('offer-pro_annual');
      await d.waitFor(find.textContaining('did not go through'));
      log.check('error: not Pro', false, container().read(entitlementServiceProvider).isPro);

      // 4. Pending (Ask to Buy): told to wait; approval later unlocks Pro
      //    with the paywall closed. 5: the purchase is completed.
      store.nextBuy = StoreEventStatus.pending;
      await d.tapKey('offer-pro_annual');
      await d.waitFor(find.textContaining('Waiting for approval'));
      log.check('pending: not Pro yet', false, container().read(entitlementServiceProvider).isPro);
      await tester.pageBack();
      await tester.pumpAndSettle();
      final completedBefore = store.completed.length;
      store.approvePending();
      await d.waitUntil(() => container().read(entitlementServiceProvider).isPro, 'approval to reach the app');
      log.check('approved later: Pro on with the paywall closed', true, container().read(entitlementServiceProvider).isPro);
      log.check('approved purchase was completed with the store', completedBefore + 1, store.completed.length);
      log.check('10. ads are gone for a subscriber', true, container().read(adsRemovedProvider));
      await d.tapKey('vehicle-switcher');
      await d.pick('+ Add vehicle');
      await d.waitFor(find.byKey(const Key('vehicle-name')));
      log.check('subscriber: second vehicle opens with no paywall', false, d.exists('paywall'));
      await d.type('vehicle-name', 'F-150');
      await d.tapKey('save-vehicle');
      await d.waitFor(find.byKey(const Key('add-fill')));
      log.check('two vehicles saved', ['Civic', 'F-150'], [for (final v in await db.select(db.vehicles).get()) v.name]);
      await d.tapKey('vehicle-switcher');
      await d.pick('Civic');
      await d.tapKey('tab-costs');
      final exportCsv = find.byKey(const Key('export-csv'));
      try {
        await d.reveal(exportCsv);
      } catch (_) {
        await d.tapKey('tab-costs');
        await d.reveal(exportCsv);
      }
      await d.tapKey('export-csv');
      await d.waitUntil(() => sharer.shared.length == 1, 'CSV export');
      log.check('subscriber: export with no paywall', false, d.exists('paywall'));
      await d.tapKey('open-settings');
      log.check('Settings shows Pro active', true, (await d.textsIn('settings-pro')).startsWith('Wrenchnote Pro is active'));
      await d.tapKey('settings-pro');
      log.check('Settings opens the store page to manage it', true,
          links.opened.last.toString().contains('play.google.com/store/account/subscriptions') ||
              links.opened.last.toString().contains('apps.apple.com/account/subscriptions'));
      await tester.pageBack();
      await tester.pumpAndSettle();

      // 6. Restart, then restart offline: Pro stays.
      await restart();
      log.check('after a restart: still Pro', true, container().read(entitlementServiceProvider).isPro);
      store.restoreFails = true;
      await restart(storeAnswers: false);
      log.check('offline restart: still Pro', true, container().read(entitlementServiceProvider).isPro);
      store.restoreFails = false;

      // 7 and 8. The subscription ends: Pro goes, the data stays.
      store.expire();
      await restart();
      log.check('expired: Pro is off after the next check', false, container().read(entitlementServiceProvider).isPro);
      log.check('expired: ads are back', false, container().read(adsRemovedProvider));
      await d.tapKey('tab-fuel');
      await d.tapKey('vehicle-switcher');
      log.check('expired: the second vehicle is still in the list', true, find.text('F-150').evaluate().isNotEmpty);
      log.check('expired: both vehicles still in the database', 2, (await db.select(db.vehicles).get()).length);
      await d.pick('+ Add vehicle');
      await d.waitFor(find.byKey(const Key('paywall')));
      log.check('expired: a third vehicle asks for Pro again', true, d.exists('paywall'));

      // 9. Restore: nothing to restore, then a subscription from another phone.
      await d.tapKey('paywall-restore');
      await d.waitFor(find.textContaining('No previous purchase found'));
      log.check('restore with nothing: says so', true, d.exists('paywall'));
      store.subscribed = true;
      await d.tapKey('paywall-restore');
      await d.waitFor(find.byKey(const Key('vehicle-name')));
      log.check('restore from another phone: Pro on and the vehicle form opens', true,
          container().read(entitlementServiceProvider).isPro);
      await tester.pageBack();
      await tester.pumpAndSettle();
      log.check('the store was asked to buy exactly 3 times (cancel, error, pending), no double taps', 3, store.buys);
    } finally {
      log.write();
      semantics.dispose();
    }
    expect(log.failures, isEmpty, reason: 'see $artifactRoot/result.json');
    await tester.pumpWidget(const SizedBox.shrink());
    await db.close().timeout(const Duration(seconds: 5), onTimeout: () {});
  }, timeout: const Timeout(Duration(minutes: 5)));
}
