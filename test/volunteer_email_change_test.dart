import 'package:club_sandwich/features/auth/application/auth_providers.dart';
import 'package:club_sandwich/features/auth/data/auth_repository.dart';
import 'package:club_sandwich/features/profiles/presentation/volunteer_email_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _EmailRepository extends Fake implements AuthRepository {
  String? requested;
  @override
  Future<void> requestEmailChange(
    String email, {
    required String redirectTo,
  }) async {
    requested = email;
  }
}

void main() {
  testWidgets('le bénévole demande le changement de son propre e-mail', (
    tester,
  ) async {
    final repository = _EmailRepository();
    const user = User(
      id: 'volunteer',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '',
      email: 'avant@example.test',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(repository),
          authStateProvider.overrideWith(
            (_) => Stream.value(
              AuthState(
                AuthChangeEvent.initialSession,
                Session(accessToken: 'test', tokenType: 'bearer', user: user),
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: VolunteerEmailCard())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('avant@example.test'), findsOneWidget);
    await tester.tap(find.text('Changer mon adresse e-mail'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'avant@example.test');
    await tester.tap(find.text('Demander le changement'));
    await tester.pumpAndSettle();
    expect(repository.requested, isNull);
    await tester.enterText(find.byType(TextFormField), ' perso@example.test ');
    await tester.tap(find.text('Demander le changement'));
    await tester.pumpAndSettle();
    expect(repository.requested, 'perso@example.test');
    expect(find.textContaining('confirmer le changement'), findsOneWidget);
    expect(find.text('avant@example.test'), findsOneWidget);
  });
}
