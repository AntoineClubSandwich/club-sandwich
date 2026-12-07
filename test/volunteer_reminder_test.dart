import 'package:club_sandwich/features/auth/application/auth_providers.dart';
import 'package:club_sandwich/features/auth/domain/user_account.dart';
import 'package:club_sandwich/features/concerts/data/concert_providers.dart';
import 'package:club_sandwich/features/concerts/domain/concert.dart';
import 'package:club_sandwich/features/volunteers/data/concert_volunteer_providers.dart';
import 'package:club_sandwich/features/volunteers/domain/concert_volunteer_application.dart';
import 'package:club_sandwich/features/volunteers/domain/volunteer_reminder.dart';
import 'package:club_sandwich/features/volunteers/presentation/volunteer_reminder_dialog.dart';
import 'package:club_sandwich/features/volunteers/presentation/volunteers_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('le lien WhatsApp conserve le texte et normalise le numéro', () {
    const message =
        'Salut Léa !\nVoici le lien : https://exemple.fr/#/maraudes/id';
    for (final phone in [
      '06 12 34 56 78',
      '+33 (0)6 12 34 56 78',
      '0033612345678',
    ]) {
      final link = volunteerWhatsAppLink(phone, message)!;
      expect(link.host, 'wa.me');
      expect(link.path, '/33612345678');
      expect(link.queryParameters['text'], message);
    }
    expect(volunteerWhatsAppLink(null, message), isNull);
    expect(volunteerWhatsAppLink('06 12 34 poste 2', message), isNull);
  });

  test('ne retient que les bénévoles sans réponse', () {
    final (concert, section) = _fixture();
    expect(volunteerHasNotResponded(concert, section, 'lea'), isTrue);
    expect(volunteerHasNotResponded(concert, section, 'camille'), isFalse);
    expect(volunteerHasNotResponded(concert, section, 'alex'), isFalse);
  });

  testWidgets('filtre plusieurs maraudes et copie une relance groupée', (
    tester,
  ) async {
    final (concert, section) = _fixture();
    final (second, secondSection) = _fixture(
      id: 'concert-2',
      artist: 'Deuxième concert',
    );
    final (third, thirdSection) = _fixture(
      id: 'concert-3',
      artist: 'Concert déjà répondu',
      selectedIds: ['camille', 'lea'],
    );
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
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
              _volunteer('lea', 'Léa'),
              _volunteer('camille', 'Camille'),
              _volunteer('alex', 'Alex'),
            ],
          ),
          concertsProvider.overrideWith(
            (ref) async => [concert, second, third],
          ),
          concertVolunteerSectionProvider(
            concert.id,
          ).overrideWith((ref) async => section),
          concertVolunteerSectionProvider(
            second.id,
          ).overrideWith((ref) async => secondSection),
          concertVolunteerSectionProvider(
            third.id,
          ).overrideWith((ref) async => thirdSection),
          volunteerReminderPhoneProvider(
            'lea',
          ).overrideWith((ref) async => null),
        ],
        child: const MaterialApp(home: VolunteersScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sans réponse'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('concert-id')));
    await tester.pumpAndSettle();
    expect(find.text('Léa Test'), findsOneWidget);
    expect(find.text('Camille Test'), findsNothing);
    expect(find.text('Alex Test'), findsNothing);
    await tester.tap(find.text('Relancer'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(
        of: dialog,
        matching: find.byKey(const ValueKey('concert-3')),
      ),
      findsNothing,
    );
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('Tout sélectionner')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aucun numéro utilisable pour WhatsApp.'), findsOneWidget);
    final whatsApp = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Ouvrir WhatsApp'),
    );
    expect(whatsApp.onPressed, isNull);
    await tester.tap(find.text('Copier le message'));
    await tester.pumpAndSettle();
    expect(clipboard, contains('Salut Léa !'));
    expect(clipboard, contains('#/maraudes/concert-id'));
    expect(clipboard, contains('#/maraudes/concert-2'));
    expect(clipboard, isNot(contains('#/maraudes/concert-3')));
    expect(find.text('Message copié.'), findsOneWidget);
    expect('• '.allMatches(clipboard!).length, 2);
    expect('serais-tu dispo'.allMatches(clipboard!).length, 1);
    expect('même si tu n’es pas dispo'.allMatches(clipboard!).length, 1);

    final edit = find.text('Modifier le message');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('reminder-message-input'));
    const custom = 'Salut Léa !\nOn fait le point jeudi ?';
    await tester.enterText(input, custom);
    await tester.tap(find.text('Copier le message'));
    await tester.pumpAndSettle();
    expect(clipboard, custom);
    await tester.enterText(input, '  ');
    await tester.pump();
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Copier le message'),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(input, custom);

    final secondCheckbox = find.descendant(
      of: dialog,
      matching: find.byKey(const ValueKey('concert-2')),
    );
    await tester.ensureVisible(secondCheckbox);
    await tester.tap(secondCheckbox);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copier le message'));
    await tester.pumpAndSettle();
    expect(
      clipboard,
      contains('Est-ce que tu serais dispo pour cette maraude ?'),
    );
    expect(clipboard, contains('#/maraudes/concert-id'));
    expect(clipboard, isNot(contains('#/maraudes/concert-2')));
  });
}

ManagedUser _volunteer(String id, String firstName) => ManagedUser(
  profileId: id,
  firstName: firstName,
  lastName: 'Test',
  email: '$id@example.test',
  role: AppUserRole.volunteer,
  status: UserAccountStatus.active,
  invitedAt: DateTime(2026),
);

(Concert, ConcertVolunteerSectionData) _fixture({
  String id = 'concert-id',
  String artist = 'Concert solidaire',
  List<String> selectedIds = const ['camille'],
}) {
  final today = DateTime.now();
  return (
    Concert(
      id: id,
      organizationId: 'org',
      artist: artist,
      date: DateTime(today.year, today.month, today.day + 7),
      status: ConcertStatus.planned,
      createdBy: 'admin',
      createdAt: today,
      updatedAt: today,
    ),
    ConcertVolunteerSectionData(
      counts: const ConcertVolunteerCounts.empty(),
      isAdmin: true,
      applications: [
        for (final userId in selectedIds)
          ConcertVolunteerApplication(
            id: 'application-$userId',
            concertId: id,
            userId: userId,
            status: ConcertVolunteerStatus.selected,
            confirmationStatus: VolunteerConfirmationStatus.pending,
            createdAt: today,
            updatedAt: today,
          ),
      ],
      unavailableVolunteers: [
        ConcertVolunteerUnavailability(
          userId: 'alex',
          firstName: 'Alex',
          lastName: 'Test',
          createdAt: today,
        ),
      ],
    ),
  );
}
