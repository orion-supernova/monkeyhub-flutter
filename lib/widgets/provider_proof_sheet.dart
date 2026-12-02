import 'package:flutter/material.dart';

import '../auth/social_sign_in.dart';
import 'sheet_kit.dart';
import 'social_sign_in_buttons.dart';

/// Which already-linked provider to re-authorise with, for an account that
/// has no password to type: the rename flow (Profile) and linking another
/// provider (Linked Accounts) both prove ownership this way.
///
/// The provider's own buttons, never restyled (see [SocialSignInButtons]).
/// Pops the provider picked, or null when dismissed.
class ProviderProofSheet extends StatelessWidget {
  const ProviderProofSheet({
    super.key,
    required this.providers,
    required this.title,
    this.subtitle,
  });

  final List<SocialProvider> providers;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => SheetFrame(
        title: title,
        subtitle: subtitle,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: SocialSignInButtons(
          only: providers,
          dividerLabel: null,
          onProvider: (p) => Navigator.of(context).pop(p),
        ),
      );
}
