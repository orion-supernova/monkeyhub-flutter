import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../chat_games/game_start_sheet.dart' show ChatGameArt;
import '../fight/core/characters/roster.dart' show roster;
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
  const ShopShelf({
    super.key,
    required this.children,
    required this.wrap,
    this.gutter = _gutter,
  });

  final List<Widget> children;
  final bool wrap;
  final double gutter;

  @override
  Widget build(BuildContext context) {
    if (wrap) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter),
        child: Wrap(spacing: 12, runSpacing: 16, children: children),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      clipBehavior: Clip.none,
      padding: EdgeInsets.symmetric(horizontal: gutter),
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
    this.selected = false,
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

/// One pack on sale.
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

  String _name(AppLocalizations l10n) => switch (pack.id) {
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
    return SpringPress(
      onTap: onTap,
      focusRadius: 18,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: theme.surfaceSunken,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: theme.ink.withValues(alpha: .08)),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, doubled ? 26 : 14, 12, 12),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    PackIcon(id: pack.id),
                    const SizedBox(height: 6),
                    Text(
                      _name(l10n),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyEmph.copyWith(color: theme.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '\u{1F34C} ${MaterialLocalizations.of(context).formatDecimal(doubled ? pack.bananas * 2 : pack.bananas)}',
                      textAlign: TextAlign.center,
                      style: theme.caption.copyWith(color: theme.inkSoft),
                    ),
                    const SizedBox(height: 6),
                    busy
                        ? const CupertinoActivityIndicator()
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              pack.priceString,
                              style: theme.bodyEmph.copyWith(
                                color: theme.accent,
                              ),
                            ),
                          ),
                  ],
                ),
              ),
            ),
          ),
          if (doubled)
            Positioned(
              top: -6,
              right: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: theme.accent,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  l10n.bananasShopRibbon,
                  style: theme.caption.copyWith(
                    color: theme.accentInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A pack's picture. The Basket is a composite: three bananas fanned in a
/// basket, peeking above the rim.
class PackIcon extends StatelessWidget {
  const PackIcon({super.key, required this.id, this.size = 40});

  final String id;
  final double size;

  @override
  Widget build(BuildContext context) {
    TextStyle style(double f) =>
        TextStyle(fontSize: size * f, height: 1);
    Widget glyph(String g, [double f = 1]) => Text(
      g,
      textScaler: TextScaler.noScaling,
      style: style(f),
    );
    if (id == 'basket') {
      return SizedBox(
        width: size * 1.3,
        height: size,
        child: Stack(
          alignment: Alignment.bottomCenter,
          clipBehavior: Clip.none,
          children: [
            // Bananas first, so the basket's rim hides their lower halves.
            Positioned(
              left: size * 0.10,
              top: size * 0.02,
              child: Transform.rotate(angle: -0.5, child: glyph('\u{1F34C}', 0.62)),
            ),
            Positioned(
              right: size * 0.10,
              top: size * 0.02,
              child: Transform.rotate(angle: 0.5, child: glyph('\u{1F34C}', 0.62)),
            ),
            Positioned(
              top: -size * 0.04,
              child: glyph('\u{1F34C}', 0.7),
            ),
            Positioned(bottom: -size * 0.04, child: glyph('\u{1F9FA}', 0.86)),
          ],
        ),
      );
    }
    final g = switch (id) {
      'handful' => '\u{1F34C}',
      'crate' => '\u{1F4E6}',
      'tree' => '\u{1F334}',
      _ => '\u{1F98D}',
    };
    return SizedBox(
      width: size * 1.3,
      height: size,
      child: Center(child: glyph(g, 0.9)),
    );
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
