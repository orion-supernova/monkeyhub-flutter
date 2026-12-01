import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../chat_games/game_start_sheet.dart' show ChatGameArt;
import '../fight/view/art/art_common.dart' show FightLook;
import '../fight/view/art/stages/stages.dart' show kFightStages;
import '../fight/view/fight_character_grid.dart' show fightFamilyOf, fightFamilyTones;
import '../fight/view/fight_stage_picker.dart' show FightStageThumb;
import '../fight/view/fighter_portrait.dart';
import '../games/catalog.dart';
import '../l10n/generated/app_localizations.dart';
import '../theme/motion.dart';
import '../theme/theme_preference.dart';
import '../theme/theme_scope.dart';
import '../widgets/spring_press.dart';
import 'banana_shop.dart' show shopFighterId, shopLook, shopStageId;
import 'banana_shop_hero.dart' show kBananaGold, kBananaInk;
import 'banana_store.dart';

const double _gutter = 20;

class ShopSectionTitle extends StatelessWidget {
  const ShopSectionTitle(this.text, {super.key, this.trailing, this.accent = false});

  final String text;
  final String? trailing;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(_gutter, 0, _gutter, 12),
      // The note drops under the title when the two do not fit on one line
      // (long languages, large text).
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 2,
        children: [
          Semantics(
            header: true,
            child: Text(
              text,
              style: theme.bodyEmph.copyWith(
                color: theme.ink,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: theme.caption.copyWith(
                color: accent ? theme.accent : theme.inkMuted,
              ),
            ),
        ],
      ),
    );
  }
}

/// A row of cards: sideways on a phone, wrapped where a mouse has no easy way
/// to scroll sideways.
class ShopShelf extends StatelessWidget {
  const ShopShelf({super.key, required this.children, required this.wrap});

  final List<Widget> children;
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    if (wrap) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: _gutter),
        child: Wrap(spacing: 12, runSpacing: 16, children: children),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      clipBehavior: Clip.none,
      padding: const EdgeInsets.symmetric(horizontal: _gutter),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) const SizedBox(width: 12),
            c,
          ],
        ],
      ),
    );
  }
}

/// One thing bananas unlock: its picture, which tries it on, and its price,
/// which buys it. Two targets side by side, never one inside the other.
class ShopItemCard extends StatelessWidget {
  const ShopItemCard({
    super.key,
    required this.width,
    required this.name,
    required this.art,
    required this.selected,
    required this.onPreview,
    required this.pill,
  });

  final double width;
  final String name;
  final Widget art;
  final bool selected;
  final VoidCallback onPreview;
  final Widget pill;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            selected: selected,
            child: SpringPress(
              onTap: onPreview,
              haptic: false,
              scale: .95,
              semanticLabel: name,
              focusRadius: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AnimatedContainer(
                    duration: MotionScope.of(context).d(theme.motionFast),
                    height: 132,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: theme.surfaceSunken,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: selected ? kBananaGold : theme.ink.withValues(alpha: .08),
                        width: selected ? 2.5 : 1,
                      ),
                    ),
                    child: RepaintBoundary(child: art),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.bodyEmph.copyWith(color: theme.ink, fontSize: 15),
                  ),
                ],
              ),
            ),
          ),
          pill,
        ],
      ),
    );
  }
}

enum PriceState { price, free, armed, busy, owned }

/// The buy button on a card. Its 44pt target is taller than the pill.
class PricePill extends StatelessWidget {
  const PricePill({
    super.key,
    required this.state,
    required this.price,
    required this.onTap,
  });

  final PriceState state;
  final int price;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final l10n = AppLocalizations.of(context);
    final armed = state == PriceState.armed || state == PriceState.busy;
    final owned = state == PriceState.owned;
    final label = switch (state) {
      PriceState.owned => l10n.bananasShopOwned,
      PriceState.free => l10n.bananasShopFree,
      PriceState.armed || PriceState.busy => l10n.bananasShopUnlock,
      PriceState.price => '\u{1F34C} $price',
    };
    final ink = owned
        ? theme.inkMuted
        : armed
        ? kBananaInk
        : theme.ink;
    final pill = AnimatedContainer(
      duration: MotionScope.of(context).d(const Duration(milliseconds: 180)),
      curve: Curves.easeOutCubic,
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: owned
            ? Colors.transparent
            : armed
            ? kBananaGold
            : kBananaGold.withValues(alpha: theme.isLight ? .38 : .2),
        borderRadius: BorderRadius.circular(17),
      ),
      child: state == PriceState.busy
          ? const CupertinoActivityIndicator(radius: 8, color: kBananaInk)
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (owned) ...[
                    Icon(CupertinoIcons.checkmark_alt, size: 15, color: ink),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    label,
                    style: theme.bodyEmph.copyWith(
                      color: ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
    );
    return SizedBox(
      height: 46,
      child: owned
          ? Center(child: pill)
          : SpringPress(
              onTap: onTap,
              haptic: false,
              focusRadius: 17,
              child: Center(child: pill),
            ),
    );
  }
}

// ── Pictures, all drawn by the games themselves ─────────────────────────────

/// Catalog item [id]'s picture, whatever kind it is.
class ShopItemArt extends StatelessWidget {
  const ShopItemArt({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => switch (catalogItem(id)?.kind) {
    CatalogKind.fighter => ShopFighterArt(
      id: shopFighterId(id),
      look: FightLook.cartoon,
    ),
    CatalogKind.stage => ShopStageArt(
      id: shopStageId(id),
      look: FightLook.cartoon,
    ),
    CatalogKind.look => ShopLookArt(look: shopLook(id), fighter: 1),
    CatalogKind.game => ShopGameArt(game: id.substring('game.'.length)),
    CatalogKind.bundle => ShopBundleArt(id: id),
    null => const SizedBox.expand(),
  };
}

class ShopFighterArt extends StatelessWidget {
  const ShopFighterArt({super.key, required this.id, required this.look});
  final int id;
  final FightLook look;

  @override
  Widget build(BuildContext context) {
    final (top, bottom, glow) = fightFamilyTones(fightFamilyOf(id));
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [top, bottom],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: FighterPortrait(charId: id, look: look, glow: glow, animate: false),
    );
  }
}

class ShopStageArt extends StatelessWidget {
  const ShopStageArt({super.key, required this.id, required this.look});
  final int id;
  final FightLook look;

  @override
  Widget build(BuildContext context) {
    final def = kFightStages[id];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [def.top, def.bottom],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: SizedBox.expand(
        child: FightStageThumb(key: ValueKey((id, look)), id: id, look: look),
      ),
    );
  }
}

/// A look, on the fighter being tried on and a stage that shows it off.
class ShopLookArt extends StatelessWidget {
  const ShopLookArt({super.key, required this.look, required this.fighter});
  final FightLook look;
  final int fighter;

  @override
  Widget build(BuildContext context) {
    final (_, _, glow) = fightFamilyTones(fightFamilyOf(fighter));
    return Stack(
      fit: StackFit.expand,
      children: [
        ShopStageArt(id: 5, look: look),
        FighterPortrait(charId: fighter, look: look, glow: glow, animate: false),
      ],
    );
  }
}

class ShopGameArt extends StatelessWidget {
  const ShopGameArt({super.key, required this.game});
  final String game;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Center(
      child: AspectRatio(aspectRatio: 1, child: ChatGameArt(game: game)),
    ),
  );
}

/// What is in the bundle: up to three of its members, side by side.
class ShopBundleArt extends StatelessWidget {
  const ShopBundleArt({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final members = catalogItem(id)?.members ?? const <String>[];
    final picks = id == 'bundle.fist'
        ? [members.first, 'stage.neon', 'look.pixel']
        : members.take(3).toList();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final m in picks)
          Expanded(
            child: ClipRect(
              child: catalogItem(m)?.kind == CatalogKind.game
                  ? FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox.square(
                        dimension: 120,
                        child: ShopItemArt(id: m),
                      ),
                    )
                  : ShopItemArt(id: m),
            ),
          ),
      ],
    );
  }
}

// ── Packs ───────────────────────────────────────────────────────────────────

/// One pack on sale: a pile that grows with what is in it, the count, and the
/// store's price.
class PackCard extends StatelessWidget {
  const PackCard({
    super.key,
    required this.pack,
    required this.doubled,
    required this.busy,
    required this.onTap,
  });

  final BananaPack pack;
  final bool doubled;
  final bool busy;
  final VoidCallback? onTap;

  static String name(AppLocalizations l10n, String id) => switch (id) {
    'handful' => l10n.bananasPackHandful,
    'basket' => l10n.bananasPackBasket,
    'crate' => l10n.bananasPackCrate,
    'tree' => l10n.bananasPackTree,
    _ => l10n.bananasPackJungle,
  };

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final l10n = AppLocalizations.of(context);
    final count = MaterialLocalizations.of(
      context,
    ).formatDecimal(doubled ? pack.bananas * 2 : pack.bananas);
    final light = theme.isLight;
    return SpringPress(
      onTap: onTap,
      focusRadius: 24,
      child: Container(
        width: 140,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: light
                ? const [Color(0xfffff3c4), Color(0xffffe08a)]
                : const [Color(0xff4a3a10), Color(0xff261d0a)],
          ),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 84,
              child: Center(child: PackIcon(id: pack.id, size: 74)),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '\u{1F34C} $count',
                style: theme.bodyEmph.copyWith(
                  color: light ? kBananaInk : Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(
              name(l10n, pack.id),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.caption.copyWith(
                color: light ? const Color(0xff6b5212) : const Color(0xffe6cf8c),
              ),
            ),
            if (doubled) ...[
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  l10n.bananasShopRibbon,
                  style: theme.caption.copyWith(
                    color: light ? const Color(0xff8a4b00) : kBananaGold,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Container(
              height: 36,
              width: double.infinity,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: kBananaGold,
                borderRadius: BorderRadius.circular(18),
              ),
              child: busy
                  ? const CupertinoActivityIndicator(radius: 8, color: kBananaInk)
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        pack.priceString,
                        style: theme.bodyEmph.copyWith(
                          color: kBananaInk,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A pack's picture: a heap of bananas, bigger for a bigger pack.
class PackIcon extends StatelessWidget {
  const PackIcon({super.key, required this.id, this.size = 40});

  final String id;
  final double size;

  /// Bananas per row, bottom row first.
  static List<int> _rows(String id) => switch (id) {
    'handful' => const [1],
    'basket' => const [2, 1],
    'crate' => const [3, 2, 1],
    'tree' => const [4, 3, 2, 1],
    _ => const [6, 5, 4, 2, 1],
  };

  @override
  Widget build(BuildContext context) {
    final rows = _rows(id);
    final g = size * (id == 'handful' ? .78 : id == 'basket' ? .56 : id == 'crate' ? .46 : id == 'tree' ? .4 : .36);
    final width = size * 1.45;
    final stepX = g * .56, stepY = g * .44;
    final heap = g + stepY * (rows.length - 1);
    final children = <Widget>[];
    for (var r = rows.length - 1; r >= 0; r--) {
      for (var i = 0; i < rows[r]; i++) {
        final off = i - (rows[r] - 1) / 2;
        children.add(
          Positioned(
            left: width / 2 + off * stepX - g / 2,
            top: size - (size - heap) / 2 - g - r * stepY,
            child: Transform.rotate(
              angle: off * .16 + (r.isEven ? .05 : -.1),
              child: Text(
                '\u{1F34C}',
                textScaler: TextScaler.noScaling,
                style: TextStyle(fontSize: g, height: 1),
              ),
            ),
          ),
        );
      }
    }
    return RepaintBoundary(
      child: SizedBox(
        width: width,
        height: size,
        child: Stack(clipBehavior: Clip.none, children: children),
      ),
    );
  }
}
