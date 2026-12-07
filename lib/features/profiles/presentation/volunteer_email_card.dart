import 'package:club_sandwich/core/config/auth_redirect.dart';
import 'package:club_sandwich/features/auth/application/auth_providers.dart';
import 'package:club_sandwich/shared/utils/error_messages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class VolunteerEmailCard extends ConsumerStatefulWidget {
  const VolunteerEmailCard({super.key});
  @override
  ConsumerState<VolunteerEmailCard> createState() => _VolunteerEmailCardState();
}

class _VolunteerEmailCardState extends ConsumerState<VolunteerEmailCard> {
  final form = GlobalKey<FormState>();
  final address = TextEditingController();
  bool editing = false, sending = false;
  String? feedback;
  @override
  void dispose() {
    address.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (sending || !form.currentState!.validate()) return;
    setState(() {
      sending = true;
      feedback = null;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .requestEmailChange(
            address.text.trim(),
            redirectTo: authRedirectUrl(),
          );
      if (mounted) {
        setState(() {
          editing = false;
          feedback =
              'Consultez votre adresse actuelle et la nouvelle pour confirmer le changement.';
          address.clear();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => feedback = describeError(
            e,
            'Impossible de demander le changement d’adresse.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateProvider).asData?.value.session?.user;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Adresse de connexion',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (user?.email case final email?) SelectableText(email),
            if ((user?.newEmail ?? '').isNotEmpty)
              Text('En attente de confirmation · ${user!.newEmail}'),
            if (!editing)
              TextButton(
                onPressed: () => setState(() {
                  editing = true;
                  feedback = null;
                }),
                child: const Text('Changer mon adresse e-mail'),
              )
            else
              Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      controller: address,
                      enabled: !sending,
                      autofocus: true,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Nouvelle adresse e-mail',
                      ),
                      validator: (v) {
                        final email = (v ?? '').trim();
                        if (!RegExp(
                          r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                        ).hasMatch(email)) {
                          return 'Saisissez une adresse e-mail valide.';
                        }
                        if (email.toLowerCase() == user?.email?.toLowerCase()) {
                          return 'Cette adresse est déjà utilisée pour votre compte.';
                        }
                        return null;
                      },
                    ),
                    Wrap(
                      children: [
                        FilledButton(
                          onPressed: sending ? null : submit,
                          child: const Text('Demander le changement'),
                        ),
                        TextButton(
                          onPressed: sending
                              ? null
                              : () => setState(() => editing = false),
                          child: const Text('Annuler'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            if (feedback != null)
              Semantics(liveRegion: true, child: Text(feedback!)),
          ],
        ),
      ),
    );
  }
}
