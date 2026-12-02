import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../fight/view/art/art_common.dart' show FightLook;
import '../games/catalog.dart';
import '../l10n/generated/app_localizations.dart';
import '../services/link_opener.dart';
import '../theme/motion.dart';
import '../theme/theme_preference.dart';
import '../theme/theme_scope.dart';
import '../ui/foundation/caps.dart';
import '../update/update_destination.dart' show kDownloadPageUrl;
import '../widgets/action_buttons.dart' show SheetActionButton;
import '../widgets/app_toast.dart';
import '../widgets/ios_kit.dart'
    show GroupedRow, GroupedSection, IosPage, PageSectionHeader;
import '../widgets/segmented_control.dart';
import '../widgets/spring_press.dart';
import 'banana_glyph.dart';
import 'banana_sheet.dart' show showBananaWallet;
import 'banana_shop_cards.dart';
import 'banana_shop_hero.dart' show kBananaGold, kBananaInk;
import 'banana_store.dart';
import 'banana_wallet.dart';
import 'fist_shop_page.dart';
import 'shop_buying.dart';
import 'unlock_sheet.dart';

/// The Banana Shop, a full page: the balance and the packs first, the free
/// ways to earn under them, then what bananas buy, one panel per collection
/// (Jungle Fist with its own tabs, chat games). A new thing to sell is a new
/// panel; the packs stay on top.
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

class _BananaShopPageState extends State<BananaShopPage> with ShopBuying {
  final _store = BananaStore.instance;
  final _scroll = ScrollController();
  List<BananaPack>? _packs;
  String? _buyingPack;
  late int _shownBalance = wallet.balance;
  int _pops = 0;

  @override
  void initState() {
    super.initState();
    if (_store.available) unawaited(_loadPacks());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void onWallet() {
    if (wallet.balance > _shownBalance) _pops++;
    _shownBalance = wallet.balance;
    super.onWallet();
  }

  Future<void> _loadPacks() async {
    final packs = await _store.packs();
    if (mounted) setState(() => _packs = packs);
  }

  /// The packs are the top of the page.
  @override
  void goToPacks() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      0,
      duration: MotionScope.of(context).d(const Duration(milliseconds: 420)),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _buyPack(BananaPack pack) async {
    final userId = wallet.userId;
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

  Future<void> _openFist([String? item]) async {
    if (await openFistShop(context, item: item) && mounted) goToPacks();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final side = ((box.maxWidth - 720) / 2).clamp(16.0, double.infinity);
        return IosPage(
          title: l10n.bananasShopTitle,
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(side, 0, side, 40),
          children: [
            _BalanceCard(balance: wallet.balance, pops: _pops),
            const SizedBox(height: 24),
            PageSectionHeader(l10n.bananasShopPacks),
            ..._packSection(context),
            const SizedBox(height: 14),
            GroupedSection(
              margin: EdgeInsets.zero,
              children: [
                GroupedRow(
                  title: l10n.bananasShopEarn,
                  subtitle: l10n.bananasShopEarnRow,
                  icon: CupertinoIcons.gift_fill,
                  onTap: () {
                    final id = wallet.userId;
                    if (id != null) {
                      showBananaWallet(context, userId: id, inShop: true);
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 34),
            PageSectionHeader(l10n.bananasShopSpend),
            if (wallet.firstPickReady && !wallet.childAccount) ...[
              GroupedSection(
                margin: EdgeInsets.zero,
                children: [
                  GroupedRow(
                    title: l10n.bananasShopFirstPickTitle,
                    subtitle: l10n.bananasShopFirstPickSub,
                    icon: CupertinoIcons.star_fill,
                    value: l10n.bananasShopFree,
                    onTap: _openFist,
                  ),
                ],
              ),
              const SizedBox(height: 14),
            ],
            _FistPanel(buying: this, onOpen: _openFist),
            const SizedBox(height: 14),
            _GamesPanel(buying: this),
          ],
        );
      },
    );
  }

  List<Widget> _packSection(BuildContext context) {
    final theme = ThemeScope.of(context);
    final l10n = AppLocalizations.of(context);
    Widget note(String text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(text, style: theme.body.copyWith(color: theme.inkSoft)),
    );
    if (wallet.childAccount) return [note(l10n.bananasShopChild)];
    // A phone whose store is not set up yet: never send it to "the phone app".
    if (!_store.available && Caps.nativeMobile) {
      return [note(l10n.bananasShopNoPacks)];
    }
    if (!_store.available) {
      return [
        note(l10n.bananasShopAppOnly),
        const SizedBox(height: 12),
        SheetActionButton(
          label: l10n.appOnlyGetApp,
          tonal: true,
          onTap: () => LinkOpener.openExternal(kDownloadPageUrl),
        ),
      ];
    }
    final packs = _packs;
    if (packs == null) {
      return const [
        SizedBox(height: 200, child: Center(child: CupertinoActivityIndicator())),
      ];
    }
    if (packs.isEmpty) return [note(l10n.bananasShopNoPacks)];
    Widget card(BananaPack p) => PackCard(
      key: ValueKey('pack_${p.id}'),
      pack: p,
      doubled: wallet.firstPackBonus,
      busy: _buyingPack == p.id,
      onTap: _buyingPack == null ? () => _buyPack(p) : null,
    );
    return [
      for (var i = 0; i < packs.length; i += 2) ...[
        if (i > 0) const SizedBox(height: 10),
        // An odd pack out, the biggest, takes the whole row.
        if (i + 1 == packs.length)
          card(packs[i])
        else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: card(packs[i])),
                const SizedBox(width: 10),
                Expanded(child: card(packs[i + 1])),
              ],
            ),
          ),
      ],
      if (wallet.firstPackBonus) ...[
        const SizedBox(height: 10),
        Text(
          l10n.bananasShopFirstDouble,
          textAlign: TextAlign.center,
          style: theme.caption.copyWith(color: theme.accent),
        ),
      ],
    ];
  }
}

/// The wallet, on banana gold: what this page is about, at a glance.
class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.balance, required this.pops});
  final int balance;
  final int pops;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final l10n = AppLocalizations.of(context);
    final count = MaterialLocalizations.of(context).formatDecimal(balance);
    return Semantics(
      label: l10n.bananaBalance(balance),
      excludeSemantics: true,
      child: Container(
        clipBehavior: Clip.antiAlias,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xffffe27a), kBananaGold, Color(0xfff5ac2b)],
          ),
          borderRadius: BorderRadius.circular(28),
        ),
        child: Row(
          children: [
            BananaGlyph(size: 60, popKey: pops),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.bananasSheetYourBananas,
                    style: theme.body.copyWith(
                      color: kBananaInk.withValues(alpha: .75),
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      count,
                      style: theme.displayLarge.copyWith(
                        color: kBananaInk,
                        fontSize: 40,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One collection bananas spend on: its own surface, so each reads as a
/// department of the shop and not as the shop.
class _Panel extends StatelessWidget {
  const _Panel({required this.header, required this.children});
  final Widget header;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: theme.isLight ? theme.surfaceRaised : theme.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: theme.ink.withValues(alpha: .07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, ...children],
      ),
    );
  }
}

class _PanelTitle extends StatelessWidget {
  const _PanelTitle({required this.title, required this.owned, required this.total, this.color});
  final String title;
  final int owned;
  final int total;

  /// Over a picture; null is the theme's ink.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: theme.bodyEmph.copyWith(
            color: color ?? theme.ink,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          AppLocalizations.of(context).bananasShopOwnedCount(owned, total),
          style: theme.caption.copyWith(
            color: color?.withValues(alpha: .85) ?? theme.inkMuted,
          ),
        ),
      ],
    );
  }
}

/// Jungle Fist: a banner into its try-on page, and its four kinds of item
/// behind tabs.
class _FistPanel extends StatefulWidget {
  const _FistPanel({required this.buying, required this.onOpen});
  final ShopBuying buying;
  final void Function([String? item]) onOpen;

  @override
  State<_FistPanel> createState() => _FistPanelState();
}

class _FistPanelState extends State<_FistPanel> {
  CatalogKind _kind = CatalogKind.fighter;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final l10n = AppLocalizations.of(context);
    final wallet = BananaWallet.instance;
    final singles = [
      ...fistItems(CatalogKind.fighter),
      ...fistItems(CatalogKind.stage),
      ...fistItems(CatalogKind.look),
    ];
    final ids = fistItems(_kind);
    return _Panel(
      header: SpringPress(
        onTap: widget.onOpen,
        scale: .98,
        semanticLabel: '${l10n.fightTitle}, ${l10n.bananasShopTryOn}',
        focusRadius: 28,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 132),
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              const Positioned.fill(
                child: RepaintBoundary(
                  child: ShopStageArt(id: 1, look: FightLook.cartoon),
                ),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xb3000000)],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 40, 18, 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: _PanelTitle(
                        title: l10n.fightTitle,
                        owned: singles.where(wallet.ownsItem).length,
                        total: singles.length,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .22),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        l10n.bananasShopTryOn,
                        style: theme.bodyEmph.copyWith(color: Colors.white, fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: IosSegmentedControl<CatalogKind>(
            value: _kind,
            onChanged: (k) => setState(() => _kind = k),
            segments: [
              IosSegment(value: CatalogKind.fighter, label: l10n.bananasTabFighters),
              IosSegment(value: CatalogKind.stage, label: l10n.bananasTabStages),
              IosSegment(value: CatalogKind.look, label: l10n.bananasTabLooks),
              IosSegment(value: CatalogKind.bundle, label: l10n.bananasTabBundles),
            ],
          ),
        ),
        ShopShelf(
          key: ValueKey(_kind),
          wrap: MediaQuery.sizeOf(context).width >= 700,
          gutter: 16,
          children: [
            for (final id in ids)
              ShopItemCard(
                key: ValueKey('shop_$id'),
                width: _kind == CatalogKind.fighter ? 112 : 160,
                name: unlockItemName(l10n, id),
                art: ShopItemArt(id: id),
                onPreview: _kind == CatalogKind.bundle
                    ? () => widget.buying.openSheet(id)
                    : () => widget.onOpen(id),
                pill: widget.buying.pricePill(id),
              ),
          ],
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}

class _GamesPanel extends StatelessWidget {
  const _GamesPanel({required this.buying});
  final ShopBuying buying;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final wallet = BananaWallet.instance;
    final games = [
      for (final i in kCatalog)
        if (i.kind == CatalogKind.game) i.id,
    ];
    return _Panel(
      header: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        child: _PanelTitle(
          title: l10n.bananasGroupGames,
          owned: games.where(wallet.ownsItem).length,
          total: games.length,
        ),
      ),
      children: [
        ShopShelf(
          wrap: MediaQuery.sizeOf(context).width >= 700,
          gutter: 16,
          children: [
            for (final id in [...games, 'bundle.gamenight'])
              ShopItemCard(
                key: ValueKey('shop_$id'),
                width: id.startsWith('bundle') ? 160 : 132,
                name: unlockItemName(l10n, id),
                art: ShopItemArt(id: id),
                onPreview: () => buying.openSheet(id),
                pill: buying.pricePill(id),
              ),
          ],
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}
