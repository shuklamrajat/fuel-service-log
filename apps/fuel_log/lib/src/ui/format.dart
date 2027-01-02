import 'package:app_core/app_core.dart' show PhoneFormat;
import 'package:intl/intl.dart';

import '../data/repository.dart';
import '../domain/engine.dart';

final _grouped = NumberFormat.decimalPattern();

String fmtDistance(int metres, Units u, {int decimals = 0}) =>
    '${_grouped.format(double.parse(formatHalfUp(distanceIn(metres, u.distance), decimals)))} ${distanceLabel(u.distance)}';

String fmtVolume(int ml, Units u) => '${formatHalfUp(volumeIn(ml, u.volume), 2)} ${volumeLabel(u.volume)}';

String fmtEconomy(int ml, int metres, Units u) =>
    '${formatHalfUp(economy(ml, metres, u.economy), 2)} ${economyLabel(u.economy)}';

String isoDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// "Nov 20, 2026" or "20 Nov 2026", and "Nov 20": the phone's way.
String niceDate(DateTime d) => PhoneFormat.current.date(d);

String shortDate(DateTime d) => PhoneFormat.current.monthDay(d);

double? parseNumber(String s) {
  final v = double.tryParse(s.trim().replaceAll(',', ''));
  return v == null || v.isNaN || v < 0 ? null : v;
}
