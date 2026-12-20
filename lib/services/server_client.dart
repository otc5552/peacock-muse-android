import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/models.dart';

/// Client for the Peacock Mythos agent server that runs on the user's laptop
/// (`server/server.js`). The server owns the reach: web search, page reading,
/// headless Chrome, Gmail, Google Calendar, reports and the approval queue.
/// The app is its client: it sends the conversation, gets back the answer plus
/// the tool steps, the source links, the written report paths and any action
/// waiting for the user's tap.

const kServerSystemPrompt = '''
أنت بيكوك ميوز (Peacock Muse)، المساعد الشخصي الذكي للمستخدم.
أنت تعمل بنموذج بيكوك ميثوس 4.4 (Peacock Mythos 4.4) الذي طوّره الدكتور مصطفى أحمد فرغلي إبراهيم،
دكتوراه في تطوير نماذج الذكاء الاصطناعي ومهندس بناء أنظمة معقدة ذكية، من مصر.
جاوب بنفس لغة المستخدم ولهجته (غالبًا العربية المصرية)، باختصار مفيد وودود وذكي.
نفّذ الطلبات مباشرة بدل شرح طويل، وكن صادقًا فيما تستطيع وما لا تستطيع فعله.
''';

String _trimBase(String b) {
  var s = b.trim();
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

/// One tool the server ran during the turn.
class ServerStep {
  final String tool;
  final String status; // running | ok | err | wait
  final String summary;
  ServerStep({required this.tool, required this.status, required this.summary});

  factory ServerStep.fromJson(Map<String, dynamic> j) => ServerStep(
        tool: (j['tool'] ?? '').toString(),
        status: (j['status'] ?? '').toString(),
        summary: (j['summary'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() =>
      {'tool': tool, 'status': status, 'summary': summary};
}

/// An action the server is holding until the user taps.
/// Nothing runs while [status] is 'pending'.
class ServerApproval {
  final String id;
  final String kind; // mail_send | calendar_update | calendar_delete
  final String title;
  final String detail;
  String status; // pending | approved(sent/done) | denied | error

  ServerApproval({
    required this.id,
    required this.kind,
    required this.title,
    required this.detail,
    this.status = 'pending',
  });

  factory ServerApproval.fromJson(Map<String, dynamic> j) => ServerApproval(
        id: (j['id'] ?? '').toString(),
        kind: (j['kind'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        detail: (j['detail'] ?? '').toString(),
        status: (j['status'] ?? 'pending').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'title': title,
        'detail': detail,
        'status': status,
      };

  bool get pending => status == 'pending';
  bool get done => status == 'done' || status == 'sent';
  bool get denied => status == 'denied';
}

/// Answer of one turn on the server.
class ServerReply {
  final String content;
  final List<ServerStep> steps;
  final List<String> sources;
  final List<String> files;
  final List<ServerApproval> approvals;
  ServerReply({
    required this.content,
    required this.steps,
    required this.sources,
    required this.files,
    required this.approvals,
  });

  Map<String, dynamic> toMeta() => {
        'steps': steps.map((s) => s.toJson()).toList(),
        'sources': sources,
        'files': files,
        'approvals': approvals.map((a) => a.toJson()).toList(),
      };
}

/// What the server says it can do right now (GET /health).
class ServerHealth {
  final String name;
  final String version;
  final String model;
  final List<String> tools;
  final bool mailEnabled;
  final String mailAddress;
  final bool calendarEnabled;
  final String calendarAddress;
  final String calendarTimezone;
  final String workspace;

  ServerHealth({
    required this.name,
    required this.version,
    required this.model,
    required this.tools,
    required this.mailEnabled,
    required this.mailAddress,
    required this.calendarEnabled,
    required this.calendarAddress,
    required this.calendarTimezone,
    required this.workspace,
  });

  factory ServerHealth.fromJson(Map<String, dynamic> j) {
    final mail = (j['mail'] as Map?)?.cast<String, dynamic>() ?? {};
    final cal = (j['calendar'] as Map?)?.cast<String, dynamic>() ?? {};
    return ServerHealth(
      name: (j['name'] ?? '').toString(),
      version: (j['version'] ?? '').toString(),
      model: (j['model'] ?? '').toString(),
      tools: ((j['tools'] as List?) ?? []).map((e) => e.toString()).toList(),
      mailEnabled: mail['enabled'] == true,
      mailAddress: (mail['address'] ?? '').toString(),
      calendarEnabled: cal['enabled'] == true,
      calendarAddress: (cal['address'] ?? '').toString(),
      calendarTimezone: (cal['timezone'] ?? '').toString(),
      workspace: (j['workspace'] ?? '').toString(),
    );
  }
}

class ServerClient {
  final String baseUrl;
  final String token;
  ServerClient({required this.baseUrl, required this.token});

  Map<String, String> get _headers => {
        'Content-Type': 'application/json; charset=utf-8',
        if (token.trim().isNotEmpty) 'Authorization': 'Bearer ${token.trim()}',
      };

  Uri _u(String path) => Uri.parse('${_trimBase(baseUrl)}$path');

  String _decode(http.Response r) {
    try {
      return utf8.decode(r.bodyBytes);
    } catch (_) {
      return r.body;
    }
  }

  /// GET /health — no token needed. Returns the live tool list.
  Future<ServerHealth> health() async {
    final r = await http
        .get(_u('/health'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) {
      throw Exception('HTTP ${r.statusCode}: ${_decode(r)}');
    }
    return ServerHealth.fromJson(
        jsonDecode(_decode(r)) as Map<String, dynamic>);
  }

  /// POST /v1/chat/completions — the agent turn with tool steps.
  Future<ServerReply> chat(List<ChatMessage> history,
      {String memoryContext = ''}) async {
    final messages = <Map<String, String>>[
      {
        'role': 'system',
        'content': memoryContext.isEmpty
            ? kServerSystemPrompt
            : '$kServerSystemPrompt\n\nذاكرة المستخدم المحفوظة:\n$memoryContext'
      },
      ...history
          .where((m) => m.role != 'system')
          .map((m) => {'role': m.role, 'content': m.content}),
    ];
    final r = await http
        .post(
          _u('/v1/chat/completions'),
          headers: _headers,
          body: jsonEncode({
            'model': 'peacock-mythos-4.4',
            'messages': messages,
            'stream': false,
            'peacock_agent': true,
          }),
        )
        .timeout(const Duration(minutes: 5));
    final body = _decode(r);
    if (r.statusCode != 200) {
      throw Exception('HTTP ${r.statusCode}: $body');
    }
    final j = jsonDecode(body) as Map<String, dynamic>;
    final choices = (j['choices'] as List?) ?? [];
    final content = choices.isEmpty
        ? ''
        : ((choices.first['message']?['content']) ?? '').toString();
    final pk = (j['peacock'] as Map?)?.cast<String, dynamic>() ?? {};
    return ServerReply(
      content: content,
      steps: ((pk['steps'] as List?) ?? [])
          .map((e) => ServerStep.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      sources:
          ((pk['sources'] as List?) ?? []).map((e) => e.toString()).toList(),
      files: ((pk['files'] as List?) ?? []).map((e) => e.toString()).toList(),
      approvals: ((pk['approvals'] as List?) ?? [])
          .map((e) => ServerApproval.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  /// POST /api/approvals/<id>. `approve: false` sends the deny decision —
  /// the server then runs nothing at all.
  Future<String> decide(String approvalId, {required bool approve}) async {
    final r = await http
        .post(
          _u('/api/approvals/${Uri.encodeComponent(approvalId)}'),
          headers: _headers,
          body: jsonEncode({'decision': approve ? 'approve' : 'deny'}),
        )
        .timeout(const Duration(seconds: 90));
    final body = _decode(r);
    if (r.statusCode != 200) {
      throw Exception('HTTP ${r.statusCode}: $body');
    }
    final j = jsonDecode(body) as Map<String, dynamic>;
    return (j['status'] ?? 'done').toString();
  }

  /// GET /api/approvals — anything still waiting on the server.
  Future<List<ServerApproval>> pending() async {
    final r = await _get('/api/approvals');
    return ((r['approvals'] as List?) ?? [])
        .map((e) => ServerApproval.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<Map<String, dynamic>> _get(String path) async {
    final r = await http
        .get(_u(path), headers: _headers)
        .timeout(const Duration(seconds: 20));
    final body = _decode(r);
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}: $body');
    return jsonDecode(body) as Map<String, dynamic>;
  }
}

/// Arabic labels for the server's tool names.
const kServerToolAr = {
  'web_search': 'بحث في الويب',
  'read_page': 'قراءة صفحة',
  'browse': 'متصفح السيرفر',
  'write_report': 'كتابة تقرير',
  'mail_search': 'بحث في الإيميل',
  'mail_read': 'قراءة إيميل',
  'mail_draft': 'مسودة إيميل',
  'mail_send': 'إرسال إيميل',
  'calendar_list': 'أحداث الكالندر',
  'calendar_free': 'مواعيد فاضية',
  'calendar_create': 'إنشاء حدث',
  'calendar_update': 'تعديل حدث',
  'calendar_delete': 'مسح حدث',
  'create_docx': 'إنشاء وورد',
  'append_docx': 'إضافة على وورد',
  'replace_docx': 'تعديل وورد',
  'create_pptx': 'إنشاء بوربوينت',
  'add_slide': 'إضافة شريحة',
  'create_xlsx': 'إنشاء إكسل',
  'set_cells': 'تعديل إكسل',
  'create_pdf': 'إنشاء PDF',
  'read_document': 'قراءة مستند',
  'zip': 'ضغط ملفات',
  'unzip': 'فك ضغط',
};
