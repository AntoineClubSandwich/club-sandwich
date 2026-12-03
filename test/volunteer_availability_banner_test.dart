import 'package:club_sandwich/features/concerts/domain/concert.dart';
import 'package:club_sandwich/features/concerts/domain/maraude_operation.dart';
import 'package:club_sandwich/features/volunteers/domain/concert_volunteer_application.dart';
import 'package:club_sandwich/features/volunteers/presentation/volunteer_availability_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compte seulement les maraudes ouvertes encore à venir ce mois-ci', () {
    final now = DateTime(2026, 12, 12, 19);
    final today = _maraude(DateTime(2026, 12, 12));
    final lastDay = _maraude(DateTime(2026, 12, 31));
    final maraudes = [
      lastDay,
      today,
      _maraude(DateTime(2026, 12, 11)),
      _maraude(DateTime(2027, 1, 1)),
      _maraude(DateTime(2026, 12, 14), unavailable: true),
      _maraude(DateTime(2026, 12, 15), reply: ConcertVolunteerStatus.pending),
      _maraude(DateTime(2026, 12, 16), status: MaraudeStatus.teamReady),
      _maraude(DateTime(2026, 12, 17), status: MaraudeStatus.cancelled),
    ];
    expect(unansweredMaraudesThisMonth(maraudes, now), [today, lastDay]);
  });

  testWidgets('affiche le nombre et ouvre la liste des maraudes sans réponse', (
    tester,
  ) async {
    final now = DateTime.now();
    final date = DateTime(now.year, now.month, now.day);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VolunteerAvailabilityBanner(
            items: [
              _maraude(date, artist: 'Concert ouvert'),
              _maraude(date, artist: 'Concert déjà répondu', unavailable: true),
            ],
          ),
        ),
      ),
    );
    expect(
      find.text('Il te reste 1 maraude à laquelle répondre ce mois-ci.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Voir les maraudes'));
    await tester.pumpAndSettle();
    expect(find.text('Concert ouvert'), findsOneWidget);
    expect(find.text('Concert déjà répondu'), findsNothing);
  });
}

MaraudeOverview _maraude(
  DateTime date, {
  String artist = 'Concert',
  MaraudeStatus status = MaraudeStatus.open,
  ConcertVolunteerStatus? reply,
  bool unavailable = false,
}) => MaraudeOverview(
  concertId: date.toIso8601String(),
  artist: artist,
  date: date,
  maraudeStatus: status,
  venueName: 'Salle de concert',
  applicationCount: 0,
  selectedCount: 0,
  isAdmin: false,
  ownStatus: reply,
  isOwnUnavailable: unavailable,
);
