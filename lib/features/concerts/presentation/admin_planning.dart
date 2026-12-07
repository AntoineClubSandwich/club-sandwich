import 'package:club_sandwich/design_system/tokens/ds_typography.dart';
import 'package:club_sandwich/features/concerts/data/concert_providers.dart';
import 'package:club_sandwich/features/concerts/domain/concert.dart';
import 'package:club_sandwich/features/concerts/domain/maraude_operation.dart';
import 'package:club_sandwich/features/concerts/presentation/agenda_widgets.dart';
import 'package:club_sandwich/features/concerts/presentation/concert_formatters.dart';
import 'package:club_sandwich/features/concerts/presentation/planning_volunteers.dart';
import 'package:club_sandwich/features/volunteers/domain/volunteer_reminder.dart';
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

  void _showVolunteers(BuildContext context, Concert concert) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: .85,
        child: Consumer(
          builder: (_, ref, _) {
            final concerts = ref.watch(concertsProvider);
            final current = concerts.value
                ?.where((item) => item.id == concert.id)
                .firstOrNull;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (current != null) ...[
                  Text(
                    [
                      agendaDate(current.date),
                      ?current.venueName,
                      current.artist,
                    ].join(' · '),
                    style: DsTypography.label,
                  ),
                  const SizedBox(height: 12),
                  PlanningVolunteers(
                    key: ValueKey(current.id),
                    concert: current,
                  ),
                ] else if (concerts.isLoading)
                  const LinearProgressIndicator()
                else if (concerts.hasError)
                  TextButton(
                    onPressed: () => ref.invalidate(concertsProvider),
                    child: const Text('Recharger la maraude'),
                  )
                else
                  const Text('Cette maraude n’est plus disponible.'),
              ],
            );
          },
        ),
      ),
    );
  }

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
    final selectedOverview = byId[selected.id];
    final confirmed = selectedOverview?.confirmedCount;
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
                          if (!wide)
                            TextButton.icon(
                              key: ValueKey('planning-team-${concert.id}'),
                              icon: const Icon(Icons.groups_outlined, size: 18),
                              label: const Text('Voir les bénévoles'),
                              onPressed: () =>
                                  _showVolunteers(context, concert),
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
                                !canRemindForConcert(concert, DateTime.now())
                            ? null
                            : () => _showVolunteers(context, concert),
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
                                detail: confirmed == null
                                    ? null
                                    : '$confirmed confirmé${confirmed > 1 ? 's' : ''} · minimum $minimumMaraudeTeamSize',
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _staffing(
                                        selected,
                                        selectedOverview,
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
                              const Divider(),
                              PlanningVolunteers(
                                key: ValueKey(selected.id),
                                concert: selected,
                              ),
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
  if (item.isReadyForTeamValidation) return 'Équipe prête à valider';
  if (concert.maraudeStatus == MaraudeStatus.open) {
    final missing = minimumMaraudeTeamSize - item.selectedCount;
    if (missing <= 0) return 'Rôles à vérifier';
    return missing == 1 ? '1 place à pourvoir' : '$missing places à pourvoir';
  }
  if (item.confirmedCount >= minimumMaraudeTeamSize &&
      item.confirmedLeaderCount == 1) {
    return 'Équipe complète';
  }
  final needed = minimumMaraudeTeamSize - item.confirmedCount;
  if (needed <= 0) return 'Responsable à confirmer';
  if (needed == 1 && item.confirmedLeaderCount == 0) {
    return 'Responsable à trouver';
  }
  return needed == 1 ? '1 place à pourvoir' : '$needed places à pourvoir';
}
