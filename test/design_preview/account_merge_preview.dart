// The merge page offered when a linked Apple/Google sign-in already belongs
// to another account. Not a test — run by path:
//
//   flutter test test/design_preview/account_merge_preview.dart
//
// Writes build/design_preview/account_merge_<kit>_<theme>[_tr].png.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monkeyhub/auth/auth_service.dart';
import 'package:monkeyhub/backend/chat_api.dart';
import 'package:monkeyhub/models/account_merge.dart';
import 'package:monkeyhub/screens/account_merge_screen.dart';
import 'package:monkeyhub/theme/theme_scope.dart';
import 'package:monkeyhub/ui/foundation/ui_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview_kit.dart';

class _FakeApi extends Fake implements ChatApi {}

class _FakeAuth extends ChangeNotifier implements AuthService {
  @override
  ChatApi get api => _FakeApi();

  @override
  Future<void> dismissLinkMerge(MergeOffer offer) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _offer = MergeOffer(
  offerId: 'offer',
  provider: 'google',
  expiresAt: DateTime.now().add(const Duration(minutes: 10)),
  current: MergeAccountCard(
    userId: 'ecki',
    username: 'ecki',
    name: 'ecki',
    avatarStorageId: null,
    createdAt: DateTime(2026, 12, 1),
    chats: 2,
    friends: 2,
  ),
  other: MergeAccountCard(
    userId: 'ecgi',
    username: 'ecgi',
    name: 'Ezgi Yılmazbaş',
    avatarStorageId: null,
    createdAt: DateTime(2026, 9, 30),
    chats: 4,
    friends: 201,
  ),
);

void main() {
  setUpAll(loadPreviewFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final kit in [UiKit.glass, UiKit.material]) {
    for (final id in ['basic', 'basic_daylight']) {
      testWidgets('account merge ${kit.name} $id', (tester) async {
        await snap(
          tester,
          previewApp(
            ThemeController.byId(id),
            UiKitScope(
              kit: kit,
              child: AccountMergeScreen(auth: _FakeAuth(), offer: _offer),
            ),
          ),
          'account_merge_${kit.name}_$id.png',
        );
      });
    }
  }
  testWidgets('account merge turkish', (tester) async {
    await snap(
      tester,
      previewApp(
        ThemeController.byId('basic'),
        AccountMergeScreen(auth: _FakeAuth(), offer: _offer),
        locale: const Locale('tr'),
      ),
      'account_merge_glass_basic_tr.png',
    );
  });
}
