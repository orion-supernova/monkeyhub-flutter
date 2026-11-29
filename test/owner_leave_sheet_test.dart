import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monkeyhub/l10n/generated/app_localizations.dart';
import 'package:monkeyhub/models/chat_user.dart';
import 'package:monkeyhub/theme/basic_theme.dart';
import 'package:monkeyhub/theme/layout.dart';
import 'package:monkeyhub/theme/theme_scope.dart';
import 'package:monkeyhub/widgets/owner_leave_sheet.dart';

/// The owner's Leave question names the heir and offers a different one.
void main() {
  testWidgets('names the next owner and returns the choice', (tester) async {
    OwnerLeaveChoice? choice;
    await tester.pumpWidget(ThemeScope(
      controller: ThemeController(BasicTheme.midnight()),
      child: LayoutScope(
        windowClass: WindowClass.compact,
        width: 400,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => choice = await showOwnerLeaveSheet(
                  context,
                  heir: ChatUser(id: 'u1', username: 'deniz', name: 'Deniz'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Deniz will become the owner.'), findsOneWidget);

    await tester.tap(find.text('Choose someone else'));
    await tester.pumpAndSettle();
    expect(choice, OwnerLeaveChoice.chooseOwner);
  });
}
