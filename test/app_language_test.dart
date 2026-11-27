import 'package:flutter_test/flutter_test.dart';
import 'package:monkeyhub/l10n/app_language.dart';

void main() {
  test('app codes become BCP-47 tags for LocaleManager', () {
    expect(AppLanguage.toTag(null), '');
    expect(AppLanguage.toTag('tr'), 'tr');
    expect(AppLanguage.toTag('pt_BR'), 'pt-BR');
  });

  test('system tags map back to the codes the picker ships', () {
    expect(AppLanguage.fromTag(null), isNull);
    expect(AppLanguage.fromTag(''), isNull);
    expect(AppLanguage.fromTag('tr'), 'tr');
    expect(AppLanguage.fromTag('tr-TR'), 'tr');
    expect(AppLanguage.fromTag('pt-BR'), 'pt_BR');
    expect(AppLanguage.fromTag('pt-PT'), 'pt');
    // A list from LocaleManager: the first entry wins.
    expect(AppLanguage.fromTag('ja,en'), 'ja');
  });
}
