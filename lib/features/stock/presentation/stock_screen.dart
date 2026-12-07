import 'package:club_sandwich/design_system/tokens/ds_spacing.dart';
import 'package:club_sandwich/design_system/tokens/ds_theme.dart';
import 'package:club_sandwich/design_system/tokens/ds_typography.dart';
import 'package:club_sandwich/features/consumables/presentation/consumables_screen.dart';
import 'package:club_sandwich/features/equipment/presentation/equipment_screen.dart';
import 'package:club_sandwich/features/stock/presentation/box_stock_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/stock_reorder.dart';
import 'reorder_actions.dart';

enum StockSection { boxes, consumables, equipment }

class StockScreen extends ConsumerStatefulWidget {
  const StockScreen({
    required this.isAdmin,
    this.initialSection = StockSection.boxes,
    super.key,
  });

  final StockSection initialSection;
  final bool isAdmin;

  @override
  ConsumerState<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends ConsumerState<StockScreen> {
  late StockSection _section = widget.initialSection;

  @override
  void didUpdateWidget(covariant StockScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSection != widget.initialSection) {
      _section = widget.initialSection;
    }
  }

  @override
  Widget build(BuildContext context) {
    final section = !widget.isAdmin && _section == StockSection.equipment
        ? StockSection.boxes
        : _section;
    return Theme(
      data: DsTheme.light,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                DsSpacing.xl,
                DsSpacing.xl,
                DsSpacing.xl,
                0,
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: DsSpacing.lg,
                runSpacing: DsSpacing.md,
                children: [
                  Text('Stock', style: DsTypography.h1),
                  SegmentedButton<StockSection>(
                    direction: MediaQuery.sizeOf(context).width < 560
                        ? Axis.vertical
                        : Axis.horizontal,
                    segments: [
                      const ButtonSegment(
                        value: StockSection.boxes,
                        label: Text('Boîtes'),
                        icon: Icon(Icons.shopping_basket_outlined),
                      ),
                      const ButtonSegment(
                        value: StockSection.consumables,
                        label: Text('Autres consommables'),
                      ),
                      if (widget.isAdmin)
                        const ButtonSegment(
                          value: StockSection.equipment,
                          label: Text('Parc matériel'),
                          icon: Icon(Icons.inventory_2_outlined),
                        ),
                    ],
                    selected: {section},
                    showSelectedIcon: false,
                    onSelectionChanged: (selection) {
                      setState(() => _section = selection.single);
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: section == StockSection.equipment
                  ? const EquipmentScreen(embedded: true)
                  : ref
                        .watch(stockReferencesProvider)
                        .when(
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                          error: (_, _) => Center(
                            child: TextButton(
                              onPressed: () =>
                                  ref.invalidate(stockReferencesProvider),
                              child: const Text('Recharger les références'),
                            ),
                          ),
                          data: (items) {
                            if (section == StockSection.boxes) {
                              final boxes = items
                                  .where((i) => i.boxes)
                                  .firstOrNull;
                              return boxes == null
                                  ? const Center(
                                      child: Text(
                                        'Référence de boîtes indisponible.',
                                      ),
                                    )
                                  : BoxStockPanel(
                                      item: boxes,
                                      isAdmin: widget.isAdmin,
                                    );
                            }
                            final others = items
                                .where((i) => !i.boxes)
                                .toList();
                            return ListView(
                              padding: const EdgeInsets.all(16),
                              children: [
                                if (widget.isAdmin)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      icon: const Icon(
                                        Icons.inventory_2_outlined,
                                      ),
                                      label: const Text(
                                        'Gérer le stock manuel',
                                      ),
                                      onPressed: () async {
                                        await Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) => Scaffold(
                                              appBar: AppBar(
                                                title: const Text(
                                                  'Stock manuel',
                                                ),
                                              ),
                                              body: const ConsumablesScreen(
                                                embedded: true,
                                                excludeBoxes: true,
                                              ),
                                            ),
                                          ),
                                        );
                                        if (mounted) {
                                          ref.invalidate(
                                            stockReferencesProvider,
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                if (others.isEmpty)
                                  const Text('Aucun consommable'),
                                for (final item in others)
                                  Card(
                                    key: ValueKey(item.key),
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: ReorderActions(
                                        item: item,
                                        isAdmin: widget.isAdmin,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
