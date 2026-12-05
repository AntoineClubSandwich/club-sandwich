import 'package:club_sandwich/design_system/tokens/ds_typography.dart';
import 'package:club_sandwich/features/concerts/presentation/concert_formatters.dart';
import 'package:flutter/material.dart';

const agendaIndigo = Color(0xFF293283);
const agendaTint = Color(0xFFEEF2FC);

class AgendaDay extends StatelessWidget {
  const AgendaDay(this.date, {this.selected = false, super.key});

  final DateTime date;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : agendaIndigo;
    return ExcludeSemantics(
      child: Container(
        constraints: const BoxConstraints(minWidth: 48),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? agendaIndigo : agendaTint,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              frenchWeekday(date).substring(0, 3),
              style: DsTypography.caption.copyWith(color: color),
            ),
            Text(
              '${date.day}',
              style: DsTypography.h2.copyWith(
                fontFamily: 'Archivo',
                fontWeight: FontWeight.w800,
                color: color,
                height: 1.05,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AgendaSpotlight extends StatelessWidget {
  const AgendaSpotlight({
    required this.label,
    required this.title,
    required this.subtitle,
    this.detail,
    this.action,
    this.onOpen,
    super.key,
  });

  final String label;
  final String title;
  final String subtitle;
  final String? detail;
  final String? action;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: agendaIndigo,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: DsTypography.label.copyWith(
              color: const Color(0xFFDFE5FF),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            style: DsTypography.h1.copyWith(
              fontFamily: 'Archivo',
              fontSize: 38,
              height: 1.12,
              letterSpacing: -1.2,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: DsTypography.h3.copyWith(color: Colors.white)),
          if (detail != null) ...[
            const SizedBox(height: 4),
            Text(
              detail!,
              style: DsTypography.body.copyWith(color: const Color(0xFFE7EBFF)),
            ),
          ],
          if (onOpen != null && action != null) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: agendaIndigo,
              ),
              onPressed: onOpen,
              icon: const Icon(Icons.arrow_outward, size: 18),
              label: Text(action!),
            ),
          ],
        ],
      ),
    );
  }
}
