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
  static Future<String> _str(String method,
      [Map<String, dynamic>? args]) async {
    try {
      return await _channel.invokeMethod<String>(method, args) ?? '';
    } on PlatformException catch (e) {
      return 'خطأ: ${e.message ?? e.code}';
    } on MissingPluginException {
      return 'القناة غير متاحة على هذا النظام';
    }
  }

  static Future<bool> _bool(String method,
      [Map<String, dynamic>? args]) async {
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<String?> getSharedText() async {
    try {
      return await _channel.invokeMethod<String>('getSharedText');
    } catch (_) {
      return null;
    }
  }

  static Future<String?> voiceInput() async {
    try {
      return await _channel.invokeMethod<String>('voiceInput');
    } catch (_) {
      return null;
    }
  }

  static Future<bool> speak(String text) => _bool('speak', {'text': text});
  static Future<bool> stopSpeak() => _bool('stopSpeak');
  static Future<bool> openUrl(String url) => _bool('openUrl', {'url': url});
  static Future<String> smsList(int limit) => _str('smsList', {'limit': limit});
  static Future<String> contactsSearch(String q) =>
      _str('contactsSearch', {'query': q});
  static Future<String> calendarList() => _str('calendarList');
  static Future<String> callLog(int limit) => _str('callLog', {'limit': limit});
  static Future<String> notificationsList() => _str('notificationsList');
  static Future<String> a11yEvents() => _str('a11yEvents');
  static Future<bool> a11yRunning() => _bool('a11yRunning');
  static Future<bool> a11yAction(String a) => _bool('a11yAction', {'action': a});
  static Future<bool> openA11ySettings() => _bool('openA11ySettings');
  static Future<bool> openNotificationListenerSettings() =>
      _bool('openNotificationListenerSettings');
  static Future<bool> requestDeviceAdmin() => _bool('requestDeviceAdmin');
  static Future<bool> deviceAdminActive() => _bool('deviceAdminActive');
  static Future<bool> lockDevice() => _bool('lockDevice');
  static Future<bool> startAgentService() => _bool('startAgentService');
  static Future<bool> stopAgentService() => _bool('stopAgentService');
  static Future<String> deviceInfo() => _str('deviceInfo');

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
