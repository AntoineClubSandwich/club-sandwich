import 'dart:convert';

import 'package:club_sandwich/features/auth/application/auth_providers.dart';
import 'package:club_sandwich/features/auth/domain/user_account.dart';
import 'package:club_sandwich/features/concerts/data/concert_providers.dart';
import 'package:club_sandwich/features/concerts/domain/concert.dart';
import 'package:club_sandwich/features/concerts/presentation/concert_detail_screen.dart';
import 'package:club_sandwich/features/volunteers/data/concert_volunteer_providers.dart';
import 'package:club_sandwich/features/volunteers/data/concert_volunteer_repository.dart';
import 'package:club_sandwich/features/volunteers/domain/concert_volunteer_application.dart';
import 'package:club_sandwich/features/volunteers/domain/volunteer_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/test_data.dart';

void main() {
  group('ConcertVolunteerApplication', () {
    test('parse, sérialise, copie et compare une candidature', () {
      final application = ConcertVolunteerApplication.fromJson({
        'id': 'application-id',
        'concert_id': 'concert-id',
        'user_id': 'user-id',
        'status': 'pending',
        'team_role': null,
        'created_at': '2026-07-25T10:00:00.000Z',
        'updated_at': '2026-07-25T10:30:00.000Z',
        'profile': {'first_name': 'Camille', 'last_name': 'Martin'},
      });

      expect(application.status.label, 'En attente');
      expect(application.displayName, 'Camille Martin');
      expect(application.toJson()['status'], 'pending');
      expect(application.teamRole, isNull);
      expect(application.attendanceStatus, isNull);
      expect(application.copyWith(), application);
      expect(
        application.copyWith(status: ConcertVolunteerStatus.selected).status,
        ConcertVolunteerStatus.selected,
      );
    });

    test('gère un profil absent et rejette un statut inconnu', () {
      final application = _application();

      expect(application.displayName, 'Bénévole');
      expect(
        () => ConcertVolunteerStatus.fromDatabase('accepted'),
        throwsFormatException,
      );
      expect(ConcertVolunteerStatus.notSelected.label, 'Non sélectionné');
      expect(ConcertVolunteerStatus.withdrawn.label, 'Désisté');
    });

    test('parse des compteurs absents comme zéro', () {
      expect(ConcertVolunteerCounts.fromJson(const {}).applicationCount, 0);
      expect(ConcertVolunteerCounts.fromJson(const {}).selectedCount, 0);
    });

    test('parse un profil bénévole complet et ses statistiques', () {
      final application = ConcertVolunteerApplication.fromJson({
        ..._applicationJson(),
        'first_name': 'Camille',
        'last_name': 'Martin',
        'email': 'camille@example.test',
        'phone': '+33 6 00 00 00 00',
        'avatar_url': 'https://example.test/avatar.png',
        'birth_date': '1992-04-12',
        'has_driving_license': true,
        'can_lift_heavy_loads': false,
        'emergency_contact_name': 'Sophie Martin',
        'emergency_contact_phone': '+33 6 99 99 99 99',
        'total_applications': 12,
        'selected_applications': 8,
        'not_selected_applications': 2,
        'withdrawn_applications': 1,
        'team_role': 'logistics',
        'attendance_status': 'present',
        'confirmation_status': 'confirmed',
        'confirmation_requested_at': '2026-07-20T10:00:00.000Z',
        'confirmation_due_at': '2026-07-21T10:00:00.000Z',
        'confirmation_responded_at': '2026-07-20T11:00:00.000Z',
        'role_acknowledged_at': '2026-07-20T11:00:00.000Z',
        'attendance_validated_at': '2026-07-20T12:00:00.000Z',
        'attendance_validated_by': 'admin-id',
        'last_modified_by': 'leader-id',
        'last_selected_date': '2026-07-15',
        'history': [
          {
            'concert_id': 'older-concert',
            'concert_date': '2026-07-02',
            'artist': 'Aupinard',
            'venue_name': 'Bataclan',
            'status': 'withdrawn',
          },
          {
            'concert_id': 'recent-concert',
            'concert_date': '2026-07-15',
            'artist': 'The Blaze',
            'venue_name': 'Olympia',
            'status': 'selected',
          },
        ],
      });

      expect(application.profile!.birthDate, DateTime(1992, 4, 12));
      expect(application.profile!.email, 'camille@example.test');
      expect(application.profile!.hasDrivingLicense, isTrue);
      expect(application.profile!.canLiftHeavyLoads, isFalse);
      expect(application.profile!.hasEmergencyContact, isTrue);
      expect(application.statistics.totalApplications, 12);
      expect(application.statistics.selectedApplications, 8);
      expect(application.statistics.notSelectedApplications, 2);
      expect(application.statistics.withdrawnApplications, 1);
      expect(application.statistics.lastSelectedDate, DateTime(2026, 7, 15));
      expect(application.statistics.history.first.artist, 'The Blaze');
      expect(application.statistics.history.last.artist, 'Aupinard');
      expect(application.teamRole, MaraudeRole.logistics);
      expect(application.attendanceStatus, VolunteerAttendanceStatus.present);
      expect(
        application.confirmationStatus,
        VolunteerConfirmationStatus.confirmed,
      );
      expect(
        application.confirmationRespondedAt,
        DateTime.utc(2026, 7, 20, 11),
      );
      expect(application.confirmationDueAt, DateTime.utc(2026, 7, 21, 10));
      expect(application.roleAcknowledgedAt, DateTime.utc(2026, 7, 20, 11));
      expect(application.attendanceValidatedBy, 'admin-id');
      expect(application.toJson()['team_role'], 'logistics');
      expect(application.toJson()['attendance_status'], 'present');
      expect(application.toJson()['confirmation_status'], 'confirmed');
      expect(application.profile!.toJson()['birth_date'], '1992-04-12');
      expect(MaraudeRole.communication.label, 'Chargé.e de communication');
      expect(
        MaraudeRole.collectionDistribution.label,
        'Chargé.e de récolte et distribution',
      );
    });

    test('accepte une candidature sans profil bénévole', () {
      final application = ConcertVolunteerApplication.fromJson(
        _applicationJson(),
      );

      expect(application.profile, isNull);
      expect(application.statistics.totalApplications, 0);
      expect(application.displayName, 'Bénévole');
    });

    test('calcule les taux et masque ceux d’un historique vide', () {
      final statistics = VolunteerStatistics.fromJson({
        'total_applications': 9,
        'selected_applications': 7,
        'not_selected_applications': 1,
        'withdrawn_applications': 1,
      });
      const emptyStatistics = VolunteerStatistics.empty();

      expect(statistics.selectionRate, 78);
      expect(statistics.withdrawalRate, 11);
      expect(emptyStatistics.selectionRate, isNull);
      expect(emptyStatistics.withdrawalRate, isNull);
      expect(emptyStatistics.lastSelectedDate, isNull);
    });

    test('calcule les compteurs de présence des seuls sélectionnés', () {
      final counts = TeamAttendanceCounts.fromApplications([
        _application(status: ConcertVolunteerStatus.pending),
        _application(
          id: 'confirmation-pending',
          status: ConcertVolunteerStatus.selected,
          confirmationStatus: VolunteerConfirmationStatus.pending,
        ),
        _application(
          id: 'legacy-selected',
          status: ConcertVolunteerStatus.selected,
        ),
        _application(
          id: 'present',
          status: ConcertVolunteerStatus.selected,
          attendanceStatus: VolunteerAttendanceStatus.present,
        ),
        _application(
          id: 'absent',
          status: ConcertVolunteerStatus.selected,
          attendanceStatus: VolunteerAttendanceStatus.absent,
        ),
      ]);

      expect(counts.selectedCount, 3);
      expect(counts.pendingCount, 1);
      expect(counts.presentCount, 1);
      expect(counts.absentCount, 1);
    });

    test('parse et synthétise les présences préchargées', () {
      final data = MaraudeAttendanceData([
        MaraudeAttendanceMember.fromJson({
          'application_id': 'first',
          'user_id': 'first-user',
          'display_name': 'Camille Martin',
          'avatar_url': 'https://example.com/camille.jpg',
          'team_role': 'team_leader',
          'confirmation_status': 'confirmed',
          'attendance_status': 'present',
          'attendance_validated_at': '2026-07-25T22:00:00.000Z',
          'attendance_validated_by': 'admin-id',
          'last_modified_at': '2026-07-25T21:00:00.000Z',
          'last_modified_by_name': 'Antoine',
          'can_validate': true,
        }),
        MaraudeAttendanceMember.fromJson({
          'application_id': 'second',
          'user_id': 'second-user',
          'display_name': 'Hugo Durand',
          'team_role': null,
          'confirmation_status': 'confirmed',
          'attendance_status': 'absent',
          'attendance_validated_at': '2026-07-25T22:00:00.000Z',
          'attendance_validated_by': 'admin-id',
          'last_modified_at': '2026-07-25T21:05:00.000Z',
          'can_validate': true,
        }),
      ]);

      expect(data.presentCount, 1);
      expect(data.absentCount, 1);
      expect(data.pendingCount, 0);
      expect(data.canValidate, isTrue);
      expect(data.isValidated, isTrue);
      expect(data.members.last.teamRole, isNull);
      expect(data.members.first.avatarUrl, 'https://example.com/camille.jpg');
    });

    test('parse la photo dans l’aperçu public de l’équipe', () {
      final entry = ConcertVolunteerRosterEntry.fromJson({
        'id': 'application-id',
        'user_id': 'volunteer-id',
        'status': 'selected',
        'team_role': 'logistics',
        'first_name': 'Camille',
        'last_name': 'Martin',
        'avatar_url': 'https://example.com/avatar.webp',
      });

      expect(entry.displayName, 'Camille Martin');
      expect(entry.avatarUrl, 'https://example.com/avatar.webp');
    });
  });

  group('ConcertVolunteerRepository', () {
    test(
      'précharge en lot les profils et statistiques administrateur',
      () async {
        final requests = <Request>[];
        final client = await _authenticatedClient((request) async {
          requests.add(request);
          final path = request.url.path;
          if (path.endsWith('/get_concert_volunteer_bundle')) {
            return Response(
              jsonEncode({
                'current_user_id': 'user-id',
                'role': 'admin',
                'is_admin': true,
                'is_promoter': false,
                'can_view_applications': true,
                'can_manage_concert': false,
                'can_apply': false,
                'counts': {'application_count': 1, 'selected_count': 0},
                'applications': [
                  {
                    ..._applicationJson(),
                    'first_name': 'Camille',
                    'last_name': 'Martin',
                    'phone': '+33 6 00 00 00 00',
                    'has_driving_license': true,
                    'total_applications': 12,
                    'selected_applications': 8,
                    'not_selected_applications': 2,
                    'withdrawn_applications': 1,
                    'attendance_status': 'present',
                    'last_selected_date': '2026-07-15',
                    'confirmation_status': 'confirmed',
                    'confirmation_requested_at': '2026-07-25T10:00:00.000Z',
                    'confirmation_responded_at': '2026-07-25T10:05:00.000Z',
                    'history': [
                      {
                        'concert_id': 'recent-concert',
                        'concert_date': '2026-07-15',
                        'artist': 'The Blaze',
                        'venue_name': 'Olympia',
                        'status': 'selected',
                      },
                    ],
                  },
                ],
              }),
              200,
              headers: _jsonHeaders,
              request: request,
            );
          }
          return Response('Not found', 404, request: request);
        });
        addTearDown(client.dispose);

        final section = await ConcertVolunteerRepository(
          client,
        ).fetchSection('concert-id');

        expect(section.applications, hasLength(1));
        expect(section.isAdmin, isTrue);
        expect(section.activeRole, AppUserRole.admin);
        expect(section.canApply, isFalse);
        expect(section.ownApplication, isNull);
        expect(section.applications.single.displayName, 'Camille Martin');
        expect(section.applications.single.statistics.totalApplications, 12);
        expect(
          section.applications.single.attendanceStatus,
          VolunteerAttendanceStatus.present,
        );
        // The whole point of this fix: one round-trip instead of six.
        expect(requests, hasLength(1));
        expect(
          requests.single.url.path,
          endsWith('/get_concert_volunteer_bundle'),
        );
      },
    );

    test(
      'précharge une vue limitée des candidatures pour le tourneur',
      () async {
        final requests = <Request>[];
        final client = await _authenticatedClient((request) async {
          requests.add(request);
          final path = request.url.path;
          if (path.endsWith('/get_concert_volunteer_bundle')) {
            return Response(
              jsonEncode({
                'current_user_id': 'user-id',
                'role': 'promoter',
                'is_admin': false,
                'is_promoter': true,
                'can_view_applications': true,
                'can_manage_concert': true,
                'can_apply': false,
                'counts': {
                  'application_count': 1,
                  'selected_count': 0,
                  'present_count': 0,
                  'absent_count': 0,
                },
                'applications': [
                  {
                    ..._applicationJson(),
                    'first_name': 'Camille',
                    'last_name': 'Martin',
                    'avatar_url': null,
                    'total_applications': 0,
                    'selected_applications': 0,
                    'not_selected_applications': 0,
                    'withdrawn_applications': 0,
                    'history': const [],
                  },
                ],
              }),
              200,
              headers: _jsonHeaders,
              request: request,
            );
          }
          return Response('Not found', 404, request: request);
        });
        addTearDown(client.dispose);

        final section = await ConcertVolunteerRepository(
          client,
        ).fetchSection('concert-id');

        expect(section.isPromoter, isTrue);
        expect(section.canManageConcert, isTrue);
        expect(section.canApply, isFalse);
        expect(section.ownApplication, isNull);
        expect(section.applications.single.displayName, 'Camille Martin');
        expect(section.applications.single.profile?.phone, isNull);
        expect(requests, hasLength(1));
        expect(
          requests.single.url.path,
          endsWith('/get_concert_volunteer_bundle'),
        );
      },
    );

    test(
      'crée une candidature pending et propage le doublon Supabase',
      () async {
        var requestCount = 0;
        final client = await _authenticatedClient((request) async {
          requestCount++;
          if (requestCount == 1) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['concert_id'], 'concert-id');
            expect(body['user_id'], 'user-id');
            expect(body['status'], 'pending');
            return Response('', 201, request: request);
          }
          return Response(
            jsonEncode({
              'code': '23505',
              'message': 'duplicate key value violates unique constraint',
              'details': null,
              'hint': null,
            }),
            409,
            headers: _jsonHeaders,
            request: request,
          );
        });
        addTearDown(client.dispose);
        final repository = ConcertVolunteerRepository(client);

        await repository.apply('concert-id');

        expect(
          repository.apply('concert-id'),
          throwsA(isA<PostgrestException>()),
        );
      },
    );

    test('enregistre un désistement sans supprimer la ligne', () async {
      late Request capturedRequest;
      final client = await _authenticatedClient((request) async {
        capturedRequest = request;
        return Response('', 204, request: request);
      });
      addTearDown(client.dispose);

      await ConcertVolunteerRepository(client).withdraw('application-id');

      expect(capturedRequest.method, 'PATCH');
      expect(capturedRequest.url.path, endsWith('/concert_volunteers'));
      expect(jsonDecode(capturedRequest.body), {'status': 'withdrawn'});
      expect(capturedRequest.url.queryParameters['id'], 'eq.application-id');
      expect(capturedRequest.url.queryParameters['user_id'], 'eq.user-id');
    });

    test('renouvelle explicitement une disponibilité par RPC', () async {
      late Request capturedRequest;
      final client = await _authenticatedClient((request) async {
        capturedRequest = request;
        return Response('null', 200, headers: _jsonHeaders, request: request);
      });
      addTearDown(client.dispose);

      await ConcertVolunteerRepository(client).reapply('concert-id');

      expect(capturedRequest.url.path, endsWith('/rpc/reapply_to_concert'));
      expect(jsonDecode(capturedRequest.body), {
        'requested_concert_id': 'concert-id',
      });
    });

    test(
      'confirme explicitement la participation sélectionnée par RPC',
      () async {
        late Request capturedRequest;
        final client = await _authenticatedClient((request) async {
          capturedRequest = request;
          return Response('null', 200, headers: _jsonHeaders, request: request);
        });
        addTearDown(client.dispose);

        await ConcertVolunteerRepository(
          client,
        ).confirmParticipation('concert-id', roleAcknowledged: true);

        expect(
          capturedRequest.url.path,
          endsWith('/rpc/confirm_concert_participation'),
        );
        expect(jsonDecode(capturedRequest.body), {
          'requested_concert_id': 'concert-id',
          'requested_role_acknowledged': true,
        });
      },
    );

    test(
      'limite le changement administrateur aux deux statuts prévus',
      () async {
        final requests = <Request>[];
        final client = await _authenticatedClient((request) async {
          requests.add(request);
          return Response('', 204, request: request);
        });
        addTearDown(client.dispose);
        final repository = ConcertVolunteerRepository(client);

        await repository.setStatus(
          'application-id',
          ConcertVolunteerStatus.selected,
        );
        await repository.setStatus(
          'application-id',
          ConcertVolunteerStatus.notSelected,
        );

        expect(jsonDecode(requests[0].body), {'status': 'selected'});
        expect(jsonDecode(requests[1].body), {'status': 'not_selected'});
        expect(
          () => repository.setStatus(
            'application-id',
            ConcertVolunteerStatus.pending,
          ),
          throwsArgumentError,
        );
      },
    );

    test('sélectionne plusieurs candidatures en une seule requête', () async {
      late Request capturedRequest;
      final client = await _authenticatedClient((request) async {
        capturedRequest = request;
        return Response('null', 200, headers: _jsonHeaders, request: request);
      });
      addTearDown(client.dispose);

      await ConcertVolunteerRepository(
        client,
      ).selectVolunteers('concert-id', ['application-1', 'application-2']);

      expect(
        capturedRequest.url.path,
        endsWith('/rpc/select_concert_volunteers'),
      );
      expect(jsonDecode(capturedRequest.body), {
        'requested_concert_id': 'concert-id',
        'requested_application_ids': ['application-1', 'application-2'],
      });
    });

    test('enregistre l’équipe complète en une seule RPC', () async {
      late Request capturedRequest;
      final client = await _authenticatedClient((request) async {
        capturedRequest = request;
        return Response('null', 200, headers: _jsonHeaders, request: request);
      });
      addTearDown(client.dispose);

      await ConcertVolunteerRepository(client).saveTeam('concert-id', const [
        MaraudeTeamMemberDraft(
          applicationId: 'application-1',
          role: MaraudeRole.teamLeader,
        ),
        MaraudeTeamMemberDraft(
          applicationId: 'application-2',
          role: MaraudeRole.communication,
        ),
      ]);

      expect(capturedRequest.url.path, endsWith('/rpc/save_maraude_team'));
      expect(jsonDecode(capturedRequest.body), {
        'requested_concert_id': 'concert-id',
        'requested_team': [
          {'application_id': 'application-1', 'team_role': 'team_leader'},
          {'application_id': 'application-2', 'team_role': 'communication'},
        ],
      });
    });

    test('enregistre un rôle sans règle d’unicité applicative', () async {
      final client = await _authenticatedClient((request) async {
        expect(jsonDecode(request.body), {'team_role': 'logistics'});
        return Response('', 204, request: request);
      });
      addTearDown(client.dispose);
      final repository = ConcertVolunteerRepository(client);

      await repository.setTeamRole('application-id', MaraudeRole.logistics);
    });

    test('enregistre les trois états de présence', () async {
      final requests = <Request>[];
      final client = await _authenticatedClient((request) async {
        requests.add(request);
        return Response('', 204, request: request);
      });
      addTearDown(client.dispose);
      final repository = ConcertVolunteerRepository(client);

      for (final status in VolunteerAttendanceStatus.values) {
        await repository.setAttendanceStatus('application-id', status);
      }

      expect(requests.map((request) => jsonDecode(request.body)), [
        {
          'requested_application_id': 'application-id',
          'requested_status': 'pending',
        },
        {
          'requested_application_id': 'application-id',
          'requested_status': 'present',
        },
        {
          'requested_application_id': 'application-id',
          'requested_status': 'absent',
        },
      ]);
      expect(
        requests.every(
          (request) =>
              request.url.path.endsWith('/rpc/set_volunteer_attendance'),
        ),
        isTrue,
      );
    });

    test('précharge, valide les présences et lit les crédits', () async {
      final client = await _authenticatedClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/get_maraude_attendance')) {
          return Response(
            jsonEncode([
              {
                'application_id': 'application-id',
                'user_id': 'volunteer-id',
                'display_name': 'Camille Martin',
                'team_role': 'team_leader',
                'confirmation_status': 'confirmed',
                'attendance_status': 'present',
                'attendance_validated_at': null,
                'attendance_validated_by': null,
                'last_modified_at': '2026-07-25T21:00:00.000Z',
                'last_modified_by_name': 'Antoine',
                'can_validate': true,
              },
            ]),
            200,
            headers: _jsonHeaders,
            request: request,
          );
        }
        if (path.endsWith('/validate_maraude_attendance')) {
          return Response('1', 200, headers: _jsonHeaders, request: request);
        }
        if (path.endsWith('/get_my_volunteer_credit_count')) {
          return Response('3', 200, headers: _jsonHeaders, request: request);
        }
        return Response('Not found', 404, request: request);
      });
      addTearDown(client.dispose);
      final repository = ConcertVolunteerRepository(client);

      final attendance = await repository.fetchAttendance('concert-id');

      expect(attendance.presentCount, 1);
      expect(await repository.validateAttendance('concert-id'), 1);
      expect(await repository.fetchCreditCount(), 3);
    });
  });

  test('le provider se recharge après invalidation', () async {
    final repository = _FakeConcertVolunteerRepository();
    final container = ProviderContainer(
      overrides: [
        concertVolunteerRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);

    await container.read(concertVolunteerSectionProvider('concert-id').future);
    container.invalidate(concertVolunteerSectionProvider('concert-id'));
    await container.read(concertVolunteerSectionProvider('concert-id').future);

    expect(repository.fetchCount, 2);
  });

  testWidgets('crée une candidature et rafraîchit les compteurs', (
    tester,
  ) async {
    final repository = _FakeConcertVolunteerRepository();
    await _pumpDetail(tester, repository);

    expect(find.text('0 volontaires'), findsOneWidget);
    expect(find.text('Je me propose'), findsOneWidget);

    await tester.ensureVisible(find.text('Je me propose'));
    await tester.tap(find.text('Je me propose'));
    await tester.pumpAndSettle();

    expect(find.text('1 volontaire'), findsOneWidget);
    expect(find.text('En attente'), findsOneWidget);
    expect(find.text('Je me désiste'), findsOneWidget);
    expect(
      find.text(
        'Votre volontariat a été enregistré.\n\n'
        'Vous serez informé si vous êtes sélectionné.',
      ),
      findsOneWidget,
    );
    expect(repository.fetchCount, greaterThanOrEqualTo(2));
  });

  testWidgets('indique puis retire une indisponibilité', (tester) async {
    final repository = _FakeConcertVolunteerRepository();
    await _pumpDetail(tester, repository);

    await tester.ensureVisible(find.text('Je ne suis pas disponible'));
    await tester.tap(find.text('Je ne suis pas disponible'));
    await tester.pumpAndSettle();

    expect(repository.isUnavailable, isTrue);
    expect(
      find.text('Vous avez indiqué ne pas être disponible pour cette maraude.'),
      findsOneWidget,
    );
    expect(find.text('Je ne suis pas disponible'), findsNothing);
    expect(find.text('0 volontaires'), findsOneWidget);

    await tester.ensureVisible(find.text('Annuler mon indisponibilité'));
    await tester.tap(find.text('Annuler mon indisponibilité'));
    await tester.pumpAndSettle();

    expect(repository.isUnavailable, isFalse);
    expect(find.text('Je ne suis pas disponible'), findsOneWidget);
  });

  testWidgets('se proposer après une indisponibilité l’efface', (tester) async {
    final repository = _FakeConcertVolunteerRepository(isUnavailable: true);
    await _pumpDetail(tester, repository);

    await tester.ensureVisible(find.text('Je me propose'));
    await tester.tap(find.text('Je me propose'));
    await tester.pumpAndSettle();

    expect(repository.isUnavailable, isFalse);
    expect(find.text('En attente'), findsOneWidget);
    expect(
      find.text('Vous avez indiqué ne pas être disponible pour cette maraude.'),
      findsNothing,
    );
  });

  testWidgets('l’admin voit la liste des bénévoles indisponibles', (
    tester,
  ) async {
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      unavailableVolunteers: [
        ConcertVolunteerUnavailability(
          userId: 'busy-user',
          firstName: 'Camille',
          lastName: 'Occupée',
          createdAt: DateTime.utc(2026, 10, 20, 9),
        ),
      ],
    );
    await _pumpDetail(tester, repository);

    await tester.ensureVisible(find.text('Indisponibles (1)'));
    expect(find.text('Indisponibles (1)'), findsOneWidget);
    expect(find.text('Je ne suis pas disponible'), findsNothing);

    await tester.tap(find.text('Indisponibles (1)'));
    await tester.pumpAndSettle();

    expect(find.text('Camille Occupée'), findsOneWidget);
  });

  testWidgets('masque les détails techniques d’une erreur de candidature', (
    tester,
  ) async {
    final repository = _FakeConcertVolunteerRepository(
      applyError: const PostgrestException(
        message: 'duplicate key value violates unique constraint',
        code: '23505',
      ),
    );
    await _pumpDetail(tester, repository);

    await tester.ensureVisible(find.text('Je me propose'));
    await tester.tap(find.text('Je me propose'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Impossible d’enregistrer votre volontariat. Veuillez réessayer.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('duplicate key value violates unique constraint'),
      findsNothing,
    );
    expect(find.text('Je me propose'), findsOneWidget);
  });

  testWidgets('affiche les candidatures déposées sans donnée personnelle', (
    tester,
  ) async {
    final repository = _FakeConcertVolunteerRepository(
      ownApplication: _application(),
      roster: const [
        ConcertVolunteerRosterEntry(
          id: 'roster-selected',
          userId: 'other-user-id',
          status: ConcertVolunteerStatus.selected,
          teamRole: MaraudeRole.logistics,
          firstName: 'Alex',
          lastName: 'Un',
        ),
        ConcertVolunteerRosterEntry(
          id: 'roster-pending',
          userId: 'third-user-id',
          status: ConcertVolunteerStatus.pending,
          firstName: 'Blaise',
          lastName: 'Deux',
        ),
      ],
    );
    await _pumpDetail(tester, repository);

    expect(find.text('Qui s’est déjà positionné'), findsOneWidget);
    expect(find.text('Déjà sélectionnés'), findsOneWidget);
    expect(find.text('Alex Un - Chargé.e de logistique'), findsOneWidget);
    expect(find.text('Volontaires en attente'), findsOneWidget);
    expect(find.text('Blaise Deux'), findsOneWidget);
  });

  testWidgets('conserve la ligne lors du désistement', (tester) async {
    final repository = _FakeConcertVolunteerRepository(
      ownApplication: _application(),
    );
    await _pumpDetail(tester, repository);

    await tester.ensureVisible(find.text('Je me désiste'));
    await tester.tap(find.text('Je me désiste'));
    await tester.pumpAndSettle();
    expect(find.text('Confirmer le désistement ?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Je me désiste'));
    await tester.pumpAndSettle();

    expect(find.text('Désisté'), findsOneWidget);
    expect(find.text('0 volontaires'), findsOneWidget);
    expect(repository.ownApplication, isNotNull);
    expect(repository.ownApplication!.status, ConcertVolunteerStatus.withdrawn);
  });

  testWidgets(
    'un bénévole sélectionné ne peut pas confirmer avant que son rôle soit verrouillé',
    (tester) async {
      final repository = _FakeConcertVolunteerRepository(
        ownApplication: _application(
          status: ConcertVolunteerStatus.selected,
          confirmationStatus: VolunteerConfirmationStatus.pending,
          teamRole: MaraudeRole.collectionDistribution,
          teamRoleLocked: false,
        ),
      );
      await _pumpDetail(tester, repository);

      expect(find.text('Confirmation demandée'), findsOneWidget);
      expect(find.text('Je confirme ma participation'), findsNothing);
      // Same fix, applied to the "Prochaine action" banner: it must not
      // invite a confirmation that isn't possible yet either (reported
      // live - the banner still said "Confirmer" after the card itself
      // was fixed).
      expect(find.text('Confirmer votre participation'), findsNothing);
      expect(
        find.text('En attente de l’attribution de votre rôle'),
        findsOneWidget,
      );
    },
  );

  testWidgets('un bénévole sélectionné confirme sa participation', (
    tester,
  ) async {
    final repository = _FakeConcertVolunteerRepository(
      ownApplication: _application(
        status: ConcertVolunteerStatus.selected,
        confirmationStatus: VolunteerConfirmationStatus.pending,
        teamRole: MaraudeRole.collectionDistribution,
        teamRoleLocked: true,
      ),
    );
    await _pumpDetail(tester, repository);

    expect(find.text('Confirmation demandée'), findsOneWidget);
    expect(find.text('Je confirme ma participation'), findsOneWidget);
    expect(find.text('Je ne suis plus disponible'), findsOneWidget);
    expect(find.textContaining('Présence :'), findsNothing);

    await tester.ensureVisible(find.text('Je confirme ma participation'));
    await tester.tap(find.text('Je confirme ma participation'));
    await tester.pumpAndSettle();

    expect(find.text('Fiche de mission'), findsOneWidget);
    final confirmationButton = find.byKey(
      const ValueKey('submit-participation-confirmation'),
    );
    expect(tester.widget<FilledButton>(confirmationButton).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('acknowledge-mission-role')));
    await tester.pump();
    expect(
      tester.widget<FilledButton>(confirmationButton).onPressed,
      isNotNull,
    );
    await tester.tap(confirmationButton);
    await tester.pumpAndSettle();

    expect(find.text('Participation confirmée'), findsOneWidget);
    expect(find.textContaining('Présence :'), findsOneWidget);
    expect(find.text('Je me désiste'), findsOneWidget);
    expect(find.text('Participation confirmée.'), findsOneWidget);
  });

  testWidgets('permet un nouveau positionnement après un désistement', (
    tester,
  ) async {
    final repository = _FakeConcertVolunteerRepository(
      ownApplication: _application(status: ConcertVolunteerStatus.withdrawn),
    );
    await _pumpDetail(tester, repository);

    expect(find.text('Désisté'), findsOneWidget);
    final reapply = find.byKey(const ValueKey('reapply-to-concert'));
    await tester.ensureVisible(reapply);
    await tester.tap(reapply);
    await tester.pumpAndSettle();

    expect(repository.ownApplication?.status, ConcertVolunteerStatus.pending);
    expect(find.text('Disponibilité transmise.'), findsOneWidget);
  });

  testWidgets('le bénévole agit sans passer par son profil', (tester) async {
    final repository = _FakeConcertVolunteerRepository(
      ownApplication: _application(
        status: ConcertVolunteerStatus.selected,
        teamRole: MaraudeRole.teamLeader,
        statistics: VolunteerStatistics(
          totalApplications: 1,
          selectedApplications: 1,
          notSelectedApplications: 0,
          withdrawnApplications: 0,
          lastSelectedDate: DateTime(2026, 7, 15),
          history: [
            VolunteerHistoryEntry(
              concertId: 'recent-concert',
              concertDate: DateTime(2026, 7, 15),
              artist: 'The Blaze',
              venueName: 'Olympia',
              status: ConcertVolunteerStatus.selected,
            ),
          ],
        ),
      ),
    );
    await _pumpDetail(
      tester,
      repository,
      maraudeStatus: MaraudeStatus.teamReady,
    );

    expect(find.text('Voir mon profil'), findsNothing);
    expect(find.text('Préparer le démarrage de la maraude'), findsOneWidget);
    expect(find.text('Suivre votre volontariat'), findsNothing);
    expect(find.text('Rôle : Chef.fe d’équipe'), findsOneWidget);
    expect(find.textContaining('Présence :'), findsOneWidget);
    expect(find.text('Je me désiste'), findsOneWidget);
    final summary = find.byKey(const ValueKey('maraude-workspace-summary'));
    await tester.ensureVisible(summary);
    await tester.tap(summary);
    await tester.pumpAndSettle();
    expect(find.text('Démarrer la maraude'), findsOneWidget);
  });

  testWidgets('un bénévole ne peut plus se désister après la clôture', (
    tester,
  ) async {
    final repository = _FakeConcertVolunteerRepository(
      ownApplication: _application(
        status: ConcertVolunteerStatus.selected,
        teamRole: MaraudeRole.teamLeader,
      ),
    );

    await _pumpDetail(
      tester,
      repository,
      maraudeStatus: MaraudeStatus.completed,
    );

    expect(find.text('Sélectionné'), findsWidgets);
    expect(find.text('Rôle : Chef.fe d’équipe'), findsOneWidget);
    expect(find.text('Je me désiste'), findsNothing);
    expect(find.text('Je ne suis plus disponible'), findsNothing);
    expect(find.text('Je confirme ma participation'), findsNothing);
    expect(repository.ownApplication?.status, ConcertVolunteerStatus.selected);
  });

  testWidgets(
    'un admin voit les actions de gestion et jamais le désistement personnel',
    (tester) async {
      final pendingApplication = _application(
        id: 'pending-id',
        userId: 'volunteer-id',
        profile: const VolunteerProfile(
          userId: 'volunteer-id',
          firstName: 'Camille',
          lastName: 'Martin',
        ),
      );
      final repository = _FakeConcertVolunteerRepository(
        isAdmin: true,
        ownApplication: pendingApplication,
        applications: [pendingApplication],
      );
      await _pumpDetail(tester, repository);

      expect(find.text('Voir le profil'), findsOneWidget);
      expect(find.text('Sélectionner'), findsOneWidget);
      expect(find.text('Refuser'), findsOneWidget);
      expect(find.text('Voir mon profil'), findsNothing);
      expect(find.text('Je me désiste'), findsNothing);
    },
  );

  testWidgets(
    'un contexte bénévole bloque une section administrateur restée en cache',
    (tester) async {
      final pendingApplication = _application(
        id: 'pending-id',
        userId: 'volunteer-id',
        profile: const VolunteerProfile(
          userId: 'volunteer-id',
          firstName: 'Camille',
          lastName: 'Martin',
        ),
      );
      final repository = _FakeConcertVolunteerRepository(
        isAdmin: true,
        ownApplication: pendingApplication,
        applications: [pendingApplication],
      );
      await _pumpDetail(
        tester,
        repository,
        settle: false,
        userContext: const CurrentUserContext(
          profileId: 'user-id',
          role: AppUserRole.volunteer,
          status: UserAccountStatus.active,
        ),
      );

      expect(find.text('Candidatures'), findsNothing);
      expect(find.text('Équipe retenue'), findsNothing);
      expect(find.text('Sélectionner'), findsNothing);
      expect(find.text('Refuser'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsWidgets);
    },
  );

  testWidgets(
    'un bénévole ne reçoit aucune action personnelle sur la candidature d’un autre',
    (tester) async {
      final repository = _FakeConcertVolunteerRepository(
        ownApplication: _application(
          userId: 'volunteer-a',
          profile: const VolunteerProfile(
            userId: 'volunteer-a',
            firstName: 'Bénévole A',
          ),
        ),
        activeRole: AppUserRole.volunteer,
        currentUserId: 'volunteer-b',
      );
      await _pumpDetail(tester, repository);

      expect(find.text('Je me désiste'), findsNothing);
      expect(find.text('Voir mon profil'), findsNothing);
      expect(find.text('Je me propose'), findsOneWidget);
    },
  );

  testWidgets(
    'l’admin voit les e-mails et copie uniquement ceux de l’équipe retenue',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String? clipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String?;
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
      final repository = _FakeConcertVolunteerRepository(
        isAdmin: true,
        applications: [
          _application(
            id: 'team-member',
            userId: 'team-member',
            status: ConcertVolunteerStatus.selected,
            teamRole: MaraudeRole.teamLeader,
            profile: const VolunteerProfile(
              userId: 'team-member',
              firstName: 'Alex',
              email: 'alex@example.com',
            ),
          ),
          _application(
            id: 'candidate',
            userId: 'candidate',
            profile: const VolunteerProfile(
              userId: 'candidate',
              firstName: 'Camille',
              email: 'camille@example.com',
            ),
          ),
        ],
      );
      await _pumpDetail(tester, repository);

      expect(find.text('alex@example.com'), findsWidgets);
      expect(find.text('camille@example.com'), findsOneWidget);

      final copyAll = find.byKey(const ValueKey('copy-team-emails'));
      await tester.ensureVisible(copyAll);
      await tester.tap(copyAll);
      await tester.pumpAndSettle();

      expect(clipboard, 'alex@example.com');
    },
  );

  testWidgets('sélection et refus actualisent immédiatement les cartes admin', (
    tester,
  ) async {
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [
        _application(
          id: 'selected-locally',
          userId: 'first-volunteer',
          profile: const VolunteerProfile(
            userId: 'first-volunteer',
            firstName: 'Alex',
          ),
        ),
        _application(
          id: 'rejected',
          userId: 'second-volunteer',
          profile: const VolunteerProfile(
            userId: 'second-volunteer',
            firstName: 'Camille',
          ),
        ),
      ],
    );
    await _pumpDetail(tester, repository);

    final select = find.byKey(
      const ValueKey('select-volunteer-selected-locally'),
    );
    await tester.ensureVisible(select);
    await tester.tap(select);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('remove-volunteer-selected-locally')),
      findsOneWidget,
    );
    expect(find.text('Retirer de l’équipe'), findsOneWidget);

    final reject = find.byKey(const ValueKey('reject-volunteer-rejected'));
    await tester.ensureVisible(reject);
    await tester.tap(reject);
    await tester.pumpAndSettle();

    expect(
      repository.applications
          .firstWhere((application) => application.id == 'rejected')
          .status,
      ConcertVolunteerStatus.notSelected,
    );
    expect(
      find.byKey(const ValueKey('reject-volunteer-rejected')),
      findsNothing,
    );
  });

  testWidgets('sélectionne en un clic et enregistre immédiatement', (
    tester,
  ) async {
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [
        _application(
          id: 'pending-id',
          userId: 'user-1',
          profile: const VolunteerProfile(
            userId: 'user-1',
            firstName: 'Camille',
            lastName: 'Martin',
          ),
        ),
        _application(
          id: 'selected-id',
          userId: 'user-2',
          status: ConcertVolunteerStatus.selected,
          teamRole: MaraudeRole.teamLeader,
          profile: const VolunteerProfile(
            userId: 'user-2',
            firstName: 'Alex',
            lastName: 'Durand',
          ),
        ),
      ],
    );
    await _pumpDetail(tester, repository);

    expect(find.text('2 volontaires'), findsOneWidget);
    expect(find.text('1 bénévole sélectionné'), findsOneWidget);
    expect(find.text('Camille Martin'), findsOneWidget);
    expect(find.text('Alex Durand'), findsWidgets);

    final selectButton = find.byKey(
      const ValueKey('select-volunteer-pending-id'),
    );
    await tester.ensureVisible(selectButton);
    await tester.tap(selectButton);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('team-mobile-tabs')));
    await tester.tap(find.text('Équipe').last);
    await tester.pump();
    expect(find.text('2 bénévoles · minimum 2'), findsOneWidget);
    // Camille has no role yet (selecting no longer defaults one, see
    // e52fdaf), so she isn't listed under any role heading here - but she
    // must still be reachable to give her one, which is the point of this
    // test: back on "Volontaires", her card now offers the role picker
    // instead of showing "Sélectionner" again.
    await tester.tap(find.text('Volontaires').last);
    await tester.pump();
    expect(
      find.byKey(const ValueKey('select-volunteer-pending-id')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('team-role-pending-id-teamLeader')),
      findsOneWidget,
    );
    expect(
      repository.applications
          .firstWhere((application) => application.id == 'pending-id')
          .status,
      ConcertVolunteerStatus.selected,
    );
    expect(repository.saveTeamCount, 0);
  });

  testWidgets('attribue le rôle directement sur la carte', (tester) async {
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [
        _application(
          status: ConcertVolunteerStatus.selected,
          teamRole: MaraudeRole.collectionDistribution,
          profile: const VolunteerProfile(
            userId: 'user-id',
            firstName: 'Camille',
            lastName: 'Martin',
          ),
        ),
      ],
    );
    await _pumpDetail(tester, repository);

    final leaderRole = find.byKey(
      const ValueKey('team-role-application-id-teamLeader'),
    );
    await tester.ensureVisible(leaderRole);
    await tester.tap(leaderRole);
    await tester.pumpAndSettle();

    expect(find.text('Chef.fe d’équipe'), findsWidgets);
    expect(repository.applications.single.teamRole, MaraudeRole.teamLeader);
    expect(repository.assignTeamRoleCount, 1);
  });

  testWidgets(
    'verrouiller un rôle empêche de le changer ou de retirer le bénévole',
    (tester) async {
      final repository = _FakeConcertVolunteerRepository(
        isAdmin: true,
        applications: [
          _application(
            status: ConcertVolunteerStatus.selected,
            teamRole: MaraudeRole.teamLeader,
            profile: const VolunteerProfile(
              userId: 'user-id',
              firstName: 'Macéo',
              lastName: 'Texeira',
            ),
          ),
        ],
      );
      await _pumpDetail(tester, repository);

      final lockButton = find.byKey(
        const ValueKey('toggle-role-lock-application-id'),
      );
      await tester.ensureVisible(lockButton);
      await tester.tap(lockButton);
      await tester.pumpAndSettle();

      expect(repository.applications.single.teamRoleLocked, isTrue);
      expect(
        find.text(
          'Rôle verrouillé : il ne peut pas être changé ni retiré '
          'par erreur.',
        ),
        findsOneWidget,
      );

      final communicationRole = tester.widget<RadioListTile<MaraudeRole>>(
        find.byKey(const ValueKey('team-role-application-id-communication')),
      );
      expect(communicationRole.enabled, isFalse);
      final removeButton = tester.widget<TextButton>(
        find.byKey(const ValueKey('remove-volunteer-application-id')),
      );
      expect(removeButton.onPressed, isNull);

      await tester.ensureVisible(lockButton);
      await tester.tap(lockButton);
      await tester.pumpAndSettle();

      expect(repository.applications.single.teamRoleLocked, isFalse);
      final unlockedRemoveButton = tester.widget<TextButton>(
        find.byKey(const ValueKey('remove-volunteer-application-id')),
      );
      expect(unlockedRemoveButton.onPressed, isNotNull);
    },
  );

  testWidgets(
    'permet de relancer un bénévole verrouillé qui n’a pas confirmé',
    (tester) async {
      final repository = _FakeConcertVolunteerRepository(
        isAdmin: true,
        applications: [
          _application(
            status: ConcertVolunteerStatus.selected,
            teamRole: MaraudeRole.teamLeader,
            teamRoleLocked: true,
            confirmationStatus: VolunteerConfirmationStatus.pending,
            profile: const VolunteerProfile(
              userId: 'user-id',
              firstName: 'Macéo',
              lastName: 'Texeira',
            ),
          ),
        ],
      );
      await _pumpDetail(
        tester,
        repository,
        userContext: const CurrentUserContext(
          profileId: 'user-id',
          role: AppUserRole.admin,
          status: UserAccountStatus.active,
        ),
        concertDate: DateTime.now().add(const Duration(days: 1)),
        directory: [
          ManagedUser(
            profileId: 'user-id',
            firstName: 'Macéo',
            lastName: 'Texeira',
            email: 'm@example.test',
            role: AppUserRole.volunteer,
            status: UserAccountStatus.active,
            invitedAt: DateTime(2026),
          ),
        ],
      );

      final remindButton = find.byKey(
        const ValueKey('remind-confirmation-application-id'),
      );
      await tester.ensureVisible(remindButton);
      await tester.tap(remindButton);
      await tester.pumpAndSettle();

      expect(repository.remindConfirmationCount, 0);
      final send = find.byKey(const ValueKey('send-confirmation-notification'));
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(repository.remindConfirmationCount, 1);
      expect(find.text('Notification envoyée'), findsOneWidget);
    },
  );

  testWidgets('ne propose pas de relance une fois la participation confirmée', (
    tester,
  ) async {
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [
        _application(
          status: ConcertVolunteerStatus.selected,
          teamRole: MaraudeRole.teamLeader,
          teamRoleLocked: true,
          confirmationStatus: VolunteerConfirmationStatus.confirmed,
          profile: const VolunteerProfile(
            userId: 'user-id',
            firstName: 'Macéo',
            lastName: 'Texeira',
          ),
        ),
      ],
    );
    await _pumpDetail(tester, repository);

    expect(
      find.byKey(const ValueKey('remind-confirmation-application-id')),
      findsNothing,
    );
  });

  testWidgets('verrouille la composition de l’équipe après le démarrage', (
    tester,
  ) async {
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [
        _application(
          status: ConcertVolunteerStatus.selected,
          teamRole: MaraudeRole.teamLeader,
          profile: const VolunteerProfile(
            userId: 'user-id',
            firstName: 'Camille',
            lastName: 'Martin',
          ),
        ),
      ],
    );

    await _pumpDetail(
      tester,
      repository,
      maraudeStatus: MaraudeStatus.completed,
    );

    expect(find.byKey(const ValueKey('locked-maraude-team')), findsOneWidget);
    expect(find.text('Camille Martin'), findsOneWidget);
    expect(find.text('Chef.fe d’équipe'), findsOneWidget);
    expect(find.text('Retirer de l’équipe'), findsNothing);
    expect(find.byKey(const ValueKey('save-maraude-team')), findsNothing);
    expect(
      find.byKey(const ValueKey('team-role-application-id-teamLeader')),
      findsNothing,
    );
  });

  testWidgets(
    'affiche l’action de validation tant que les crédits ne sont pas attribués',
    (tester) async {
      final repository = _FakeConcertVolunteerRepository(isAdmin: true);

      await _pumpDetail(
        tester,
        repository,
        maraudeStatus: MaraudeStatus.completed,
        attendance: MaraudeAttendanceData([
          MaraudeAttendanceMember(
            applicationId: 'application-id',
            userId: 'volunteer-id',
            displayName: 'Camille Martin',
            teamRole: MaraudeRole.teamLeader,
            confirmationStatus: VolunteerConfirmationStatus.confirmed,
            attendanceStatus: VolunteerAttendanceStatus.present,
            lastModifiedAt: DateTime(2026, 8, 1),
            canValidate: true,
          ),
        ]),
      );

      expect(
        find.text('Valider les présences et attribuer les crédits'),
        findsOneWidget,
      );
      expect(find.text('Maraude archivée'), findsNothing);
    },
  );

  testWidgets(
    'remplace l’action de validation par « Maraude archivée » une fois les crédits attribués',
    (tester) async {
      final repository = _FakeConcertVolunteerRepository(isAdmin: true);

      await _pumpDetail(
        tester,
        repository,
        maraudeStatus: MaraudeStatus.completed,
        attendance: MaraudeAttendanceData([
          MaraudeAttendanceMember(
            applicationId: 'application-id',
            userId: 'volunteer-id',
            displayName: 'Camille Martin',
            teamRole: MaraudeRole.teamLeader,
            confirmationStatus: VolunteerConfirmationStatus.confirmed,
            attendanceStatus: VolunteerAttendanceStatus.present,
            attendanceValidatedAt: DateTime(2026, 8, 1),
            lastModifiedAt: DateTime(2026, 8, 1),
            canValidate: false,
          ),
        ]),
      );

      expect(find.text('Maraude archivée'), findsOneWidget);
      expect(
        find.text('Valider les présences et attribuer les crédits'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'signale une équipe incomplète tant que le minimum n’est pas atteint',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      addTearDown(() {
        tester.view.resetDevicePixelRatio();
        tester.view.resetPhysicalSize();
      });
      final repository = _FakeConcertVolunteerRepository(
        isAdmin: true,
        applications: [
          _application(
            profile: const VolunteerProfile(
              userId: 'user-id',
              firstName: 'Camille',
            ),
          ),
        ],
      );
      await _pumpDetail(tester, repository);

      final select = find.byKey(
        const ValueKey('select-volunteer-application-id'),
      );
      await tester.ensureVisible(select);
      await tester.tap(select);
      await tester.pumpAndSettle();
      expect(find.text('Sélectionnez au moins 2 bénévoles.'), findsOneWidget);
    },
  );

  testWidgets('retire immédiatement le dernier membre de l’équipe', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [
        _application(
          status: ConcertVolunteerStatus.selected,
          teamRole: MaraudeRole.communication,
          profile: const VolunteerProfile(
            userId: 'user-id',
            firstName: 'Camille',
          ),
        ),
      ],
    );
    await _pumpDetail(tester, repository);

    final remove = find.byKey(
      const ValueKey('remove-volunteer-application-id'),
    );
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();

    expect(
      repository.applications.single.status,
      ConcertVolunteerStatus.notSelected,
    );
    expect(find.text('Sélectionnez au moins 2 bénévoles.'), findsOneWidget);
  });

  testWidgets('empêche plusieurs chefs d’équipe', (tester) async {
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [
        _application(
          id: 'first',
          profile: const VolunteerProfile(
            userId: 'first-user',
            firstName: 'Camille',
            lastName: 'Martin',
          ),
        ),
        _application(
          id: 'second',
          userId: 'second-user',
          profile: const VolunteerProfile(
            userId: 'second-user',
            firstName: 'Hugo',
            lastName: 'Durand',
          ),
        ),
      ],
    );
    await _pumpDetail(tester, repository);

    await tester.ensureVisible(
      find.byKey(const ValueKey('select-volunteer-first')),
    );
    await tester.tap(find.byKey(const ValueKey('select-volunteer-first')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('team-role-first-teamLeader')),
    );
    await tester.tap(find.byKey(const ValueKey('team-role-first-teamLeader')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey('select-volunteer-second')),
    );
    await tester.tap(find.byKey(const ValueKey('select-volunteer-second')));
    await tester.pumpAndSettle();
    final secondLeader = tester.widget<RadioListTile<MaraudeRole>>(
      find.byKey(const ValueKey('team-role-second-teamLeader')),
    );

    expect(secondLeader.enabled, isFalse);
  });

  testWidgets(
    'compose une équipe complète en enregistrant chaque action immédiatement',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 1100);
      addTearDown(() {
        tester.view.resetDevicePixelRatio();
        tester.view.resetPhysicalSize();
      });
      final repository = _FakeConcertVolunteerRepository(
        isAdmin: true,
        applications: [
          for (var index = 1; index <= 4; index++)
            _application(
              id: 'candidate-$index',
              userId: 'user-$index',
              profile: VolunteerProfile(
                userId: 'user-$index',
                firstName: 'Bénévole $index',
              ),
            ),
        ],
      );
      await _pumpDetail(tester, repository);

      for (var index = 1; index <= 4; index++) {
        final button = find.byKey(
          ValueKey('select-volunteer-candidate-$index'),
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      expect(
        repository.applications
            .where(
              (application) =>
                  application.status == ConcertVolunteerStatus.selected,
            )
            .length,
        4,
      );
      expect(
        find.text('Attribuez le rôle de chef d’équipe à une personne.'),
        findsOneWidget,
      );

      final leaderRole = find.byKey(
        const ValueKey('team-role-candidate-1-teamLeader'),
      );
      await tester.ensureVisible(leaderRole);
      await tester.tap(leaderRole);
      await tester.pumpAndSettle();

      expect(
        repository.applications
            .firstWhere((application) => application.id == 'candidate-1')
            .teamRole,
        MaraudeRole.teamLeader,
      );
      expect(
        find.text('Attribuez un rôle à chaque bénévole sélectionné.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('affiche Candidatures et Équipe sous forme d’onglets mobiles', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [
        _application(
          profile: const VolunteerProfile(
            userId: 'user-id',
            firstName: 'Camille',
          ),
        ),
      ],
    );
    await _pumpDetail(tester, repository);

    expect(find.byKey(const ValueKey('team-builder-mobile')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('team-candidates-column')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('team-builder-summary')), findsNothing);

    await tester.ensureVisible(find.byKey(const ValueKey('team-mobile-tabs')));
    await tester.ensureVisible(find.byKey(const ValueKey('team-mobile-tabs')));
    await tester.tap(find.text('Équipe').last);
    await tester.pump();

    expect(find.byKey(const ValueKey('team-builder-summary')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recherche, filtre et ordonne les candidatures', (tester) async {
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [
        _application(
          id: 'not-selected-id',
          status: ConcertVolunteerStatus.notSelected,
          profile: const VolunteerProfile(
            userId: 'user-4',
            firstName: 'Zoé',
            lastName: 'Bernard',
            email: 'zoe@example.test',
          ),
        ),
        _application(
          id: 'withdrawn-id',
          status: ConcertVolunteerStatus.withdrawn,
          profile: const VolunteerProfile(
            userId: 'user-3',
            firstName: 'Inès',
            lastName: 'Robert',
            email: 'ines@example.test',
          ),
        ),
        _application(
          id: 'pending-id',
          profile: const VolunteerProfile(
            userId: 'user-2',
            firstName: 'Barthélémy',
            lastName: 'Durand',
            email: 'barthelemy@example.test',
            phone: '06 11 22 33 44',
          ),
        ),
        _application(
          id: 'selected-id',
          status: ConcertVolunteerStatus.selected,
          teamRole: MaraudeRole.teamLeader,
          profile: const VolunteerProfile(
            userId: 'user-1',
            firstName: 'Antoine',
            lastName: 'Vignol',
            email: 'antoine@example.test',
          ),
        ),
      ],
    );
    await _pumpDetail(tester, repository);

    await tester.ensureVisible(find.byKey(const ValueKey('team-mobile-tabs')));
    await tester.tap(find.text('Équipe').last);
    await tester.pump();
    expect(find.text('1 bénévole · minimum 2'), findsOneWidget);
    expect(find.text('Sélectionnez au moins 2 bénévoles.'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('team-mobile-tabs')));
    await tester.tap(find.text('Volontaires').last);
    await tester.pump();
    final selectedCard = find.byKey(
      const ValueKey('volunteer-card-selected-id'),
    );
    final pendingCard = find.byKey(const ValueKey('volunteer-card-pending-id'));
    final withdrawnCard = find.byKey(
      const ValueKey('volunteer-card-withdrawn-id'),
    );
    final notSelectedCard = find.byKey(
      const ValueKey('volunteer-card-not-selected-id'),
    );
    expect(
      tester.getTopLeft(selectedCard).dy,
      lessThan(tester.getTopLeft(pendingCard).dy),
    );
    expect(
      tester.getTopLeft(pendingCard).dy,
      lessThan(tester.getTopLeft(withdrawnCard).dy),
    );
    expect(
      tester.getTopLeft(withdrawnCard).dy,
      lessThan(tester.getTopLeft(notSelectedCard).dy),
    );

    final searchField = find.byKey(const ValueKey('volunteer-search-field'));
    await tester.ensureVisible(searchField);
    await tester.enterText(searchField, 'barthelemy@example.test');
    await tester.pump();

    expect(pendingCard, findsOneWidget);
    expect(selectedCard, findsNothing);

    await tester.enterText(searchField, '');
    await tester.tap(find.byKey(const ValueKey('volunteer-filter-selected')));
    await tester.pump();

    expect(selectedCard, findsOneWidget);
    expect(pendingCard, findsNothing);
  });

  testWidgets('propose la validation dès que le binôme a ses rôles', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [
        _application(
          id: 'chef',
          userId: 'user-chef',
          status: ConcertVolunteerStatus.selected,
          confirmationStatus: VolunteerConfirmationStatus.pending,
          teamRole: MaraudeRole.teamLeader,
        ),
        _application(
          id: 'binome',
          userId: 'user-binome',
          status: ConcertVolunteerStatus.selected,
          confirmationStatus: VolunteerConfirmationStatus.pending,
          teamRole: MaraudeRole.logistics,
        ),
      ],
    );
    await _pumpDetail(tester, repository);
    expect(find.text('2 bénévoles · minimum 2'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('validate-team-from-summary')),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('affiche les deux colonnes desktop et le résumé des rôles', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 1000);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [
        _application(
          id: 'leader-id',
          status: ConcertVolunteerStatus.selected,
          confirmationStatus: VolunteerConfirmationStatus.pending,
          teamRole: MaraudeRole.teamLeader,
          profile: const VolunteerProfile(
            userId: 'leader',
            firstName: 'Antoine',
          ),
        ),
        _application(
          id: 'driver-id',
          status: ConcertVolunteerStatus.selected,
          confirmationStatus: VolunteerConfirmationStatus.pending,
          teamRole: MaraudeRole.logistics,
          profile: const VolunteerProfile(userId: 'driver', firstName: 'Hugo'),
        ),
        _application(
          id: 'photographer-id',
          status: ConcertVolunteerStatus.selected,
          confirmationStatus: VolunteerConfirmationStatus.pending,
          teamRole: MaraudeRole.communication,
          profile: const VolunteerProfile(
            userId: 'photographer',
            firstName: 'Inès',
          ),
        ),
        _application(
          id: 'volunteer-id',
          status: ConcertVolunteerStatus.selected,
          confirmationStatus: VolunteerConfirmationStatus.pending,
          teamRole: MaraudeRole.collectionDistribution,
          profile: const VolunteerProfile(
            userId: 'volunteer',
            firstName: 'Barthélémy',
          ),
        ),
      ],
    );
    await _pumpDetail(tester, repository);

    expect(find.byKey(const ValueKey('team-builder-desktop')), findsOneWidget);
    expect(find.byType(DataTable), findsNothing);
    expect(find.text('4 bénévoles · minimum 2'), findsOneWidget);
    expect(
      find.text(
        'Valider la maraude confirme la participation de toute l’équipe sélectionnée.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('validate-team-from-summary')),
      findsOneWidget,
    );
    expect(find.text('Équipe retenue'), findsOneWidget);
    expect(find.text('Chargé.e de communication'), findsWidgets);
    expect(find.text('Chargé.e de logistique'), findsWidgets);
    expect(find.text('Chargé.e de récolte et distribution'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('affiche, modifie et synthétise les présences', (tester) async {
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [
        _application(
          id: 'pending-attendance',
          status: ConcertVolunteerStatus.selected,
          teamRole: MaraudeRole.collectionDistribution,
          profile: const VolunteerProfile(
            userId: 'user-1',
            firstName: 'Julie',
            lastName: 'Martin',
          ),
        ),
        _application(
          id: 'present-attendance',
          userId: 'user-2',
          status: ConcertVolunteerStatus.selected,
          teamRole: MaraudeRole.logistics,
          attendanceStatus: VolunteerAttendanceStatus.present,
        ),
        _application(
          id: 'absent-attendance',
          userId: 'user-3',
          status: ConcertVolunteerStatus.selected,
          teamRole: MaraudeRole.collectionDistribution,
          attendanceStatus: VolunteerAttendanceStatus.absent,
        ),
      ],
    );
    final attendance = MaraudeAttendanceData([
      MaraudeAttendanceMember(
        applicationId: 'pending-attendance',
        userId: 'user-1',
        displayName: 'Julie Martin',
        teamRole: MaraudeRole.collectionDistribution,
        confirmationStatus: VolunteerConfirmationStatus.confirmed,
        attendanceStatus: VolunteerAttendanceStatus.pending,
        lastModifiedAt: DateTime.utc(2026, 7, 25, 20),
        lastModifiedByName: 'Pierre',
        canValidate: true,
      ),
      MaraudeAttendanceMember(
        applicationId: 'present-attendance',
        userId: 'user-2',
        displayName: 'Hugo Durand',
        teamRole: MaraudeRole.logistics,
        confirmationStatus: VolunteerConfirmationStatus.confirmed,
        attendanceStatus: VolunteerAttendanceStatus.present,
        lastModifiedAt: DateTime.utc(2026, 7, 25, 20, 5),
        canValidate: true,
      ),
      MaraudeAttendanceMember(
        applicationId: 'absent-attendance',
        userId: 'user-3',
        displayName: 'Inès Robert',
        teamRole: MaraudeRole.communication,
        confirmationStatus: VolunteerConfirmationStatus.confirmed,
        attendanceStatus: VolunteerAttendanceStatus.absent,
        lastModifiedAt: DateTime.utc(2026, 7, 25, 20, 10),
        canValidate: true,
      ),
    ]);
    await _pumpDetail(
      tester,
      repository,
      attendance: attendance,
      maraudeStatus: MaraudeStatus.completed,
      workspace: 'attendance',
    );

    expect(find.text('Présents : 1'), findsOneWidget);
    expect(find.text('Absents : 1'), findsOneWidget);
    expect(find.text('En attente : 1'), findsOneWidget);
    expect(
      find.textContaining('Dernière modification par Pierre'),
      findsOneWidget,
    );
    final selector = find.byKey(
      const ValueKey('attendance-pending-attendance'),
    );
    await tester.ensureVisible(selector);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Présent').last);
    await tester.pumpAndSettle();

    expect(repository.lastAttendanceStatus, VolunteerAttendanceStatus.present);
  });

  testWidgets(
    'masque les présences et crédits à l’administrateur avant la clôture',
    (tester) async {
      final repository = _FakeConcertVolunteerRepository(
        isAdmin: true,
        applications: [
          _application(
            id: 'confirmed-member',
            status: ConcertVolunteerStatus.selected,
            teamRole: MaraudeRole.teamLeader,
          ),
        ],
      );

      await _pumpDetail(
        tester,
        repository,
        maraudeStatus: MaraudeStatus.inProgress,
      );

      expect(find.text('Présences et crédits'), findsNothing);
      expect(
        find.byKey(const ValueKey('validate-maraude-attendance')),
        findsNothing,
      );
    },
  );

  testWidgets('affiche les informations utiles à la décision sur la carte', (
    tester,
  ) async {
    final application = _application(
      profile: VolunteerProfile(
        userId: 'user-id',
        firstName: 'Camille',
        lastName: 'Martin',
        phone: '+33 6 00 00 00 00',
        birthDate: DateTime(1992, 4, 12),
        hasDrivingLicense: true,
        canLiftHeavyLoads: true,
        emergencyContactName: 'Sophie Martin',
        emergencyContactPhone: '+33 6 99 99 99 99',
      ),
      statistics: const VolunteerStatistics(
        totalApplications: 12,
        selectedApplications: 8,
        notSelectedApplications: 2,
        withdrawnApplications: 1,
        lastSelectedDate: null,
        history: [],
      ),
    );
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [application],
    );
    await _pumpDetail(tester, repository);

    expect(find.text('Camille Martin'), findsOneWidget);
    expect(find.text('Maraudes'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('Dernière participation'), findsOneWidget);
    expect(find.text('Aucune'), findsOneWidget);
    expect(find.text('Désistements'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('Disponibilité'), findsOneWidget);
    expect(find.text('Disponible'), findsOneWidget);
    expect(find.text('+33 6 00 00 00 00'), findsNothing);
    expect(find.text('Permis : Oui'), findsNothing);
    expect(find.text('Sophie Martin'), findsNothing);
    expect(find.text('+33 6 99 99 99 99'), findsNothing);
  });

  testWidgets('ouvre le profil complet en lecture seule', (tester) async {
    final application = _application(
      profile: VolunteerProfile(
        userId: 'user-id',
        firstName: 'Camille',
        lastName: 'Martin',
        phone: '+33 6 00 00 00 00',
        birthDate: DateTime(1992, 4, 12),
        hasDrivingLicense: true,
        canLiftHeavyLoads: false,
        emergencyContactName: 'Sophie Martin',
        emergencyContactPhone: '+33 6 99 99 99 99',
      ),
      statistics: VolunteerStatistics(
        totalApplications: 12,
        selectedApplications: 8,
        notSelectedApplications: 2,
        withdrawnApplications: 1,
        lastSelectedDate: DateTime(2026, 7, 15),
        history: [
          VolunteerHistoryEntry(
            concertId: 'recent-concert',
            concertDate: DateTime(2026, 7, 15),
            artist: 'The Blaze',
            venueName: 'Olympia',
            status: ConcertVolunteerStatus.selected,
          ),
          VolunteerHistoryEntry(
            concertId: 'older-concert',
            concertDate: DateTime(2026, 7, 2),
            artist: 'Aupinard',
            venueName: 'Bataclan',
            status: ConcertVolunteerStatus.withdrawn,
          ),
        ],
      ),
    );
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [application],
    );
    await _pumpDetail(tester, repository);

    final card = find.byKey(const ValueKey('volunteer-card-application-id'));
    await tester.ensureVisible(card);
    await tester.tap(
      find.descendant(of: card, matching: find.byType(InkWell)).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Profil bénévole'), findsOneWidget);
    expect(find.text('12 avril 1992'), findsOneWidget);
    expect(find.text('Permis'), findsNothing);
    expect(find.text('Port de charges lourdes'), findsNothing);
    expect(find.text('Contact d’urgence'), findsOneWidget);
    expect(find.text('Sophie Martin'), findsOneWidget);
    expect(find.text('+33 6 99 99 99 99'), findsOneWidget);
    expect(find.text('2 non-sélections'), findsOneWidget);
    expect(find.text('Dernière participation'), findsNWidgets(2));
    expect(find.text('15 juillet 2026'), findsNWidgets(2));
    expect(find.text('Taux de sélection : 67 %'), findsOneWidget);
    expect(find.text('Taux de désistement : 8 %'), findsOneWidget);
    expect(find.text('Historique des maraudes'), findsOneWidget);
    expect(find.text('The Blaze'), findsOneWidget);
    expect(find.text('Olympia'), findsOneWidget);
    expect(find.text('Aupinard'), findsOneWidget);
    expect(find.text('Bataclan'), findsOneWidget);
    expect(find.text('Fermer'), findsOneWidget);
    expect(find.text('Modifier'), findsNothing);
  });

  testWidgets('affiche les valeurs manquantes et la photo par défaut', (
    tester,
  ) async {
    final repository = _FakeConcertVolunteerRepository(
      isAdmin: true,
      applications: [
        _application(
          profile: const VolunteerProfile(
            userId: 'user-id',
            firstName: 'Camille',
            lastName: 'Martin',
          ),
        ),
      ],
    );
    await _pumpDetail(tester, repository);

    expect(find.text('Maraudes'), findsOneWidget);
    final card = find.byKey(const ValueKey('volunteer-card-application-id'));
    expect(find.descendant(of: card, matching: find.text('0')), findsOneWidget);
    expect(find.text('Dernière participation'), findsOneWidget);
    expect(find.text('Aucune'), findsOneWidget);
    expect(find.text('Disponible'), findsOneWidget);
    expect(find.byIcon(Icons.person_outline), findsWidgets);

    await tester.ensureVisible(card);
    await tester.tap(
      find.descendant(of: card, matching: find.byType(InkWell)).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Non renseignée'), findsOneWidget);
    expect(find.text('Non renseigné'), findsWidgets);
    expect(find.text('Aucune'), findsNWidgets(2));
    expect(find.text('Aucun historique.'), findsOneWidget);
    expect(find.textContaining('Taux de sélection'), findsNothing);
  });
}

const _jsonHeaders = {'content-type': 'application/json'};

Future<SupabaseClient> _authenticatedClient(
  Future<Response> Function(Request request) handler,
) async {
  final client = SupabaseClient(
    'http://localhost',
    'test-key',
    httpClient: MockClient(handler),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  await client.auth.recoverSession(
    jsonEncode({
      'access_token': 'test-token',
      'token_type': 'bearer',
      'user': {
        'id': 'user-id',
        'aud': 'authenticated',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-07-25T10:00:00.000Z',
      },
    }),
  );
  return client;
}

Map<String, dynamic> _applicationJson({
  String id = 'application-id',
  String userId = 'user-id',
  String status = 'pending',
}) {
  return {
    'id': id,
    'concert_id': 'concert-id',
    'user_id': userId,
    'status': status,
    'created_at': '2026-07-25T10:00:00.000Z',
    'updated_at': '2026-07-25T10:00:00.000Z',
  };
}

ConcertVolunteerApplication _application({
  String id = 'application-id',
  String userId = 'user-id',
  ConcertVolunteerStatus status = ConcertVolunteerStatus.pending,
  VolunteerProfile? profile,
  VolunteerStatistics statistics = const VolunteerStatistics.empty(),
  MaraudeRole? teamRole,
  bool teamRoleLocked = false,
  VolunteerAttendanceStatus? attendanceStatus,
  VolunteerConfirmationStatus? confirmationStatus,
}) {
  return ConcertVolunteerApplication(
    id: id,
    concertId: 'concert-id',
    userId: userId,
    status: status,
    createdAt: DateTime.utc(2026, 7, 25, 10),
    updatedAt: DateTime.utc(2026, 7, 25, 10),
    profile: profile,
    statistics: statistics,
    teamRole: teamRole,
    teamRoleLocked: teamRoleLocked,
    attendanceStatus: attendanceStatus,
    confirmationStatus:
        confirmationStatus ??
        (status == ConcertVolunteerStatus.selected
            ? VolunteerConfirmationStatus.confirmed
            : null),
  );
}

Future<void> _pumpDetail(
  WidgetTester tester,
  _FakeConcertVolunteerRepository repository, {
  CurrentUserContext? userContext,
  List<ManagedUser>? directory,
  DateTime? concertDate,
  MaraudeAttendanceData attendance = const MaraudeAttendanceData([]),
  MaraudeStatus maraudeStatus = MaraudeStatus.open,
  bool settle = true,
  String workspace = 'team',
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        concertDetailsProvider.overrideWith(
          (ref, concertId) async =>
              buildConcert(maraudeStatus: maraudeStatus, date: concertDate),
        ),
        if (directory != null)
          managedUsersProvider.overrideWith((ref) async => directory),
        concertVolunteerRepositoryProvider.overrideWithValue(repository),
        maraudeAttendanceProvider.overrideWith(
          (ref, concertId) async => attendance,
        ),
        if (userContext != null)
          currentUserContextProvider.overrideWith((ref) async => userContext),
      ],
      child: const MaterialApp(
        home: ConcertDetailScreen(concertId: 'concert-id'),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  final workspaceButton = find.byKey(ValueKey('maraude-workspace-$workspace'));
  if (workspaceButton.evaluate().isNotEmpty) {
    await tester.ensureVisible(workspaceButton);
    await tester.tap(workspaceButton);
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

class _FakeConcertVolunteerRepository extends ConcertVolunteerRepository {
  _FakeConcertVolunteerRepository({
    this.ownApplication,
    this.isAdmin = false,
    this.activeRole,
    this.currentUserId = 'user-id',
    this.applyError,
    List<ConcertVolunteerApplication> applications = const [],
    this.roster = const [],
    this.isUnavailable = false,
    this.unavailableVolunteers = const [],
  }) : applications = [...applications],
       super(
         SupabaseClient(
           'http://localhost',
           'test-key',
           authOptions: const AuthClientOptions(autoRefreshToken: false),
         ),
       );

  ConcertVolunteerApplication? ownApplication;
  final bool isAdmin;
  final AppUserRole? activeRole;
  final String currentUserId;
  final Object? applyError;
  final List<ConcertVolunteerApplication> applications;
  final List<ConcertVolunteerRosterEntry> roster;
  bool isUnavailable;
  final List<ConcertVolunteerUnavailability> unavailableVolunteers;
  int fetchCount = 0;
  int saveTeamCount = 0;
  List<MaraudeTeamMemberDraft> lastSavedTeam = const [];
  VolunteerAttendanceStatus? lastAttendanceStatus;

  @override
  Future<ConcertVolunteerSectionData> fetchSection(String concertId) async {
    fetchCount++;
    final visibleApplications = isAdmin
        ? List<ConcertVolunteerApplication>.unmodifiable(applications)
        : const <ConcertVolunteerApplication>[];
    final allApplications = isAdmin ? applications : [?ownApplication];
    return ConcertVolunteerSectionData(
      ownApplication: ownApplication,
      counts: ConcertVolunteerCounts(
        applicationCount: allApplications
            .where(
              (application) =>
                  application.status != ConcertVolunteerStatus.withdrawn,
            )
            .length,
        selectedCount: allApplications
            .where(
              (application) =>
                  application.status == ConcertVolunteerStatus.selected,
            )
            .length,
        presentCount: allApplications
            .where(
              (application) =>
                  application.status == ConcertVolunteerStatus.selected &&
                  application.effectiveAttendanceStatus ==
                      VolunteerAttendanceStatus.present,
            )
            .length,
        absentCount: allApplications
            .where(
              (application) =>
                  application.status == ConcertVolunteerStatus.selected &&
                  application.effectiveAttendanceStatus ==
                      VolunteerAttendanceStatus.absent,
            )
            .length,
      ),
      isAdmin: isAdmin,
      activeRole:
          activeRole ?? (isAdmin ? AppUserRole.admin : AppUserRole.volunteer),
      currentUserId: currentUserId,
      applications: visibleApplications,
      isUnavailable: !isAdmin && isUnavailable,
      unavailableVolunteers: isAdmin ? unavailableVolunteers : const [],
    );
  }

  @override
  Future<void> setUnavailable(
    String concertId, {
    required bool unavailable,
  }) async {
    if (unavailable && ownApplication != null) {
      throw StateError('Une candidature existe déjà.');
    }
    isUnavailable = unavailable;
  }

  @override
  Future<List<ConcertVolunteerRosterEntry>> fetchRoster(
    String concertId,
  ) async {
    return roster;
  }

  @override
  Future<void> apply(String concertId) async {
    if (applyError != null) throw applyError!;
    if (ownApplication != null) {
      throw StateError('Une candidature existe déjà.');
    }
    ownApplication = _application();
    isUnavailable = false;
  }

  @override
  Future<void> withdraw(String applicationId) async {
    ownApplication = ownApplication?.copyWith(
      status: ConcertVolunteerStatus.withdrawn,
      teamRole: null,
      attendanceStatus: null,
    );
    final index = applications.indexWhere(
      (application) => application.id == applicationId,
    );
    if (index >= 0) {
      applications[index] = applications[index].copyWith(
        status: ConcertVolunteerStatus.withdrawn,
        teamRole: null,
        attendanceStatus: null,
      );
    }
  }

  @override
  Future<void> reapply(String concertId) async {
    ownApplication = ownApplication?.copyWith(
      status: ConcertVolunteerStatus.pending,
      teamRole: null,
      attendanceStatus: null,
    );
  }

  @override
  Future<void> confirmParticipation(
    String concertId, {
    required bool roleAcknowledged,
  }) async {
    if (!roleAcknowledged) {
      throw StateError('La fiche de mission doit être reconnue.');
    }
    ownApplication = ownApplication?.copyWith(
      confirmationStatus: VolunteerConfirmationStatus.confirmed,
      confirmationRespondedAt: DateTime.utc(2026, 7, 25, 11),
      roleAcknowledgedAt: DateTime.utc(2026, 7, 25, 11),
    );
  }

  @override
  Future<void> setStatus(
    String applicationId,
    ConcertVolunteerStatus status,
  ) async {
    final index = applications.indexWhere(
      (application) => application.id == applicationId,
    );
    if (applications[index].teamRoleLocked) {
      throw const PostgrestException(
        message: 'Le rôle de ce bénévole est verrouillé',
        code: '55000',
      );
    }
    applications[index] = applications[index].copyWith(
      status: status,
      teamRole: status == ConcertVolunteerStatus.selected
          ? applications[index].teamRole ?? MaraudeRole.collectionDistribution
          : null,
      attendanceStatus: status == ConcertVolunteerStatus.selected
          ? applications[index].attendanceStatus ??
                VolunteerAttendanceStatus.pending
          : null,
    );
  }

  @override
  Future<void> selectVolunteers(
    String concertId,
    Iterable<String> applicationIds,
  ) async {
    for (final applicationId in applicationIds) {
      final index = applications.indexWhere(
        (application) => application.id == applicationId,
      );
      // Mirrors select_concert_volunteers: selection never assigns a
      // default role (see e52fdaf) - that's a separate, later admin step.
      applications[index] = applications[index].copyWith(
        status: ConcertVolunteerStatus.selected,
        teamRole: applications[index].teamRole,
        attendanceStatus:
            applications[index].attendanceStatus ??
            VolunteerAttendanceStatus.pending,
      );
    }
  }

  @override
  Future<void> saveTeam(
    String concertId,
    Iterable<MaraudeTeamMemberDraft> members,
  ) async {
    saveTeamCount++;
    lastSavedTeam = members.toList(growable: false);
    final roles = {
      for (final member in lastSavedTeam) member.applicationId: member.role,
    };
    for (var index = 0; index < applications.length; index++) {
      final application = applications[index];
      final role = roles[application.id];
      if (role != null) {
        applications[index] = application.copyWith(
          status: ConcertVolunteerStatus.selected,
          teamRole: role,
          attendanceStatus:
              application.attendanceStatus ?? VolunteerAttendanceStatus.pending,
        );
      } else if (application.status == ConcertVolunteerStatus.selected) {
        applications[index] = application.copyWith(
          status: ConcertVolunteerStatus.notSelected,
          teamRole: null,
          attendanceStatus: null,
        );
      }
    }
  }

  @override
  Future<void> setTeamRole(String applicationId, MaraudeRole role) async {
    final index = applications.indexWhere(
      (application) => application.id == applicationId,
    );
    applications[index] = applications[index].copyWith(teamRole: role);
  }

  int assignTeamRoleCount = 0;

  @override
  Future<void> assignTeamRole(String applicationId, MaraudeRole role) async {
    assignTeamRoleCount++;
    final index = applications.indexWhere(
      (application) => application.id == applicationId,
    );
    if (applications[index].teamRoleLocked) {
      throw const PostgrestException(
        message: 'Le rôle de ce bénévole est verrouillé',
        code: '55000',
      );
    }
    if (role == MaraudeRole.teamLeader &&
        applications.any(
          (application) =>
              application.id != applicationId &&
              application.status == ConcertVolunteerStatus.selected &&
              application.teamRole == MaraudeRole.teamLeader,
        )) {
      throw const PostgrestException(
        message: 'Un autre bénévole est déjà chef d’équipe',
        code: '23505',
      );
    }
    applications[index] = applications[index].copyWith(teamRole: role);
  }

  @override
  Future<void> setRoleLock(String applicationId, bool locked) async {
    final index = applications.indexWhere(
      (application) => application.id == applicationId,
    );
    applications[index] = applications[index].copyWith(teamRoleLocked: locked);
  }

  int remindConfirmationCount = 0;

  @override
  Future<void> remindVolunteerConfirmation(
    String applicationId, {
    String? message,
  }) async {
    remindConfirmationCount++;
  }

  @override
  Future<void> setAttendanceStatus(
    String applicationId,
    VolunteerAttendanceStatus status,
  ) async {
    lastAttendanceStatus = status;
    final index = applications.indexWhere(
      (application) => application.id == applicationId,
    );
    if (applications[index].status != ConcertVolunteerStatus.selected) {
      throw StateError('Le bénévole n’est pas sélectionné.');
    }
    applications[index] = applications[index].copyWith(
      attendanceStatus: status,
    );
  }
}
