import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

import '../data/settings_store.dart';

/// Who owns the app's display language on this platform.
enum LanguageOwner {
  /// iOS: the per-app language in the Settings app. There is no supported API
  /// to set it from inside, so the Language row opens that page instead.
  iosSettings,

  /// Android 13+: the system per-app language (LocaleManager). The in-app
  /// picker writes it, and Android's own Settings page shows the same value.
  androidSystem,

  /// Everywhere else (macOS, Windows, Linux, web, Android 12 and older): the
  /// in-app picker, saved as [SettingsStore.localeCode].
  inApp,
}

/// The app's display language, with ONE source of truth per platform.
///
/// Why: on iOS the in-app picker only covered the Flutter UI, while the
/// per-app language in the Settings app covered everything native (CallKit's
/// screen, permission prompts) and was Flutter's starting locale. With the two
/// set differently, the app came up in one language and switched to the other
/// once the saved choice was read, which a reviewer saw mid-call
/// (2026-11-27). See docs/architecture/ui-architecture.html.
class AppLanguage {
  AppLanguage._();
  static final AppLanguage instance = AppLanguage._();

  static const _channel = MethodChannel('monkeyhub/app_language');

  LanguageOwner _owner = LanguageOwner.inApp;
  LanguageOwner get owner => _owner;

  /// Android 13+ only: the system per-app language as an app code ('tr',
  /// 'pt_BR'), or null for "follow the system". Listenable so the picker and
  /// the Settings hub row update when it changes.
  final ValueNotifier<String?> androidCode = ValueNotifier<String?>(null);

  /// Whether `MaterialApp.locale` should come from [SettingsStore.localeCode].
  /// False where the OS owns the language: Flutter's platform locale already
  /// IS the per-app language there.
  bool get usesStoredOverride => _owner == LanguageOwner.inApp;

  Future<void> load() async {
    if (kIsWeb) return;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      _owner = LanguageOwner.iosSettings;
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final supported =
            await _channel.invokeMethod<bool>('supported') ?? false;
        if (supported) {
          _owner = LanguageOwner.androidSystem;
          androidCode.value = fromTag(
            await _channel.invokeMethod<String>('get'),
          );
        }
      } catch (e) {
        debugPrint('AppLanguage.load: $e');
      }
    }
    if (_owner != LanguageOwner.inApp) unawaited(_migrateStoredChoice());
  }

  /// A language picked in the app before the OS took over: Android hands it
  /// to the system (unless the system already has one), iOS cannot, so the
  /// Settings-app language applies from now on. Either way the stored copy is
  /// cleared so it can never fight the OS again.
  Future<void> _migrateStoredChoice() async {
    await SettingsStore.instance.ready;
    final stored = SettingsStore.instance.localeCode;
    if (stored == null) return;
    if (_owner == LanguageOwner.androidSystem && androidCode.value == null) {
      await setAndroid(stored);
    }
    await SettingsStore.instance.setLocaleCode(null);
  }

  /// Android 13+: sets the system per-app language; null follows the system.
  Future<void> setAndroid(String? code) async {
    try {
      await _channel.invokeMethod('set', {'tag': toTag(code)});
      androidCode.value = code;
    } catch (e) {
      debugPrint('AppLanguage.setAndroid: $e');
    }
  }

  /// iOS: opens the app's page in the Settings app, where its Language row is.
  Future<bool> openIosSettings() => Geolocator.openAppSettings();

  /// The language the app actually resolved to, as an app code. What the
  /// Settings hub row shows on iOS, where the app keeps no copy of the choice.
  static String resolvedCode(BuildContext context) {
    final l = Localizations.localeOf(context);
    final cc = l.countryCode;
    return cc == null || cc.isEmpty ? l.languageCode : '${l.languageCode}_$cc';
  }

  // App codes use '_' ('pt_BR'), BCP-47 tags use '-' ('pt-BR').
  @visibleForTesting
  static String toTag(String? code) => code?.replaceAll('_', '-') ?? '';
  @visibleForTesting
  static String? fromTag(String? tag) {
    if (tag == null || tag.isEmpty) return null;
    // LocaleManager may hand back a fuller tag than was set ('tr-TR'); keep
    // only what the app ships: a region survives for pt-BR alone.
    // A list ('ja,en') arrives comma-separated; the first entry is the one
    // the app is shown in.
    final parts = tag.split(',').first.split(RegExp('[-_]'));
    final lang = parts.first;
    if (lang == 'pt' && parts.length > 1 && parts[1] == 'BR') return 'pt_BR';
    return lang;
  }
}
