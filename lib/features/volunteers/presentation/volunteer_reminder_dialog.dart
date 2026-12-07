import 'package:club_sandwich/core/config/auth_redirect.dart';
import 'package:club_sandwich/design_system/tokens/ds_spacing.dart';
import 'package:club_sandwich/features/auth/application/auth_providers.dart';
import 'package:club_sandwich/features/auth/domain/user_account.dart';
import 'package:club_sandwich/features/concerts/data/concert_providers.dart';
import 'package:club_sandwich/features/concerts/domain/concert.dart';
import 'package:club_sandwich/features/concerts/presentation/concert_formatters.dart';
import 'package:club_sandwich/features/concerts/presentation/agenda_widgets.dart';
import 'package:club_sandwich/features/profiles/data/profile_providers.dart';
import 'package:club_sandwich/features/volunteers/data/concert_volunteer_providers.dart';
import 'package:club_sandwich/features/volunteers/domain/volunteer_reminder.dart';
import 'package:club_sandwich/shared/widgets/app_state_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

String maraudeReminderLink(String id) =>
    '${authRedirectUrl()}#/maraudes/${Uri.encodeComponent(id)}';

final volunteerReminderPhoneProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, userId) {
      ref.watch(authStateProvider);
      return ref.watch(profileRepositoryProvider).fetchProfilePhone(userId);
    });

final upcomingReminderMaraudesProvider = Provider((ref) {
  return ref.watch(concertsProvider).whenData((items) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return items
        .where(
          (concert) =>
              !concert.date.isBefore(today) &&
              concert.maraudeStatus == MaraudeStatus.open,
        )
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
  });
});

class VolunteerReminderMaraudePicker extends ConsumerWidget {
  const VolunteerReminderMaraudePicker({
    required this.selected,
    required this.onChanged,
    this.eligibleMaraudes,
    super.key,
  });

  final List<Concert> selected;
  final List<Concert>? eligibleMaraudes;
  final ValueChanged<List<Concert>> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eligible = eligibleMaraudes;
    final options = eligible == null
        ? ref.watch(upcomingReminderMaraudesProvider)
        : AsyncData(eligible);
    return options.when(
      loading: () => const AppLoadingState(label: 'Chargement des maraudes'),
      error: (_, _) => AppErrorState(
        message: 'Impossible de charger les maraudes.',
        onRetry: () => ref.invalidate(concertsProvider),
      ),
      data: (maraudes) {
        if (maraudes.isEmpty) {
          return Text(
            eligible == null
                ? 'Aucune maraude à venir.'
                : 'Aucune maraude sans réponse pour ce bénévole.',
          );
        }
        final selectedIds = selected.map((concert) => concert.id).toSet();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Sélectionner une ou plusieurs maraudes'),
            TextButton(
              onPressed: () => onChanged(
                maraudes.every((item) => selectedIds.contains(item.id))
                    ? const []
                    : maraudes,
              ),
              child: Text(
                maraudes.every((item) => selectedIds.contains(item.id))
                    ? 'Tout désélectionner'
                    : 'Tout sélectionner',
              ),
            ),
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
                      [
                        agendaDate(concert.date),
                        ?concert.venueName,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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

class VolunteerReminderDialog extends StatelessWidget {
  const VolunteerReminderDialog({
    required this.volunteer,
    this.initialMaraudes = const [],
    super.key,
  });
  final ManagedUser volunteer;
  final List<Concert> initialMaraudes;

  @override
  Widget build(BuildContext context) => VolunteerReminderEditor(
    volunteer: volunteer,
    initialMaraudes: initialMaraudes,
    inDialog: true,
  );
}

class VolunteerReminderEditor extends ConsumerStatefulWidget {
  const VolunteerReminderEditor({
    required this.volunteer,
    this.initialMaraudes = const [],
    this.inDialog = false,
    super.key,
  });
  final ManagedUser volunteer;
  final List<Concert> initialMaraudes;
  final bool inDialog;

  @override
  ConsumerState<VolunteerReminderEditor> createState() =>
      _VolunteerReminderEditorState();
}

class _VolunteerReminderEditorState
    extends ConsumerState<VolunteerReminderEditor> {
  late List<Concert> _maraudes = widget.initialMaraudes;

  @override
  Widget build(BuildContext context) {
    final volunteer = widget.volunteer;
    final upcoming = ref.watch(upcomingReminderMaraudesProvider);
    final sections = {
      for (final maraude in upcoming.value ?? const <Concert>[])
        maraude: ref.watch(concertVolunteerSectionProvider(maraude.id)),
    };
    final loading =
        upcoming.isLoading ||
        sections.values.any((section) => section.isLoading);
    final failed = sections.entries.where((entry) => entry.value.hasError);
    final eligible = <Concert>[];
    for (final entry in sections.entries) {
      final data = entry.value.asData?.value;
      if (data != null &&
          volunteerHasNotResponded(entry.key, data, volunteer.profileId)) {
        eligible.add(entry.key);
      }
    }
    final selectedIds = _maraudes.map((item) => item.id).toSet();
    final reminders = eligible
        .where((item) => selectedIds.contains(item.id))
        .toList();
    final message =
        loading || failed.isNotEmpty || upcoming.hasError || reminders.isEmpty
        ? null
        : _message(reminders);
    return VolunteerReminderComposer(
      userId: volunteer.profileId,
      message: message,
      dialogTitle: widget.inDialog ? 'Relancer ${volunteer.displayName}' : null,
      fields: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (loading)
            const AppLoadingState(label: 'Vérification des réponses')
          else if (upcoming.hasError || failed.isNotEmpty)
            AppErrorState(
              message: 'Impossible de vérifier les réponses.',
              onRetry: () {
                if (upcoming.hasError) ref.invalidate(concertsProvider);
                for (final entry in failed) {
                  ref.invalidate(concertVolunteerSectionProvider(entry.key.id));
                }
              },
            )
          else
            VolunteerReminderMaraudePicker(
              eligibleMaraudes: eligible,
              selected: reminders,
              onChanged: (value) => setState(() => _maraudes = value),
            ),
        ],
      ),
    );
  }

  String _message(List<Concert> reminders) {
    final firstName = widget.volunteer.firstName.trim();
    final greeting = firstName.isEmpty ? 'Salut !' : 'Salut $firstName !';
    final question = reminders.length == 1
        ? 'Est-ce que tu serais dispo pour cette maraude ?'
        : 'Pour quelles maraudes serais-tu dispo parmi celles-ci ?';
    final list = reminders
        .map((maraude) {
          final date = agendaDate(maraude.date);
          final placeAndTime = [
            maraude.artist,
            ?maraude.venueName,
            ?meetingTime(maraude.cateringClosesAt),
          ].join(' · ');
          final url = maraudeReminderLink(maraude.id);
          return '• $date – $placeAndTime\n$url';
        })
        .join('\n\n');
    return '$greeting\n\n$question\n\n$list\n\n'
        'Tu peux indiquer ta réponse via chaque lien, même si tu n’es pas dispo.\n\n'
        'Merci !\nL’équipe Club Sandwich';
  }
}

class VolunteerReminderComposer extends ConsumerStatefulWidget {
  const VolunteerReminderComposer({
    required this.userId,
    required this.message,
    required this.fields,
    this.dialogTitle,
    this.notificationAction,
    this.externalActionsEnabled = true,
    super.key,
  });

  final String userId;
  final String? message;
  final Widget fields;
  final String? dialogTitle;
  final bool externalActionsEnabled;
  final Widget Function(String? Function() currentMessage)? notificationAction;

  @override
  ConsumerState<VolunteerReminderComposer> createState() =>
      _VolunteerReminderComposerState();
}

class _VolunteerReminderComposerState
    extends ConsumerState<VolunteerReminderComposer> {
  late final _draft = TextEditingController(text: widget.message);
  late String? _template = widget.message;
  bool _editing = false;
  String? _feedback;

  String? get _message =>
      widget.message == null || _draft.text.trim().isEmpty ? null : _draft.text;

  @override
  void didUpdateWidget(VolunteerReminderComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final recipientChanged = widget.userId != oldWidget.userId;
    if (recipientChanged ||
        (widget.message != null && widget.message != _template)) {
      final wasEdited = _template != null && _draft.text != _template;
      _template = widget.message;
      _draft.text = _template ?? '';
      if (recipientChanged) _editing = false;
      _feedback = wasEdited && !recipientChanged
          ? 'Le message a été actualisé pour les maraudes sélectionnées.'
          : null;
    }
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final message = _message;
    final phone = widget.message == null || !widget.externalActionsEnabled
        ? null
        : ref.watch(volunteerReminderPhoneProvider(widget.userId));
    final whatsApp = message == null
        ? null
        : volunteerWhatsAppLink(phone?.asData?.value, message);
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.fields,
        if (widget.message != null) ...[
          const SizedBox(height: DsSpacing.md),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: () => setState(() => _editing = !_editing),
                icon: Icon(
                  _editing ? Icons.visibility_outlined : Icons.edit_outlined,
                ),
                label: Text(_editing ? 'Voir l’aperçu' : 'Modifier le message'),
              ),
              if (_draft.text != _template)
                TextButton(
                  onPressed: () => setState(() {
                    _draft.text = _template!;
                    _feedback = null;
                  }),
                  child: const Text('Rétablir le modèle'),
                ),
            ],
          ),
          if (_editing)
            TextField(
              key: const ValueKey('reminder-message-input'),
              controller: _draft,
              minLines: 4,
              maxLines: 8,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Message de relance',
                alignLabelWithHint: true,
              ),
              onChanged: (_) => setState(() => _feedback = null),
            )
          else if (widget.externalActionsEnabled)
            DecoratedBox(
              decoration: BoxDecoration(
                color: agendaTint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: SelectableText(_draft.text),
              ),
            ),
          if (phone?.hasError == true)
            const Text('Impossible de charger le numéro de téléphone.')
          else if (message != null &&
              phone?.hasValue == true &&
              whatsApp == null)
            const Text('Aucun numéro utilisable pour WhatsApp.'),
        ],
        if (widget.notificationAction case final buildAction?)
          buildAction(() => _message),
        if (_feedback != null) ...[
          const SizedBox(height: DsSpacing.sm),
          Semantics(liveRegion: true, child: Text(_feedback!)),
        ],
      ],
    );
    final actions = [
      OutlinedButton(
        onPressed: message == null || !widget.externalActionsEnabled
            ? null
            : _copy,
        child: const Text('Copier le message'),
      ),
      FilledButton(
        onPressed: whatsApp == null
            ? null
            : () => _openWhatsApp(phone?.asData?.value),
        child: const Text('Ouvrir WhatsApp'),
      ),
    ];
    if (widget.dialogTitle != null) {
      return AlertDialog(
        title: Text(widget.dialogTitle!),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(child: content),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
          ...actions,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        content,
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: actions),
      ],
    );
  }

  Future<void> _copy() async {
    final message = _message;
    if (message == null || !widget.externalActionsEnabled) return;
    try {
      await Clipboard.setData(ClipboardData(text: message));
      if (mounted && _message == message) {
        setState(() => _feedback = 'Message copié.');
      }
    } catch (_) {
      if (mounted && _message == message) {
        setState(() => _feedback = 'Sélectionnez le texte pour le copier.');
      }
    }
  }

  Future<void> _openWhatsApp(String? phone) async {
    final message = _message;
    if (message == null || !widget.externalActionsEnabled) return;
    final link = volunteerWhatsAppLink(phone, message);
    if (link == null) return;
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
