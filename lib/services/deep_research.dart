import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import 'mythos_api.dart';

/// V4 deep research: expand the question into several search queries,
/// search DuckDuckGo for each, fetch the top pages, extract readable
/// text, then synthesize an answer with numbered citations [1]..[n]
/// using Mythos when reachable (extractive fallback otherwise).
/// No API keys. Honest limits: DDG HTML results only, JS-heavy pages
/// may extract poorly, synthesis quality depends on Mythos.
class ResearchSource {
  final String title;
  final String url;
  final String snippet;
  String text = '';
  ResearchSource(this.title, this.url, this.snippet);
}

class DeepResearch {
  final MythosApi? api;
  DeepResearch({this.api});

  static const _ua = 'Mozilla/5.0 (Linux; Android) PeacockMuse/4.0';

  List<String> expandQueries(String q) {
    final t = q.trim();
    return [
      t,
      '$t شرح',
      '$t latest',
      '$t مقارنة مزايا عيوب',
    ];
  }

  String _strip(String s) => s
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#x27;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .trim();

  String _realUrl(String href) {
    // DDG wraps links: //duckduckgo.com/l/?uddg=<encoded>&rut=...
    final m = RegExp(r'uddg=([^&]+)').firstMatch(href);
    if (m != null) return Uri.decodeComponent(m.group(1)!);
    if (href.startsWith('//')) return 'https:$href';
    return href;
  }

  Future<List<ResearchSource>> _search(String query) async {
    final uri = Uri.parse(
        'https://html.duckduckgo.com/html/?q=${Uri.encodeQueryComponent(query)}');
    final resp = await http
        .get(uri, headers: {'User-Agent': _ua})
        .timeout(const Duration(seconds: 20));
    if (resp.statusCode != 200) return [];
    final out = <ResearchSource>[];
    final re = RegExp(
        r'<a[^>]*class="result__a"[^>]*href="([^"]+)"[^>]*>(.*?)</a>.*?class="result__snippet"[^>]*>(.*?)</a>',
        dotAll: true);
    for (final m in re.allMatches(resp.body).take(6)) {
      out.add(ResearchSource(
          _strip(m.group(2)!), _realUrl(m.group(1)!), _strip(m.group(3)!)));
    }
    return out;
  }

  Future<String> _fetchText(String url) async {
    try {
      final r = await http
          .get(Uri.parse(url), headers: {'User-Agent': _ua})
          .timeout(const Duration(seconds: 18));
      if (r.statusCode != 200) return '';
      var body = utf8.decode(r.bodyBytes, allowMalformed: true);
      body = body
          .replaceAll(RegExp(r'<script.*?</script>', dotAll: true), ' ')
          .replaceAll(RegExp(r'<style.*?</style>', dotAll: true), ' ')
          .replaceAll(
              RegExp(r'<(nav|header|footer|aside).*?</\1>', dotAll: true), ' ')
          .replaceAll(RegExp(r'</(p|div|li|h[1-6]|tr)>'), '\n')
          .replaceAll(RegExp(r'<[^>]+>'), ' ');
      body = _strip(body.replaceAll(RegExp(r'[ \t]+'), ' '));
      final lines = body
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.length > 40)
          .toList();
      final text = lines.join('\n');
      return text.length > 3500 ? text.substring(0, 3500) : text;
    } catch (_) {
      return '';
    }
  }

  /// Runs the full pipeline. [onProgress] gets Arabic status lines.
  Future<String> run(String question,
      {void Function(String)? onProgress, int maxSources = 6}) async {
    final queries = expandQueries(question);
    final byUrl = <String, ResearchSource>{};
    for (final q in queries) {
      onProgress?.call('🔎 ببحث: $q');
      try {
        for (final s in await _search(q)) {
          byUrl.putIfAbsent(s.url, () => s);
        }
      } catch (_) {}
    }
    if (byUrl.isEmpty) {
      return '⚠️ البحث العميق ملقاش نتائج ل: $question\nاتأكد من النت وجرّب صياغة تانية.';
    }
    final sources = byUrl.values.take(maxSources).toList();
    for (var i = 0; i < sources.length; i++) {
      onProgress?.call('📄 بقرأ المصدر ${i + 1}/${sources.length}: ${sources[i].title}');
      sources[i].text = await _fetchText(sources[i].url);
    }
    final usable = sources.where((s) => s.text.isNotEmpty || s.snippet.isNotEmpty).toList();
    final refs = StringBuffer('\n\n📚 المصادر:\n');
    for (var i = 0; i < usable.length; i++) {
      refs.writeln('[${i + 1}] ${usable[i].title}\n${usable[i].url}');
    }

    if (api != null) {
      onProgress?.call('🧠 بلخّص وبقارن المصادر بميثوس…');
      final corpus = StringBuffer();
      for (var i = 0; i < usable.length; i++) {
        corpus.writeln(
            '--- مصدر [${i + 1}] ${usable[i].title} (${usable[i].url})\n${usable[i].text.isEmpty ? usable[i].snippet : usable[i].text}\n');
      }
      try {
        final answer = await api!.complete([
          ChatMessage(role: 'user', content: '''
اعمل بحث عميق وجاوب على السؤال ده اعتمادًا على المصادر اللي تحت بس، من غير ما تخترع معلومات.
اكتب: ملخص تنفيذي، النقاط الأساسية، أي تعارض بين المصادر لو موجود، والخلاصة العملية.
حط رقم المصدر بين قوسين مربعين بعد كل معلومة، زي [1] و[2]. جاوب بالعربية المصرية.

السؤال: $question

المصادر:
$corpus
''')
        ]);
        if (answer.trim().isNotEmpty) return '${answer.trim()}$refs';
      } catch (_) {
        // fall through to extractive summary
      }
    }

    // Extractive fallback (model unreachable): snippets + first lines.
    final buf = StringBuffer('🔬 نتائج البحث العميق عن «$question»\n'
        '(تلخيص مباشر من المصادر — ميثوس مش متاح دلوقتي للتركيب)\n');
    for (var i = 0; i < usable.length; i++) {
      final s = usable[i];
      buf.writeln('\n[${i + 1}] ${s.title}');
      buf.writeln(s.snippet);
      if (s.text.isNotEmpty) {
        final first = s.text.split('\n').take(3).join(' ');
        buf.writeln(first.length > 500 ? first.substring(0, 500) : first);
      }
    }
    buf.write(refs);
    return buf.toString();
  }
}
