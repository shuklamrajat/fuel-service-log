
import 'package:app_core/app_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repository.dart';
import '../domain/engine.dart';
import 'costs_tab.dart';
import 'edit_screens.dart';
import 'format.dart';
import 'next_up_panel.dart';
import 'scenes.dart';
import 'service_tab.dart';
import 'units_section.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    // The tap that launched the app came before this screen did.
    final tap = ref.read(reminderTapProvider);
    if (tap != null) _openFrom(tap);
  }

  /// A tapped reminder opens its own car's service list.
  void _openFrom(String tap) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      ref.read(reminderTapProvider.notifier).done();
      if (!backToHome(context)) return;
      final car = tap.startsWith('service:') ? int.tryParse(tap.substring(8)) : null;
      if (car != null) await ref.read(selectedVehicleIdProvider.notifier).select(car);
      if (mounted) setState(() => _tab = 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The tour points at the first tab, wherever it was replayed from.
    ref.listen(tourControllerProvider.select((t) => t.active), (_, on) {
      if (on) setState(() => _tab = 0);
    });
    ref.listen(reminderTapProvider, (_, tap) {
      if (tap != null) _openFrom(tap);
    });
    final vehicles = ref.watch(vehiclesProvider).value;
    final v = ref.watch(currentVehicleProvider);
    if (vehicles == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (vehicles.isEmpty || v == null) {
      return Scaffold(
        appBar: AppBar(title: Text(ref.watch(appConfigProvider).appName)),
        body: EmptyState(
          icon: Icons.directions_car_outlined,
          scene: newCarScene,
          title: 'Add your vehicle',
          body: 'Give it a name you will recognise, like "Civic" or "Work van".',
          action: FilledButton(
            key: const Key('add-first-vehicle'),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VehicleEditScreen())),
            child: const Text('Add vehicle'),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          // An AppBar title is announced as a heading; say it is a switcher.
          button: true,
          label: 'Switch vehicle',
          child: DropdownButton<int>(
            key: const Key('vehicle-switcher'),
            value: v.id,
            underline: const SizedBox.shrink(),
            itemHeight: null, // as tall as the words
            items: [
              for (final x in vehicles) DropdownMenuItem(value: x.id, child: Text(x.name)),
              const DropdownMenuItem(value: -1, child: Text('+ Add vehicle')),
            ],
            onChanged: (id) async {
              if (id == null) return;
              if (id == -1) {
                if (!await requirePro(context, ref, 'multiple_vehicles')) return;
                if (!context.mounted) return;
                await Navigator.push(context, MaterialPageRoute(builder: (_) => const VehicleEditScreen()));
                return;
              }
              await ref.read(selectedVehicleIdProvider.notifier).select(id);
            },
          ),
        ),
        actions: [
          IconButton(
            key: const Key('open-settings'),
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const CoreSettingsScreen(appSection: [UnitsSection()])),
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          CarTab(vehicle: v, onAll: () => setState(() => _tab = 1)),
          ServiceTab(vehicle: v),
          CostsTab(vehicle: v),
        ],
      ),
      bottomNavigationBar: AdDock(
        add: switch (_tab) {
          0 => DockedAdd(
            buttonKey: const Key('add-fill'),
            icon: Icons.local_gas_station,
            label: 'Add fill-up',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => FillEditScreen(vehicle: v))),
          ),
          1 => DockedAdd(
            buttonKey: const Key('add-service'),
            icon: Icons.build,
            label: 'Log service',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ServiceEditScreen(vehicle: v))),
          ),
          _ => const DockedAdd(buttonKey: Key('add-none'), icon: Icons.add, label: '', onPressed: null),
        },
        child: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(key: Key('tab-fuel'), icon: Icon(Icons.directions_car_outlined), selectedIcon: Icon(Icons.directions_car), label: 'Car'),
            NavigationDestination(key: Key('tab-service'), icon: Icon(Icons.build_outlined), label: 'Service'),
            NavigationDestination(key: Key('tab-costs'), icon: Icon(Icons.payments_outlined), label: 'Costs'),
          ],
        ),
      ),
    );
  }
}

/// The first screen: what the car needs next, then how it drives.
class CarTab extends ConsumerWidget {
  const CarTab({super.key, required this.vehicle, required this.onAll});
  final Vehicle vehicle;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fills = ref.watch(fillsProvider(vehicle.id)).value ?? const <FillUp>[];
    final eco = ref.watch(economyProvider(vehicle.id));
    final units = ref.watch(unitsProvider);
    final currency = ref.watch(coreSettingsProvider).currency;
    final theme = Theme.of(context);
    final top = [
      NextUpPanel(vehicle: vehicle, onAll: onAll),
      const ReminderCard(),
    ];
    if (fills.isEmpty) {
      return ListView(
        key: const Key('car-list'),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          ...top,
          const SizedBox(height: 12),
          const Center(child: SizedBox(width: 150, height: 110, child: AnimatedScene(paint: gaugeScene, aspectRatio: 150 / 110))),
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 4, 32, 0),
            child: Column(
              children: [
                Text('No fill-ups yet', textAlign: TextAlign.center, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text('Fill the tank to the top and log it. Fuel economy shows from the second full tank.', textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      );
    }
    final last = eco?.segments.isNotEmpty == true ? eco!.segments.last : null;
    final brand = BrandColors.of(context);
    final byId = {for (final f in fills) '${f.id}': f};
    final hasEco = eco != null && eco.hasEconomy;
    return ListView(
      key: const Key('car-list'),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        ...top,
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Average economy', style: theme.textTheme.titleSmall),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          hasEco ? fmtEconomy(eco.totalVolumeMl, eco.totalDistanceM, units) : '–',
                          key: const Key('avg-economy'),
                          style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _FactChip(
                            icon: Icons.local_gas_station_rounded,
                            label: 'Last tank',
                            value: last == null ? '–' : fmtEconomy(last.volumeMl, last.distanceM, units),
                            valueKey: const Key('last-economy'),
                          ),
                          _FactChip(
                            icon: Icons.speed_rounded,
                            label: 'Odometer',
                            value: fmtDistance(ref.watch(currentOdometerProvider(vehicle.id)) ?? 0, units),
                            valueKey: const Key('odometer'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 104,
                  height: 86,
                  child: AnimatedScene(
                    paint: economyGaugeScene(score: _score(eco, last), ink: theme.colorScheme.onSurface),
                    aspectRatio: 104 / 86,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (eco != null && eco.segments.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 4),
                    child: Text('Economy per tank', style: theme.textTheme.titleSmall),
                  ),
                  AnimatedLineChart(
                    key: const Key('economy-chart'),
                    color: brand.accent,
                    points: [
                      for (final seg in eco.segments)
                        (shortDate(byId[seg.endId]!.date), economy(seg.volumeMl, seg.distanceM, units.economy)),
                    ],
                    valueLabel: (v) => formatHalfUp(v, 1),
                    semanticsLabel:
                        'Economy per tank. ${[for (final seg in eco.segments) '${shortDate(byId[seg.endId]!.date)} ${fmtEconomy(seg.volumeMl, seg.distanceM, units)}'].join('. ')}.',
                  ),
                ],
              ),
            ),
          ),
        SectionHeader('Fill-ups', trailing: Text('${fills.length}', style: theme.textTheme.labelLarge)),
        for (final (i, f) in fills.indexed)
          Appear(
            index: i,
            child: Card(
              child: ListTile(
                key: Key('fill-${f.id}'),
                leading: IconBadge(
                  icon: f.isFull ? Icons.local_gas_station_rounded : Icons.water_drop_outlined,
                  color: f.isFull ? theme.colorScheme.primary : brand.accent,
                  size: 40,
                ),
                title: Text(
                  '${niceDate(f.date)} · ${fmtDistance(f.odometerM, units)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(_subtitle(f, eco, units)),
                trailing: Text(
                  Money.format(f.costCents, currency: currency),
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                ),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => FillEditScreen(vehicle: vehicle, fill: f),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _subtitle(FillUp f, EconomyResult? eco, Units units) {
    final parts = [fmtVolume(f.volumeMl, units)];
    final seg = eco?.segmentEndingAt('${f.id}');
    if (seg != null) parts.add(fmtEconomy(seg.volumeMl, seg.distanceM, units));
    if (!f.isFull) parts.add('partial');
    if (f.missedPrevious) parts.add('after a missed fill-up');
    return parts.join(' · ');
  }
}

/// Where the hero gauge's needle points: the last tank against the average,
/// in distance per volume. Better than average leans green, worse leans red.
double _score(EconomyResult? eco, Segment? last) {
  if (eco == null || !eco.hasEconomy || last == null || last.volumeMl <= 0) return 0.5;
  final avg = eco.totalDistanceM / eco.totalVolumeMl;
  final mine = last.distanceM / last.volumeMl;
  return (0.5 + (mine / avg - 1) * 1.25).clamp(0.08, 0.95);
}

class _FactChip extends StatelessWidget {
  const _FactChip({required this.icon, required this.label, required this.value, this.valueKey});
  final IconData icon;
  final String label;
  final String value;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: scheme.onSurface),
          const SizedBox(width: 5),
          // On a narrow phone with long units (miles, mpg) the value moves under
          // its label instead of running off the chip.
          Flexible(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('$label ', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
                Text(
                  value,
                  key: valueKey,
                  style: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
