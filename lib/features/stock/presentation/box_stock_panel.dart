import 'package:club_sandwich/core/supabase/supabase_provider.dart';
import 'package:club_sandwich/design_system/tokens/ds_spacing.dart';
import 'package:club_sandwich/shared/utils/error_messages.dart';
import 'package:club_sandwich/shared/widgets/app_state_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

final boxStockProvider = FutureProvider.autoDispose<num?>((ref) async {
  final row = await ref
      .watch(supabaseClientProvider)
      .from('box_stock')
      .select('quantity, initialized_at')
      .single();
  return row['initialized_at'] == null ? null : row['quantity'] as num;
});

class BoxStockPanel extends ConsumerStatefulWidget {
  const BoxStockPanel({super.key});

  @override
  ConsumerState<BoxStockPanel> createState() => _BoxStockPanelState();
}

class _BoxStockPanelState extends ConsumerState<BoxStockPanel> {
  bool _saving = false;
  ({int quantity, String id})? _pendingReceipt;

  Future<void> _record({required bool initialize}) async {
    final formKey = GlobalKey<FormState>();
    final quantity = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          initialize ? 'Saisir le stock de départ' : 'Ajouter une livraison',
        ),
        content: Form(
          key: formKey,
          child: TextFormField(
            autofocus: true,
            initialValue: initialize
                ? null
                : _pendingReceipt?.quantity.toString(),
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: initialize ? 'Boîtes disponibles' : 'Boîtes reçues',
            ),
            validator: (value) {
              final count = int.tryParse(value?.trim() ?? '');
              if (count == null ||
                  count < (initialize ? 0 : 1) ||
                  count > 2147483647) {
                return 'Saisissez un nombre de boîtes valide.';
              }
              return null;
            },
            onSaved: (value) =>
                Navigator.pop(context, int.parse(value!.trim())),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                formKey.currentState!.save();
              }
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    if (!mounted || quantity == null) return;
    if (!initialize && _pendingReceipt?.quantity != quantity) {
      _pendingReceipt = (quantity: quantity, id: const Uuid().v4());
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(supabaseClientProvider)
          .rpc<void>(
            'record_box_stock',
            params: {
              'requested_quantity': quantity,
              'requested_initialization': initialize,
              if (!initialize) 'requested_receipt_id': _pendingReceipt!.id,
            },
          );
      _pendingReceipt = null;
      ref.invalidate(boxStockProvider);
    } catch (error) {
      if (mounted) {
        _showMessage(describeError(error, 'Impossible de modifier le stock.'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static const _boxesPerCarton = 300;
  static const _boxReference =
      'Saladier carton kraft rond 750 mL | Carton de 300 unités';

  void _showOrderDialog() {
    final formKey = GlobalKey<FormState>();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Commander des boîtes'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(_boxReference),
              const SizedBox(height: DsSpacing.md),
              TextFormField(
                initialValue: '${_boxesPerCarton * 3}',
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Nombre de boîtes',
                ),
                validator: (value) {
                  final count = int.tryParse(value?.trim() ?? '');
                  return count == null || count <= 0
                      ? 'Saisissez un nombre entier positif.'
                      : null;
                },
                onSaved: (value) {
                  final quantity = int.parse(value!.trim());
                  Navigator.pop(context);
                  _order(quantity);
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                formKey.currentState!.save();
              }
            },
            child: const Text('Ouvrir dans Outlook'),
          ),
        ],
      ),
    );
  }

  Future<void> _order(int quantity) async {
    final reference = quantity % _boxesPerCarton == 0
        ? '$_boxReference × ${quantity ~/ _boxesPerCarton}'
        : _boxReference;
    final fields = {
      'to': 'contact@comptoir-du-consommable.com',
      'subject': 'Club Sandwich – Commande de boîtes',
      'body':
          'Bonjour,\r\n\r\n'
          'Nous souhaitons commander $quantity boîtes pour l’association Club Sandwich.\r\n'
          'Référence : $reference\r\n\r\n'
          'Pouvez-vous nous confirmer le tarif et le délai de livraison ?\r\n\r\n'
          'Merci,\r\nAntoine\r\nClub Sandwich',
    };
    // Outlook decodes percent escapes but leaves form-encoded '+' as text.
    final query = fields.entries
        .map((field) => '${field.key}=${Uri.encodeComponent(field.value)}')
        .join('&');
    final composeUrl = Uri.https(
      'outlook.office.com',
      '/mail/deeplink/compose',
    ).replace(query: query);
    try {
      if (await launchUrl(
        composeUrl,
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_blank',
      )) {
        return;
      }
    } catch (_) {
      // The browser may block opening a new tab.
    }
    if (mounted) {
      _showMessage(
        'Ouvrez Outlook pour écrire à contact@comptoir-du-consommable.com.',
      );
    }
  }

  void _showMessage(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    return ref
        .watch(boxStockProvider)
        .when(
          loading: () => const AppLoadingState(label: 'Chargement du stock'),
          error: (error, _) => AppErrorState(
            message: describeError(
              error,
              'Impossible de charger le stock de boîtes.',
            ),
            onRetry: () => ref.invalidate(boxStockProvider),
          ),
          data: (quantity) => ListView(
            padding: const EdgeInsets.all(DsSpacing.xl),
            children: [
              Text(
                quantity == null
                    ? 'Stock de départ à saisir'
                    : '$quantity boîtes en stock',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (quantity != null && quantity <= 120)
                const Text(
                  'Stock bas · Il est temps de recommander des boîtes.',
                ),
              const SizedBox(height: DsSpacing.lg),
              Wrap(
                spacing: DsSpacing.md,
                runSpacing: DsSpacing.sm,
                children: [
                  FilledButton.icon(
                    onPressed: _saving
                        ? null
                        : () => _record(initialize: quantity == null),
                    icon: const Icon(Icons.add),
                    label: Text(
                      quantity == null
                          ? 'Saisir le stock de départ'
                          : 'Ajouter une livraison',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _showOrderDialog,
                    icon: const Icon(Icons.mail_outline),
                    label: const Text('Commander des boîtes'),
                  ),
                ],
              ),
              const SizedBox(height: DsSpacing.sm),
              const Text(
                'Pour envoyer la commande, sélectionnez antoine@clubsandwich-records.com dans Outlook.',
              ),
            ],
          ),
        );
  }
}
