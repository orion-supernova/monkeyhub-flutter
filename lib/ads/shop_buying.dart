import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/generated/app_localizations.dart';
import '../widgets/app_toast.dart';
import 'banana_shop_cards.dart';
import 'banana_wallet.dart';
import 'unlock_sheet.dart';

/// Buying catalog items in place, for every page that sells them: the armed
/// price pill, the unlock, and where a short wallet or a child goes instead.
mixin ShopBuying<T extends StatefulWidget> on State<T> {
  final wallet = BananaWallet.instance;

  /// The item being unlocked, and the price pill waiting for its second tap.
  String? unlocking;
  String? armed;
  Timer? _disarmTimer;

  /// Show the banana packs: where a wallet that is short goes.
  void goToPacks();

  void onArmed(String id) {}
  void onUnlocked(String id) {}

  @override
  void initState() {
    super.initState();
    wallet.addListener(onWallet);
  }

  @override
  void dispose() {
    wallet.removeListener(onWallet);
    _disarmTimer?.cancel();
    super.dispose();
  }

  @mustCallSuper
  void onWallet() {
    if (mounted) setState(() {});
  }

  void disarm() {
    _disarmTimer?.cancel();
    armed = null;
  }

  bool isFree(String id) => wallet.firstPickReady && firstPickEligible(id);

  /// A price pill: the first tap arms it, the second buys. Nothing arms that
  /// cannot be bought: a child asks, and a short wallet goes to the packs.
  void tapPrice(String id) {
    if (unlocking != null) return;
    if (armed == id) {
      unawaited(unlockItem(id));
      return;
    }
    if (wallet.childAccount) {
      unawaited(showUnlockSheet(context, id));
      return;
    }
    if (wallet.loaded && !isFree(id) && wallet.balance < wallet.priceOf(id)) {
      showShort(id);
      return;
    }
    HapticFeedback.selectionClick();
    onArmed(id);
    setState(() => armed = id);
    _disarmTimer?.cancel();
    _disarmTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => armed = null);
    });
  }

  void showShort(String id) {
    final l10n = AppLocalizations.of(context);
    AppToast.of(context).show(
      l10n.bananasSheetShort(wallet.priceOf(id) - wallet.balance),
    );
    goToPacks();
  }

  Future<void> unlockItem(String id) async {
    final userId = wallet.userId;
    if (userId == null || unlocking != null) return;
    final l10n = AppLocalizations.of(context);
    final toast = AppToast.of(context);
    _disarmTimer?.cancel();
    setState(() {
      armed = null;
      unlocking = id;
    });
    try {
      if (!wallet.loaded) await wallet.refresh(userId);
      await wallet.unlock(userId, id, firstPick: isFree(id));
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      toast.show(l10n.bananasSheetUnlocked(unlockItemName(l10n, id)));
      onUnlocked(id);
    } catch (e) {
      if (!mounted) return;
      switch (unlockErrorCode(e)) {
        case 'OWNED':
          unawaited(wallet.refresh(userId));
        case 'NO_BANANAS':
          await wallet.refresh(userId);
          if (mounted) showShort(id);
        default:
          toast.show(l10n.bananasSheetFailed);
      }
    }
    if (mounted) setState(() => unlocking = null);
  }

  /// [id]'s own sheet, whose "Get bananas" comes back to this shop's packs.
  void openSheet(String id) => unawaited(
    showUnlockSheet(context, id, onGetBananas: goToPacks),
  );

  /// [id]'s price pill, in whatever state this page has it.
  PricePill pricePill(String id) => PricePill(
    state: wallet.ownsItem(id)
        ? PriceState.owned
        : unlocking == id
        ? PriceState.busy
        : armed == id
        ? PriceState.armed
        : !wallet.childAccount && isFree(id)
        ? PriceState.free
        : PriceState.price,
    price: wallet.priceOf(id),
    onTap: () => tapPrice(id),
  );
}
