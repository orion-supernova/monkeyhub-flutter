import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../fight/view/art/art_common.dart' show FightLook;
import '../games/catalog.dart';
import '../l10n/generated/app_localizations.dart';
import '../theme/motion.dart';
import '../theme/theme_scope.dart';
import '../widgets/glass_buttons.dart';
import '../widgets/liquid_glass.dart' show GlassTone;
import 'banana_glyph.dart';
import 'banana_shop_cards.dart';
import 'banana_shop_hero.dart';
import 'shop_buying.dart';
import 'unlock_sheet.dart';

/// Jungle Fist's page in the Banana Shop: a live scene that tries on fighters,
/// stages and looks, and everything bananas unlock in the game. Pops `true`
/// when the player needs bananas, for the shop to show its packs.
Future<bool> openFistShop(BuildContext context, {String? item}) async =>
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(builder: (_) => FistShopPage(item: item)),
    ) ??
    false;

class FistShopPage extends StatefulWidget {
  const FistShopPage({super.key, this.item});

  /// What to try on first.
  final String? item;

  @override
  State<FistShopPage> createState() => _FistShopPageState();
}

class _FistShopPageState extends State<FistShopPage>
    with SingleTickerProviderStateMixin, ShopBuying {
  final _scroll = ScrollController();
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  // What the scene shows.
  late int _fighter;
  int _stage = 1;
  FightLook _look = FightLook.cartoon;

  /// The item the scene's button is about: the last thing tried on.
  late String _focus;

  /// Bumped by an unlock: the fighter throws a punch.
  bool _cheer = false;
  late int _shownBalance = wallet.balance;
  int _pops = 0;

  /// The scene has scrolled away: the bar is over the page, not a picture.
  bool _past = false;
  double _heroHeight = 0;

  void _scrolled() {
    final past = _scroll.offset > _heroHeight * .45 + 60;
    if (past != _past) setState(() => _past = past);
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_scrolled);
    final fighters = [
      for (final i in kCatalog)
        if (i.kind == CatalogKind.fighter) i.id,
    ];
    final firstLocked = fighters.firstWhere(
      (id) => !wallet.ownsItem(id),
      orElse: () => fighters.first,
    );
    _focus = widget.item ?? firstLocked;
    _fighter = shopFighterId(firstLocked);
    switch (catalogItem(_focus)?.kind) {
      case CatalogKind.fighter:
        _fighter = shopFighterId(_focus);
      case CatalogKind.stage:
        _stage = shopStageId(_focus);
      case CatalogKind.look:
        _look = shopLook(_focus);
      default:
        _focus = firstLocked;
    }
  }

  @override
  void dispose() {
    _burst.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void onWallet() {
    if (wallet.balance > _shownBalance) _pops++;
    _shownBalance = wallet.balance;
    super.onWallet();
  }

  @override
  void goToPacks() => Navigator.of(context).pop(true);

  @override
  void onArmed(String id) => _preview(id, scroll: false);

  @override
  void onUnlocked(String id) {
    setState(() => _cheer = true);
    if (!MotionScope.of(context).calm) unawaited(_burst.forward(from: 0));
    Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _cheer = false);
    });
  }

  // ── Trying on ─────────────────────────────────────────────────────────────

  /// A card's picture: the scene puts it on. A bundle has nothing to
  /// put on, so it opens its sheet.
  void _preview(String id, {bool scroll = true}) {
    final kind = catalogItem(id)?.kind;
    if (kind == CatalogKind.bundle) {
      if (scroll) openSheet(id);
      return;
    }
    setState(() {
      _focus = id;
      disarm();
      switch (kind) {
        case CatalogKind.fighter:
          _fighter = shopFighterId(id);
        case CatalogKind.stage:
          _stage = shopStageId(id);
        case CatalogKind.look:
          _look = shopLook(id);
        default:
      }
    });
    if (!scroll) return;
    HapticFeedback.selectionClick();
    if (_scroll.hasClients && _scroll.offset > 60) {
      _scroll.animateTo(
        0,
        duration: MotionScope.of(context).d(const Duration(milliseconds: 460)),
        curve: Curves.easeOutCubic,
      );
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final l10n = AppLocalizations.of(context);
    final media = MediaQuery.of(context);
    return Scaffold(
      backgroundColor: theme.background,
      body: DefaultTextStyle.merge(
        style: theme.body,
        child: LayoutBuilder(
          builder: (context, box) {
            final side = ((box.maxWidth - 920) / 2).clamp(0.0, double.infinity);
            final heroHeight =
                (box.maxHeight * 0.52).clamp(340.0, 480.0) + media.padding.top;
            _heroHeight = heroHeight;
            final wide = box.maxWidth >= 700;
            final tone = _past ? GlassTone.app : GlassTone.media;
            return Stack(
              children: [
                SingleChildScrollView(
                  controller: _scroll,
                  padding: EdgeInsets.only(bottom: 32 + media.padding.bottom),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(height: heroHeight, child: _hero(context)),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: side),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: _sections(context, wide),
                        ),
                      ),
                    ],
                  ),
                ),
                // Past the scene, cards dissolve under the bar instead of
                // sliding raw behind the glass.
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: media.padding.top + 72,
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _scroll,
                      builder: (context, child) {
                        final past = _scroll.hasClients
                            ? (_scroll.offset - heroHeight * .45) / 90
                            : 0.0;
                        return Opacity(
                          opacity: past.clamp(0.0, 1.0),
                          child: child,
                        );
                      },
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              theme.background,
                              theme.background.withValues(alpha: .92),
                              theme.background.withValues(alpha: 0),
                            ],
                            stops: const [0, .7, 1],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: media.padding.top + 4,
                  left: 16,
                  right: 16,
                  child: Row(
                    children: [
                      GlassBackButton(tone: tone),
                      const Spacer(),
                      GlassPillButton(
                        tone: tone,
                        label: '${wallet.balance}',
                        semanticLabel: l10n.bananaBalance(wallet.balance),
                        glyph: BananaGlyph(size: 20, popKey: _pops),
                        onTap: goToPacks,
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _hero(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final id = _focus;
    final owned = wallet.ownsItem(id);
    final price = wallet.priceOf(id);
    final child = wallet.childAccount;
    final free = !child && isFree(id);
    final short = !child && !free && wallet.balance < price;
    return ShopHero(
      fighter: _fighter,
      stage: _stage,
      look: _look,
      cheer: _cheer,
      burst: _burst,
      title: unlockItemName(l10n, id),
      subtitle: owned
          ? null
          : free
          ? l10n.bananasSheetFirstPickNote
          : short
          ? l10n.bananasSheetShort(price - wallet.balance)
          : l10n.bananasSheetForever,
      button: ShopHeroButton(
        label: owned
            ? l10n.bananasShopOwned
            : child
            ? l10n.bananasAskButton
            : free
            ? l10n.bananasSheetFirstPick
            : short
            ? l10n.bananasSheetGetBananas
            : l10n.bananasUnlockFor(price),
        owned: owned,
        busy: unlocking == id,
        onTap: owned || unlocking != null
            ? null
            : child
            ? () => unawaited(showUnlockSheet(context, id))
            : short
            ? goToPacks
            : () => unawaited(unlockItem(id)),
      ),
    );
  }

  List<Widget> _sections(BuildContext context, bool wide) {
    final l10n = AppLocalizations.of(context);
    Widget shelf(
      String title,
      CatalogKind kind,
      double width,
      Widget Function(String id) art,
    ) {
      final ids = fistItems(kind);
      return Padding(
        padding: const EdgeInsets.only(top: 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ShopSectionTitle(
              title,
              trailing: l10n.bananasShopOwnedCount(
                ids.where(wallet.ownsItem).length,
                ids.length,
              ),
            ),
            ShopShelf(
              wrap: wide,
              children: [
                for (final id in ids)
                  ShopItemCard(
                    key: ValueKey('shop_$id'),
                    width: width,
                    name: unlockItemName(l10n, id),
                    selected: id == _focus,
                    art: art(id),
                    onPreview: () => _preview(id),
                    pill: pricePill(id),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    return [
      shelf(
        l10n.bananasTabFighters,
        CatalogKind.fighter,
        112,
        (id) => ShopFighterArt(id: shopFighterId(id), look: _look),
      ),
      shelf(
        l10n.bananasTabStages,
        CatalogKind.stage,
        176,
        (id) => ShopStageArt(id: shopStageId(id), look: _look),
      ),
      shelf(
        l10n.bananasTabLooks,
        CatalogKind.look,
        160,
        (id) => ShopLookArt(look: shopLook(id), fighter: _fighter),
      ),
      shelf(
        l10n.bananasTabBundles,
        CatalogKind.bundle,
        176,
        (id) => ShopBundleArt(id: id),
      ),
    ];
  }
}

/// What Jungle Fist sells, by kind; the chat games' bundle is not its.
List<String> fistItems(CatalogKind kind) => [
  for (final i in kCatalog)
    if (i.kind == kind && i.id != 'bundle.gamenight') i.id,
];
