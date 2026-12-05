import 'package:club_sandwich/design_system/tokens/ds_typography.dart';
import 'package:club_sandwich/features/auth/application/auth_providers.dart';
import 'package:club_sandwich/features/auth/domain/user_account.dart';
import 'package:club_sandwich/features/concerts/data/concert_providers.dart';
import 'package:club_sandwich/features/concerts/domain/concert.dart';
import 'package:club_sandwich/features/concerts/presentation/concert_formatters.dart';
import 'package:club_sandwich/features/volunteers/data/concert_volunteer_providers.dart';
import 'package:club_sandwich/features/volunteers/domain/concert_volunteer_application.dart';
import 'package:club_sandwich/features/volunteers/domain/volunteer_reminder.dart';
import 'package:club_sandwich/features/volunteers/presentation/confirmation_reminder_dialog.dart';
import 'package:club_sandwich/features/volunteers/presentation/volunteer_reminder_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class PlanningVolunteers extends ConsumerWidget {
  const PlanningVolunteers({required this.concert, super.key});
  final Concert concert;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(currentUserContextProvider).asData?.value;
    if (account == null ||
        account.role != AppUserRole.admin ||
        account.status != UserAccountStatus.active) {
      return const SizedBox.shrink();
    }
    final provider = concertVolunteerSectionProvider(concert.id);
    final section = ref.watch(provider);
    final directory = ref.watch(managedUsersProvider);
    final users = {
      for (final user in directory.asData?.value ?? <ManagedUser>[])
        user.profileId: user,
    };
    final active = canRemindForConcert(concert, DateTime.now());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('Suivi des bénévoles', style: DsTypography.h3),
            ),
            IconButton(
              tooltip: 'Actualiser le suivi',
              icon: const Icon(Icons.refresh),
              onPressed: () {
                ref.invalidate(provider);
                ref.invalidate(managedUsersProvider);
              },
            ),
          ],
        ),
        if (section.hasError)
          const Text(
            'Impossible de charger les réponses. Actualise le suivi pour réessayer.',
          )
        else if (section.asData == null)
          const LinearProgressIndicator()
        else if (section.requireValue.isAdmin &&
            section.requireValue.currentUserId == account.profileId) ...[
          _PlanningRoster(
            concert: concert,
            section: section.requireValue,
            users: users,
            canRemind: active,
          ),
          if (active && directory.hasError)
            TextButton.icon(
              onPressed: () => ref.invalidate(managedUsersProvider),
              icon: const Icon(Icons.refresh),
              label: const Text('Recharger les bénévoles à relancer'),
            )
          else if (active && directory.asData == null)
            const LinearProgressIndicator()
          else if (active && concert.maraudeStatus == MaraudeStatus.open) ...[
            const Divider(height: 24),
            _AvailabilityReminder(
              concert: concert,
              eligible: [
                for (final user in users.values)
                  if (user.role == AppUserRole.volunteer &&
                      user.status == UserAccountStatus.active &&
                      volunteerHasNotResponded(
                        concert,
                        section.requireValue,
                        user.profileId,
                      ))
                    user,
              ]..sort((a, b) => a.displayName.compareTo(b.displayName)),
            ),
          ],
        ],
      ],
    );
  }
}

enum _ResponseGroup {
  awaiting('En attente de confirmation'),
  confirmed('Participations confirmées'),
  selected('Sélectionnés, confirmation non demandée'),
  available('Disponibles, en attente de sélection'),
  unavailable('Indisponibles'),
  notSelected('Non retenus'),
  withdrawn('Désistements');

  const _ResponseGroup(this.label);
  final String label;

  static _ResponseGroup forApplication(ConcertVolunteerApplication app) =>
      switch (app.status) {
        ConcertVolunteerStatus.selected
            when app.confirmationStatus ==
                VolunteerConfirmationStatus.confirmed =>
          confirmed,
        ConcertVolunteerStatus.selected when app.awaitsLockedRoleConfirmation =>
          awaiting,
        ConcertVolunteerStatus.selected => selected,
        ConcertVolunteerStatus.pending => available,
        ConcertVolunteerStatus.notSelected => notSelected,
        ConcertVolunteerStatus.withdrawn => withdrawn,
      };
}

typedef _RosterMember = ({String name, String? detail, String? reminderId});

class _PlanningRoster extends ConsumerWidget {
  const _PlanningRoster({
    required this.concert,
    required this.section,
    required this.users,
    required this.canRemind,
  });
  final Concert concert;
  final ConcertVolunteerSectionData section;
  final Map<String, ManagedUser> users;
  final bool canRemind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = {
      for (final group in _ResponseGroup.values) group: <_RosterMember>[],
    };
    for (final app in section.applications) {
      final user = users[app.userId];
      final group = _ResponseGroup.forApplication(app);
      var role = app.teamRole?.label;
      if (group == _ResponseGroup.selected && canRemind) {
        if (role == null) {
          role = 'Rôle à attribuer';
        } else if (!app.teamRoleLocked) {
          role = '$role · à verrouiller';
        }
      }
      final details = <String>[?role];
      if (group == _ResponseGroup.awaiting && canRemind) {
        final due = app.confirmationDueAt;
        if (user?.status == UserAccountStatus.disabled) {
          details.add('Compte désactivé');
        } else if (due == null || app.confirmationIsOverdue) {
          details.add('Délai à renouveler');
        } else {
          final deadline = formatFrenchDateTime(due).replaceFirst('\n', ' à ');
          details.add('À confirmer avant le $deadline');
        }
      }
      groups[group]!.add((
        name: user?.displayName ?? app.displayName,
        detail: details.isEmpty ? null : details.join(' · '),
        reminderId:
            canRemind &&
                group == _ResponseGroup.awaiting &&
                user?.role == AppUserRole.volunteer &&
                user?.status == UserAccountStatus.active
            ? app.id
            : null,
      ));
    }
    for (final response in section.unavailableVolunteers) {
      groups[_ResponseGroup.unavailable]!.add((
        name: users[response.userId]?.displayName ?? response.displayName,
        detail: null,
        reminderId: null,
      ));
    }
    if (groups.values.every((group) => group.isEmpty)) {
      return const Text('Aucun bénévole ne s’est encore positionné.');
    }

    for (final members in groups.values) {
      members.sort((a, b) => a.name.compareTo(b.name));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in groups.entries)
          if (entry.value.isNotEmpty)
            Padding(
              key: ValueKey('planning-group-${entry.key.name}'),
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${entry.key == _ResponseGroup.awaiting && !canRemind ? 'Participations non confirmées' : entry.key.label} · ${entry.value.length}',
                    style: DsTypography.label.copyWith(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  for (final member in entry.value)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  member.name,
                                  style: Theme.of(context).textTheme.bodyLarge,
                                ),
                                if (member.detail case final detail?)
                                  Text(detail, style: DsTypography.meta),
                              ],
                            ),
                          ),
                          if (member.reminderId case final id?)
                            TextButton(
                              key: ValueKey('planning-remind-$id'),
                              onPressed: () {
                                ref.invalidate(
                                  concertVolunteerSectionProvider(concert.id),
                                );
                                ref.invalidate(
                                  concertDetailsProvider(concert.id),
                                );
                                showDialog<void>(
                                  context: context,
                                  builder: (_) => ConfirmationReminderDialog(
                                    concertId: concert.id,
                                    applicationId: id,
                                  ),
                                );
                              },
                              child: Text(
                                'Relancer',
                                semanticsLabel:
                                    'Relancer la confirmation de ${member.name}',
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
      ],
    );
  }
}

class _AvailabilityReminder extends StatefulWidget {
  const _AvailabilityReminder({required this.concert, required this.eligible});
  final Concert concert;
  final List<ManagedUser> eligible;

  @override
  State<_AvailabilityReminder> createState() => _AvailabilityReminderState();
}

class _AvailabilityReminderState extends State<_AvailabilityReminder> {
  String? _volunteerId;

  @override
  Widget build(BuildContext context) {
    final eligible = widget.eligible;
    if (eligible.isEmpty) {
      return const Text('Aucune disponibilité à relancer pour cette maraude.');
    }
    final selected = eligible
        .where((user) => user.profileId == _volunteerId)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Relancer les disponibilités', style: DsTypography.h3),
        const SizedBox(height: 8),
        InputDecorator(
          decoration: InputDecoration(
            labelText: 'Disponibilités sans réponse · ${eligible.length}',
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const ValueKey('planning-volunteer'),
              isExpanded: true,
              isDense: true,
              hint: const Text('Choisir un bénévole'),
              value: selected?.profileId,
              items: [
                for (final user in eligible)
                  DropdownMenuItem(
                    value: user.profileId,
                    child: Text(
                      user.displayName,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) => setState(() => _volunteerId = id),
            ),
          ),
        ),
        if (selected != null) ...[
          const SizedBox(height: 12),
          VolunteerReminderEditor(
            key: ValueKey(selected.profileId),
            volunteer: selected,
            initialMaraudes: [widget.concert],
          ),
        ],
      ],
    );
  }
}
