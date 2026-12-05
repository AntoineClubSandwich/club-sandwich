import 'package:club_sandwich/design_system/tokens/ds_typography.dart';
import 'package:club_sandwich/features/concerts/data/concert_providers.dart';
import 'package:club_sandwich/features/concerts/domain/concert.dart';
import 'package:club_sandwich/features/concerts/presentation/agenda_widgets.dart';
import 'package:club_sandwich/features/concerts/presentation/concert_formatters.dart';
import 'package:club_sandwich/shared/utils/error_messages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class MeetingScreen extends ConsumerStatefulWidget {
  const MeetingScreen({required this.concert, super.key});
  final Concert concert;

  @override
  ConsumerState<MeetingScreen> createState() => _MeetingScreenState();
}

class _MeetingScreenState extends ConsumerState<MeetingScreen> {
  late String? _initial = widget.concert.cateringClosesAt;
  late String? _closesAt = _initial;
  bool _saving = false;
  String? _error;
  bool _conflict = false;

  Future<void> _chooseTime() async {
    final parts = _closesAt?.split(':');
    final time = await showTimePicker(
      context: context,
      cancelText: 'Annuler',
      confirmText: 'Valider',
      helpText: 'Fermeture du catering',
      hourLabelText: 'Heure',
      minuteLabelText: 'Minute',
      initialTime: parts == null
          ? TimeOfDay.now()
          : TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (!mounted || time == null) return;
    setState(() {
      _error = null;
      _closesAt =
          "${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}";
    });
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/maraudes/${widget.concert.id}');
    }
  }

  Future<void> _save() async {
    final id = widget.concert.id;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await ref
          .read(concertRepositoryProvider)
          .updateCateringClose(id, _closesAt, previous: _initial);
      if (!mounted) return;
      if (!saved) {
        setState(() {
          _conflict = true;
          _error =
              'La maraude a été modifiée. Rechargez le rendez-vous pour voir les horaires à jour.';
        });
        return;
      }
      ref.invalidate(concertsProvider);
      ref.invalidate(concertDetailsProvider(id));
      ref.invalidate(maraudeOverviewProvider);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Rendez-vous enregistré.')));
      _back();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = describeError(
            error,
            'Impossible d’enregistrer le rendez-vous.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reload() async {
    setState(() => _saving = true);
    try {
      final current = await ref.refresh(
        concertDetailsProvider(widget.concert.id).future,
      );
      if (!mounted || current == null) return;
      setState(() {
        _initial = current.cateringClosesAt;
        _closesAt = _initial;
        _error = null;
        _conflict = false;
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = describeError(
            error,
            'Impossible de recharger le rendez-vous.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final concert = widget.concert;
    final entrance = concert.venue?.artistEntranceDetails;
    final time = meetingTime(_closesAt);
    final changed = _closesAt != null && _initial != null
        ? formatDatabaseTime(_closesAt!) != formatDatabaseTime(_initial!)
        : _closesAt != _initial;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _saving ? null : _back,
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('Retour'),
                    ),
                  ),
                  Text(
                    [agendaDate(concert.date), ?concert.venueName].join(' · '),
                    style: DsTypography.label.copyWith(color: agendaIndigo),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Le rendez-vous',
                    style: DsTypography.h1.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  Text(concert.artist, style: DsTypography.body),
                  const SizedBox(height: 16),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('Par où entrer ?', style: DsTypography.h3),
                          Text(
                            entrance ??
                                'Entrée artistes à préciser par l’équipe qui gère la salle.',
                          ),
                          const Divider(height: 28),
                          const Text(
                            'Fermeture du catering',
                            style: DsTypography.h3,
                          ),
                          const SizedBox(height: 6),
                          OutlinedButton.icon(
                            key: const ValueKey('meeting-time'),
                            onPressed: _saving || _conflict
                                ? null
                                : _chooseTime,
                            icon: const Icon(Icons.schedule),
                            label: Text(
                              _closesAt == null
                                  ? 'Choisir une heure'
                                  : formatDatabaseTime(_closesAt!),
                            ),
                          ),
                          if (_closesAt != null)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: _saving || _conflict
                                    ? null
                                    : () => setState(() => _closesAt = null),
                                child: const Text('Retirer l’horaire'),
                              ),
                            ),
                          Text(
                            time == null
                                ? 'Le rendez-vous est fixé 15 minutes avant la fermeture du catering.'
                                : 'Rendez-vous bénévole à $time, 15 minutes avant la fermeture.',
                          ),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(_error!),
                              ),
                            ),
                          if (_conflict)
                            TextButton(
                              onPressed: _saving ? null : _reload,
                              child: const Text('Recharger le rendez-vous'),
                            ),
                          const SizedBox(height: 18),
                          FilledButton(
                            onPressed: _saving || !changed || _conflict
                                ? null
                                : _save,
                            child: Text(
                              _saving
                                  ? 'Enregistrement…'
                                  : 'Enregistrer le rendez-vous',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
