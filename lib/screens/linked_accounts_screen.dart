import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../auth/auth_errors.dart';
import '../auth/auth_service.dart';
import '../auth/social_sign_in.dart';
import '../l10n/generated/app_localizations.dart';
import '../theme/theme_scope.dart';
import 'account_merge_screen.dart';
import '../widgets/account_kit.dart';
import '../widgets/adaptive_sheet.dart';
import '../widgets/ios_kit.dart';
import '../widgets/labeled_field.dart' show FormErrorBanner;
import '../widgets/password_prompt_sheet.dart';
import '../widgets/provider_proof_sheet.dart';
import '../widgets/social_sign_in_buttons.dart';
import '../widgets/status_pill.dart';

/// The Apple/Google accounts attached to this one, a card per provider.
///
/// This used to be two bare LINK/UNLINK rows buried at the bottom of the
/// ACCOUNT section, where the label was the only thing telling you the current
/// state — you had to read "UNLINK APPLE" and work backwards to "so Apple is
/// linked". Here the state is the headline and the action is secondary.
///
/// NOT called "sign-in methods", though it was for one commit: the password
/// and the recovery phrase are also ways into the account, and they live in
/// their own rows outside this screen. A name that claimed to cover them would
/// send people here looking for something that isn't here.
///
/// Linking a provider is offered through [SocialSignInButtons], not a themed
/// button of our own: on Apple's side the mark, wording and colour treatment
/// are fixed by the HIG whatever screen the flow starts from.
class LinkedAccountsScreen extends StatefulWidget {
  const LinkedAccountsScreen({super.key, required this.auth});

  final AuthService auth;

  @override
  State<LinkedAccountsScreen> createState() => _LinkedAccountsScreenState();
}

class _LinkedAccountsScreenState extends State<LinkedAccountsScreen> {
  /// Providers attached to this account. Null while unknown — the cards render
  /// a neutral "checking" state rather than claiming "not linked" and inviting
  /// a duplicate link the backend would only reject.
  List<SocialProvider>? _linked;
  SocialProvider? _busy;
  String? _error;

  /// Whether this account has a password to prove itself with. False for an
  /// account made with Apple/Google, which proves itself by signing in again
  /// with a provider it already has instead. Null (not known yet, or an older
  /// backend) is treated as "has one", the profile screen's rule: a password
  /// prompt nobody can satisfy beats a link attempted with no proof.
  bool? _hasPassword;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final auth = widget.auth;
    if (auth.isChild || !auth.isSignedIn) return;
    try {
      final userId = auth.session!.userId;
      final results = await Future.wait([
        auth.linkedProviders(),
        auth.api
            .getProfile(userId, viewerUserId: userId)
            .then<Object?>((u) => u?.hasPassword)
            .catchError((Object _) => null),
      ]);
      if (!mounted) return;
      setState(() {
        _linked = results[0] as List<SocialProvider>;
        _hasPassword = results[1] as bool?;
      });
    } catch (_) {
      // Offline or an older backend. Null keeps the cards honest about not
      // knowing.
    }
  }

  /// Attaches or detaches a provider, proof-gated in both directions.
  ///
  /// Linking runs the native provider sheet FIRST and asks for the proof
  /// second: the provider flow is the one that can be cancelled casually, and
  /// making someone type their password before finding that out would be rude.
  /// A sign-in that already belongs to another account opens the merge page
  /// ([AccountMergeScreen]) instead of failing.
  Future<void> _toggle(SocialProvider provider) async {
    final auth = widget.auth;
    if (auth.isChild || _busy != null) return;
    final linked = _linked?.contains(provider) ?? false;

    setState(() => _error = null);
    try {
      if (linked) {
        final password = await _askPassword(
          title: AppLocalizations.of(
            context,
          ).laUnlinkProvider(provider.label),
          actionLabel: AppLocalizations.of(
            context,
          ).laUnlink,
          subtitle: AppLocalizations.of(
            context,
          ).linkedAccountsScreenUnlinkSubtitle(provider.label),
        );
        if (password == null) return;
        setState(() => _busy = provider);
        await auth.unlinkSocialIdentity(password: password, provider: provider);
      } else {
        final credential = await SocialSignIn.forProvider(provider);
        if (!mounted) return;
        final proof = await _proveOwnership(provider);
        if (proof == null || !mounted) return;
        setState(() => _busy = provider);
        final offer = await auth.linkSocialIdentity(
          password: proof.password,
          proof: proof.credential,
          credential: credential,
        );
        if (offer != null && mounted) {
          // The sign-in belongs to another of this person's accounts. The card
          // stops spinning: the decision is the merge page's now.
          setState(() => _busy = null);
          await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => AccountMergeScreen(auth: auth, offer: offer),
            ),
          );
          if (!mounted) return;
        }
      }
      await _refresh();
    } on SocialSignInCancelled {
      // Backed out of the native sheet — not a failure, say nothing.
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = humanizeAuthError(e, AppLocalizations.of(context)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// The proof that whoever holds the phone owns THIS account, collected
  /// after the provider sheet (which is the step people back out of casually).
  /// A password when the account has one; otherwise a fresh sign-in with a
  /// provider already linked here. Null when the person backed out.
  Future<({String? password, SocialCredential? credential})?> _proveOwnership(
    SocialProvider adding,
  ) async {
    final l10n = AppLocalizations.of(context);
    final linked = (_linked ?? const <SocialProvider>[])
        .where((p) => p != adding)
        .toList();
    if (_hasPassword != false || linked.isEmpty) {
      final password = await _askPassword(
        title: l10n.laLinkProvider(adding.label),
        actionLabel: l10n.laLink,
        subtitle: l10n.linkedAccountsScreenLinkSubtitle(adding.label),
      );
      return password == null ? null : (password: password, credential: null);
    }
    final pick = await showAdaptiveSheet<SocialProvider>(
      context,
      builder: (_) => ProviderProofSheet(
        providers: linked,
        title: l10n.linkedAccountsProofTitle,
        subtitle: l10n.linkedAccountsProofSubtitle,
      ),
    );
    if (pick == null) return null;
    // Without this the SDK hands back the last account silently, and the
    // "proof" becomes a token nobody re-authorised.
    await SocialSignIn.forgetProviders();
    final credential = await SocialSignIn.forProvider(pick);
    return (password: null, credential: credential);
  }

  Future<String?> _askPassword({
    required String title,
    required String actionLabel,
    required String subtitle,
  }) => askPassword(
    context,
    title: title,
    actionLabel: actionLabel,
    subtitle: subtitle,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final providers = SocialSignInButtons.available;
    return IosPage(
      title: l10n.acctRowLinked,
      subtitle: l10n.linkedAccountsScreenSubtitle,
      slivers: readableSlivers(context, [
        if (providers.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: EmptyState(
              icon: CupertinoIcons.link,
              title: l10n.linkedAccountsScreenEmptyState,
            ),
          )
        else
          for (final provider in providers)
            _ProviderCard(
              provider: provider,
              linked: _linked?.contains(provider),
              busy: _busy == provider,
              anyBusy: _busy != null,
              onToggle: () => _toggle(provider),
            ),
        if (_error != null) FormErrorBanner(_error!),
      ]),
    );
  }
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.provider,
    required this.linked,
    required this.busy,
    required this.anyBusy,
    required this.onToggle,
  });

  final SocialProvider provider;

  /// True linked, false not, null not yet known.
  final bool? linked;
  final bool busy;

  /// Some provider is mid-flight — possibly a different one. Both cards go
  /// inert, because two native sheets stacked on top of each other is a mess
  /// only one of them can back out of.
  final bool anyBusy;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final isLinked = linked == true;
    return GroupedCard(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // No vendor glyph here on purpose. Apple's mark and Google's
              // both come with usage rules, and neither is needed — the name
              // is right there, and the only thing that must carry their
              // branding is the button below, which is Apple's own widget.
              Expanded(
                child: Text(
                  provider.label,
                  style: groupedTitleStyle(theme)
                      .copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              _StatusPill(linked: linked),
            ],
          ),
          const SizedBox(height: 8),
          Text(switch (linked) {
            null => AppLocalizations.of(
              context,
            ).linkedAccountsScreenStatusChecking,
            true => AppLocalizations.of(
              context,
            ).linkedAccountsScreenStatusLinked(provider.label),
            false => AppLocalizations.of(
              context,
            ).linkedAccountsScreenStatusNotLinked(provider.label),
          }, style: groupedSubtitleStyle(theme)),
          const SizedBox(height: 14),
          if (linked == null)
            const SizedBox.shrink()
          else if (isLinked)
            // The shared capsule, tonal red, with its own same-size spinner
            // while the unlink runs.
            SheetActionButton(
              label: AppLocalizations.of(
                context,
              ).laUnlinkProvider(provider.label),
              tonal: true,
              destructive: true,
              busy: busy,
              // A busy button ignores taps itself; only the OTHER card is
              // greyed while one provider is mid-flight.
              onTap: anyBusy && !busy ? null : onToggle,
            )
          else
            // Apple's own widget, never restyled. See SocialSignInButtons.
            SocialSignInButtons(
              only: [provider],
              dividerLabel: null,
              enabled: !anyBusy,
              busyProvider: busy ? provider : null,
              onProvider: (_) => onToggle(),
            ),
        ],
      ),
    );
  }
}

/// Linked or not, as an iOS status: a glyph and a word, no box.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.linked});

  /// Null while the server's answer is in flight.
  final bool? linked;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final l10n = AppLocalizations.of(context);
    if (linked == null) {
      return SizedBox(
        width: 14,
        height: 14,
        child: CupertinoActivityIndicator(radius: 7, color: theme.inkMuted),
      );
    }
    final on = linked!;
    return StatusPill(
      fill: StatusFill.none,
      icon: on ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
      tone: on ? StatusTone.success : StatusTone.muted,
      label: on ? l10n.laLinked : l10n.laNotLinked,
    );
  }
}
