import 'dart:async';

import 'package:club_sandwich/features/auth/application/auth_providers.dart';
import 'package:club_sandwich/features/auth/domain/user_account.dart';
import 'package:club_sandwich/features/concerts/data/concert_providers.dart';
import 'package:club_sandwich/features/concerts/presentation/concert_formatters.dart';
import 'package:club_sandwich/features/volunteers/data/concert_volunteer_providers.dart';
import 'package:club_sandwich/features/volunteers/domain/concert_volunteer_application.dart';
import 'package:club_sandwich/features/volunteers/domain/volunteer_reminder.dart';
import 'package:club_sandwich/features/volunteers/presentation/volunteer_reminder_dialog.dart';
import 'package:club_sandwich/shared/utils/error_messages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> showConfirmationReminder(
  WidgetRef ref, {
  required String concertId,
  required String applicationId,
}) {
  ref.invalidate(concertVolunteerSectionProvider(concertId));
  ref.invalidate(concertDetailsProvider(concertId));
  return showDialog<void>(
    context: ref.context,
    builder: (_) => ConfirmationReminderDialog(
      concertId: concertId,
      applicationId: applicationId,
    ),
  );
}

class ConfirmationReminderDialog extends ConsumerStatefulWidget {
  const ConfirmationReminderDialog({
    required this.concertId,
    required this.applicationId,
    super.key,
  });

  final String concertId;
  final String applicationId;

  @override
  ConsumerState<ConfirmationReminderDialog> createState() =>
      _ConfirmationReminderDialogState();
}

class _ConfirmationReminderDialogState
    extends ConsumerState<ConfirmationReminderDialog> {
  bool _sending = false;
  bool _sent = false;
  String? _error;

  DateTime? _deadline;
  Timer? _deadlineTimer;

  @override
  void dispose() {
    _deadlineTimer?.cancel();
    super.dispose();
  }

  bool _canConfirmBefore(DateTime? deadline) {
    final remaining = deadline?.difference(DateTime.now()) ?? Duration.zero;
    if (deadline != _deadline) {
      _deadline = deadline;
      _deadlineTimer?.cancel();
      if (remaining > Duration.zero) {
        _deadlineTimer = Timer(remaining, () => setState(() => _sent = false));
      }
    }
    return remaining > Duration.zero && _deadlineTimer?.isActive == true;
  }

  Future<void> _notify(String? message) async {
    if (_sending || _sent) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await sendVolunteerConfirmationReminder(
        ref,
        concertId: widget.concertId,
        applicationId: widget.applicationId,
        message: message,
      );
      if (mounted) setState(() => _sent = true);
    } catch (error) {
      if (mounted) {
        setState(
          () =>
              _error = describeError(error, 'Impossible d’envoyer le rappel.'),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(currentUserContextProvider).asData?.value;
    if (account == null ||
        account.role != AppUserRole.admin ||
        account.status != UserAccountStatus.active) {
      return _notice(
        const Text('Cette action est réservée aux administrateurs.'),
      );
    }
    final concertProvider = concertDetailsProvider(widget.concertId);
    final sectionProvider = concertVolunteerSectionProvider(widget.concertId);
    final details = ref.watch(concertProvider);
    final section = ref.watch(sectionProvider);
    final users = ref.watch(managedUsersProvider);
    if (details.hasError || section.hasError || users.hasError) {
      return _notice(
        TextButton.icon(
          icon: const Icon(Icons.refresh),
          label: const Text('Recharger les informations de la relance'),
          onPressed: () {
            if (details.hasError) ref.invalidate(concertProvider);
            if (section.hasError) ref.invalidate(sectionProvider);
            if (users.hasError) ref.invalidate(managedUsersProvider);
          },
        ),
      );
    }
    if (!details.hasValue || !section.hasValue || !users.hasValue) {
      return _notice(const LinearProgressIndicator());
    }
    final concert = details.requireValue;
    final data = section.requireValue;
    final application = data.applications
        .where(
          (a) =>
              a.id == widget.applicationId && a.concertId == widget.concertId,
        )
        .firstOrNull;
    if (!data.isAdmin ||
        data.currentUserId != account.profileId ||
        concert == null ||
        !canRemindForConcert(concert, DateTime.now()) ||
        application == null) {
      return _notice(
        const Text('Cette relance n’est plus disponible pour cette maraude.'),
      );
    }
    if (application.status == ConcertVolunteerStatus.selected &&
        application.confirmationStatus ==
            VolunteerConfirmationStatus.confirmed) {
      return _notice(const Text('La participation est déjà confirmée.'));
    }
    final volunteer = users.requireValue
        .where(
          (u) =>
              u.profileId == application.userId &&
              u.role == AppUserRole.volunteer &&
              u.status == UserAccountStatus.active,
        )
        .firstOrNull;
    if (volunteer == null || !application.awaitsLockedRoleConfirmation) {
      return _notice(
        const Text(
          'Il n’y a plus de confirmation à relancer pour cette personne.',
        ),
      );
    }

    final greeting = volunteer.firstName.trim().isEmpty
        ? 'Salut !'
        : 'Salut ${volunteer.firstName.trim()} !';
    final date = agendaDate(concert.date);
    final arrival = meetingTime(concert.cateringClosesAt);
    final appointment = [
      date,
      ?concert.venueName,
      concert.artist,
      if (arrival != null) 'rendez-vous à $arrival',
    ].join(' · ');
    final canConfirmNow = _canConfirmBefore(application.confirmationDueAt);
    final message =
        '$greeting\n\nTu fais partie de l’équipe pour cette maraude avec le rôle « ${application.teamRole!.label} ».\n'
        '$appointment\n\nPeux-tu ouvrir ta fiche de mission et confirmer ta participation sur Club Sandwich ?\n'
        '${maraudeReminderLink(concert.id)}\n\nMerci !\nL’équipe Club Sandwich';

    return AbsorbPointer(
      absorbing: details.isLoading || section.isLoading || users.isLoading,
      child: VolunteerReminderComposer(
        userId: volunteer.profileId,
        dialogTitle: 'Relancer ${volunteer.displayName}',
        message: message,
        externalActionsEnabled: canConfirmNow,
        fields: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!canConfirmNow) Text(appointment),
            Text(
              canConfirmNow
                  ? 'Une notification sur le site renouvelle le délai de confirmation de 24 h.'
                  : 'Pour rouvrir le délai de confirmation de 24 h, envoie un rappel sur le site.',
            ),
            if (_error != null)
              Semantics(liveRegion: true, child: Text(_error!)),
          ],
        ),
        notificationAction: (draft) => Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const ValueKey('send-confirmation-notification'),
            icon: const Icon(Icons.notifications_active_outlined),
            label: Text(
              _sent
                  ? 'Notification envoyée'
                  : _sending
                  ? 'Envoi en cours…'
                  : 'Envoyer une notification',
            ),
            onPressed: _sending || _sent || draft() == null
                ? null
                : () {
                    final current = draft();
                    if (current != null) _notify(current);
                  },
          ),
        ),
      ),
    );
  }

  Widget _notice(Widget content) => AlertDialog(
    title: const Text('Relance de confirmation'),
    content: content,
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Fermer'),
      ),
    ],
  );
}
