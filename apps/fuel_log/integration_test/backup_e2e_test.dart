// End-to-end: a person backs up a car's fill-ups and reminders, keeps going, then has to
// bring the backup back, and on the way tries files that must be refused.
//
// What could go wrong, written down before the code (the shared list is in
// packages/app_core/docs/backup-failure-modes.md):
//   1. The saved file misses a table (reminders, say), so a restore loses them.
//   2. Cancel on the preview still replaces the data.
//   3. Restore leaves the fill-ups added after the backup, or doubles them.
//   4. The screen keeps showing the old economy after a restore.
//   5. A photo, another app's backup, an edited file or one from a newer
//      version is accepted and wipes the data.
//   6. No way back after restoring the wrong file (no safety copy).
//   7. Rows restored with new ids, so the next fill-up saved clashes.
// Leaves result.json and the backup file that was restored (wrenchnote-backup.json).
//
// Run: tool/run_e2e.sh
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

const artifactRoot = String.fromEnvironment('ARTIFACT_DIR', defaultValue: 'test-artifacts/manual-backup');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Wrenchnote backup: save, keep driving, restore, refuse bad files, undo', (tester) async {
    WidgetController.hitTestWarningShouldBeFatal = true;
    Motion.ambient = false; // endless decorative loops would block pumpAndSettle
    addTearDown(() => Motion.ambient = true);
    final log = E2eLog('fuel_log: backup, restore, refusals, undo', '$artifactRoot/backup');
    final tmp = await Directory.systemTemp.createTemp('fuel_backup');
    final backups = Directory('${tmp.path}/backups');
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    final db = FuelDb(NativeDatabase(File('${tmp.path}/fuel.sqlite')));
    final clock = TestClock(DateTime(2026, 11, 13, 18));
    final sharer = RecordingFileSharer();
    Uint8List? toPick;
    final d = E2eDriver(tester);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          appConfigProvider.overrideWithValue(fuelConfig),
          fuelDbProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(clock.call),
          fileSharerProvider.overrideWithValue(sharer),
          exportDirProvider.overrideWithValue(() async => tmp),
          reviewRequesterProvider.overrideWithValue(RecordingReviewRequester()),
          coreBackupDirProvider.overrideWithValue(() async => backups.create(recursive: true)),
          coreBackupPickerProvider.overrideWithValue(() async => toPick),
          fuelBackupOverride,
        ],
        child: const FuelApp(),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> addFill(String date, String km, String litres, String paid) async {
      await d.tapKey('add-fill');
      await d.type('fill-date', date);
      await d.type('fill-odometer', km);
      await d.type('fill-volume', litres);
      await d.type('fill-cost', paid);
      await d.tapKey('save-fill');
      await d.waitUntil(() => !d.exists('save-fill'), 'fill-up $date saved');
    }

    Future<void> openBackup() async {
      await d.tapKey('open-settings');
      await d.tapKey('settings-backup');
      await d.waitFor(find.byKey(const Key('backup-save')));
    }

    Future<void> backHome() async {
      while (!d.exists('open-settings')) {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    }

    Future<String> refusal(Uint8List bytes) async {
      toPick = bytes;
      await d.tapKey('backup-restore-file');
      await d.waitFor(find.byKey(const Key('restore-refused')));
      final why = await d.textOf('restore-refused-reason');
      await d.tap(find.text('OK'));
      return why;
    }

    Future<List<String>> state() async => [
      for (final f in await db.select(db.fillUps).get()) 'fill ${f.id} ${f.odometerM}',
      for (final r in await db.select(db.reminders).get()) 'reminder ${r.id} ${r.title}',
    ];

    try {
      await d.tapKey('onboarding-skip');
      await d.tapKey('add-first-vehicle');
      await d.type('vehicle-name', 'Civic');
      await d.tapKey('save-vehicle');
      await d.waitFor(find.byKey(const Key('add-fill')));
      await d.skipTour();
      await addFill('2026-10-01', '10000', '40', '60.00');
      await addFill('2026-10-15', '10500', '40', '62.00');
      await addFill('2026-10-29', '11000', '35', '55.00');
      log.check('average before the backup', '7.50 L/100 km', await d.textOf('avg-economy'));
      await d.tapKey('tab-service');
      await d.tapKey('add-reminder');
      await d.type('reminder-title', 'Oil change');
      await d.type('reminder-days', '180');
      await d.type('reminder-distance', '8000');
      await d.type('reminder-last-date', '2026-09-01');
      await d.type('reminder-last-odometer', '10000');
      await d.tapKey('save-reminder');
      await d.waitFor(find.byKey(const Key('add-reminder')));
      await d.tapKey('tab-fuel');

      await openBackup();
      log.check('no backup yet', 'No backup yet', (await d.textsIn('backup-status')).split(' | ').first);
      await d.tapKey('backup-save');
      await d.waitUntil(() => sharer.shared.length == 1, 'backup handed to the share sheet');
      final saved = log.keep(sharer.shared.single, 'wrenchnote-backup.json');
      final doc = jsonDecode(saved.readAsStringSync()) as Map<String, dynamic>;
      final tables = (doc['data'] as Map)['tables'] as Map;
      log.check('backup names the app', 'wrenchnote', doc['app']);
      log.check('backup holds every table', ['vehicles', 'fill_ups', 'services', 'reminders'], tables.keys.toList());
      log.check(
        'backup holds the car, three fill-ups and the reminder',
        [1, 3, 0, 1],
        [
          for (final t in ['vehicles', 'fill_ups', 'services', 'reminders']) (tables[t]['rows'] as List).length,
        ],
      );
      final before = await state();
      await backHome();

      // Keep driving: one more fill-up, and the reminder deleted by mistake.
      clock.now = DateTime(2026, 11, 14, 9);
      await addFill('2026-11-05', '11400', '40', '64.00');
      await d.tapKey('tab-service');
      final oil = (await db.select(db.reminders).get()).single;
      await d.tap(find.byKey(Key('reminder-${oil.id}')));
      await d.tap(find.byTooltip('Delete reminder'));
      await d.tapKey('confirm-ok');
      await d.waitFor(find.byKey(const Key('add-reminder')));
      log.check('reminder gone after the mistake', 0, (await db.select(db.reminders).get()).length);
      await d.tapKey('tab-fuel');
      final afterMistake = await state();

      await openBackup();
      final pdf = Uint8List.fromList(utf8.encode('%PDF-1.7 not a backup'));
      log.check('a PDF is refused', 'This isn’t a Wrenchnote backup file.', await refusal(pdf));
      final other = Map<String, dynamic>.from(doc)
        ..['app'] = 'wagebird'
        ..['appName'] = 'Wagebird';
      log.check(
        'another app’s backup is refused, naming it',
        'This backup is from Wagebird, not Wrenchnote.',
        await refusal(Uint8List.fromList(utf8.encode(jsonEncode(other)))),
      );
      final newer = Map<String, dynamic>.from(doc)..['schemaVersion'] = 99;
      log.check(
        'a backup from a newer version is refused',
        true,
        (await refusal(Uint8List.fromList(utf8.encode(jsonEncode(newer))))).contains('Update the app'),
      );
      final edited = saved.readAsStringSync().replaceFirst('"Oil change"', '"Oil chang3"');
      log.check(
        'an edited backup is refused',
        true,
        (await refusal(Uint8List.fromList(utf8.encode(edited)))).contains('damaged or was changed'),
      );
      log.check('refused files changed nothing', afterMistake, await state());

      // The same story as the first App Store version saved it.
      toPick = Uint8List.fromList(firstVersionBackup('wrenchnote-0.2.0.json', saved.readAsBytesSync()));
      await d.tapKey('backup-restore-file');
      await d.waitFor(find.byKey(const Key('restore-preview')));
      log.check(
        'preview counts what the file holds',
        'It holds 1 vehicle, 3 fill-ups, 0 services, 1 reminder.',
        await d.textOf('restore-preview-counts'),
      );
      await d.tapKey('restore-cancel');
      log.check('Cancel changes nothing', afterMistake, await state());

      await d.tapKey('backup-restore-file');
      await d.waitFor(find.byKey(const Key('restore-preview')));
      await d.tapKey('restore-confirm');
      await d.waitFor(find.byKey(const Key('backup-snack')));
      log.check('restore brings back exactly the backed-up rows, same ids', before, await state());
      final rows = [for (final b in (backups.listSync().whereType<File>())) b.uri.pathSegments.last]..sort();
      log.check(
        'a safety copy of the replaced data was kept',
        true,
        rows.any((n) => n.startsWith('wrenchnote-safety-')),
      );
      await backHome();
      await tester.pumpAndSettle();
      log.check('the economy redraws from the restored fill-ups', '7.50 L/100 km', await d.textOf('avg-economy'));
      await d.tapKey('tab-service');
      log.check('the reminder is back on screen', true, d.exists('reminder-${oil.id}'));
      await d.tapKey('tab-fuel');

      await addFill('2026-11-05', '11400', '40', '64.00');
      final ids = [for (final f in await db.select(db.fillUps).get()) f.id];
      log.check('new fill-up after restore has a new id', ids.length, ids.toSet().length);

      await openBackup();
      final safety = backups.listSync().whereType<File>().firstWhere(
        (f) => f.uri.pathSegments.last.startsWith('wrenchnote-safety-'),
      );
      await d.tap(
        find.descendant(
          of: find.byKey(Key('backup-row-${safety.uri.pathSegments.last}')),
          matching: find.text('Restore'),
        ),
      );
      await d.waitFor(find.byKey(const Key('restore-preview')));
      await d.tapKey('restore-confirm');
      await d.waitFor(find.byKey(const Key('backup-snack')));
      log.check('safety copy brings back the state before the restore', afterMistake, await state());
      await backHome();
    } catch (e, st) {
      log.check('no exception', 'none', '$e\n$st');
    }
    log.write();
    expect(log.failures, isEmpty, reason: 'see $artifactRoot/backup/result.json');
  });
}
