import 'package:club_sandwich/core/config/auth_redirect.dart';
import 'package:club_sandwich/design_system/tokens/ds_spacing.dart';
import 'package:club_sandwich/features/auth/application/auth_providers.dart';
import 'package:club_sandwich/features/auth/domain/user_account.dart';
import 'package:club_sandwich/features/concerts/data/concert_providers.dart';
import 'package:club_sandwich/features/concerts/domain/concert.dart';
import 'package:club_sandwich/features/profiles/data/profile_providers.dart';
import 'package:club_sandwich/features/volunteers/data/concert_volunteer_providers.dart';
import 'package:club_sandwich/features/volunteers/domain/volunteer_reminder.dart';
import 'package:club_sandwich/shared/widgets/app_state_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

final volunteerReminderPhoneProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, userId) {
      ref.watch(authStateProvider);
      return ref.watch(profileRepositoryProvider).fetchProfilePhone(userId);
    });

class VolunteerReminderMaraudePicker extends ConsumerWidget {
  const VolunteerReminderMaraudePicker({
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final List<Concert> selected;
  final ValueChanged<List<Concert>> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(concertsProvider)
        .when(
          loading: () =>
              const AppLoadingState(label: 'Chargement des maraudes'),
          error: (_, _) => AppErrorState(
            message: 'Impossible de charger les maraudes.',
            onRetry: () => ref.invalidate(concertsProvider),
          ),
          data: (items) {
            final now = DateTime.now();
            final today = DateTime(now.year, now.month, now.day);
            final maraudes =
                items
                    .where(
                      (concert) =>
                          !concert.date.isBefore(today) &&
                          (concert.maraudeStatus == MaraudeStatus.open ||
                              concert.maraudeStatus == MaraudeStatus.teamReady),
                    )
                    .toList()
                  ..sort((a, b) => a.date.compareTo(b.date));
            if (maraudes.isEmpty) return const Text('Aucune maraude à venir.');
            final selectedIds = selected.map((concert) => concert.id).toSet();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Sélectionner une ou plusieurs maraudes'),
                SizedBox(
                  height: maraudes.length.clamp(1, 4) * 64.0,
                  child: ListView.builder(
                    primary: false,
                    padding: EdgeInsets.zero,
                    itemExtent: 64,
                    itemCount: maraudes.length,
                    itemBuilder: (context, index) {
                      final concert = maraudes[index];
                      return CheckboxListTile(
                        key: ValueKey(concert.id),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          concert.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          MaterialLocalizations.of(
                            context,
                          ).formatShortDate(concert.date),
                        ),
                        value: selectedIds.contains(concert.id),
                        onChanged: (checked) {
                          final next = {...selectedIds};
                          if (checked == true) {
                            next.add(concert.id);
                          } else {
                            next.remove(concert.id);
                          }
                          onChanged(
                            maraudes
                                .where((entry) => next.contains(entry.id))
                                .toList(),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
  }
}

class VolunteerReminderDialog extends ConsumerStatefulWidget {
  const VolunteerReminderDialog({
    required this.volunteer,
    this.initialMaraudes = const [],
    super.key,
  });

  final ManagedUser volunteer;
  final List<Concert> initialMaraudes;

  @override
  ConsumerState<VolunteerReminderDialog> createState() =>
      _VolunteerReminderDialogState();
}

class _VolunteerReminderDialogState
    extends ConsumerState<VolunteerReminderDialog> {
  late List<Concert> _maraudes = widget.initialMaraudes;
  String? _feedback;

  @override
  Widget build(BuildContext context) {
    final volunteer = widget.volunteer;
    final sections = {
      for (final maraude in _maraudes)
        maraude: ref.watch(concertVolunteerSectionProvider(maraude.id)),
    };
    final loading = sections.values.any((section) => section.isLoading);
    final failed = sections.entries.where((entry) => entry.value.hasError);
    final reminders = <(Concert, VolunteerReminderReason)>[];
    for (final entry in sections.entries) {
      final data = entry.value.asData?.value;
      if (data == null) continue;
      final reason = volunteerReminderReason(
        entry.key,
        data,
        volunteer.profileId,
      );
      if (reason != null) reminders.add((entry.key, reason));
    }
    final message = loading || failed.isNotEmpty || reminders.isEmpty
        ? null
        : _message(context, reminders);
    final phone = message == null
        ? null
        : ref.watch(volunteerReminderPhoneProvider(volunteer.profileId));
    final whatsApp = message == null
        ? null
        : volunteerWhatsAppLink(phone?.asData?.value, message);

    return AlertDialog(
      title: Text('Relancer ${volunteer.displayName}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              VolunteerReminderMaraudePicker(
                selected: _maraudes,
                onChanged: (value) {
                  for (final item in value) {
                    if (!_maraudes.any((selected) => selected.id == item.id)) {
                      ref.invalidate(concertVolunteerSectionProvider(item.id));
                    }
                  }
                  setState(() {
                    _maraudes = value;
                    _feedback = null;
                  });
                },
              ),
              if (loading)
                const AppLoadingState(label: 'Vérification des réponses')
              else if (failed.isNotEmpty)
                AppErrorState(
                  message: 'Impossible de vérifier les réponses.',
                  onRetry: () {
                    for (final entry in failed) {
                      ref.invalidate(
                        concertVolunteerSectionProvider(entry.key.id),
                      );
                    }
                  },
                )
              else if (_maraudes.isNotEmpty && reminders.isEmpty)
                const Text(
                  'Aucune relance à faire pour les maraudes sélectionnées.',
                ),
              if (message != null) ...[
                const SizedBox(height: DsSpacing.md),
                if (reminders.length < _maraudes.length)
                  Text(
                    '${reminders.length} maraude(s) à relancer sur ${_maraudes.length} sélectionnée(s).',
                  ),
                SelectableText(message),
                if (phone?.hasError == true)
                  const Text('Impossible de charger le numéro de téléphone.')
                else if (phone?.hasValue == true && whatsApp == null)
                  const Text('Aucun numéro utilisable pour WhatsApp.'),
              ],
              if (_feedback != null) ...[
                const SizedBox(height: DsSpacing.sm),
                Semantics(liveRegion: true, child: Text(_feedback!)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
        OutlinedButton(
          onPressed: message == null ? null : () => _copy(message),
          child: const Text('Copier le message'),
        ),
        FilledButton(
          onPressed: whatsApp == null ? null : () => _openWhatsApp(whatsApp),
          child: const Text('Ouvrir WhatsApp'),
        ),
      ],
    );
  }

  String _message(
    BuildContext context,
    List<(Concert, VolunteerReminderReason)> reminders,
  ) {
    final firstName = widget.volunteer.firstName.trim();
    final greeting = firstName.isEmpty ? 'Salut !' : 'Salut $firstName !';
    final requests = reminders
        .map((entry) {
          final (maraude, reason) = entry;
          final date = MaterialLocalizations.of(
            context,
          ).formatFullDate(maraude.date);
          final url =
              '${authRedirectUrl()}#/maraudes/${Uri.encodeComponent(maraude.id)}';
          final request = switch (reason) {
            VolunteerReminderReason.noReply =>
              'Est-ce que tu serais dispo pour la maraude du $date (${maraude.artist}) ? '
                  'Tu peux nous indiquer ta réponse, même si tu n’es pas dispo.',
            VolunteerReminderReason.pendingConfirmation =>
              'Tu as été sélectionné·e pour la maraude du $date (${maraude.artist}). '
                  'Peux-tu confirmer ta place dès que possible ?',
          };
          return '$request\n$url';
        })
        .join('\n\n');
    return '$greeting\n\n$requests\n\nMerci !\nL’équipe Club Sandwich';
  }

  Future<void> _copy(String message) async {
    try {
      await Clipboard.setData(ClipboardData(text: message));
      if (mounted) setState(() => _feedback = 'Message copié.');
    } catch (_) {
      if (mounted) {
        setState(() => _feedback = 'Sélectionnez le texte pour le copier.');
      }
    }
  }

  Future<void> _openWhatsApp(Uri link) async {
    try {
      if (await launchUrl(
        link,
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_blank',
      )) {
        return;
      }
    } catch (_) {
      // The copy action is still available if the browser blocks the tab.
    }
    if (mounted) {
      setState(
        () => _feedback = 'WhatsApp n’a pas pu s’ouvrir. Copiez le message.',
      );
    }
  }
}
