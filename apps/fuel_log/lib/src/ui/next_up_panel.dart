import 'package:app_core/app_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repository.dart';
import '../domain/next_up.dart';
import 'edit_screens.dart';
import 'format.dart';
import 'scenes.dart';

/// "In 42 days", "In about 20 days", "Tomorrow", "Due now", or null when it can't be told.
String? countdown(NextUp x, DateTime now) {
  if (x.due) return 'Due now';
  final w = x.when;
  if (w == null) return null;
  final days = DateTime.utc(w.year, w.month, w.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  final about = x.status.dueDate == w ? '' : 'about ';
  final s = switch (days) {
    <= 0 => 'any day now',
    1 => 'tomorrow',
    < 60 => 'in $about$days days',
    _ => 'in about ${(days / 30.44).round()} months',
  };
  return s[0].toUpperCase() + s.substring(1);
}

/// The full story in a line: the date, the distance, and how far off it is.
String dueLine(NextUp x, Units units) {
  final s = x.status;
  final date = s.dueDate, odo = s.dueOdometerM, left = s.metresLeft;
  final parts = [
    if (date != null) 'on ${niceDate(date)}',
    if (odo != null) 'at ${fmtDistance(odo, units)}${left == null || left <= 0 ? '' : ' (${fmtDistance(left, units).split(' ').first} to go)'}',
  ];
  if (parts.isEmpty) return 'Add a date or a distance to know when.';
  return '${x.due ? 'Was due' : 'Due'} ${parts.join(x.due ? ' or ' : ', or ')}';
}

/// The top of the first screen: what this car needs next, how close it is,
/// and the one tap that says it's done. Without any reminder it offers the
/// jobs most cars need.
class NextUpPanel extends ConsumerWidget {
  const NextUpPanel({super.key, required this.vehicle, required this.onAll});
  final Vehicle vehicle;

  /// Shows the whole list (the Service tab).
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(nextUpsProvider(vehicle.id));
    if (items == null) return const SizedBox.shrink();
    return AnimatedSwitcher(
      duration: Motion.of(context, 320),
      layoutBuilder: (now, before) => Stack(alignment: Alignment.topCenter, children: [...before, ?now]),
      child: items.isEmpty ? _Start(key: ValueKey('start-${vehicle.id}'), vehicle: vehicle) : _Next(key: ValueKey('next-${items.first.id}-${items.first.status.dueDate}-${items.first.status.dueOdometerM}'), vehicle: vehicle, items: items, onAll: onAll),
    );
  }
}

TextStyle _overline(BrandColors b) => TextStyle(color: b.onBrand.withValues(alpha: 0.78), fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1);

class _Next extends ConsumerWidget {
  const _Next({super.key, required this.vehicle, required this.items, required this.onAll});
  final Vehicle vehicle;
  final List<NextUp> items;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = BrandColors.of(context);
    final theme = Theme.of(context);
    final now = ref.watch(clockProvider)();
    final units = ref.watch(unitsProvider);
    final x = items.first;
    final soon = countdown(x, now);
    final then = items.length > 1 ? items[1] : null;
    final thenWhen = then == null ? null : countdown(then, now);
    return BrandPanel(
      key: const Key('next-up'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('WHAT ${vehicle.name.toUpperCase()} NEEDS NEXT', style: _overline(brand)),
          const SizedBox(height: 4),
          Text(x.title, key: const Key('next-up-title'), style: theme.textTheme.headlineSmall?.copyWith(color: brand.onBrand, fontWeight: FontWeight.w800)),
          if (soon != null)
            Text(soon, key: const Key('next-up-when'), style: theme.textTheme.titleMedium?.copyWith(color: brand.onBrand, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(dueLine(x, units), key: const Key('next-up-line'), style: TextStyle(color: brand.onBrand.withValues(alpha: 0.88))),
          const SizedBox(height: 10),
          Semantics(
            label: '${(x.used * 100).round()} percent of the way to the next ${x.title.toLowerCase()}',
            image: true,
            child: SizedBox(
              height: 96,
              width: double.infinity,
              child: AnimatedScene(
                key: ValueKey('road-${x.id}-${x.used}'),
                paint: roadToServiceScene(x.used),
                aspectRatio: 3.6,
                intro: const Duration(milliseconds: 1800),
                loop: const Duration(seconds: 8),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                key: const Key('next-up-done'),
                style: FilledButton.styleFrom(backgroundColor: brand.onBrand, foregroundColor: brand.gradient.last),
                icon: const Icon(Icons.check_rounded),
                label: const Text('It’s done'),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ServiceEditScreen(vehicle: vehicle, title: x.title))),
              ),
              TextButton(
                key: const Key('next-up-all'),
                style: TextButton.styleFrom(foregroundColor: brand.onBrand),
                onPressed: onAll,
                child: Text(
                  then == null
                      ? 'All reminders'
                      : 'Then ${then.title.toLowerCase()}${thenWhen == null ? '' : ', ${thenWhen[0].toLowerCase()}${thenWhen.substring(1)}'}',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Start extends StatelessWidget {
  const _Start({super.key, required this.vehicle});
  final Vehicle vehicle;

  @override
  Widget build(BuildContext context) {
    final brand = BrandColors.of(context);
    final theme = Theme.of(context);
    void open(CommonJob? job) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => ReminderEditScreen(vehicle: vehicle, start: job)));
    return BrandPanel(
      key: const Key('next-up-start'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('What does ${vehicle.name} need next?', style: theme.textTheme.titleLarge?.copyWith(color: brand.onBrand, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            'Pick one and say when it was last done. Your car’s manual has the exact numbers.',
            style: TextStyle(color: brand.onBrand.withValues(alpha: 0.88)),
          ),
          const SizedBox(height: 8),
          const SizedBox(height: 104, width: double.infinity, child: AnimatedScene(paint: liftScene, aspectRatio: 3.2, loop: Duration(seconds: 6))),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final j in commonJobs)
                ActionChip(
                  key: Key('start-${j.title}'),
                  label: Text(j.title),
                  labelStyle: TextStyle(color: brand.gradient.last, fontWeight: FontWeight.w700),
                  backgroundColor: brand.onBrand,
                  side: BorderSide.none,
                  onPressed: () => open(j),
                ),
              TextButton.icon(
                key: const Key('start-other'),
                style: TextButton.styleFrom(foregroundColor: brand.onBrand),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Something else'),
                onPressed: () => open(null),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
