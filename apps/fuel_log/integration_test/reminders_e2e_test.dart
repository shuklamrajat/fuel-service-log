// End-to-end: what the car needs next, on Wrenchnote's first screen and from
// the phone, in the real app over a real database, with a phone that keeps
// reminders the way iOS does. The closing, denying and clock-change stories
// all six apps share run in Stashbird's test and against real iOS in
// tool/ios_reminders.
//
// What could go wrong here, written before the code:
//   1. A service that was just done is still asked for, or asked for again on
//      the old date.
//   2. The distance comes up months before the date and nobody says so; or
//      the guess doesn't move when a new reading shows a different pace.
//   3. Only the car on screen is watched.
//   4. Tapping it shows the wrong car.
//   5. Something already overdue when it's typed in fires at once, or piles
//      up.
//   6. The first screen and the phone disagree about what comes next.
//
// Worked by hand, in miles. Oil: every 182 days or 5,000 mi, last Nov 15,
// 2026 at 40,000. Date: May 16, 2027. Distance: 45,000.
//   Jan 20 at 42,000 and Feb 26 at 43,850: 1,850 mi in 37 days = 50 a day.
//     1,150 to go = 23 days after Feb 26                       -> Mar 21
//   Mar 21 at 44,500: 2,500 mi in 60 days; 500 to go = 12 days -> Apr 2
//   Done Mar 28 at 44,900: +182 days -> Sep 26; 2,900 mi in 67 days,
//     5,000 to go = 116 days                                   -> Jul 22
//   F-150 inspection: 365 days from Apr 10, 2026               -> Apr 10
import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:drift/native.dart';
import 'package:e2e_driver/reminder_world.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fuel_log/src/app.dart';
import 'package:fuel_log/src/data/repository.dart';
import 'package:integration_test/integration_test.dart';

const artifactRoot = String.fromEnvironment('ARTIFACT_DIR', defaultValue: 'test-artifacts/manual');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the next service, by date or by distance, for every car', (tester) async {
    late final FuelDb db;
    final w = ReminderWorld(
      tester,
      name: 'wrenchnote: what the car needs next',
      start: DateTime(2027, 3, 1, 10),
      artifacts: artifactRoot,
      app: () => const FuelApp(),
      appOverrides: () => [
        appConfigProvider.overrideWithValue(fuelConfig),
        fuelDbProvider.overrideWithValue(db),
        fuelRemindersOverride,
      ],
    );
    await w.setUp();
    db = FuelDb(NativeDatabase(File('${w.root.path}/fuel.sqlite')));
    final d = w.d, log = w.log;
    String car() {
      final v = tester.widget<DropdownButton<int>>(find.byKey(const Key('vehicle-switcher'))).value;
      return v == 1 ? 'Civic' : 'F-150';
    }

    Future<void> closeForm(String save) async {
      await d.tapKey(save);
      await d.waitUntil(() => !d.exists(save), '$save closes the form');
      await w.settle();
    }

    Future<void> fill(String date, String miles) async {
      await d.tapKey('tab-fuel');
      await d.tapKey('add-fill');
      await w.type('fill-date', date);
      await w.type('fill-odometer', miles);
      await w.type('fill-volume', '10');
      await w.type('fill-cost', '35.00');
      await closeForm('save-fill');
    }

    try {
      await w.prefs.setString('fuel.distanceUnit', 'mi');
      await w.prefs.setString('fuel.volumeUnit', 'galUs');
      await w.prefs.setString('fuel.economyUnit', 'mpgUs');
      await w.open();
      await d.tapKey('onboarding-skip');
      await d.tapKey('add-first-vehicle');
      await w.type('vehicle-name', 'Civic');
      await closeForm('save-vehicle');
      await d.skipTour();
      log.check('a new car: the first screen asks what it needs', '0 | true | false', '${w.phone.asked} | ${d.exists('next-up-start')} | ${d.exists('reminder-card')}');
      await w.shots.take('01_start');
      await d.tapKey('start-Oil change');
      String field(String k) => tester.widget<TextFormField>(find.byKey(Key(k))).controller!.text;
      log.check('one tap fills in the usual numbers', 'Oil change, 182 days, 5000 mi', '${field('reminder-title')}, ${field('reminder-days')} days, ${field('reminder-distance')} mi');
      await w.type('reminder-last-date', '11/15/2026');
      await w.type('reminder-last-odometer', '40000');
      await closeForm('save-reminder');
      await d.waitFor(find.byKey(const Key('next-up')));
      log.check('the first screen leads with it', 'Oil change | In about 2 months | Due on May 16, 2027, or at 45,000 mi',
          '${await d.textOf('next-up-title')} | ${await d.textOf('next-up-when')} | ${await d.textOf('next-up-line')}');
      log.check('now the card, and still no question from iOS', '0 | true', '${w.phone.asked} | ${d.exists('reminder-card')}');
      await w.shots.take('02_next');
      await d.tapKey('reminder-yes');
      await w.settle();
      const dates = ['2027-05-09 09:00 Oil change for Civic / Due in a week, on May 16.', '2027-05-16 09:00 Oil change for Civic / Due today.'];
      log.check('held: a week before, and the day', dates, w.heldLines());

      await fill('01/20/2027', '42000');
      await fill('02/26/2027', '43850');
      const near = 'Oil change for Civic / You’re probably near 45,000 mi. Check the odometer.';
      log.check('at 50 miles a day the distance comes first [2]', ['2027-03-21 09:00 $near', ...dates], w.heldLines());
      await d.reveal(find.byKey(const Key('next-up')));
      log.check('the first screen says the same day [6]', 'In about 20 days | Due on May 16, 2027, or at 45,000 mi (1,150 to go)',
          '${await d.textOf('next-up-when')} | ${await d.textOf('next-up-line')}');
      await w.shots.take('03_pace');

      // Three weeks on, over the spring clock change, with the app closed.
      await w.kill();
      w.pass(DateTime(2027, 3, 21, 9, 5));
      log.check('9 AM stays 9 AM after the clocks change', '2027-03-21 09:00 Oil change for Civic', w.shown());
      w.phone.tap(w.phone.shown.last.r, cold: true);
      await w.open();
      await w.settle();
      log.check('a tap opens the service list', true, find.byKey(const Key('add-service')).hitTestable().evaluate().isNotEmpty);
      await fill('03/21/2027', '44500');
      log.check('driven less than thought: the guess moves [2]', ['2027-04-02 09:00 $near', ...dates], w.heldLines());

      // Done, from the first screen.
      w.pass(DateTime(2027, 3, 28, 12));
      await w.awayAndBack();
      await d.tapKey('next-up-done');
      log.check('“It’s done” has the name filled in', 'Oil change', field('service-title'));
      await w.type('service-odometer', '44900');
      await w.type('service-cost', '79.99');
      await closeForm('save-service');
      const after = [
        '2027-07-22 09:00 Oil change for Civic / You’re probably near 49,900 mi. Check the odometer.',
        '2027-09-19 09:00 Oil change for Civic / Due in a week, on Sep 26.',
        '2027-09-26 09:00 Oil change for Civic / Due today.',
      ];
      log.check('done: the old dates are gone, the next round is held [1]', after, w.heldLines());

      // A second car, and something long overdue on the first.
      await d.tapKey('vehicle-switcher');
      await d.pick('+ Add vehicle');
      await d.waitFor(find.byKey(const Key('offer-pro_annual')));
      await d.tapKey('offer-pro_annual');
      await d.waitFor(find.byKey(const Key('vehicle-name')));
      await w.type('vehicle-name', 'F-150');
      await closeForm('save-vehicle');
      if (car() != 'F-150') {
        await d.tapKey('vehicle-switcher');
        await d.pick('F-150');
      }
      await d.tapKey('start-Inspection');
      await w.type('reminder-last-date', '04/10/2026');
      await closeForm('save-reminder');
      log.check('both cars are watched [3]', ['2027-04-03 09:00 Inspection for F-150 / Due in a week, on Apr 10.', '2027-04-10 09:00 Inspection for F-150 / Due today.', ...after], w.heldLines());
      await d.tapKey('tab-service');
      await d.tapKey('add-reminder');
      await w.type('reminder-title', 'Wiper blades');
      await w.type('reminder-days', '180');
      await w.type('reminder-last-date', '01/01/2026');
      await closeForm('save-reminder');
      log.check('already overdue: said here, not rung [5]', 5, w.phone.held.length);
      await d.tapKey('tab-fuel');
      log.check('overdue leads the first screen', 'Wiper blades | Due now', '${await d.textOf('next-up-title')} | ${await d.textOf('next-up-when')}');
      await w.shots.take('04_due');

      // The Civic's reminder is tapped while the F-150 is on screen.
      w.phone.tap(w.phone.held.firstWhere((r) => r.title.contains('Civic')));
      await w.settle();
      log.check('a tap shows its own car [4]', 'Civic', car());

      // Kilometres, and a deleted reminder.
      await d.tapKey('open-settings');
      await d.tapKey('unit-distance');
      await d.pick('Kilometres');
      await w.settle();
      log.check('the words follow the units', true, w.heldLines().any((l) => l.contains('near 80,306 km')));
      await w.shots.take('05_settings');
    } finally {
      await w.finish(db.close);
    }
    w.verify();
  });
}
