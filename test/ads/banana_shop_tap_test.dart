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

  testWidgets('tapping a pack buys it', (tester) async {
    await open(tester);
    final bought = <String>[];
    BananaStore.debugBuy = (p) async {
      bought.add(p.id);
      return 80;
    };
    await tester.tap(find.text(r'$0.99'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(bought, ['handful']);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('tapping an item opens its unlock sheet', (tester) async {
    await open(tester);
    await tester.ensureVisible(find.text('MOJO'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('MOJO'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Unlock MOJO'), findsOneWidget);
  });
}
