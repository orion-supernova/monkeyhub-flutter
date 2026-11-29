import 'package:flutter/material.dart';

import '../backend/chat_api.dart';
import '../l10n/generated/app_localizations.dart';
import '../models/chat_user.dart';
import 'adaptive_sheet.dart';
import 'people_picker.dart';
import 'sheet_kit.dart';

enum OwnerLeaveChoice { leave, chooseOwner }

/// The owner's Leave question: it names who gets the group, with the way to
/// give it to somebody else instead. Null means stay.
Future<OwnerLeaveChoice?> showOwnerLeaveSheet(
  BuildContext context, {
  required ChatUser heir,
}) {
  final l10n = AppLocalizations.of(context);
  return showIosActionSheet<OwnerLeaveChoice>(
    context,
    title: l10n.roomInfoScreenLeaveConfirmTitle,
    message: l10n.roomLeaveOwnerBody(heir.displayName),
    actions: [
      IosSheetAction(
        label: l10n.roomLeaveOwnerChoose,
        value: OwnerLeaveChoice.chooseOwner,
      ),
      IosSheetAction(
        label: l10n.roomInfoScreenLeaveConfirmButton,
        value: OwnerLeaveChoice.leave,
        destructive: true,
      ),
    ],
  );
}

/// Pick the next owner on the way out. One tap hands over and leaves.
Future<ChatUser?> showNewOwnerPicker(
  BuildContext context, {
  required ChatApi api,
  required List<ChatUser> people,
}) {
  final l10n = AppLocalizations.of(context);
  return showAdaptiveSheet<ChatUser>(
    context,
    useSafeArea: true,
    builder: (ctx) => SheetFrame(
      title: l10n.roomLeaveOwnerPickerTitle,
      maxHeightFraction: 0.92,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      scrollsUnderInset: true,
      child: PeoplePicker(
        bottomPadding: 16 + sheetBottomInset(MediaQuery.of(ctx)),
        people: people,
        api: api,
        onPick: (u) => Navigator.of(ctx).pop(u),
        hintText: l10n.roomLeaveOwnerSearch,
        emptyLabel: l10n.roomLeaveOwnerNoMatch,
        noMatchLabel: l10n.roomLeaveOwnerNoMatch,
      ),
    ),
  );
}
