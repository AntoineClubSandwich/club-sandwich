import 'package:club_sandwich/core/supabase/supabase_provider.dart';
import 'package:club_sandwich/features/auth/application/auth_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class StockReference {
  const StockReference({
    required this.key,
    required this.name,
    required this.url,
    this.photo,
    this.quantity,
    this.cartonSize,
    this.pendingSince,
    this.search = false,
    this.unit = 'unit',
  });
  final String key, name, url, unit;
  final String? photo;
  final num? quantity;
  final int? cartonSize;
  final DateTime? pendingSince;
  final bool search;
  bool get boxes => key == 'boxes';

  factory StockReference.fromJson(Map<String, dynamic> row) => StockReference(
    key: row['item_key'],
    name: row['product_name'],
    url: row['order_url'],
    photo: row['photo_url'],
    quantity: row['quantity'],
    cartonSize: row['units_per_carton'],
    unit: row['unit'],
    search: row['supplier_search'] == true,
    pendingSince: DateTime.tryParse(row['requested_at'] ?? '')?.toLocal(),
  );
}

final stockReferencesProvider =
    FutureProvider.autoDispose<List<StockReference>>((ref) async {
      ref.watch(authStateProvider);
      final rows = await ref
          .watch(supabaseClientProvider)
          .rpc<List<dynamic>>('get_stock_reorder_catalog');
      return rows
          .cast<Map<String, dynamic>>()
          .map(StockReference.fromJson)
          .toList();
    });

final stockOrdersProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, key) async {
      ref.watch(authStateProvider);
      return ref
          .watch(supabaseClientProvider)
          .from('stock_purchase_orders')
          .select('quantity, unit, ordered_on, product_name')
          .eq('item_key', key)
          .order('ordered_on', ascending: false)
          .order('recorded_at', ascending: false)
          .limit(100);
    });
