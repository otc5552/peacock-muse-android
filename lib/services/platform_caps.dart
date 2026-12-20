import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

/// What the platform the app is running on can actually do.
///
/// The app is one codebase on Android and on Windows. A control that has no
/// implementation on the platform it is running on is hidden rather than shown
/// dead, and the settings screen says why in one line.
class PlatformCaps {
  static bool get isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  static bool get isWindows => !kIsWeb && Platform.isWindows;

  /// The microphone path goes through the Android MethodChannel bridge in
  /// MainActivity.kt; there is no Windows implementation of it.
  static bool get hasVoiceInput => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// webview_flutter ships Android and iOS implementations only; on Windows the
  /// browser tab would be an empty page, so it is hidden there.
  static bool get hasWebView => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Termux, share intents, the accessibility service and the SMS/contacts
  /// readers are Android-only.
  static bool get hasAndroidBridge => !kIsWeb && Platform.isAndroid;

  /// One Arabic line for the settings screen, or empty when everything is here.
  static String get missingFeaturesNote {
    if (isWindows) {
      return 'على ويندوز: المايك والتيرمينال وأدوات الموبايل (الرسائل، جهات الاتصال، الإشعارات) '
          'مش متاحين — التطبيق بيدعمهم على أندرويد بس. الشات وسيرفر بيكوك ميثوس '
          'والموافقات شغالين عادي.';
    }
    return '';
  }
}
