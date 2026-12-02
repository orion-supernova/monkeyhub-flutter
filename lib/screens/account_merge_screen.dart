import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../auth/auth_errors.dart';
import '../auth/auth_service.dart';
import '../auth/social_sign_in.dart';
import '../l10n/generated/app_localizations.dart';
import '../backend/chat_api.dart';
import '../models/account_merge.dart';
import '../theme/theme_scope.dart';
import '../widgets/account_kit.dart' show SoftNote;
import '../widgets/app_toast.dart';
import '../widgets/destructive_sheet.dart' show showConfirmSheet;
import '../widgets/floating_floor.dart';
import '../widgets/ios_kit.dart';
import '../widgets/status_pill.dart';
import '../widgets/user_avatar.dart';

/// "This Google sign-in already belongs to @ecgi. Make them one account?"
///
/// Opened from Linked Accounts when the server answers a link with a
/// [MergeOffer] (docs/design/account-merge.md, "In app"). A PAGE, not a sheet:
/// the person chooses which account to keep here, and a sheet never holds a
/// choice (ui-architecture §10). The irreversible step is the confirm sheet
/// that follows, which names the account about to be deleted.
///
/// Pops `true` once a merge INTO this account has started (the caller toasts
/// and refreshes). Keeping the other account switches the whole app to it, so
/// this page is simply torn down with the old shell.
class AccountMergeScreen extends StatefulWidget {
  const AccountMergeScreen({super.key, required this.auth, required this.offer});

  final AuthService auth;
  final MergeOffer offer;

  @override
  State<AccountMergeScreen> createState() => _AccountMergeScreenState();
}

class _AccountMergeScreenState extends State<AccountMergeScreen> {
  /// Which account stays. Preselected: the one with more in it (older on a
  /// tie), which is the account a person who made a second one by accident
  /// almost always wants. One tap changes it.
  late bool _keepCurrent = _richer(widget.offer.current, widget.offer.other);

  bool _busy = false;

  /// The offer was used or dismissed; leaving the page must not dismiss it.
  bool _settled = false;

  static bool _richer(MergeAccountCard current, MergeAccountCard other) {
    final a = current.chats + current.friends;
    final b = other.chats + other.friends;
    if (a != b) return a > b;
    return !current.createdAt.isAfter(other.createdAt);
  }

  MergeAccountCard get _kept => _keepCurrent ? widget.offer.current : widget.offer.other;
  MergeAccountCard get _gone => _keepCurrent ? widget.offer.other : widget.offer.current;

  @override
  void dispose() {
    // Backed out (swipe, back button): the offer goes now rather than lingering
    // for its ten minutes.
    if (!_settled) unawaited(widget.auth.dismissLinkMerge(widget.offer));
    super.dispose();
  }

  void _notNow() {
    _settled = true;
    unawaited(widget.auth.dismissLinkMerge(widget.offer));
    Navigator.of(context).pop(false);
  }

  Future<void> _merge() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final toast = AppToast.of(context);
    final navigator = Navigator.of(context);
    if (widget.offer.expired) {
      toast.show(l10n.authErrorMergeOfferGone, tone: ToastTone.danger);
      _settled = true;
      navigator.pop(false);
      return;
    }
    final kept = _kept;
    final gone = _gone;
    final keepCurrent = _keepCurrent;
    final ok = await showConfirmSheet(
      context,
      headline: l10n.accountMergeConfirmHeadline(gone.username),
      body: keepCurrent
          ? l10n.accountMergeConfirmBodyStay(gone.username, kept.username)
          : l10n.accountMergeConfirmBodySwitch(gone.username, kept.username),
      confirmLabel: l10n.accountMergeConfirmAction,
      icon: CupertinoIcons.person_2_fill,
    );
    if (!ok || !mounted) return;

    setState(() => _busy = true);
    try {
      _settled = true;
      await widget.auth.confirmLinkMerge(widget.offer, keepCurrent: keepCurrent);
      if (keepCurrent) {
        toast.show(
          l10n.accountMergeStartedToast(gone.username),
          tone: ToastTone.success,
        );
        if (mounted) navigator.pop(true);
      }
      // Keeping the other account: the app is switching to it and this page
      // goes with the old shell. Nothing to do here.
    } catch (e) {
      final gone = e.toString().contains('MERGE_OFFER_GONE');
      // A refused or failed confirm leaves the offer as it was, except when it
      // is gone, so backing out may still dismiss it.
      _settled = gone;
      toast.show(humanizeAuthError(e, l10n), tone: ToastTone.danger);
      if (gone && mounted) navigator.pop(false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final offer = widget.offer;
    final provider = SocialProvider.values
        .where((p) => p.wire == offer.provider)
        .map((p) => p.label)
        .firstOrNull ?? offer.provider;
    return FloatingFloor(
      floor: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetActionButton(
            label: l10n.accountMergeAction(_kept.username),
            busy: _busy,
            onTap: _merge,
          ),
          const SizedBox(height: 6),
          Center(
            child: TextLinkButton(
              label: l10n.acctNotNow,
              muted: true,
              onTap: _busy ? null : _notNow,
            ),
          ),
        ],
      ),
      child: IosPage(
        title: l10n.accountMergeTitle,
        subtitle: l10n.accountMergeSubtitle(provider, offer.other.username),
        children: [
          GroupedHeader(l10n.accountMergeKeepHeader),
          for (final card in [offer.current, offer.other])
            _AccountChoice(
              card: card,
              api: widget.auth.api,
              here: card.userId == offer.current.userId,
              picked: (card.userId == offer.current.userId) == _keepCurrent,
              enabled: !_busy,
              onTap: () => setState(
                () => _keepCurrent = card.userId == offer.current.userId,
              ),
            ),
          const SizedBox(height: 8),
          SoftNote(
            icon: CupertinoIcons.arrow_right_arrow_left,
            text: l10n.accountMergeWhatMoves,
          ),
          const SizedBox(height: 12),
          SoftNote(
            icon: CupertinoIcons.person_crop_circle_badge_checkmark,
            text: l10n.accountMergeKeptKeeps,
          ),
        ],
      ),
    );
  }
}

/// One account to keep: face, name, handle, age and what is in it, with the
/// radio on the right. The whole card is the target.
class _AccountChoice extends StatelessWidget {
  const _AccountChoice({
    required this.card,
    required this.api,
    required this.here,
    required this.picked,
    required this.enabled,
    required this.onTap,
  });

  final MergeAccountCard card;
  final ChatApi api;
  final bool here;
  final bool picked;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final l10n = AppLocalizations.of(context);
    final named = card.name.trim().isNotEmpty && card.name != card.username;
    final since = l10n.accountMergeSince(
      DateFormat.yMMM(l10n.localeName).format(card.createdAt),
    );
    final chats = card.chats > MergeOffer.countCap
        ? l10n.accountMergeChatsCapped(MergeOffer.countCap)
        : l10n.accountMergeChats(card.chats);
    final friends = card.friends > MergeOffer.countCap
        ? l10n.accountMergeFriendsCapped(MergeOffer.countCap)
        : l10n.accountMergeFriends(card.friends);
    return Semantics(
      selected: picked,
      inMutuallyExclusiveGroup: true,
      child: SpringPress(
        onTap: enabled ? onTap : null,
        semanticLabel: l10n.accountMergeKeepSemantic(card.username),
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          // The selection ring frames the card from outside its content, so
          // picking one never shifts what is inside (§10: foregroundDecoration).
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(groupedRadius(theme)),
            border: Border.all(
              color: picked ? theme.accent : Colors.transparent,
              width: 2,
            ),
          ),
          child: GroupedCard(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                UserAvatar(user: card.asUser, api: api, size: 52, showStatus: false),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // A name that is just the handle (the sign-up
                      // default) is said once, as the handle.
                      Text(
                        named ? card.name : '@${card.username}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: groupedTitleStyle(theme)
                            .copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (named)
                        Text(
                          '@${card.username}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: groupedSubtitleStyle(theme),
                        ),
                      const SizedBox(height: 4),
                      for (final line in [since, '$chats · $friends'])
                        Text(
                          line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: groupedSubtitleStyle(theme)
                              .copyWith(color: theme.inkMuted, fontSize: 13),
                        ),
                      if (here) ...[
                        const SizedBox(height: 6),
                        StatusPill(
                          fill: StatusFill.none,
                          dense: true,
                          explainOnTap: false,
                          icon: CupertinoIcons.device_phone_portrait,
                          tone: StatusTone.muted,
                          label: l10n.accountMergeSignedInHere,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SelectionCheck.radio(picked: picked),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
