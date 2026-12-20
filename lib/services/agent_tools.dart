import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import 'deep_research.dart';
import 'email_service.dart';
import 'long_memory.dart';
import 'mythos_api.dart';
import 'platform_bridge.dart';
import 'store.dart';

/// V3 tool-calling: the model requests a tool by replying with ONLY a
/// fenced JSON block:  ```tool {"tool":"web_search","query":"..."} ```
/// The app executes it, feeds the result back as a user message
/// "[نتيجة الأداة ...]" and the model continues (max 5 rounds in chat).
/// Sensitive tools ask the user first unless auto-approve is enabled.
// kToolsPrompt lives in mythos_api.dart (avoids import cycle).

const sensitiveTools = {
  'terminal', 'termux', 'laptop_command', 'write_file', 'open_app',
  'a11y_action', 'sms_list', 'call_log', 'email_search', 'email_read',
};

class ToolCall {
  final String name;
  final Map<String, dynamic> args;
  ToolCall(this.name, this.args);
}

/// Extract a tool call from a model reply, or null if it's a plain answer.
ToolCall? parseToolCall(String reply) {
  final fence = RegExp(r'```tool\s*(\{.*?\})\s*```', dotAll: true)
      .firstMatch(reply);
  String? raw = fence?.group(1);
  if (raw == null) {
    final t = reply.trim();
    if (t.startsWith('{') && t.contains('"tool"')) raw = t;
  }
  if (raw == null) return null;
  try {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final name = j.remove('tool')?.toString();
    if (name == null || name.isEmpty) return null;
    return ToolCall(name, j);
  } catch (_) {
    return null;
  }
}

class AgentTools {
  final Store store;
  AgentTools(this.store);

  String _s(Map<String, dynamic> a, String k, [String d = '']) =>
      a[k]?.toString() ?? d;
  int _i(Map<String, dynamic> a, String k, [int d = 20]) =>
      a[k] is num ? (a[k] as num).toInt() : int.tryParse('${a[k]}') ?? d;

  Future<String> execute(ToolCall call) async {
    final a = call.args;
    try {
      switch (call.name) {
        case 'web_search':
          return await duckDuckGoSearch(_s(a, 'query'));
        case 'deep_research':
          final api = MythosApi(
              baseUrl: await store.baseUrl,
              apiKey: await store.apiKey,
              model: await store.model);
          return await DeepResearch(api: api).run(_s(a, 'query'));
        case 'memory_search':
          final hits = await LongMemory().search(_s(a, 'query'), topK: 15);
          if (hits.isEmpty) return 'مفيش ذكريات مطابقة في الذاكرة الطويلة.';
          return hits
              .map((m) =>
                  '- [${memoryCategories[m.category] ?? m.category} ${m.at.toIso8601String().substring(0, 10)}] ${m.text}')
              .join('\n');
        case 'journal_today':
          final j = await LongMemory().journalAll();
          if (j.isEmpty) return 'اليوميات فاضية لسه.';
          final days = j.keys.toList()..sort((x, y) => y.compareTo(x));
          return days.take(7).map((d) {
            final e = Map<String, dynamic>.from(j[d] as Map? ?? {});
            return '$d: ${e['summary'] ?? '${e['messages'] ?? 0} رسالة، مواضيع: ${(e['topics'] as List?)?.join('؛ ') ?? ''}'}';
          }).join('\n');
        case 'open_url':
          return await _fetchUrl(_s(a, 'url'));
        case 'terminal':
          final r = await Process.run('/system/bin/sh', ['-c', _s(a, 'command')])
              .timeout(const Duration(seconds: 60));
          return 'exit=${r.exitCode}\n${r.stdout}\n${r.stderr}'.trim();
        case 'termux':
          return await PlatformBridge.runTermuxCommand(_s(a, 'command')) ??
              'أُرسل الأمر إلى Termux (المخرجات تظهر هناك)';
        case 'laptop_command':
          final host = await store.laptopHost;
          final port = await store.laptopPort;
          final path = await store.laptopAgentPath;
          final r = await http
              .post(Uri.parse('http://$host:$port$path'),
                  headers: {'Content-Type': 'application/json'},
                  body: jsonEncode({'command': _s(a, 'command')}))
              .timeout(const Duration(seconds: 120));
          return 'HTTP ${r.statusCode}\n${r.body}';
        case 'read_file':
          final f = File(_s(a, 'path'));
          final t = await f.readAsString();
          return t.length > 8000 ? t.substring(0, 8000) : t;
        case 'write_file':
          await File(_s(a, 'path')).writeAsString(_s(a, 'content'));
          return 'اتكتب الملف: ${_s(a, 'path')}';
        case 'list_files':
          final dir = Directory(_s(a, 'path', '/storage/emulated/0'));
          final items = await dir.list().take(100).toList();
          return items
              .map((e) => '${e is Directory ? '📁' : '📄'} ${e.path}')
              .join('\n');
        case 'memory_save':
          await LongMemory()
              .add(_s(a, 'category', 'general'), _s(a, 'text'), source: 'manual');
          return 'اتحفظت في الذاكرة الطويلة 🦚';
        case 'reminder_add':
          final rems = await store.loadReminders();
          rems.add(Reminder(
              id: DateTime.now().microsecondsSinceEpoch.toString(),
              text: _s(a, 'text'),
              when: DateTime.tryParse(_s(a, 'when_iso')) ??
                  DateTime.now().add(const Duration(hours: 1))));
          await store.saveReminders(rems);
          return 'اتضاف التذكير (داخل التطبيق؛ إشعار نظام يحتاج خدمة الخلفية)';
        case 'open_app':
          final ok = await PlatformBridge.launchApp(_s(a, 'package'));
          return ok ? 'اتفتح التطبيق' : 'مش قادر أفتح ${_s(a, 'package')} (مش مثبّت؟)';
        case 'sms_list':
          return await PlatformBridge.smsList(_i(a, 'limit'));
        case 'contacts_search':
          return await PlatformBridge.contactsSearch(_s(a, 'query'));
        case 'calendar_list':
          return await PlatformBridge.calendarList();
        case 'call_log':
          return await PlatformBridge.callLog(_i(a, 'limit'));
        case 'notifications_list':
          return await PlatformBridge.notificationsList();
        case 'email_search':
          return await EmailService(store)
              .search(_s(a, 'query'), limit: _i(a, 'limit', 10));
        case 'email_read':
          return await EmailService(store).read(_i(a, 'uid'));
        case 'speak':
          await PlatformBridge.speak(_s(a, 'text'));
          return 'اتنطق صوتيًا';
        case 'device_info':
          return await PlatformBridge.deviceInfo();
        case 'a11y_action':
          final ok = await PlatformBridge.a11yAction(_s(a, 'action'));
          return ok ? 'اتنفذ الإجراء' : 'خدمة الوصول مش مفعّلة أو الإجراء غير مدعوم';
        default:
          return 'أداة غير معروفة: ${call.name}';
      }
    } catch (e) {
      return 'خطأ في تنفيذ ${call.name}: $e';
    }
  }

  Future<String> _fetchUrl(String url) async {
    final r = await http.get(Uri.parse(url), headers: {
      'User-Agent': 'Mozilla/5.0 (Linux; Android) PeacockMuse/3.0'
    }).timeout(const Duration(seconds: 25));
    var body = r.body
        .replaceAll(RegExp(r'<script.*?</script>', dotAll: true), ' ')
        .replaceAll(RegExp(r'<style.*?</style>', dotAll: true), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (body.length > 6000) body = body.substring(0, 6000);
    return 'HTTP ${r.statusCode}\n$body';
  }
}
