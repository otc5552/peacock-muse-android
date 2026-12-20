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
