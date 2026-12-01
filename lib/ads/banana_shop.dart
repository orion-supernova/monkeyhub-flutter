import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../fight/core/characters/roster.dart' show roster;
import '../fight/view/art/art_common.dart' show FightLook;
import '../games/catalog.dart';
import '../l10n/generated/app_localizations.dart';
import '../services/link_opener.dart';
import '../theme/motion.dart';
import '../theme/theme_scope.dart';
import '../update/update_destination.dart' show kDownloadPageUrl;
import '../widgets/action_buttons.dart' show SheetActionButton;
import '../widgets/app_toast.dart';
import '../widgets/glass_buttons.dart';
import '../widgets/liquid_glass.dart' show GlassTone;
import '../widgets/ios_kit.dart' show GroupedRow, GroupedSection;
import 'banana_glyph.dart';
import 'banana_sheet.dart' show showBananaWallet;
import 'banana_shop_cards.dart';
import 'banana_shop_hero.dart';
import 'banana_store.dart';
import 'banana_wallet.dart';
import 'unlock_sheet.dart';

/// The Banana Shop, a full page. The top is a live Jungle Fist scene: tapping
/// a fighter, stage or look card tries it on there. Every card carries its
/// price and is bought in place: the first tap on a price turns it into
/// "Unlock", the second spends. Packs sit under the fighters, with the free
/// ways to earn.
///
/// A page, not a sheet, so the sheets it opens (the wallet, a game's or
/// bundle's unlock sheet) never stack on one.
///
/// Design: docs/design/bananas-and-unlocks.html, Screens.
Future<void> showBananaShop(BuildContext context) {
  final wallet = BananaWallet.instance;
  final userId = wallet.userId;
  if (userId != null) unawaited(wallet.refresh(userId));
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const BananaShopPage()),
  );
}

class BananaShopPage extends StatefulWidget {
  const BananaShopPage({super.key});

  @override
  State<BananaShopPage> createState() => _BananaShopPageState();
}

class _BananaShopPageState extends State<BananaShopPage>
    with SingleTickerProviderStateMixin {
  final _wallet = BananaWallet.instance;
  final _store = BananaStore.instance;
  final _scroll = ScrollController();
  final _packsKey = GlobalKey();
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  List<BananaPack>? _packs;
  String? _buyingPack;

  /// The item being unlocked, and the price pill waiting for its second tap.
  String? _unlocking;
  String? _armed;
  Timer? _disarm;

  // What the scene shows.
  late int _fighter;
  int _stage = 1;
  FightLook _look = FightLook.cartoon;

  /// The item the scene's button is about: the last thing tried on.
  late String _focus;

  /// Bumped by an unlock: the fighter throws a punch.
  bool _cheer = false;
  late int _shownBalance = _wallet.balance;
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
    _wallet.addListener(_changed);
    if (_store.available) unawaited(_loadPacks());
    final fighters = [
      for (final i in kCatalog)
        if (i.kind == CatalogKind.fighter) i.id,
    ];
    _focus = fighters.firstWhere(
      (id) => !_wallet.ownsItem(id),
      orElse: () => fighters.first,
    );
    _fighter = shopFighterId(_focus);
  }

  @override
  void dispose() {
    _wallet.removeListener(_changed);
    _disarm?.cancel();
    _burst.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {
      if (_wallet.balance > _shownBalance) _pops++;
      _shownBalance = _wallet.balance;
    });
  }

  Future<void> _loadPacks() async {
    final packs = await _store.packs();
    if (mounted) setState(() => _packs = packs);
  }

  // ── Buying ────────────────────────────────────────────────────────────────

  Future<void> _buyPack(BananaPack pack) async {
    final userId = _wallet.userId;
    if (userId == null || _buyingPack != null) return;
    final l10n = AppLocalizations.of(context);
    final toast = AppToast.of(context);
    setState(() => _buyingPack = pack.id);
    try {
      final gained = await _store.buy(userId, pack);
      if (!mounted) return;
      if (gained > 0) {
        HapticFeedback.heavyImpact();
        toast.show(l10n.bananaGot(gained));
      } else if (!_store.lastCancelled) {
        toast.show(l10n.bananasShopLate);
      }
    } catch (_) {
      toast.show(l10n.bananasShopFailed);
    }
    if (mounted) setState(() => _buyingPack = null);
  }

  bool _free(String id) => _wallet.firstPickReady && firstPickEligible(id);

  /// A price pill: the first tap arms it, the second buys. Nothing arms that
  /// cannot be bought: a child asks, and a short wallet goes to the packs.
  void _tapPrice(String id) {
    if (_unlocking != null) return;
    if (_armed == id) {
      unawaited(_unlock(id));
      return;
    }
    if (_wallet.childAccount) {
      unawaited(showUnlockSheet(context, id));
      return;
    }
    if (_wallet.loaded && !_free(id) && _wallet.balance < _wallet.priceOf(id)) {
      _short(id);
      return;
    }
    HapticFeedback.selectionClick();
    _preview(id, scroll: false);
    setState(() => _armed = id);
    _disarm?.cancel();
    _disarm = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _armed = null);
    });
  }

  void _short(String id) {
    final l10n = AppLocalizations.of(context);
    AppToast.of(context).show(
      l10n.bananasSheetShort(_wallet.priceOf(id) - _wallet.balance),
    );
    _toPacks();
  }

  void _toPacks() {
    final target = _packsKey.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: 0.22,
      duration: MotionScope.of(context).d(const Duration(milliseconds: 420)),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _unlock(String id) async {
    final userId = _wallet.userId;
    if (userId == null || _unlocking != null) return;
    final l10n = AppLocalizations.of(context);
    final toast = AppToast.of(context);
    final calm = MotionScope.of(context).calm;
    _disarm?.cancel();
    setState(() {
      _armed = null;
      _unlocking = id;
    });
    try {
      if (!_wallet.loaded) await _wallet.refresh(userId);
      await _wallet.unlock(userId, id, firstPick: _free(id));
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      toast.show(l10n.bananasSheetUnlocked(unlockItemName(l10n, id)));
      setState(() => _cheer = true);
      if (!calm) unawaited(_burst.forward(from: 0));
      Timer(const Duration(milliseconds: 1400), () {
        if (mounted) setState(() => _cheer = false);
      });
    } catch (e) {
      if (!mounted) return;
      switch (unlockErrorCode(e)) {
        case 'OWNED':
          unawaited(_wallet.refresh(userId));
        case 'NO_BANANAS':
          await _wallet.refresh(userId);
          if (mounted) _short(id);
        default:
          toast.show(l10n.bananasSheetFailed);
      }
    }
    if (mounted) setState(() => _unlocking = null);
  }

  // ── Trying on ─────────────────────────────────────────────────────────────

  /// A card's picture: the scene puts it on. Games and bundles have nothing
  /// to put on, so they open their sheet.
  void _preview(String id, {bool scroll = true}) {
    final kind = catalogItem(id)?.kind;
    if (kind == CatalogKind.game || kind == CatalogKind.bundle) {
      if (scroll) unawaited(showUnlockSheet(context, id));
      return;
    }
    setState(() {
      _focus = id;
      _armed = null;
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

  static const double _gutter = 20;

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
                        label: '${_wallet.balance}',
                        semanticLabel: l10n.bananaBalance(_wallet.balance),
                        glyph: BananaGlyph(size: 20, popKey: _pops),
                        onTap: _toPacks,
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
    final owned = _wallet.ownsItem(id);
    final price = _wallet.priceOf(id);
    final child = _wallet.childAccount;
    final free = !child && _free(id);
    final short = !child && !free && _wallet.balance < price;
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
          ? l10n.bananasSheetShort(price - _wallet.balance)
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
        busy: _unlocking == id,
        onTap: owned || _unlocking != null
            ? null
            : child
            ? () => unawaited(showUnlockSheet(context, id))
            : short
            ? _toPacks
            : () => unawaited(_unlock(id)),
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
      final ids = [
        for (final i in kCatalog)
          if (i.kind == kind) i.id,
      ];
      return Padding(
        padding: const EdgeInsets.only(top: 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ShopSectionTitle(
              title,
              trailing: l10n.bananasShopOwnedCount(
                ids.where(_wallet.ownsItem).length,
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
                    pill: PricePill(
                      state: _wallet.ownsItem(id)
                          ? PriceState.owned
                          : _unlocking == id
                          ? PriceState.busy
                          : _armed == id
                          ? PriceState.armed
                          : !_wallet.childAccount && _free(id)
                          ? PriceState.free
                          : PriceState.price,
                      price: _wallet.priceOf(id),
                      onTap: () => _tapPrice(id),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    return [
      shelf(
        l10n.bananasGroupFighters,
        CatalogKind.fighter,
        112,
        (id) => ShopFighterArt(id: shopFighterId(id), look: _look),
      ),
      Padding(
        key: _packsKey,
        padding: const EdgeInsets.only(top: 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ShopSectionTitle(
              l10n.bananasShopPacks,
              trailing: _packs?.isNotEmpty == true && _wallet.firstPackBonus
                  ? l10n.bananasShopFirstDouble
                  : null,
              accent: true,
            ),
            ..._packSection(context, wide),
            const SizedBox(height: 14),
            GroupedSection(
              margin: const EdgeInsets.symmetric(horizontal: _gutter),
              children: [
                GroupedRow(
                  title: l10n.bananasShopEarn,
                  subtitle: l10n.bananasShopEarnRow,
                  onTap: () {
                    final id = _wallet.userId;
                    if (id != null) {
                      showBananaWallet(context, userId: id, inShop: true);
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
      shelf(
        l10n.bananasGroupStages,
        CatalogKind.stage,
        176,
        (id) => ShopStageArt(id: shopStageId(id), look: _look),
      ),
      shelf(
        l10n.bananasGroupLooks,
        CatalogKind.look,
        160,
        (id) => ShopLookArt(look: shopLook(id), fighter: _fighter),
      ),
      shelf(
        l10n.bananasGroupGames,
        CatalogKind.game,
        132,
        (id) => ShopGameArt(game: id.substring('game.'.length)),
      ),
      shelf(
        l10n.bananasGroupBundles,
        CatalogKind.bundle,
        176,
        (id) => ShopBundleArt(id: id),
      ),
    ];
  }

  List<Widget> _packSection(BuildContext context, bool wide) {
    final theme = ThemeScope.of(context);
    final l10n = AppLocalizations.of(context);
    Widget note(String text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: _gutter),
      child: Text(text, style: theme.body.copyWith(color: theme.inkSoft)),
    );
    if (_wallet.childAccount) return [note(l10n.bananasShopChild)];
    if (!_store.available) {
      return [
        note(l10n.bananasShopAppOnly),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _gutter),
          child: SheetActionButton(
            label: l10n.appOnlyGetApp,
            tonal: true,
            onTap: () => LinkOpener.openExternal(kDownloadPageUrl),
          ),
        ),
      ];
    }
    final packs = _packs;
    if (packs == null) {
      return const [
        SizedBox(height: 180, child: Center(child: CupertinoActivityIndicator())),
      ];
    }
    if (packs.isEmpty) return [note(l10n.bananasShopNoPacks)];
    return [
      ShopShelf(
        wrap: wide,
        children: [
          for (final p in packs)
            PackCard(
              key: ValueKey('pack_${p.id}'),
              pack: p,
              doubled: _wallet.firstPackBonus,
              busy: _buyingPack == p.id,
              onTap: _buyingPack == null ? () => _buyPack(p) : null,
            ),
        ],
      ),
    ];
  }
}

// ── Catalog ids to what the fight art draws ─────────────────────────────────

int shopFighterId(String itemId) {
  final i = kFighterKeys.indexOf(itemId.substring('fighter.'.length));
  return i < 0 || i >= roster.length ? 0 : i;
}

int shopStageId(String itemId) {
  final i = kStageKeys.indexOf(itemId.substring('stage.'.length));
  return i < 0 ? 0 : i;
}

FightLook shopLook(String itemId) =>
    itemId == 'look.pixel' ? FightLook.pixel : FightLook.painted;
