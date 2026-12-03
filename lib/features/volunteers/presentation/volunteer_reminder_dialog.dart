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
    required this.onSelected,
    super.key,
  });

  final Concert? selected;
  final ValueChanged<Concert?> onSelected;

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
            return DropdownButton<Concert>(
              value: maraudes
                  .where((entry) => entry.id == selected?.id)
                  .firstOrNull,
              isExpanded: true,
              hint: const Text('Choisir une maraude'),
              items: [
                for (final concert in maraudes)
                  DropdownMenuItem(
                    value: concert,
                    child: Text(
                      '${concert.artist} · ${MaterialLocalizations.of(context).formatShortDate(concert.date)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: onSelected,
            );
          },
        );
  }
}

class VolunteerReminderDialog extends ConsumerStatefulWidget {
  const VolunteerReminderDialog({
    required this.volunteer,
    this.initialMaraude,
    super.key,
  });

  final ManagedUser volunteer;
  final Concert? initialMaraude;

  @override
  ConsumerState<VolunteerReminderDialog> createState() =>
      _VolunteerReminderDialogState();
}

class _VolunteerReminderDialogState
    extends ConsumerState<VolunteerReminderDialog> {
  late Concert? _maraude = widget.initialMaraude;
  String? _feedback;

  @override
  Widget build(BuildContext context) {
    final volunteer = widget.volunteer;
    final maraude = _maraude;
    final section = maraude == null
        ? null
        : ref.watch(concertVolunteerSectionProvider(maraude.id));
    final data = section?.asData?.value;
    final reason = maraude == null || data == null
        ? null
        : volunteerReminderReason(maraude, data, volunteer.profileId);
    final message = maraude == null || reason == null
        ? null
        : _message(context, maraude, reason);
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
                selected: maraude,
                onSelected: (value) {
                  if (value != null) {
                    ref.invalidate(concertVolunteerSectionProvider(value.id));
                  }
                  setState(() {
                    _maraude = value;
                    _feedback = null;
                  });
                },
              ),
              if (section?.isLoading == true)
                const AppLoadingState(label: 'Vérification de la réponse'),
              if (section?.hasError == true)
                AppErrorState(
                  message: 'Impossible de vérifier la réponse.',
                  onRetry: () => ref.invalidate(
                    concertVolunteerSectionProvider(maraude!.id),
                  ),
                ),
              if (data != null && message == null)
                const Text('Aucune relance à faire pour cette maraude.'),
              if (message != null) ...[
                const SizedBox(height: DsSpacing.md),
                Text(
                  reason!.label,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: DsSpacing.sm),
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
    Concert maraude,
    VolunteerReminderReason reason,
  ) {
    final firstName = widget.volunteer.firstName.trim();
    final greeting = firstName.isEmpty ? 'Salut !' : 'Salut $firstName !';
    final date = MaterialLocalizations.of(context).formatFullDate(maraude.date);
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
    return '$greeting\n\n$request\n$url\n\nMerci !\nL’équipe Club Sandwich';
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
