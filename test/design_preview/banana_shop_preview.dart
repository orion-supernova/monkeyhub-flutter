// The Banana Shop page. flutter test test/design_preview/banana_shop_preview.dart
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monkeyhub/ads/banana_shop.dart';
import 'package:monkeyhub/ads/banana_store.dart';
import 'package:monkeyhub/ads/banana_wallet.dart';
import 'package:monkeyhub/theme/basic_theme.dart';

import 'preview_kit.dart';

void main() {
  setUpAll(() async {
    await loadPreviewFonts();
    final f = File('/System/Library/Fonts/Apple Color Emoji.ttc');
    if (!f.existsSync()) return;
    final b = f.readAsBytesSync();
    await (FontLoader('PreviewEmoji')..addFont(Future.value(ByteData.view(b.buffer)))).load();
  });
  setUp(() {
    BananaWallet.debugOffline = true;
    BananaStore.debugAvailable = true;
    BananaStore.debugPacks = const [
      BananaPack(id: 'handful', bananas: 80, priceString: r'$0.99'),
      BananaPack(id: 'basket', bananas: 450, priceString: r'$4.99'),
      BananaPack(id: 'crate', bananas: 1000, priceString: r'$9.99'),
      BananaPack(id: 'tree', bananas: 2200, priceString: r'$19.99'),
      BananaPack(id: 'jungle', bananas: 6000, priceString: r'$49.99'),
    ];
    BananaWallet.instance
      ..userId = 'u'
      ..loaded = true
      ..balance = 212
      ..owned = {'fighter.tank', 'game.chess'}
      ..firstPackBonus = true
      ..firstPickReady = false;
  });

  Future<void> shot(
    WidgetTester tester,
    String name, {
    bool light = false,
    double scroll = 0,
    Locale locale = const Locale('en'),
    double text = 1,
    Size size = kIphone16Pro,
    Future<void> Function()? act,
  }) async {
    final desktop = size.width > 600;
    debugDefaultTargetPlatformOverride =
        desktop ? TargetPlatform.macOS : TargetPlatform.iOS;
    await snap(
      tester,
      previewApp(
        light ? BasicTheme.daylight() : BasicTheme.midnight(),
        Builder(
          builder: (c) => MediaQuery(
            data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(text)),
            child: DefaultTextStyle.merge(
              style: const TextStyle(fontFamilyFallback: ['PreviewEmoji']),
              child: const BananaShopPage(),
            ),
          ),
        ),
        locale: locale,
      ),
      'shop_$name.png',
      size: size,
      dpr: 2,
      topInset: desktop ? 0 : kIphoneTopInset,
      bottomInset: desktop ? 0 : kIphoneBottomInset,
      act: () async {
        if (act != null) await act();
        if (scroll > 0) {
          await tester.drag(
            find.byType(SingleChildScrollView).first,
            Offset(0, -scroll),
          );
        }
      },
    );
    debugDefaultTargetPlatformOverride = null;
  }

  testWidgets('dark', (t) => shot(t, 'dark'));
  testWidgets('dark mid', (t) => shot(t, 'dark_mid', scroll: 560));
  testWidgets('dark end', (t) => shot(t, 'dark_end', scroll: 3000));
  testWidgets('light mid', (t) => shot(t, 'light_mid', light: true, scroll: 560));
  testWidgets('light top', (t) => shot(t, 'light', light: true));
  testWidgets('tr big', (t) => shot(t, 'tr_big', locale: const Locale('tr'), text: 1.5, scroll: 500));
  testWidgets('desktop', (t) => shot(t, 'desktop', size: const Size(1280, 900)));
  testWidgets('armed', (t) => shot(t, 'armed', act: () async {
    await t.tap(find.text('\u{1F34C} 60').first);
  }));
  testWidgets('pixel neon', (t) => shot(t, 'pixel', act: () async {
    for (final n in ['Neon alley', 'Neon Alley', 'Neon', 'Pixel art']) {
      final f = find.text(n);
      if (f.evaluate().isEmpty) continue;
      await t.ensureVisible(f.first);
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(f.first);
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
    }
  }));
}
