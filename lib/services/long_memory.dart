import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';

/// V4 long-term memory.
/// - Append-only JSONL archive of EVERY message (never deleted by the app;
///   deleting a conversation in the UI only removes it from the list).
/// - Extracted facts (profile/work/daily/preference/people/project) in
///   memories.json, deduplicated, editable/deletable by the user.
/// - Local TF-IDF search with Arabic normalization (no embeddings model,
///   no cloud): relevant memories are injected into the prompt per message.
/// - Daily journal: one entry per day, auto-built from that day's activity,
///   optionally summarized by the model from the memory screen.
/// All data stays on the phone under app documents/peacock_memory/.
class MemoryItem {
  String id;
  String category; // profile|work|daily|preference|people|project|general
  String text;
  String source; // chat|manual|import|journal
  DateTime at;
  int hits;
  MemoryItem({
    required this.id,
    required this.category,
    required this.text,
    this.source = 'chat',
    DateTime? at,
    this.hits = 0,
  }) : at = at ?? DateTime.now();
  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category,
        'text': text,
        'source': source,
        'at': at.toIso8601String(),
        'hits': hits,
      };
  factory MemoryItem.fromJson(Map<String, dynamic> j) => MemoryItem(
        id: j['id']?.toString() ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        category: j['category']?.toString() ?? 'general',
        text: j['text']?.toString() ?? '',
        source: j['source']?.toString() ?? 'chat',
        at: DateTime.tryParse(j['at']?.toString() ?? ''),
        hits: (j['hits'] as num?)?.toInt() ?? 0,
      );
}

const memoryCategories = <String, String>{
  'profile': '👤 عني',
  'work': '💼 شغل',
  'daily': '📅 يومي',
  'preference': '❤️ تفضيلات',
  'people': '👥 ناس',
  'project': '🚀 مشاريع',
  'general': '🧠 عام',
};

String normalizeArabic(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[ً-ٰٟ]'), '')
    .replaceAll('إ', 'ا')
    .replaceAll('أ', 'ا')
    .replaceAll('آ', 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll('ؤ', 'و')
    .replaceAll('ئ', 'ي');

List<String> tokenize(String s) => normalizeArabic(s)
    .split(RegExp(r'[^a-z0-9\u0600-\u06FF]+'))
    .where((t) => t.length > 2)
    .toList();

class LongMemory {
  Directory? _dir;
  List<MemoryItem>? _cache;

  Future<Directory> _d() async {
    if (_dir != null) return _dir!;
    final base = await getApplicationDocumentsDirectory();
    _dir = Directory('${base.path}/peacock_memory');
    if (!await _dir!.exists()) await _dir!.create(recursive: true);
    return _dir!;
  }

  Future<File> _f(String name) async => File('${(await _d()).path}/$name');

  // ---------- never-delete archive ----------
  Future<void> archiveMessage(
      String conversationId, String role, String content) async {
    if (content.trim().isEmpty) return;
    final f = await _f('archive.jsonl');
    await f.writeAsString(
        '${jsonEncode({'conv': conversationId, 'role': role, 'content': content, 'at': DateTime.now().toIso8601String()})}\n',
        mode: FileMode.append);
  }

  Future<int> archiveCount() async {
    final f = await _f('archive.jsonl');
    if (!await f.exists()) return 0;
    return (await f.readAsLines()).where((l) => l.trim().isNotEmpty).length;
  }

  // ---------- facts store ----------
  Future<List<MemoryItem>> all({bool reload = false}) async {
    if (_cache != null && !reload) return _cache!;
    final f = await _f('memories.json');
    if (!await f.exists()) return _cache = [];
    try {
      final list = jsonDecode(await f.readAsString()) as List;
      _cache = list
          .map((e) => MemoryItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      _cache = [];
    }
    return _cache!;
  }

  Future<void> _save() async {
    final f = await _f('memories.json');
    await f.writeAsString(
        jsonEncode((_cache ?? []).map((m) => m.toJson()).toList()));
  }

  /// Add a fact, deduplicated by normalized text. Returns true if new.
  Future<bool> add(String category, String text,
      {String source = 'chat'}) async {
    final t = text.trim();
    if (t.length < 4) return false;
    final items = await all();
    final norm = normalizeArabic(t);
    for (final m in items) {
      if (normalizeArabic(m.text) == norm) {
        m.hits++;
        await _save();
        return false;
      }
    }
    items.add(MemoryItem(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        category: memoryCategories.containsKey(category) ? category : 'general',
        text: t,
        source: source));
    await _save();
    return true;
  }

  Future<void> update(MemoryItem item) async {
    final items = await all();
    final i = items.indexWhere((m) => m.id == item.id);
    if (i >= 0) items[i] = item;
    await _save();
  }

  Future<void> delete(String id) async {
    final items = await all();
    items.removeWhere((m) => m.id == id);
    await _save();
    // Note: archive.jsonl is intentionally untouched (never-delete).
  }

  // ---------- auto extraction from chat ----------
  static final _patterns = <(String, RegExp)>[
    ('profile', RegExp(r'(اسمي|أنا اسمي|انا اسمي|عمري|ساكن|عايش في|من مصر|من محافظة)')),
    ('work', RegExp(r'(شغلي|بشتغل|وظيفتي|مهندس|دكتوراه|شركتي|عميل|عملاء|مرتب|اجتماع شغل)')),
    ('preference', RegExp(r'(بحب|بفضل|بكره|مش بحب|عاوز دايمًا|عاوز دايما|أفضل|افضل)')),
    ('people', RegExp(r'(قابلت|كلمت|صاحبي|أخويا|اخويا|أختي|اختي|مراتي|ابني|بنتي|والدي|والدتي|مديري)')),
    ('project', RegExp(r'(مشروع|تطبيق|بوت|نموذج|بيكوك|ميثوس|حص[ةه]|كودكس|ريبو|مستودع)')),
    ('daily', RegExp(r'(النهارده|النهاردة|امبارح|بكره|بكرة|رحت|جيت|اشتريت|دفعت|سددت|تعبت|نمت|صحيت)')),
  ];

  /// Extract durable facts from a user message. Heuristic, on-device:
  /// sentences matching category signals are stored verbatim (the user's
  /// own words), plus the full message as a daily episodic entry when it
  /// is substantive. Returns how many new facts were stored.
  Future<int> extractFromUserMessage(String text) async {
    var added = 0;
    final sentences = text
        .split(RegExp(r'[.!؟?\n،,؛;]+'))
        .map((s) => s.trim())
        .where((s) => s.length >= 8)
        .toList();
    for (final s in sentences) {
      for (final (cat, re) in _patterns) {
        if (re.hasMatch(s)) {
          if (await add(cat, s)) added++;
          break;
        }
      }
    }
    // Episodic: keep substantive messages so nothing is forgotten.
    if (text.trim().length >= 25 && sentences.length > 1) {
      final day = DateTime.now().toIso8601String().substring(0, 10);
      if (await add('daily', '[$day] ${text.trim()}')) added++;
    }
    await _touchJournal(text);
    return added;
  }

  // ---------- TF-IDF search / RAG ----------
  Future<List<MemoryItem>> search(String query, {int topK = 12}) async {
    final items = await all();
    if (items.isEmpty) return [];
    final qTokens = tokenize(query).toSet();
    if (qTokens.isEmpty) return [];
    final docs = items.map((m) => tokenize('${m.category} ${m.text}')).toList();
    final df = <String, int>{};
    for (final d in docs) {
      for (final t in d.toSet()) df[t] = (df[t] ?? 0) + 1;
    }
    final scored = <(double, MemoryItem)>[];
    for (var i = 0; i < items.length; i++) {
      final tf = <String, int>{};
      for (final t in docs[i]) tf[t] = (tf[t] ?? 0) + 1;
      var score = 0.0;
      for (final t in qTokens) {
        if (!tf.containsKey(t)) continue;
        final idf = math.log((items.length + 1) / ((df[t] ?? 0) + 1)) + 1;
        score += (1 + math.log(tf[t]!)) * idf;
      }
      // Slight recency + reuse boost; profile facts always relevant.
      final ageDays = DateTime.now().difference(items[i].at).inDays;
      score *= 1 + 0.3 / (1 + ageDays / 30) + items[i].hits * 0.02;
      if (items[i].category == 'profile') score += 0.5;
      if (score > 0) scored.add((score, items[i]));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return scored.take(topK).map((e) => e.$2).toList();
  }

  /// Context block injected into the system prompt for a user message:
  /// all profile facts (who the user is) + TF-IDF-relevant memories.
  Future<String> contextFor(String query) async {
    final items = await all();
    if (items.isEmpty) return '';
    final profile = items.where((m) => m.category == 'profile').take(10);
    final relevant = await search(query);
    final seen = <String>{};
    final lines = <String>[];
    for (final m in [...profile, ...relevant]) {
      if (!seen.add(m.id)) continue;
      lines.add(
          '- [${memoryCategories[m.category] ?? m.category} ${m.at.toIso8601String().substring(0, 10)}] ${m.text}');
    }
    return lines.join('\n');
  }

  // ---------- daily journal ----------
  Future<Map<String, dynamic>> _journal() async {
    final f = await _f('journal.json');
    if (!await f.exists()) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(await f.readAsString()));
    } catch (_) {
      return {};
    }
  }

  Future<void> _touchJournal(String userText) async {
    final j = await _journal();
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final entry = Map<String, dynamic>.from(j[day] as Map? ?? {});
    entry['messages'] = ((entry['messages'] as num?)?.toInt() ?? 0) + 1;
    final topics = (entry['topics'] as List?)?.cast<String>() ?? <String>[];
    final t = userText.trim();
    if (t.length >= 8 && topics.length < 20) {
      topics.add(t.length > 90 ? '${t.substring(0, 90)}…' : t);
    }
    entry['topics'] = topics;
    j[day] = entry;
    await (await _f('journal.json')).writeAsString(jsonEncode(j));
  }

  Future<Map<String, dynamic>> journalAll() => _journal();

  Future<void> saveJournalSummary(String day, String summary) async {
    final j = await _journal();
    final entry = Map<String, dynamic>.from(j[day] as Map? ?? {});
    entry['summary'] = summary;
    j[day] = entry;
    await (await _f('journal.json')).writeAsString(jsonEncode(j));
    await add('daily', 'ملخص يوم $day: $summary', source: 'journal');
  }

  // ---------- export / import ----------
  Future<String> exportTo(String path) async {
    final data = {
      'app': 'Peacock Muse',
      'version': 4,
      'exported_at': DateTime.now().toIso8601String(),
      'memories': (await all()).map((m) => m.toJson()).toList(),
      'journal': await _journal(),
    };
    await File(path).writeAsString(jsonEncode(data));
    return path;
  }

  Future<int> importFrom(String path) async {
    final data = jsonDecode(await File(path).readAsString());
    var added = 0;
    for (final e in (data['memories'] as List? ?? [])) {
      final m = MemoryItem.fromJson(Map<String, dynamic>.from(e));
      if (await add(m.category, m.text, source: 'import')) added++;
    }
    return added;
  }
}
