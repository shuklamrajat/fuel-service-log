// What the car needs next, when, and what the phone is asked to say about
// it. Stories and failure modes: packages/app_core/docs/reminders.md.
import 'package:app_core/app_core.dart' show PhoneReminder, ReminderPlan;

import 'engine.dart';

/// Jobs most cars need, as a start to edit: the manual has the real numbers.
class CommonJob {
  const CommonJob(this.title, {this.days, this.miles, this.km});
  final String title;
  final int? days;
  final int? miles;
  final int? km;
}

const commonJobs = [
  CommonJob('Oil change', days: 182, miles: 5000, km: 8000),
  CommonJob('Tire rotation', miles: 6000, km: 10000),
  CommonJob('Inspection', days: 365),
];

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime _plus(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);
int _daysBetween(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// Metres driven a day, from the readings of the last four months. Null
/// until they span two weeks: a single long weekend is no pace.
double? drivingPace(Iterable<({DateTime date, int odometerM})> readings, DateTime now) {
  final from = _plus(_day(now), -120);
  final r = [for (final x in readings) if (!x.date.isBefore(from) && !_day(x.date).isAfter(_day(now))) x]
    ..sort((a, b) => a.odometerM.compareTo(b.odometerM));
  if (r.length < 2) return null;
  final days = _daysBetween(r.first.date, r.last.date);
  final metres = r.last.odometerM - r.first.odometerM;
  return days < 14 || metres <= 0 ? null : metres / days;
}

/// One service reminder, with the day it is likely to come due.
class NextUp {
  const NextUp({required this.id, required this.title, required this.status, required this.used, this.byDistance});
  final int id;
  final String title;
  final ReminderStatus status;

  /// How much of the interval has gone, 0 to 1.
  final double used;

  /// The day the distance runs out at the pace this car is driven.
  final DateTime? byDistance;

  bool get due => status.state == DueState.overdue;

  /// The earlier of the two, or null when it can't be told yet.
  DateTime? get when {
    final d = status.dueDate, o = byDistance;
    return d == null ? o : (o == null || d.isBefore(o) ? d : o);
  }
}

NextUp nextUpFor({
  required int id,
  required String title,
  required int? intervalDays,
  required int? intervalM,
  required DateTime lastDoneDate,
  required int? lastDoneOdometerM,
  required Iterable<({DateTime date, int odometerM})> readings,
  required DateTime now,
}) {
  ({DateTime date, int odometerM})? latest;
  for (final r in readings) {
    if (latest == null || r.odometerM > latest.odometerM) latest = r;
  }
  final s = reminderStatus(
    intervalDays: intervalDays,
    intervalM: intervalM,
    lastDoneDate: lastDoneDate,
    lastDoneOdometerM: lastDoneOdometerM,
    now: now,
    currentOdometerM: latest?.odometerM,
  );
  DateTime? by;
  final left = s.metresLeft;
  if (left != null && latest != null) {
    if (left <= 0) {
      by = _day(now);
    } else {
      final pace = drivingPace(readings, now);
      if (pace != null) {
        by = _plus(_day(latest.date), (left / pace).round());
        // By now she has probably driven that far; the next reading will tell.
        if (by.isBefore(_day(now))) by = _day(now);
      }
    }
  }
  var used = 0.0;
  if (intervalDays != null && intervalDays > 0) used = _daysBetween(lastDoneDate, now) / intervalDays;
  if (left != null && intervalM! > 0) {
    final d = 1 - left / intervalM;
    if (d > used) used = d;
  }
  return NextUp(id: id, title: title, status: s, used: used.clamp(0.0, 1.0), byDistance: by);
}

/// Due first, then by the likely day, then the ones that can't be told.
List<NextUp> inOrder(Iterable<NextUp> all) => [...all]
  ..sort((a, b) {
    if (a.due != b.due) return a.due ? -1 : 1;
    final x = a.when, y = b.when;
    if (x == null || y == null) return x == y ? a.id.compareTo(b.id) : (x == null ? 1 : -1);
    final c = x.compareTo(y);
    return c != 0 ? c : a.id.compareTo(b.id);
  });

/// 9 AM: late enough to be awake, early enough to call the garage.
DateTime _nine(DateTime d) => DateTime(d.year, d.month, d.day, 9);

/// What the phone should say about one car: a week before the date and on
/// it, and once when the distance is likely up, unless the date says so at
/// about the same time anyway.
ReminderPlan servicePlan({
  required int vehicleId,
  required String vehicle,
  required Iterable<NextUp> items,
  required String Function(DateTime) day,
  required String Function(int metres) distance,
  required DateTime now,
}) {
  final upcoming = <PhoneReminder>[];
  final stillTrue = <String>{};
  void add(String id, DateTime at, String title, String body) {
    if (!at.isAfter(now)) {
      stillTrue.add(id);
      return;
    }
    upcoming.add(PhoneReminder.clock(id: id, at: at, title: title, body: body, open: 'service:$vehicleId'));
  }

  for (final x in items) {
    final title = '${x.title} for $vehicle';
    final due = x.status.dueDate;
    if (due != null) {
      final key = 'svc-${x.id}-${due.year}-${due.month}-${due.day}';
      add('$key-week', _nine(_plus(due, -7)), title, 'Due in a week, on ${day(due)}.');
      add('$key-day', _nine(due), title, 'Due today.');
    }
    final by = x.byDistance, left = x.status.metresLeft, odo = x.status.dueOdometerM;
    if (by != null && left != null && left > 0 && odo != null && (due == null || by.isBefore(_plus(due, -10)))) {
      add('svc-${x.id}-at$odo', _nine(by), title, 'You’re probably near ${distance(odo)}. Check the odometer.');
    }
  }
  return ReminderPlan(upcoming, stillTrue: stillTrue);
}
