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
    Scrollable.ensureVisible(tester.element(f.first), alignment: .5);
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

  testWidgets('packs come before anything they buy', (tester) async {
    await open(tester);
    final pack = tester.getTopLeft(find.text(r'$0.99')).dy;
    expect(pack, lessThan(852));
    expect(pack, lessThan(tester.getTopLeft(find.text('Jungle Fist')).dy));
  });

  testWidgets('a fighter opens the Jungle Fist page on that fighter', (tester) async {
    await open(tester);
    await centre(tester, find.text('NYX'));
    await tester.tap(find.text('NYX'));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    // The scene's title and its card.
    expect(find.text('NYX'), findsNWidgets(2));
    expect(find.text('Unlock \u00B7 \u{1F34C} 90'), findsOneWidget);
  });

  testWidgets('the Jungle Fist tabs switch what is on the shelf', (tester) async {
    await open(tester);
    await centre(tester, find.text('Looks'));
    await tester.tap(find.text('Looks'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('Pixel art'), findsOneWidget);
    expect(find.text('NYX'), findsNothing);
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

  testWidgets('a bundle opens its sheet, whose Get bananas returns to the packs', (tester) async {
    await open(tester);
    Future<void> settle() async {
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await tester.drag(find.byType(Scrollable).first, const Offset(0, -4000));
    await settle();
    await centre(tester, find.text('Game night'));
    await tester.tap(find.text('Game night'));
    await settle();
    expect(find.text('Unlock Game night'), findsOneWidget);
    BananaWallet.instance.balance = 3;
    BananaWallet.instance.debugApply({'balance': 3});
    await tester.pump();
    await tester.tap(find.text('Get bananas'));
    await settle();
    expect(find.text('Unlock Game night'), findsNothing);
    expect(find.byType(BananaShopPage), findsOneWidget);
    expect(tester.getTopLeft(find.text(r'$0.99')).dy, inInclusiveRange(0, 852));
  });
}
