import 'package:club_sandwich/design_system/tokens/ds_theme.dart';
import 'package:club_sandwich/features/auth/application/auth_providers.dart';
import 'package:club_sandwich/features/auth/domain/user_account.dart';
import 'package:club_sandwich/features/concerts/data/concert_providers.dart';
import 'package:club_sandwich/features/concerts/data/concert_repository.dart';
import 'package:club_sandwich/features/concerts/domain/concert.dart';
import 'package:club_sandwich/features/concerts/domain/maraude_operation.dart';
import 'package:club_sandwich/features/concerts/presentation/concert_detail_screen.dart';
import 'package:club_sandwich/features/concerts/presentation/concerts_screen.dart';
import 'package:club_sandwich/features/concerts/presentation/meeting_screen.dart';
import 'package:club_sandwich/features/dashboard/presentation/volunteer_agenda.dart';
import 'package:club_sandwich/features/organizations/data/organization_providers.dart';
import 'package:club_sandwich/features/venues/domain/venue.dart';
import 'package:club_sandwich/features/volunteers/data/concert_volunteer_providers.dart';
import 'package:club_sandwich/features/volunteers/domain/concert_volunteer_application.dart';
import 'package:club_sandwich/features/volunteers/presentation/volunteer_reminder_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/test_data.dart';

const _venue = Venue(
  id: 'venue',
  name: 'Salle Atlas',
  publicAddressLine1: '12 rue des Lilas',
  postalCode: '75000',
  city: 'Paris',
  accessInstructions: 'Porte B, côté cour',
);

MaraudeOverview _overview(
  String id,
  String venue,
  DateTime date, {
  bool confirmed = false,
}) => MaraudeOverview(
  concertId: id,
  artist: 'Concert $id',
  venueName: venue,
  date: date,
  maraudeStatus: confirmed ? MaraudeStatus.teamReady : MaraudeStatus.open,
  cateringClosesAt: '20:30',
  selectedCount: confirmed ? 3 : 2,
  confirmedCount: confirmed ? 3 : 2,
  applicationCount: 3,
  confirmedLeaderCount: 1,
  isAdmin: false,
  ownStatus: confirmed ? ConcertVolunteerStatus.selected : null,
  ownConfirmationStatus: confirmed
      ? VolunteerConfirmationStatus.confirmed
      : null,
);

void main() {
  testWidgets(
    'sur mobile le rendez-vous du jour précède les disponibilités et la consultation est indépendante',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final today = DateTime(2026, 12, 3);
      final items = [
        _overview('19', 'Atelier 14', DateTime(2026, 12, 19)),
        _overview('old', 'Salle passée', DateTime(2026, 12, 2)),
        _overview('03', _venue.name, today, confirmed: true),
        _overview('11', 'Le Rivage', DateTime(2026, 12, 11)),
        _overview(
          'declined',
          'Déjà répondu',
          DateTime(2026, 12, 12),
        ).markedOwnUnavailable(),
      ];
      final detailed = <String>[];
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [VolunteerAgenda(items: items, today: today)],
              ),
            ),
          ),
          GoRoute(
            path: '/maraudes/:id',
            builder: (_, state) => Text('Fiche ${state.pathParameters['id']}'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            concertDetailsProvider.overrideWith((ref, id) async {
              detailed.add(id);
              return buildConcert(id: id, venue: _venue);
            }),
          ],
          child: MaterialApp.router(theme: DsTheme.light, routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 dates sans réponse'), findsOneWidget);
      expect(find.textContaining('Porte B, côté cour'), findsOneWidget);
      expect(detailed, ['03']);
      expect(find.text('Salle passée'), findsNothing);
      expect(
        tester.getTopLeft(find.text('20 h 15')).dy,
        lessThan(tester.getTopLeft(find.text('Mes dispos de décembre')).dy),
      );
      final row = find.byKey(const ValueKey('availability-11'));
      for (final label in ['Dispo', 'Pas dispo', 'Voir la fiche']) {
        expect(
          find.descendant(of: row, matching: find.text(label)),
          findsOneWidget,
        );
      }
      await tester.tap(
        find.descendant(of: row, matching: find.text('Voir la fiche')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fiche 11'), findsOneWidget);
    },
  );

  testWidgets(
    'le planning conserve le contexte et compose une seule relance pour les dates cochées',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1220, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final today = DateUtils.dateOnly(DateTime.now());
      final concerts = [
        for (var i = 1; i <= 3; i++)
          buildConcert(
            id: 'date-$i',
            artist: 'Concert $i',
            date: today.add(Duration(days: i)),
            venue: _venue,
            cateringClosesAt: '21:00',
          ),
      ];
      final user = ManagedUser(
        profileId: 'camille',
        firstName: 'Camille',
        lastName: 'Martin',
        email: 'camille@example.test',
        role: AppUserRole.volunteer,
        status: UserAccountStatus.active,
        invitedAt: today,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserContextProvider.overrideWith(
              (ref) async => const CurrentUserContext(
                profileId: 'hugo',
                role: AppUserRole.admin,
                status: UserAccountStatus.active,
              ),
            ),
            managedUsersProvider.overrideWith((ref) async => [user]),
            organizationsProvider.overrideWith((ref) async => []),
            concertsProvider.overrideWith((ref) async => concerts),
            maraudeOverviewProvider.overrideWith(
              (ref) async => [
                for (final c in concerts) _overview(c.id, _venue.name, c.date),
              ],
            ),
            concertVolunteerSectionProvider.overrideWith(
              (ref, id) async => ConcertVolunteerSectionData(
                currentUserId: 'hugo',
                activeRole: AppUserRole.admin,
                counts: const ConcertVolunteerCounts.empty(),
                isAdmin: true,
                applications: const [],
                unavailableVolunteers: [
                  if (id == 'date-3')
                    ConcertVolunteerUnavailability(
                      userId: user.profileId,
                      firstName: 'Camille',
                      lastName: 'Martin',
                      createdAt: today,
                    ),
                ],
              ),
            ),
            volunteerReminderPhoneProvider.overrideWith(
              (ref, id) async => null,
            ),
          ],
          child: MaterialApp(
            theme: DsTheme.light,
            home: const ConcertsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('concert-card-date-2')));
      await tester.pumpAndSettle();
      expect(find.text('Concert 2 · Rendez-vous à 20 h 45'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('planning-volunteer')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Camille Martin').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('date-3')), findsNothing);
      String message() =>
          tester.widget<SelectableText>(find.byType(SelectableText)).data!;
      expect(message(), contains('#/maraudes/date-2'));
      expect(message(), isNot(contains('#/maraudes/date-1')));
      await tester.tap(find.text('Tout sélectionner'));
      await tester.pumpAndSettle();
      expect(message(), contains('#/maraudes/date-1'));
      expect(message(), isNot(contains('#/maraudes/date-3')));
      expect('Salut Camille'.allMatches(message()).length, 1);
      expect('• '.allMatches(message()).length, 2);
      await tester.tap(find.byKey(const ValueKey('concert-card-date-3')));
      await tester.pumpAndSettle();
      expect(
        find.text('Aucune disponibilité à relancer pour cette maraude.'),
        findsOneWidget,
      );
      expect(find.byType(SelectableText), findsNothing);
    },
  );

  for (final editable in [true, false]) {
    testWidgets(
      'le lien rendez-vous respecte le droit de gestion du concert ($editable)',
      (tester) async {
        final concert = buildConcert(
          date: DateTime.now(),
          venue: _venue,
          cateringClosesAt: '21:00',
        );
        final role = editable ? AppUserRole.promoter : AppUserRole.volunteer;
        final repository = _MeetingRepository();
        final router = GoRouter(
          initialLocation: '/maraudes/id?rendezvous=1',
          routes: [
            GoRoute(
              path: '/maraudes/:id',
              builder: (_, state) => ConcertDetailScreen(
                concertId: concert.id,
                editMeeting: state.uri.queryParameters['rendezvous'] == '1',
              ),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              concertRepositoryProvider.overrideWithValue(repository),
              currentUserContextProvider.overrideWith(
                (ref) async => CurrentUserContext(
                  profileId: 'viewer',
                  role: role,
                  status: UserAccountStatus.active,
                ),
              ),
              concertDetailsProvider.overrideWith((ref, id) async => concert),
              concertVolunteerSectionProvider.overrideWith(
                (ref, id) async => ConcertVolunteerSectionData(
                  counts: const ConcertVolunteerCounts.empty(),
                  isAdmin: false,
                  isPromoter: editable,
                  activeRole: role,
                  currentUserId: 'viewer',
                  canManageConcert: editable,
                  applications: const [],
                ),
              ),
            ],
            child: MaterialApp.router(
              theme: DsTheme.light,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byType(MeetingScreen),
          editable ? findsOneWidget : findsNothing,
        );
        if (editable) {
          expect(find.text('Porte B, côté cour'), findsOneWidget);
          expect(find.textContaining('20 h 45'), findsOneWidget);
          await tester.tap(find.text('Retirer l’horaire'));
          await tester.pump();
          await tester.tap(find.text('Enregistrer le rendez-vous'));
          await tester.pumpAndSettle();
          expect(repository.updates, [(concert.id, null, '21:00')]);
        } else {
          expect(find.text('Enregistrer le rendez-vous'), findsNothing);
          expect(find.text('Je me propose'), findsOneWidget);
          expect(repository.updates, isEmpty);
        }
      },
    );
  }
}

class _MeetingRepository extends ConcertRepository {
  _MeetingRepository()
    : super(
        SupabaseClient(
          'https://example.test',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );
  final updates = <(String, String?, String?)>[];
  @override
  Future<bool> updateCateringClose(
    String concertId,
    String? time, {
    required String? previous,
  }) async {
    updates.add((concertId, time, previous));
    return true;
  }
}
