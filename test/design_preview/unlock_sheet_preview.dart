// The unlock sheet. flutter test test/design_preview/unlock_sheet_preview.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monkeyhub/ads/banana_wallet.dart';
import 'package:monkeyhub/ads/unlock_sheet.dart';
import 'package:monkeyhub/theme/basic_theme.dart';

import 'preview_kit.dart';

void main() {
  setUpAll(loadPreviewFonts);
  for (final id in ['fighter.kage', 'game.liarsdice', 'bundle.fist', 'bundle.gamenight']) {
    testWidgets(id, (tester) async {
      BananaWallet.debugOffline = true;
      BananaWallet.instance
        ..userId = 'u'
        ..loaded = true
        ..balance = 212;
      late BuildContext c;
      await snap(
        tester,
        previewApp(BasicTheme.midnight(), Builder(builder: (x) {
          c = x;
          return const SizedBox.expand();
        })),
        'unlock_$id.png',
        dpr: 2,
        act: () async {
          showUnlockSheet(c, id);
        },
      );
    });
  }
}
