import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../fight/view/art/art_common.dart' show FightLook;
import '../fight/view/fight_character_grid.dart' show fightFamilyOf, fightFamilyTones;
import '../fight/view/fight_stage_picker.dart';
import '../fight/view/fighter_portrait.dart';
import '../theme/motion.dart';
import '../theme/theme_scope.dart';
import '../widgets/spring_press.dart';
import 'unlock_sheet.dart' show BananaBurst;

/// The gold every price in the shop is written on, and its ink.
const kBananaGold = Color(0xffffcf3f);
const kBananaInk = Color(0xff2b1c00);

/// The shop's scene: the tried-on fighter alive on the tried-on stage, in the
/// tried-on look, with what it costs underneath.
///
/// Cost: the stage is one still image and the fighter the only thing that
/// ticks, inside its own repaint boundary.
class ShopHero extends StatelessWidget {
  const ShopHero({
    super.key,
    required this.fighter,
    required this.stage,
    required this.look,
    required this.cheer,
    required this.burst,
    required this.title,
    required this.subtitle,
    required this.button,
  });

  final int fighter;
  final int stage;
  final FightLook look;
  final bool cheer;
  final Animation<double> burst;
  final String title;
  final String? subtitle;
  final Widget button;

  /// The floor's height in the scene, as a fraction. [FighterPortrait] plants
  /// its feet at .86 of its own box.
  static const double _floor = .64;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final motion = MotionScope.of(context);
    final (_, _, glow) = fightFamilyTones(fightFamilyOf(fighter));
    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight;
        final top = MediaQuery.paddingOf(context).top + 34;
        final portraitH = (h * _floor - top) / .86;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: motion.d(const Duration(milliseconds: 320)),
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [...previous, ?current],
                ),
                child: _StageStill(
                  key: ValueKey((stage, look)),
                  stage: stage,
                  look: look,
                  floor: _floor,
                ),
              ),
            ),
            // The scene sinks into the page, and stays dark enough behind the
            // status bar and the glass.
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      const Color(0x59000000),
                      const Color(0x00000000),
                      theme.background.withValues(alpha: 0),
                      theme.background.withValues(alpha: .92),
                      theme.background,
                    ],
                    stops: const [0, .22, .52, .76, 1],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: top,
              height: portraitH,
              child: Center(
                child: SizedBox(
                  width: 280,
                  child: AnimatedSwitcher(
                    duration: motion.d(const Duration(milliseconds: 360)),
                    switchInCurve: Curves.easeOutBack,
                    switchOutCurve: Curves.easeIn,
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a.drive(CurveTween(curve: const Interval(0, .5))),
                      child: SlideTransition(
                        position: a.drive(
                          Tween(begin: const Offset(0, -.12), end: Offset.zero),
                        ),
                        child: child,
                      ),
                    ),
                    child: FighterPortrait(
                      key: ValueKey((fighter, look)),
                      charId: fighter,
                      look: look,
                      glow: glow,
                      ready: cheer,
                      animate: !motion.calm,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: top,
              height: portraitH,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: burst,
                  builder: (context, _) => burst.isAnimating
                      ? BananaBurst(t: burst.value)
                      : const SizedBox.shrink(),
                ),
              ),
            ),
            Positioned(
              left: 20,
              right: 20,
              bottom: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.displayLarge.copyWith(
                      color: theme.ink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      textAlign: TextAlign.center,
                      style: theme.body.copyWith(color: theme.inkSoft),
                    ),
                  ],
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: button,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// One stage, drawn once at the size it is shown and owned by this state, so
/// an outgoing stage stays valid through its crossfade.
class _StageStill extends StatefulWidget {
  const _StageStill({
    super.key,
    required this.stage,
    required this.look,
    required this.floor,
  });

  final int stage;
  final FightLook look;
  final double floor;

  @override
  State<_StageStill> createState() => _StageStillState();
}

class _StageStillState extends State<_StageStill> {
  ui.Image? _img;
  Size _at = Size.zero;

  @override
  void dispose() {
    _img?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.look == FightLook.pixel) {
      // The small still has its floor at .85: sized so that lands on ours.
      return FractionallySizedBox(
        alignment: Alignment.topCenter,
        heightFactor: widget.floor / .85,
        child: SizedBox.expand(
          child: FightStageThumb(id: widget.stage, look: widget.look),
        ),
      );
    }
    // 2x is past what these soft, half-faded backdrops can show.
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0);
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest * dpr;
        if (_img == null || _at != size) {
          final old = _img;
          _at = size;
          _img = FightStageThumbs.large(
            widget.stage,
            widget.look,
            size,
            floor: widget.floor,
          );
          if (old != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
          }
        }
        return RawImage(image: _img, fit: BoxFit.cover);
      },
    );
  }
}

/// The scene's one button, on banana gold.
class ShopHeroButton extends StatelessWidget {
  const ShopHeroButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.owned,
    required this.busy,
  });

  final String label;
  final VoidCallback? onTap;
  final bool owned;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final ink = owned ? theme.inkSoft : kBananaInk;
    return SpringPress(
      onTap: onTap,
      semanticLabel: label,
      focusRadius: 26,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: owned ? theme.ink.withValues(alpha: .08) : null,
          gradient: owned
              ? null
              : const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xffffdf6b), kBananaGold],
                ),
          borderRadius: BorderRadius.circular(26),
        ),
        child: busy
            ? const CupertinoActivityIndicator(color: kBananaInk)
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (owned) ...[
                    Icon(CupertinoIcons.checkmark_alt, size: 18, color: ink),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: theme.bodyEmph.copyWith(
                        color: ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
