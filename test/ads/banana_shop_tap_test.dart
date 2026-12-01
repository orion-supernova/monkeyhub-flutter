// The shop shipped with every pack and unlock row dead to touch: they were
// wrapped in FocusableTap, which answers only the keyboard. These tap.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monkeyhub/ads/banana_shop.dart';
import 'package:monkeyhub/ads/banana_store.dart';
import 'package:monkeyhub/ads/banana_wallet.dart';
import 'package:monkeyhub/theme/basic_theme.dart';

import '../design_preview/preview_kit.dart' show previewApp;

void main() {
  setUp(() {
    BananaWallet.debugOffline = true;
    BananaStore.debugAvailable = true;
    BananaStore.debugPacks = const [
      BananaPack(id: 'handful', bananas: 80, priceString: r'$0.99'),
    ];
    BananaWallet.instance
      ..userId = 'u'
      ..loaded = true
      ..balance = 500
      ..owned = {}
      ..prices = {}
      ..child = null
      ..childAccount = false
      ..firstPickReady = false;
  });
  tearDown(() {
    BananaStore.debugAvailable = null;
    BananaStore.debugPacks = null;
    BananaStore.debugBuy = null;
    BananaWallet.instance.userId = null;
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 852) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late BuildContext ctx;
    await tester.pumpWidget(
      previewApp(
        BasicTheme.midnight(),
        Builder(builder: (c) {
          ctx = c;
          return const SizedBox.expand();
        }),
      ),
    );
    showBananaShop(ctx);
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// Mid-screen, clear of the page's top bar.
  Future<void> centre(WidgetTester tester, Finder f) async {
    Scrollable.ensureVisible(tester.element(f), alignment: .5);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('tapping a pack buys it', (tester) async {
    await open(tester);
    final bought = <String>[];
    BananaStore.debugBuy = (p) async {
      bought.add(p.id);
      return 80;
    };
    await centre(tester, find.text(r'$0.99'));
    await tester.tap(find.text(r'$0.99'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(bought, ['handful']);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a picture tries the fighter on', (tester) async {
    await open(tester);
    expect(find.text('NYX'), findsOneWidget);
    await centre(tester, find.text('NYX'));
    await tester.tap(find.text('NYX'));
    await tester.pump();
    // The scene's title and the card.
    expect(find.text('NYX'), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a price arms on the first tap, and disarms by itself', (tester) async {
    await open(tester);
    final price = find.descendant(
      of: find.byKey(const ValueKey('shop_fighter.mojo')),
      matching: find.text('\u{1F34C} 60'),
    );
    await centre(tester, price);
    await tester.tap(price);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Unlock'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Unlock'), findsNothing);
  });

  testWidgets('a price the wallet cannot cover never arms', (tester) async {
    BananaWallet.instance.balance = 3;
    await open(tester);
    final price = find.descendant(
      of: find.byKey(const ValueKey('shop_fighter.mojo')),
      matching: find.text('\u{1F34C} 60'),
    );
    await centre(tester, price);
    await tester.tap(price);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Unlock'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a bundle opens its unlock sheet', (tester) async {
    await open(tester);
    await centre(tester, find.text('Game night'));
    await tester.tap(find.text('Game night'));
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('Unlock Game night'), findsOneWidget);
  });
}
