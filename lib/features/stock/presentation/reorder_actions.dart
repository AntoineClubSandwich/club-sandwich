import 'package:club_sandwich/core/supabase/supabase_provider.dart';
import 'package:club_sandwich/features/stock/data/stock_reorder.dart';
import 'package:club_sandwich/features/consumables/data/consumable_providers.dart';
import 'package:club_sandwich/features/consumables/domain/consumable.dart';
import 'package:club_sandwich/shared/utils/error_messages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

String _dayLabel(DateTime day) =>
    '${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}/${day.year}';

class ReorderActions extends ConsumerStatefulWidget {
  const ReorderActions({required this.item, required this.isAdmin, super.key});
  final StockReference item;
  final bool isAdmin;
  @override
  ConsumerState<ReorderActions> createState() => _ReorderActionsState();
}

class _ReorderActionsState extends ConsumerState<ReorderActions> {
  bool busy = false;
  bool expanded = false;
  Future<void> request() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final created = await ref
          .read(supabaseClientProvider)
          .rpc<bool>(
            'request_stock_restock',
            params: {'requested_item': widget.item.key},
          );
      ref.invalidate(stockReferencesProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              created
                  ? 'Demande transmise aux administrateurs.'
                  : 'Une demande est déjà en cours.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              describeError(e, 'Impossible de transmettre la demande.'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(bool order) async {
    final saved = await showDialog<bool>(
      barrierDismissible: false,
      context: context,
      builder: (_) => _StockForm(item: widget.item, order: order),
    );
    if (!mounted || saved != true) return;
    ref.invalidate(stockReferencesProvider);
    ref.invalidate(consumablesProvider);
    ref.invalidate(stockOrdersProvider(widget.item.key));
    if (order) setState(() => expanded = true);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (item.photo case final photo?)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Image.network(
              photo,
              height: item.boxes ? 128 : 68,
              width: item.boxes ? 160 : 85,
              fit: BoxFit.contain,
              semanticLabel: item.name,
              errorBuilder: (_, _, _) => const Text('Photo indisponible'),
            ),
          ),
        Text(item.name, style: Theme.of(context).textTheme.titleMedium),
        if (item.pendingSince case final since?)
          Text('Réassort demandé le ${_dayLabel(since)}'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.notifications_outlined),
              label: Text(
                item.pendingSince == null ? 'À restocker' : 'Demande en cours',
              ),
              onPressed: item.pendingSince == null && !busy ? request : null,
            ),
            if (widget.isAdmin) ...[
              TextButton(
                onPressed: () async {
                  try {
                    if (await launchUrl(
                      Uri.parse(item.url),
                      webOnlyWindowName: '_blank',
                    )) {
                      return;
                    }
                  } catch (_) {}
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Impossible d’ouvrir le lien fournisseur.',
                        ),
                      ),
                    );
                  }
                },
                child: Text(
                  item.search
                      ? 'Rechercher chez le fournisseur'
                      : 'Fiche fournisseur',
                ),
              ),
              TextButton(
                onPressed: () => edit(false),
                child: const Text('Modifier la référence'),
              ),
              OutlinedButton(
                onPressed: () => edit(true),
                child: const Text('Enregistrer une commande'),
              ),
              TextButton(
                onPressed: () => setState(() => expanded = !expanded),
                child: const Text('Historique des commandes'),
              ),
            ],
          ],
        ),
        if (widget.isAdmin && expanded)
          ref
              .watch(stockOrdersProvider(item.key))
              .when(
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => TextButton(
                  onPressed: () =>
                      ref.invalidate(stockOrdersProvider(item.key)),
                  child: const Text('Recharger les commandes'),
                ),
                data: (rows) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (rows.isEmpty)
                      const Text('Aucune commande enregistrée.'),
                    for (final row in rows)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${_dayLabel(DateTime.parse(row['ordered_on']))} · ${row['quantity']} ${InventoryUnit.fromJson(row['unit']).label}${row['quantity'] > 1 ? 's' : ''}',
                        ),
                        subtitle: Text(row['product_name']),
                      ),
                    if (rows.length == 100)
                      const Text('Les 100 commandes les plus récentes.'),
                  ],
                ),
              ),
      ],
    );
  }
}

class _StockForm extends ConsumerStatefulWidget {
  const _StockForm({required this.item, required this.order});
  final StockReference item;
  final bool order;
  @override
  ConsumerState<_StockForm> createState() => _StockFormState();
}

class _StockFormState extends ConsumerState<_StockForm> {
  final form = GlobalKey<FormState>();
  final id = const Uuid().v4();
  late String name = widget.item.name,
      url = widget.item.url,
      photo = widget.item.photo ?? '';
  late int carton = widget.item.cartonSize ?? 1;
  int quantity = 0;
  DateTime day = DateUtils.dateOnly(DateTime.now());
  bool saving = false;
  String? error;
  String? link(String? input) {
    final uri = Uri.tryParse(input?.trim() ?? '');
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? null
        : 'Saisissez un lien HTTPS valide.';
  }

  String? positive(String? value) {
    final n = int.tryParse(value?.trim() ?? '');
    return n != null && n > 0 && n <= 2147483647
        ? null
        : 'Saisissez un entier positif.';
  }

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    form.currentState!.save();
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final client = ref.read(supabaseClientProvider);
      if (widget.order) {
        await client.rpc(
          'record_stock_order',
          params: {
            'requested_id': id,
            'requested_item': widget.item.key,
            'requested_quantity': quantity,
            'requested_date': day.toIso8601String().substring(0, 10),
          },
        );
      } else {
        await client.rpc(
          'configure_stock_reference',
          params: {
            'requested_item': widget.item.key,
            'requested_name': name,
            'requested_url': url,
            'requested_photo': photo.isEmpty ? null : photo,
            'requested_carton': widget.item.boxes ? carton : null,
          },
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = describeError(e, 'Enregistrement impossible.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.order ? 'Enregistrer une commande' : 'Modifier la référence',
    ),
    content: SingleChildScrollView(
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.order) ...[
              Text(widget.item.name),
              TextFormField(
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: widget.item.boxes
                      ? 'Nombre de boîtes commandées'
                      : 'Quantité commandée (${InventoryUnit.fromJson(widget.item.unit).label})',
                ),
                validator: positive,
                onSaved: (v) => quantity = int.parse(v!.trim()),
              ),
              TextButton.icon(
                icon: const Icon(Icons.calendar_today_outlined),
                onPressed: saving
                    ? null
                    : () async {
                        final value = await showDatePicker(
                          context: context,
                          initialDate: day,
                          firstDate: DateTime(2000),
                          lastDate: DateTime.now(),
                        );
                        if (mounted && value != null) {
                          setState(() => day = value);
                        }
                      },
                label: Text('Commande du ${_dayLabel(day)}'),
              ),
            ] else ...[
              TextFormField(
                initialValue: name,
                decoration: const InputDecoration(
                  labelText: 'Nom de la référence',
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Renseignez le nom.' : null,
                onSaved: (v) => name = v!.trim(),
              ),
              TextFormField(
                initialValue: url,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Lien de commande',
                ),
                validator: link,
                onSaved: (v) => url = v!.trim(),
              ),
              TextFormField(
                initialValue: photo,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Lien de la photo',
                ),
                validator: (v) => (v ?? '').trim().isEmpty ? null : link(v),
                onSaved: (v) => photo = v!.trim(),
              ),
              if (widget.item.boxes)
                TextFormField(
                  initialValue: '$carton',
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Boîtes par carton',
                  ),
                  validator: (v) =>
                      positive(v) ??
                      (int.parse(v!.trim()) > 1000000
                          ? 'Quantité trop grande.'
                          : null),
                  onSaved: (v) => carton = int.parse(v!.trim()),
                ),
            ],
            if (error != null) Text(error!),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: saving ? null : () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: saving ? null : save,
        child: const Text('Enregistrer'),
      ),
    ],
  );
}
