import 'package:club_sandwich/design_system/tokens/ds_theme.dart';
import 'package:club_sandwich/features/consumables/data/consumable_providers.dart';
import 'package:club_sandwich/features/consumables/domain/consumable.dart';
import 'package:club_sandwich/features/equipment/data/equipment_providers.dart';
import 'package:club_sandwich/features/equipment/domain/equipment_asset.dart';
import 'package:club_sandwich/features/consumables/presentation/consumables_screen.dart';
import 'package:club_sandwich/features/stock/data/stock_reorder.dart';
import 'package:club_sandwich/features/stock/presentation/stock_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _box = StockReference(
  key: 'boxes',
  name: 'Saladier carton kraft rond 750 mL',
  url: 'https://example.test/boites',
  quantity: 120,
  cartonSize: 300,
);

void main() {
  testWidgets('le bénévole peut signaler le stock sans accès à la gestion', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          stockReferencesProvider.overrideWith((ref) async => const [_box]),
        ],
        child: const MaterialApp(
          home: StockScreen(
            isAdmin: false,
            initialSection: StockSection.equipment,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('À restocker'), findsOneWidget);
    expect(find.text('Modifier la référence'), findsNothing);
    expect(find.text('Parc matériel'), findsNothing);
    expect(find.text('Ajouter une livraison'), findsNothing);
  });

  testWidgets(
    'sépare boîtes, autres consommables et parc matériel sur la page Stock',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            stockReferencesProvider.overrideWith(
              (ref) async => const [
                _box,
                StockReference(
                  key: "sacs",
                  name: "Sacs kraft",
                  url: "https://example.test/sacs",
                ),
              ],
            ),
            consumablesProvider.overrideWith(
              (ref) async => [
                _stockItem('Boîtes alimentaires', InventoryUnit.box),
                _stockItem('Sacs kraft', InventoryUnit.pack),
              ],
            ),
            equipmentLocationsProvider.overrideWith((ref) async => const []),
            equipmentAssetsProvider.overrideWith((ref) async => const []),
          ],
          child: MaterialApp(
            theme: DsTheme.light,
            home: const StockScreen(isAdmin: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Stock'), findsOneWidget);
      expect(find.text('Commander des boîtes'), findsOneWidget);
      expect(find.textContaining('Stock bas'), findsOneWidget);
      expect(find.text('120 boîtes en stock'), findsOneWidget);
      expect(find.text('Aucun matériel'), findsNothing);

      await tester.tap(find.text('Commander des boîtes'));
      await tester.pumpAndSettle();
      expect(find.text('900'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('Saladier carton kraft rond 750 mL'),
        ),
        findsOneWidget,
      );
      final order = find.widgetWithText(TextFormField, 'Nombre de boîtes');
      await tester.enterText(order, '0');
      await tester.tap(find.text('Ouvrir dans Outlook'));
      await tester.pumpAndSettle();
      expect(find.text('Saisissez un nombre entier positif.'), findsOneWidget);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Autres consommables'));
      await tester.pumpAndSettle();
      expect(find.text('Sacs kraft'), findsOneWidget);
      expect(find.text('Boîtes alimentaires'), findsNothing);
      await tester.tap(find.text('Gérer le stock manuel'));
      await tester.pumpAndSettle();
      expect(find.text('Nouveau consommable'), findsOneWidget);
      await tester.tap(find.text('Nouveau consommable'));
      await tester.pumpAndSettle();
      final unitSelector = find.byType(DropdownButtonFormField<InventoryUnit>);
      await tester.ensureVisible(unitSelector);
      await tester.tap(unitSelector);
      await tester.pumpAndSettle();
      expect(find.text('boîte'), findsNothing);
      await tester.tap(find.text('rouleau').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Parc matériel'));
      await tester.pumpAndSettle();

      expect(find.text('120 boîtes en stock'), findsNothing);
      expect(find.text('Aucun matériel'), findsOneWidget);
    },
  );

  testWidgets('peut ouvrir directement la section matériel', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          stockReferencesProvider.overrideWith((ref) async => const [_box]),
          consumablesProvider.overrideWith((ref) async => const []),
          equipmentAssetsProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          theme: DsTheme.light,
          home: const StockScreen(
            isAdmin: true,
            initialSection: StockSection.equipment,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Aucun matériel'), findsOneWidget);
    expect(find.text('120 boîtes en stock'), findsNothing);
  });

  testWidgets('reste utilisable à 320 px dans les trois sections', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          stockReferencesProvider.overrideWith((ref) async => const [_box]),
          consumablesProvider.overrideWith((ref) async => const []),
          equipmentAssetsProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          theme: DsTheme.light,
          home: const StockScreen(isAdmin: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('120 boîtes en stock'), findsOneWidget);
    await tester.tap(find.text('Autres consommables'));
    await tester.pumpAndSettle();
    expect(find.text('Aucun consommable'), findsOneWidget);
    await tester.tap(find.text('Parc matériel'));
    await tester.pumpAndSettle();
    expect(find.text('Aucun matériel'), findsOneWidget);
  });

  testWidgets('le consommable sélectionne un emplacement partagé', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          consumablesProvider.overrideWith((ref) async => const []),
          equipmentAssetsProvider.overrideWith((ref) async => const []),
          equipmentLocationsProvider.overrideWith(
            (ref) async => const [
              EquipmentLocation(id: 'cave-id', name: 'Cave', isActive: true),
              EquipmentLocation(id: 'local-id', name: 'Local', isActive: true),
            ],
          ),
        ],
        child: MaterialApp(
          theme: DsTheme.light,
          home: const ConsumablesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nouveau consommable'));
    await tester.pumpAndSettle();

    expect(find.text('Créer un emplacement'), findsOneWidget);
    final selector = find.byType(DropdownButtonFormField<String?>);
    expect(selector, findsOneWidget);
    await tester.tap(selector);
    await tester.pumpAndSettle();

    expect(find.text('Cave'), findsOneWidget);
    expect(find.text('Local'), findsOneWidget);
  });

  testWidgets('un ancien emplacement libre reste sélectionné en modification', (
    tester,
  ) async {
    final item = Consumable(
      id: 'item-id',
      name: 'Petites boîtes',
      category: 'Conditionnement',
      currentQuantity: 300,
      unit: InventoryUnit.box,
      alertThreshold: 100,
      storageLocation: 'Ancienne cave',
      isArchived: false,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          consumablesProvider.overrideWith((ref) async => [item]),
          equipmentAssetsProvider.overrideWith((ref) async => const []),
          equipmentLocationsProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          theme: DsTheme.light,
          home: const ConsumablesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Modifier').last);
    await tester.pumpAndSettle();

    final selector = tester.widget<DropdownButtonFormField<String?>>(
      find.byType(DropdownButtonFormField<String?>),
    );
    expect(selector.initialValue, 'Ancienne cave');
  });
}

Consumable _stockItem(String name, InventoryUnit unit) => Consumable(
  id: name,
  name: name,
  category: 'Conditionnement',
  currentQuantity: 30,
  unit: unit,
  alertThreshold: 10,
  isArchived: false,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);
