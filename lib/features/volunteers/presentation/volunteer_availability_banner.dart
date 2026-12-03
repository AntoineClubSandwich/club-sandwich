import 'package:club_sandwich/design_system/tokens/ds_spacing.dart';
import 'package:club_sandwich/features/concerts/domain/maraude_operation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

List<MaraudeOverview> unansweredMaraudesThisMonth(
  Iterable<MaraudeOverview> maraudes,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  final nextMonth = DateTime(now.year, now.month + 1);
  return maraudes
      .where(
        (maraude) =>
            maraude.isOpenForApplication &&
            !maraude.isOwnUnavailable &&
            !maraude.date.isBefore(today) &&
            maraude.date.isBefore(nextMonth),
      )
      .toList()
    ..sort((a, b) => a.date.compareTo(b.date));
}

class VolunteerAvailabilityBanner extends StatelessWidget {
  const VolunteerAvailabilityBanner({required this.items, super.key});

  final List<MaraudeOverview> items;

  @override
  Widget build(BuildContext context) {
    final unanswered = unansweredMaraudesThisMonth(items, DateTime.now());
    if (unanswered.isEmpty) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;
    final count = unanswered.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpacing.md),
      child: MaterialBanner(
        backgroundColor: colors.primaryContainer,
        leading: Icon(
          Icons.event_available_outlined,
          color: colors.onPrimaryContainer,
        ),
        content: Text(
          count == 1
              ? 'Il te reste 1 maraude à laquelle répondre ce mois-ci.'
              : 'Il te reste $count maraudes auxquelles répondre ce mois-ci.',
          style: TextStyle(color: colors.onPrimaryContainer),
        ),
        actions: [
          TextButton(
            onPressed: () => _showMaraudes(context, unanswered),
            child: const Text('Voir les maraudes'),
          ),
        ],
      ),
    );
  }

  void _showMaraudes(BuildContext context, List<MaraudeOverview> unanswered) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Maraudes sans réponse ce mois-ci'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final maraude in unanswered)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(maraude.artist),
                    subtitle: Text(
                      MaterialLocalizations.of(
                        context,
                      ).formatFullDate(maraude.date),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.of(dialogContext).pop();
                      context.go('/maraudes/${maraude.concertId}');
                    },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }
}
