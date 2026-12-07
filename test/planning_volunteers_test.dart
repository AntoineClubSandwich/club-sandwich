import 'package:club_sandwich/design_system/tokens/ds_theme.dart';
import 'package:club_sandwich/features/auth/application/auth_providers.dart';
import 'package:club_sandwich/features/auth/domain/user_account.dart';
import 'package:club_sandwich/features/concerts/data/concert_providers.dart';
import 'package:club_sandwich/features/concerts/domain/concert.dart';
import 'package:club_sandwich/features/concerts/presentation/concerts_screen.dart';
import 'package:club_sandwich/features/organizations/data/organization_providers.dart';
import 'package:club_sandwich/features/volunteers/data/concert_volunteer_providers.dart';
import 'package:club_sandwich/features/volunteers/data/concert_volunteer_repository.dart';
import 'package:club_sandwich/features/volunteers/domain/concert_volunteer_application.dart';
import 'package:club_sandwich/features/volunteers/presentation/volunteer_reminder_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'helpers/test_data.dart';

void main() {
  testWidgets(
    'le suivi distingue les réponses, la sélection et la confirmation de chaque personne',
    (tester) async {
      final fixture = _PlanningFixture();
      await fixture.pump(tester);
      final expected = {
        'available': 'Anouk Test',
        'selected': 'Bilal Test',
        'awaiting': 'Camille Test',
        'confirmed': 'Lou Test',
        'unavailable': 'Sam Test',
        'notSelected': 'Noé Test',
        'withdrawn': 'Zoé Test',
      };
      for (final entry in expected.entries) {
        final group = find.byKey(ValueKey('planning-group-${entry.key}'));
        expect(
          find.descendant(of: group, matching: find.text(entry.value)),
          findsOneWidget,
        );
      }
      expect(
        find.text('Chargé.e de logistique · rôle non verrouillé'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('planning-remind-app-camille')),
        findsOneWidget,
      );
      for (final id in [
        'anouk',
        'bilal',
        'lou',
        'noe',
        'zoe',
        'inactive',
        'sam',
      ]) {
        expect(find.byKey(ValueKey('planning-remind-app-$id')), findsNothing);
      }
      expect(find.textContaining('Confirmation par l’admin'), findsOneWidget);
      expect(find.byKey(const ValueKey('planning-volunteer')), findsOneWidget);
    },
  );

  testWidgets(
    'le brouillon de confirmation vise une seule maraude et se retire après la confirmation',
    (tester) async {
      final fixture = _PlanningFixture();
      final container = await fixture.pump(tester);
      String? clipboard;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await fixture.openReminder(tester);
      final draft = tester
          .widget<SelectableText>(find.byType(SelectableText))
          .data!;
      expect(draft, contains('Salut Camille !'));
      expect(draft, contains('confirmer ta participation'));
      expect(draft, contains('Les Ondes'));
      expect(draft, contains('Salle Pleyel'));
      expect(draft, contains('20 h 45'));
      expect(draft, contains('Chargé.e de logistique'));
      expect(draft, contains('#/maraudes/upcoming'));
      expect(draft, isNot(contains('dispo')));
      expect(draft, isNot(contains('archive')));
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Ouvrir WhatsApp'),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.text('Copier le message'));
      await tester.pumpAndSettle();
      expect(clipboard, draft);
      expect(fixture.repository.notifications, isEmpty);
      fixture.confirmCamille();
      container.invalidate(concertVolunteerSectionProvider('upcoming'));
      await tester.pumpAndSettle();
      expect(find.text('La participation est déjà confirmée.'), findsOneWidget);
      expect(find.text('Ouvrir WhatsApp'), findsNothing);
      expect(find.text('Envoyer une notification'), findsNothing);
      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('planning-remind-app-camille')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('planning-group-confirmed')),
          matching: find.text('Camille Test'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('la notification et WhatsApp reprennent le texte modifié', (
    tester,
  ) async {
    final fixture = _PlanningFixture();
    await fixture.pump(tester);
    await fixture.openReminder(tester);
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    Uri? opened;
    messenger.setMockMethodCallHandler(channel, (call) async {
      opened = Uri.parse((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final edit = find.text('Modifier le message');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('reminder-message-input'));
    const custom = 'Bonjour Camille !\nTu peux confirmer ? Merci, Hugo.';
    await tester.enterText(input, custom);
    await tester.tap(find.text('Ouvrir WhatsApp'));
    await tester.pumpAndSettle();
    expect(opened?.queryParameters['text'], custom);
    final send = find.byKey(const ValueKey('send-confirmation-notification'));
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(fixture.repository.messages, [custom]);
    expect(tester.widget<TextField>(input).controller!.text, custom);
    await tester.ensureVisible(find.text('Rétablir le modèle'));
    await tester.tap(find.text('Rétablir le modèle'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(input).controller!.text,
      contains('#/maraudes/upcoming'),
    );
  });

  testWidgets(
    'le rappel du site rouvre le délai et la copie fonctionne sans téléphone',
    (tester) async {
      final fixture = _PlanningFixture(phone: null);
      fixture.setCamilleDeadline(
        DateTime.now().subtract(const Duration(minutes: 5)),
      );
      await fixture.pump(tester);
      expect(find.textContaining('Délai à renouveler'), findsOneWidget);
      await fixture.openReminder(tester);
      expect(find.byType(SelectableText), findsNothing);
      expect(find.textContaining('rouvrir le délai'), findsOneWidget);
      final send = find.byKey(const ValueKey('send-confirmation-notification'));
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Copier le message'),
            )
            .onPressed,
        isNull,
      );
      final edit = find.text('Modifier le message');
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('reminder-message-input')),
        'Ton délai est rouvert pour 24 h.',
      );
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(fixture.repository.notifications, ['app-camille']);
      expect(find.text('Notification envoyée'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(send).onPressed, isNull);
      expect(fixture.repository.messages, ['Ton délai est rouvert pour 24 h.']);
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('reminder-message-input')),
            )
            .controller!
            .text,
        'Ton délai est rouvert pour 24 h.',
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Ouvrir WhatsApp'),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Copier le message'),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'si le délai expire pendant la rédaction, le rappel sur le site reste disponible',
    (tester) async {
      final fixture = _PlanningFixture();
      fixture.setCamilleDeadline(
        DateTime.now().add(const Duration(minutes: 10)),
      );
      await fixture.pump(tester);
      await fixture.openReminder(tester);
      expect(find.byType(SelectableText), findsOneWidget);
      await tester.pump(const Duration(minutes: 11));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNothing);
      expect(find.textContaining('rouvrir le délai'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('send-confirmation-notification')),
            )
            .onPressed,
        isNotNull,
      );
      expect(fixture.repository.notifications, isEmpty);
    },
  );

  testWidgets(
    'sur mobile le planning donne accès aux noms et garde les archives en lecture seule',
    (tester) async {
      final fixture = _PlanningFixture();
      await fixture.pump(tester, size: const Size(390, 844));
      await tester.tap(find.byKey(const ValueKey('planning-team-upcoming')));
      await tester.pumpAndSettle();
      expect(find.text('Suivi des bénévoles'), findsOneWidget);
      await fixture.openReminder(tester);
      expect(find.text('Relancer Camille Test'), findsOneWidget);
      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Suivi des bénévoles'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Historique'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('planning-team-archive')));
      await tester.pumpAndSettle();
      expect(find.text('Camille Test'), findsOneWidget);
      expect(find.text('Anouk Test'), findsNothing);
      expect(find.text('Relancer'), findsNothing);
      expect(find.byKey(const ValueKey('planning-volunteer')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'une équipe validée peut encore relancer une confirmation en attente',
    (tester) async {
      final fixture = _PlanningFixture(status: MaraudeStatus.teamReady);
      await fixture.pump(tester);
      expect(find.byKey(const ValueKey('planning-volunteer')), findsNothing);
      await fixture.openReminder(tester);
      expect(find.text('Envoyer une notification'), findsOneWidget);
    },
  );
}

class _PlanningFixture {
  _PlanningFixture({
    this.phone = '06 12 34 56 78',
    MaraudeStatus status = MaraudeStatus.open,
  }) {
    final today = DateTime.now();
    upcoming = buildConcert(
      id: 'upcoming',
      artist: 'Les Ondes',
      venue: testVenue,
      cateringClosesAt: '21:00',
      date: today.add(const Duration(days: 1)),
      maraudeStatus: status,
    );
    archive = buildConcert(
      id: 'archive',
      date: today.subtract(const Duration(days: 2)),
      maraudeStatus: MaraudeStatus.completed,
    );
    applications = [
      _application('anouk', ConcertVolunteerStatus.pending),
      _application('bilal', ConcertVolunteerStatus.selected, locked: false),
      _application('camille', ConcertVolunteerStatus.selected),
      _application(
        'lou',
        ConcertVolunteerStatus.selected,
        confirmation: VolunteerConfirmationStatus.confirmed,
      ).copyWith(teamValidatedAt: today),
      _application('noe', ConcertVolunteerStatus.notSelected),
      _application('zoe', ConcertVolunteerStatus.withdrawn),
      _application('inactive', ConcertVolunteerStatus.selected),
    ];
    repository = _ReminderRepository(
      () => setCamilleDeadline(DateTime.now().add(const Duration(hours: 24))),
    );
  }

  final String? phone;
  late final Concert upcoming;
  late final Concert archive;
  late final _ReminderRepository repository;
  late final List<ConcertVolunteerApplication> applications;
  void setCamilleDeadline(DateTime deadline) {
    final i = applications.indexWhere((a) => a.userId == 'camille');
    applications[i] = applications[i].copyWith(confirmationDueAt: deadline);
  }

  void confirmCamille() {
    final i = applications.indexWhere((a) => a.userId == 'camille');
    applications[i] = applications[i].copyWith(
      confirmationStatus: VolunteerConfirmationStatus.confirmed,
    );
  }

  Future<void> openReminder(WidgetTester tester) async {
    final action = find.byKey(const ValueKey('planning-remind-app-camille'));
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
  }

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 950),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });
    final names = {
      'anouk': 'Anouk',
      'bilal': 'Bilal',
      'camille': 'Camille',
      'lou': 'Lou',
      'sam': 'Sam',
      'noe': 'Noé',
      'zoe': 'Zoé',
      'inactive': 'Inactif',
      'unanswered': 'Léa',
    };
    final container = ProviderContainer(
      overrides: [
        currentUserContextProvider.overrideWith(
          (ref) async => const CurrentUserContext(
            profileId: 'admin',
            role: AppUserRole.admin,
            status: UserAccountStatus.active,
          ),
        ),
        managedUsersProvider.overrideWith(
          (ref) async => [
            for (final e in names.entries)
              ManagedUser(
                profileId: e.key,
                firstName: e.value,
                lastName: 'Test',
                email: '${e.key}@example.test',
                role: AppUserRole.volunteer,
                status: e.key == 'inactive'
                    ? UserAccountStatus.disabled
                    : UserAccountStatus.active,
                invitedAt: DateTime(2026),
              ),
          ],
        ),
        organizationsProvider.overrideWith((ref) async => []),
        concertsProvider.overrideWith((ref) async => [upcoming, archive]),
        concertDetailsProvider.overrideWith(
          (ref, id) async => id == upcoming.id ? upcoming : archive,
        ),
        maraudeOverviewProvider.overrideWith((ref) async => []),
        concertVolunteerRepositoryProvider.overrideWithValue(repository),
        concertVolunteerSectionProvider.overrideWith(
          (ref, id) async => ConcertVolunteerSectionData(
            currentUserId: 'admin',
            activeRole: AppUserRole.admin,
            counts: const ConcertVolunteerCounts.empty(),
            isAdmin: true,
            applications: id == upcoming.id
                ? List.of(applications)
                : [
                    _application(
                      'camille',
                      ConcertVolunteerStatus.selected,
                      concertId: archive.id,
                    ),
                  ],
            unavailableVolunteers: [
              if (id == upcoming.id)
                ConcertVolunteerUnavailability(
                  userId: 'sam',
                  firstName: 'Sam',
                  lastName: 'Test',
                  createdAt: DateTime.now(),
                ),
            ],
          ),
        ),
        volunteerReminderPhoneProvider.overrideWith(
          (ref, id) async => id == 'camille' ? phone : null,
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: DsTheme.light, home: const ConcertsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }
}

ConcertVolunteerApplication _application(
  String id,
  ConcertVolunteerStatus status, {
  bool locked = true,
  String concertId = 'upcoming',
  VolunteerConfirmationStatus confirmation =
      VolunteerConfirmationStatus.pending,
}) {
  final date = DateTime.now();
  return ConcertVolunteerApplication(
    id: 'app-$id',
    userId: id,
    concertId: concertId,
    status: status,
    createdAt: date,
    updatedAt: date,
    teamRole: status == ConcertVolunteerStatus.selected
        ? MaraudeRole.logistics
        : null,
    teamRoleLocked: status == ConcertVolunteerStatus.selected && locked,
    confirmationStatus: status == ConcertVolunteerStatus.selected
        ? confirmation
        : null,
    confirmationDueAt: date.add(const Duration(hours: 8)),
  );
}

class _ReminderRepository extends ConcertVolunteerRepository {
  _ReminderRepository(this.renew)
    : super(
        SupabaseClient(
          'http://localhost',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );
  final VoidCallback renew;
  final notifications = <String>[];
  final messages = <String?>[];
  @override
  Future<void> remindVolunteerConfirmation(
    String applicationId, {
    String? message,
  }) async {
    notifications.add(applicationId);
    messages.add(message);
    renew();
  }
}
