import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';

class Store {
  static const _kConvs = 'conversations';
  static const _kNotes = 'memory_notes';
  static const _kReminders = 'reminders';
  static const _kBaseUrl = 'base_url';
  static const _kApiKey = 'api_key';
  static const _kModel = 'model_name';
  static const _kLaptopHost = 'laptop_host';
  static const _kLaptopPort = 'laptop_port';
  static const _kLaptopPath = 'laptop_agent_path';
  static const _kLaptopMac = 'laptop_mac';
  static const _kAutoApprove = 'auto_approve_tools';
  static const _kServerUrl = 'server_url';
  static const _kServerToken = 'server_token';
  static const _kEmail = 'email_address';
  static const _kEmailPass = 'email_app_password';
  static const _kImapHost = 'imap_host';
  static const _kSmtpHost = 'smtp_host';

  static const defaultBaseUrl = 'http://100.111.86.87:8080/v1';
  static const defaultModel = 'peacock-mythos-4.4';

  Future<SharedPreferences> get _p => SharedPreferences.getInstance();

  Future<String> get baseUrl async =>
      (await _p).getString(_kBaseUrl) ?? defaultBaseUrl;
  Future<String> get apiKey async => (await _p).getString(_kApiKey) ?? '';
  Future<String> get model async =>
      (await _p).getString(_kModel) ?? defaultModel;

  Future<void> saveSettings(String baseUrl, String apiKey, String model) async {
    final p = await _p;
    await p.setString(_kBaseUrl, baseUrl.trim());
    await p.setString(_kApiKey, apiKey.trim());
    await p.setString(_kModel, model.trim());
  }

  /// العنوان اللي بيتحط وقت البناء من سيكرت الريبو (dart-define)، عشان التطبيق
  /// ييجي جاهز على عنوان اللاب من غير ما العنوان يتكتب في الكود.
  static const compiledServerUrl =
      String.fromEnvironment('PM_DEFAULT_SERVER_URL');

  /// عنوان سيرفر بيكوك ميثوس (تاني أو نفق cloudflared) + التوكن.
  /// اللي المستخدم بيحفظه في الإعدادات بيغلب اللي جاي من البناء.
  Future<String> get serverUrl async =>
      (await _p).getString(_kServerUrl) ?? compiledServerUrl;
  Future<String> get serverToken async =>
      (await _p).getString(_kServerToken) ?? '';
  Future<void> saveServer(String url, String token) async {
    final p = await _p;
    await p.setString(_kServerUrl, url.trim());
    await p.setString(_kServerToken, token.trim());
  }

  Future<String> get laptopHost async =>
      (await _p).getString(_kLaptopHost) ?? '100.111.86.87';
  Future<String> get laptopPort async =>
      (await _p).getString(_kLaptopPort) ?? '8080';
  Future<String> get laptopAgentPath async =>
      (await _p).getString(_kLaptopPath) ?? '/agent/command';
  Future<String> get laptopMac async =>
      (await _p).getString(_kLaptopMac) ?? '';

  Future<void> saveLaptop(
      String host, String port, String path, String mac) async {
    final p = await _p;
    await p.setString(_kLaptopHost, host.trim());
    await p.setString(_kLaptopPort, port.trim());
    await p.setString(_kLaptopPath, path.trim());
    await p.setString(_kLaptopMac, mac.trim());
  }

  Future<bool> get autoApprove async =>
      (await _p).getBool(_kAutoApprove) ?? false;
  Future<void> saveAutoApprove(bool v) async =>
      (await _p).setBool(_kAutoApprove, v);

  /// Email account: stored ONLY locally on the phone (SharedPreferences,
  /// not encrypted). Use a Gmail App Password, never the main password.
  Future<EmailAccount> loadEmailAccount() async {
    final p = await _p;
    return EmailAccount(
      email: p.getString(_kEmail) ?? '',
      password: p.getString(_kEmailPass) ?? '',
      imapHost: p.getString(_kImapHost) ?? 'imap.gmail.com',
      smtpHost: p.getString(_kSmtpHost) ?? 'smtp.gmail.com',
    );
  }

  Future<void> saveEmailAccount(
      String email, String password, String imapHost, String smtpHost) async {
    final p = await _p;
    await p.setString(_kEmail, email.trim());
    await p.setString(_kEmailPass, password.trim());
    await p.setString(_kImapHost, imapHost.trim());
    await p.setString(_kSmtpHost, smtpHost.trim());
  }

  Future<List<Conversation>> loadConversations() async {
    final raw = (await _p).getString(_kConvs);
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .map((e) => Conversation.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> saveConversations(List<Conversation> convs) async =>
      (await _p).setString(
          _kConvs, jsonEncode(convs.map((c) => c.toJson()).toList()));

  Future<List<Note>> loadNotes() async {
    final raw = (await _p).getString(_kNotes);
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .map((e) => Note.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> saveNotes(List<Note> notes) async => (await _p)
      .setString(_kNotes, jsonEncode(notes.map((n) => n.toJson()).toList()));

  Future<List<Reminder>> loadReminders() async {
    final raw = (await _p).getString(_kReminders);
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .map((e) => Reminder.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> saveReminders(List<Reminder> r) async => (await _p)
      .setString(_kReminders, jsonEncode(r.map((e) => e.toJson()).toList()));
}
