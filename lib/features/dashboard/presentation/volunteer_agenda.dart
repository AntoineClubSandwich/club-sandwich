import 'package:club_sandwich/design_system/tokens/ds_typography.dart';
import 'package:club_sandwich/features/concerts/data/concert_providers.dart';
import 'package:club_sandwich/features/concerts/domain/maraude_operation.dart';
import 'package:club_sandwich/features/concerts/presentation/agenda_widgets.dart';
import 'package:club_sandwich/features/concerts/presentation/concert_formatters.dart';
import 'package:club_sandwich/features/concerts/presentation/maraude_answer_actions.dart';
import 'package:club_sandwich/features/concerts/presentation/maraude_list_section.dart';
import 'package:club_sandwich/features/volunteers/domain/concert_volunteer_application.dart';
import 'package:club_sandwich/features/volunteers/presentation/volunteer_availability_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class VolunteerAgenda extends StatelessWidget {
  const VolunteerAgenda({required this.items, required this.today, super.key});

  final List<MaraudeOverview> items;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final agenda = VolunteerMaraudeAgenda(items, today);
    final unanswered = unansweredMaraudesThisMonth(items, today);
    final missions = agenda.upcoming.where(
      (item) =>
          item.ownStatus == ConcertVolunteerStatus.selected &&
          item.ownConfirmationStatus == VolunteerConfirmationStatus.confirmed,
    );
    final tonight = missions
        .where((item) => DateUtils.isSameDay(item.date, today))
        .firstOrNull;
    final confirmation = agenda.toConfirm.firstOrNull;
    final nextMission = missions.firstOrNull;
    final focus = tonight ?? confirmation ?? nextMission;
    final pendingConfirmation = focus != null && focus == confirmation;
    final spotlight = focus == null
        ? null
        : _MissionSpotlight(
            item: focus,
            label: pendingConfirmation
                ? 'Participation à confirmer'
                : focus == tonight
                ? 'Ma maraude aujourd’hui'
                : 'Prochaine mission',
            confirm: pendingConfirmation,
          );
    final responsesFirst =
        tonight == null && confirmation == null && unanswered.isNotEmpty;
    final later = agenda.toAnswer.where(
      (item) => !DateUtils.isSameMonth(item.date, today),
    );
    final otherConfirmations = agenda.toConfirm
        .where((item) => item != focus)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (spotlight != null && !responsesFirst) spotlight,
        if (unanswered.isNotEmpty)
          _AnswerSection(
            title: 'Mes dispos de ${frenchMonth(today)}',
            items: unanswered,
            monthly: true,
          ),
        if (spotlight != null && responsesFirst) spotlight,
        if (otherConfirmations.isNotEmpty)
          MaraudeListSection(
            title: 'Participations à confirmer',
            items: otherConfirmations,
            actionLabel: 'Confirmer ma participation',
          ),
        if (later.isNotEmpty)
          _AnswerSection(
            title: 'Prochaines dates ouvertes',
            items: later.take(3).toList(),
          ),
        if (focus == null && agenda.toAnswer.isEmpty && agenda.upcoming.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Text('Aucune action en attente.'),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => context.go('/maraudes'),
            icon: const Icon(Icons.calendar_today_outlined, size: 18),
            label: const Text('Toutes les maraudes à venir'),
          ),
        ),
        MaraudeListSection(
          title: 'Disponibilités en attente',
          items: agenda.upcoming
              .where((item) => item.ownStatus == ConcertVolunteerStatus.pending)
              .take(3)
              .toList(),
          actionLabel: 'En attente de sélection',
        ),
        MaraudeListSection(
          title: 'Indisponibilités renseignées',
          items: agenda.upcoming
              .where(
                (item) => item.isOpenForApplication && item.isOwnUnavailable,
              )
              .take(3)
              .toList(),
          showAnswerActions: true,
        ),
      ],
    );
  }
}

class _MissionSpotlight extends ConsumerWidget {
  const _MissionSpotlight({
    required this.item,
    required this.label,
    required this.confirm,
  });
  final MaraudeOverview item;
  final String label;
  final bool confirm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final time = meetingTime(item.cateringClosesAt);
    final venue = confirm
        ? null
        : ref
              .watch(concertDetailsProvider(item.concertId))
              .asData
              ?.value
              ?.venue;
    final details = [
      item.artist,
      if (item.ownTeamRole != null) 'Rôle : ${item.ownTeamRole!.label}',
      ?venue?.artistEntranceDetails,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AgendaSpotlight(
        label: '$label · ${agendaDate(item.date)}',
        title: time ?? item.venueName,
        subtitle: time == null ? 'Horaire à préciser' : item.venueName,
        detail: details.join('\n'),
        action: confirm ? 'Confirmer ma participation' : 'Voir mon rendez-vous',
        onOpen: () => context.go('/maraudes/${item.concertId}'),
      ),
    );
  }
}

class _AnswerSection extends StatelessWidget {
  const _AnswerSection({
    required this.title,
    required this.items,
    this.monthly = false,
  });
  final String title;
  final List<MaraudeOverview> items;
  final bool monthly;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                title,
                style: DsTypography.h2.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (monthly)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: agendaTint,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Text(
                      '${items.length} ${items.length == 1 ? 'date' : 'dates'} sans réponse',
                      style: DsTypography.label.copyWith(color: agendaIndigo),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final item in items)
            Padding(
              key: ValueKey('availability-${item.concertId}'),
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    label: formatLongFrenchDate(item.date),
                    child: AgendaDay(item.date),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.venueName,
                                    style: DsTypography.h3.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurface,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    [
                                      item.artist,
                                      if (!monthly)
                                        formatLongFrenchDate(item.date),
                                      meetingTime(item.cateringClosesAt) ??
                                          'Horaire à préciser',
                                    ].join(' · '),
                                    style: DsTypography.meta,
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: () =>
                                  context.go('/maraudes/${item.concertId}'),
                              child: const Text('Voir la fiche'),
                            ),
                          ],
                        ),
                        MaraudeAnswerActions(maraude: item, compact: true),
                        const Divider(height: 12),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
