import 'package:flutter/services.dart';

/// Bridge to Android intents implemented in MainActivity.kt.
/// Used for Termux integration: launching Termux and (when Termux allows
/// external apps) sending it a RUN_COMMAND intent.
class PlatformBridge {
  static const _channel = MethodChannel('peacock/platform');

  static Future<bool> isAppInstalled(String packageName) async {
    try {
      return await _channel.invokeMethod<bool>(
              'isAppInstalled', {'package': packageName}) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> launchApp(String packageName) async {
    try {
      return await _channel.invokeMethod<bool>(
              'launchApp', {'package': packageName}) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Sends a command to Termux via com.termux.RUN_COMMAND.
  /// Requires: Termux installed, `allow-external-apps=true` in
  /// ~/.termux/termux.properties, and the com.termux.permission.RUN_COMMAND
  /// permission granted to this app. Returns an error string, or null on
  /// success (the command runs inside Termux; output stays there).
  static Future<String?> runTermuxCommand(String command) async {
    try {
      final ok = await _channel.invokeMethod<bool>(
          'runTermuxCommand', {'command': command});
      return ok == true ? null : 'تعذر إرسال الأمر إلى Termux';
    } on PlatformException catch (e) {
      return e.message ?? e.code;
    } on MissingPluginException {
      return 'القناة غير متاحة على هذا النظام';
    }
  }
}
