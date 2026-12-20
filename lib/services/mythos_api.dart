import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/models.dart';

const kSystemPrompt = '''
أنت بيكوك ميوز (Peacock Muse)، المساعد الشخصي الذكي للمستخدم.
أنت تعمل بنموذج بيكوك ميثوس 4.4 (Peacock Mythos 4.4) الذي طوّره الدكتور مصطفى أحمد فرغلي إبراهيم،
دكتوراه في تطوير نماذج الذكاء الاصطناعي ومهندس بناء أنظمة معقدة ذكية، من مصر.
لو سألك أحد من أنت أو من صنعك، عرّف نفسك بهذه الهوية. لا تدّعِ أنك نموذج آخر.
جاوب بنفس لغة المستخدم ولهجته (غالبًا العربية المصرية)، باختصار مفيد وودود وذكي.
نفّذ الطلبات مباشرة بدل شرح طويل، وكن صادقًا فيما تستطيع وما لا تستطيع فعله.
''';

class MythosApi {
  final String baseUrl;
  final String apiKey;
  final String model;
  MythosApi({required this.baseUrl, required this.apiKey, required this.model});

  String get _endpoint {
    var b = baseUrl.trim();
    while (b.endsWith('/')) b = b.substring(0, b.length - 1);
    return '$b/chat/completions';
  }

  /// Streaming chat completion (OpenAI-compatible SSE).
  /// Yields text deltas as they arrive from llama-server / any compatible API.
  Stream<String> streamChat(List<ChatMessage> history,
      {String memoryContext = ''}) async* {
    final messages = <Map<String, String>>[
      {
        'role': 'system',
        'content': memoryContext.isEmpty
            ? kSystemPrompt
            : '$kSystemPrompt\n\nذاكرة المستخدم المحفوظة:\n$memoryContext'
      },
      ...history
          .where((m) => m.role != 'system')
          .map((m) => {'role': m.role, 'content': m.content}),
    ];
    final req = http.Request('POST', Uri.parse(_endpoint))
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({
        'model': model,
        'messages': messages,
        'stream': true,
        'temperature': 0.7,
        'max_tokens': 2048,
      });
    if (apiKey.isNotEmpty) req.headers['Authorization'] = 'Bearer $apiKey';

    final client = http.Client();
    try {
      final resp = await client.send(req).timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) {
        final body = await resp.stream.bytesToString();
        throw Exception('HTTP ${resp.statusCode}: $body');
      }
      var buffer = '';
      await for (final chunk in resp.stream.transform(utf8.decoder)) {
        buffer += chunk;
        while (buffer.contains('\n')) {
          final idx = buffer.indexOf('\n');
          final line = buffer.substring(0, idx).trim();
          buffer = buffer.substring(idx + 1);
          if (!line.startsWith('data:')) continue;
          final data = line.substring(5).trim();
          if (data == '[DONE]') return;
          try {
            final json = jsonDecode(data) as Map<String, dynamic>;
            final choices = json['choices'] as List?;
            if (choices == null || choices.isEmpty) continue;
            final delta = choices.first['delta'] as Map<String, dynamic>?;
            final content = delta?['content'] as String?;
            if (content != null && content.isNotEmpty) yield content;
          } catch (_) {
            // ignore partial / keep-alive lines
          }
        }
      }
    } finally {
      client.close();
    }
  }

  Future<bool> ping() async {
    var b = baseUrl.trim();
    while (b.endsWith('/')) b = b.substring(0, b.length - 1);
    try {
      final resp = await http
          .get(Uri.parse('$b/models'),
              headers: apiKey.isEmpty
                  ? {}
                  : {'Authorization': 'Bearer $apiKey'})
          .timeout(const Duration(seconds: 10));
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}

/// Simple web search via DuckDuckGo HTML (no API key).
Future<String> duckDuckGoSearch(String query) async {
  final uri = Uri.parse(
      'https://html.duckduckgo.com/html/?q=${Uri.encodeQueryComponent(query)}');
  final resp = await http.get(uri, headers: {
    'User-Agent': 'Mozilla/5.0 (Linux; Android) PeacockMuse/1.0'
  }).timeout(const Duration(seconds: 20));
  if (resp.statusCode != 200) {
    throw Exception('بحث الويب فشل: HTTP ${resp.statusCode}');
  }
  final html = resp.body;
  final results = <String>[];
  final linkRe = RegExp(
      r'class="result__a"[^>]*>(.*?)</a>.*?class="result__snippet"[^>]*>(.*?)</a>',
      dotAll: true);
  String strip(String s) => s
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#x27;', "'")
      .trim();
  for (final m in linkRe.allMatches(html).take(5)) {
    results.add('• ${strip(m.group(1)!)}\n${strip(m.group(2)!)}');
  }
  if (results.isEmpty) return 'مفيش نتائج واضحة لبحث: $query';
  return results.join('\n\n');
}
