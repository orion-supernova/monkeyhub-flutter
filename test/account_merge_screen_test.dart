import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monkeyhub/auth/auth_service.dart';
import 'package:monkeyhub/backend/chat_api.dart';
import 'package:monkeyhub/l10n/generated/app_localizations.dart';
import 'package:monkeyhub/models/account_merge.dart';
import 'package:monkeyhub/screens/account_merge_screen.dart';
import 'package:monkeyhub/theme/basic_theme.dart';
import 'package:monkeyhub/theme/theme_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends Fake implements ChatApi {}

class _FakeAuth extends ChangeNotifier implements AuthService {
  final confirms = <bool>[];
  int dismissed = 0;
  Object? failWith;

  @override
  ChatApi get api => _FakeApi();

  @override
  Future<void> confirmLinkMerge(MergeOffer offer, {required bool keepCurrent}) async {
    if (failWith != null) throw failWith!;
    confirms.add(keepCurrent);
  }

  @override
  Future<void> dismissLinkMerge(MergeOffer offer) async => dismissed++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MergeAccountCard _card(String id, {int chats = 0, int friends = 0, DateTime? since}) =>
    MergeAccountCard(
      userId: id,
      username: id,
      name: id == 'ecgi' ? 'Ezgi' : id,
      avatarStorageId: null,
      createdAt: since ?? DateTime(2026, 12, 1),
      chats: chats,
      friends: friends,
    );

MergeOffer _offer({MergeAccountCard? current, MergeAccountCard? other, Duration ttl = const Duration(minutes: 10)}) =>
    MergeOffer(
      offerId: 'o1',
      provider: 'google',
      expiresAt: DateTime.now().add(ttl),
      current: current ?? _card('ecki', chats: 2, friends: 2),
      other: other ?? _card('ecgi', chats: 4, friends: 9, since: DateTime(2026, 9, 30)),
    );

Future<void> _pump(WidgetTester tester, _FakeAuth auth, MergeOffer offer) async {
  await tester.binding.setSurfaceSize(const Size(393, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ThemeScope(
      controller: ThemeController(BasicTheme.midnight()),
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AccountMergeScreen(auth: auth, offer: offer),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// Taps the confirm sheet's own Merge button (the page's is "Keep @x and merge").
Future<void> _confirmSheet(WidgetTester tester) async {
  await tester.tap(find.text('Merge').last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('offer JSON parses; anything else is not an offer', () {
    final offer = MergeOffer.maybeFromJson({
      'status': 'mergeOffer',
      'offerId': 'o1',
      'provider': 'google',
      'expiresAt': 1000,
      'current': {'userId': 'a', 'username': 'ecki', 'name': 'ecki', 'createdAt': 5, 'chats': 2, 'friends': 1},
      'other': {'userId': 'b', 'username': 'ecgi', 'name': 'Ezgi', 'avatarStorageId': 'kg1', 'createdAt': 3, 'chats': 201, 'friends': 0},
    })!;
    expect(offer.other.avatarStorageId, 'kg1');
    expect(offer.other.chats, 201);
    expect(offer.current.createdAt.millisecondsSinceEpoch, 5);
    expect(offer.expired, isTrue);
    expect(MergeOffer.maybeFromJson(null), isNull);
    expect(MergeOffer.maybeFromJson({'status': 'merging'}), isNull);
  });

  testWidgets('preselects the fuller account and confirms keeping it', (tester) async {
    final auth = _FakeAuth();
    await _pump(tester, auth, _offer());
    expect(find.text('Keep @ecgi and merge'), findsOneWidget);
    await tester.tap(find.text('Keep @ecgi and merge'));
    await tester.pumpAndSettle();
    expect(find.text('Delete @ecki?'), findsOneWidget);
    await _confirmSheet(tester);
    expect(auth.confirms, [false]);
    expect(auth.dismissed, 0);
  });

  testWidgets('picking this account keeps it, and the page pops', (tester) async {
    final auth = _FakeAuth();
    await _pump(tester, auth, _offer());
    await tester.tap(find.text('@ecki'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep @ecki and merge'));
    await tester.pumpAndSettle();
    expect(find.text('Delete @ecgi?'), findsOneWidget);
    await _confirmSheet(tester);
    expect(auth.confirms, [true]);
    expect(find.byType(AccountMergeScreen), findsNothing);
    // The toast's timer.
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Not now and backing out both dismiss the offer, once', (tester) async {
    final auth = _FakeAuth();
    await _pump(tester, auth, _offer());
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(auth.dismissed, 1);
    expect(auth.confirms, isEmpty);

    final auth2 = _FakeAuth();
    await _pump(tester, auth2, _offer());
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.pop();
    await tester.pumpAndSettle();
    expect(auth2.dismissed, 1);
  });

  testWidgets('an expired offer is refused before the confirm sheet', (tester) async {
    final auth = _FakeAuth();
    await _pump(tester, auth, _offer(ttl: const Duration(seconds: -1)));
    await tester.tap(find.text('Keep @ecgi and merge'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Delete @'), findsNothing);
    expect(auth.confirms, isEmpty);
    expect(find.byType(AccountMergeScreen), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a refused confirm stays on the page and says why', (tester) async {
    final auth = _FakeAuth()..failWith = Exception('MERGE_REFUSED:SUSPENDED');
    await _pump(tester, auth, _offer());
    await tester.tap(find.text('Keep @ecgi and merge'));
    await tester.pumpAndSettle();
    await _confirmSheet(tester);
    expect(find.byType(AccountMergeScreen), findsOneWidget);
    expect(find.text("These two accounts can't be merged."), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });
}
