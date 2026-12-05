import 'package:club_sandwich/design_system/tokens/ds_typography.dart';
import 'package:club_sandwich/features/auth/application/auth_providers.dart';
import 'package:club_sandwich/features/auth/domain/user_account.dart';
import 'package:club_sandwich/features/concerts/data/concert_providers.dart';
import 'package:club_sandwich/features/concerts/domain/concert.dart';
import 'package:club_sandwich/features/concerts/domain/maraude_operation.dart';
import 'package:club_sandwich/features/concerts/presentation/agenda_widgets.dart';
import 'package:club_sandwich/features/concerts/presentation/concert_formatters.dart';
import 'package:club_sandwich/features/volunteers/data/concert_volunteer_providers.dart';
import 'package:club_sandwich/features/volunteers/domain/volunteer_reminder.dart';
import 'package:club_sandwich/features/volunteers/presentation/volunteer_reminder_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class AdminPlanning extends ConsumerStatefulWidget {
  const AdminPlanning({
    required this.concerts,
    required this.archived,
    required this.menu,
    super.key,
  });
  final List<Concert> concerts;
  final bool archived;
  final Widget Function(Concert concert, VoidCallback? onRemind) menu;

  @override
  ConsumerState<AdminPlanning> createState() => _AdminPlanningState();
}

class _AdminPlanningState extends ConsumerState<AdminPlanning> {
  String? _selectedId;

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(maraudeOverviewProvider);
    final byId = {
      for (final item in overview.asData?.value ?? <MaraudeOverview>[])
        item.concertId: item,
    };
    final concerts = widget.concerts;
    final selected =
        concerts.where((concert) => concert.id == _selectedId).firstOrNull ??
        concerts.first;
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.crossAxisExtent >= 820;
        Widget row(BuildContext context, int index) {
          final concert = concerts[index];
          final active = selected.id == concert.id && wide;
          final status = _staffing(concert, byId[concert.id], widget.archived);
          return Material(
            color: active ? agendaTint : Colors.white,
            child: InkWell(
              key: ValueKey('concert-card-${concert.id}'),
              onTap: () {
                if (wide) {
                  setState(() => _selectedId = concert.id);
                } else {
                  context.go('/maraudes/${concert.id}');
                }
              },
              child: Container(
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: active ? agendaIndigo : Colors.transparent,
                      width: 4,
                    ),
                    bottom: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Semantics(
                      label: formatLongFrenchDate(concert.date),
                      child: AgendaDay(concert.date, selected: active),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            concert.venueName ?? concert.artist,
                            style: DsTypography.h3,
                          ),
                          Text(
                            [
                              if (concert.venueName != null) concert.artist,
                              formatLongFrenchDate(concert.date),
                            ].join(' · '),
                            style: DsTypography.meta,
                          ),
                          Text(
                            status,
                            style: DsTypography.label.copyWith(
                              color: agendaIndigo,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (meetingTime(concert.cateringClosesAt) case final time?)
                      Text(time, style: DsTypography.label),
                    if (!wide)
                      widget.menu(
                        concert,
                        widget.archived ||
                                concert.maraudeStatus != MaraudeStatus.open
                            ? null
                            : () {
                                showModalBottomSheet<void>(
                                  context: context,
                                  isScrollControlled: true,
                                  useSafeArea: true,
                                  showDragHandle: true,
                                  builder: (_) => FractionallySizedBox(
                                    heightFactor: .85,
                                    child: ListView(
                                      padding: const EdgeInsets.all(16),
                                      children: [
                                        Text(
                                          [
                                            agendaDate(concert.date),
                                            ?concert.venueName,
                                            concert.artist,
                                          ].join(' · '),
                                          style: DsTypography.label,
                                        ),
                                        const SizedBox(height: 12),
                                        _PlanningReminder(concert: concert),
                                      ],
                                    ),
                                  ),
                                );
                              },
                      ),
                  ],
                ),
              ),
            ),
          );
        }

        if (!wide) {
          return SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
            sliver: SliverList.builder(
              itemCount: concerts.length,
              itemBuilder: row,
            ),
          );
        }
        return SliverFillRemaining(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 4,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ListView.builder(
                      primary: false,
                      padding: const EdgeInsets.only(bottom: 80),
                      itemCount: concerts.length,
                      itemBuilder: row,
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  flex: 5,
                  child: ListView(
                    primary: false,
                    padding: const EdgeInsets.only(bottom: 88),
                    children: [
                      Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              AgendaSpotlight(
                                label: agendaDate(selected.date),
                                title: selected.venueName ?? selected.artist,
                                subtitle: [
                                  if (selected.venueName != null)
                                    selected.artist,
                                  if (meetingTime(selected.cateringClosesAt)
                                      case final time?)
                                    'Rendez-vous à $time',
                                ].join(' · '),
                                detail: byId[selected.id] == null
                                    ? null
                                    : '${byId[selected.id]!.confirmedCount} / 3 confirmés',
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _staffing(
                                        selected,
                                        byId[selected.id],
                                        widget.archived,
                                      ),
                                      style: DsTypography.label,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        context.go('/maraudes/${selected.id}'),
                                    child: const Text('Ouvrir la fiche'),
                                  ),
                                  widget.menu(selected, null),
                                ],
                              ),
                              if (!widget.archived &&
                                  selected.maraudeStatus ==
                                      MaraudeStatus.open) ...[
                                const Divider(),
                                _PlanningReminder(
                                  key: ValueKey(selected.id),
                                  concert: selected,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

String _staffing(Concert concert, MaraudeOverview? item, bool archived) {
  if (archived ||
      (concert.maraudeStatus != MaraudeStatus.open &&
          concert.maraudeStatus != MaraudeStatus.teamReady)) {
    return concert.maraudeStatus.label;
  }
  if (item == null) {
    return '${concert.selectedVolunteerCount} bénévole${concert.selectedVolunteerCount == 1 ? '' : 's'} sélectionné${concert.selectedVolunteerCount == 1 ? '' : 's'}';
  }
  if (item.confirmedCount >= 3 && item.confirmedLeaderCount == 1) {
    return 'Équipe complète';
  }
  final needed = 3 - item.confirmedCount;
  if (needed <= 0) return 'Responsable à confirmer';
  if (needed == 1 && item.confirmedLeaderCount == 0) {
    return 'Responsable à trouver';
  }
  return needed == 1 ? '1 place à pourvoir' : '$needed places à pourvoir';
}

class _PlanningReminder extends ConsumerStatefulWidget {
  const _PlanningReminder({required this.concert, super.key});
  final Concert concert;

  @override
  ConsumerState<_PlanningReminder> createState() => _PlanningReminderState();
}

class _PlanningReminderState extends ConsumerState<_PlanningReminder> {
  String? _volunteerId;

  @override
  Widget build(BuildContext context) {
    final users = ref.watch(managedUsersProvider);
    final sectionProvider = concertVolunteerSectionProvider(widget.concert.id);
    final section = ref.watch(sectionProvider);
    if (users.hasError || section.hasError) {
      return TextButton.icon(
        onPressed: () {
          ref.invalidate(managedUsersProvider);
          ref.invalidate(sectionProvider);
        },
        icon: const Icon(Icons.refresh),
        label: const Text('Recharger les bénévoles à relancer'),
      );
    }
    if (users.asData == null || section.asData == null) {
      return const LinearProgressIndicator();
    }
    final eligible =
        users.requireValue
            .where(
              (user) =>
                  user.role == AppUserRole.volunteer &&
                  user.status == UserAccountStatus.active &&
                  volunteerHasNotResponded(
                    widget.concert,
                    section.requireValue,
                    user.profileId,
                  ),
            )
            .toList()
          ..sort((a, b) => a.displayName.compareTo(b.displayName));
    if (eligible.isEmpty) {
      return const Text('Aucun bénévole à relancer pour cette date.');
    }
    final selected = eligible
        .where((user) => user.profileId == _volunteerId)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Relancer un bénévole', style: DsTypography.h3),
        const SizedBox(height: 8),
        InputDecorator(
          decoration: const InputDecoration(
            labelText: 'Bénévoles sans réponse',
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
