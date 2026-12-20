import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/agent_tools.dart';
import '../services/deep_research.dart';
import '../services/long_memory.dart';
import '../services/mythos_api.dart';
import '../services/platform_bridge.dart';
import '../services/platform_caps.dart';
import '../services/server_client.dart';
import '../services/store.dart';

class ChatScreen extends StatefulWidget {
  final Store store;
  final Conversation conversation;
  final VoidCallback onChanged;
  final String? initialText;
  const ChatScreen(
      {super.key,
      required this.store,
      required this.conversation,
      required this.onChanged,
      this.initialText});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;
  String _liveStatus = '';

  @override
  void initState() {
    super.initState();
    if (widget.initialText != null) _input.text = widget.initialText!;
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
      // الرد + كارت الموافقة بيطولوا بعد أول frame، فبننزل تاني بعد لحظة
      Future.delayed(const Duration(milliseconds: 350), () {
        if (mounted && _scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    _input.clear();
    final conv = widget.conversation;
    setState(() {
      conv.messages.add(ChatMessage(role: 'user', content: text));
      if (conv.title == 'محادثة جديدة') {
        conv.title = text.length > 40 ? '${text.substring(0, 40)}…' : text;
      }
      _busy = true;
    });
    widget.onChanged();
    _scrollDown();
    // V4: never-delete archive + auto fact extraction + journal,
    // whichever backend (server or local Mythos) answers.
    final mem = LongMemory();
    await mem.archiveMessage(conv.id, 'user', text);
    await mem.extractFromUserMessage(text);

    // بحث عميق بأمر صريح (محلي، بالمصادر)
    if (text.startsWith('بحث عميق ') || text.startsWith('/research ')) {
      final q = text.replaceFirst(RegExp(r'^(بحث عميق |/research )'), '');
      final status = ChatMessage(role: 'assistant', content: '🔬 ببدأ البحث العميق…');
      setState(() => conv.messages.add(status));
      try {
        final api = MythosApi(baseUrl: await widget.store.baseUrl, apiKey: await widget.store.apiKey, model: await widget.store.model);
        final r = await DeepResearch(api: api).run(q, onProgress: (st) {
          if (mounted) setState(() => status.content = st);
        });
        status.content = r;
        await mem.archiveMessage(conv.id, 'assistant', r);
      } catch (e) {
        status.content = '⚠️ البحث العميق فشل: $e';
      }
      setState(() => _busy = false);
      widget.onChanged();
      _scrollDown();
      return;
    }

    // لو فيه سيرفر ميثوس مضبوط، الشات بيروح عليه: هو اللي عنده الأدوات
    // والبحث والإيميل والكالندر والموافقات.
    final serverUrl = (await widget.store.serverUrl).trim();
    if (serverUrl.isNotEmpty) {
      await _sendViaServer(conv, serverUrl, text, mem);
      return;
    }

    // أدوات بسيطة بأوامر صريحة (شغل محلي على الموبايل)
    if (text.startsWith('ابحث ') || text.startsWith('/search ')) {
      final q = text.replaceFirst(RegExp(r'^(ابحث |/search )'), '');
      try {
        final r = await duckDuckGoSearch(q);
        setState(() =>
            conv.messages.add(ChatMessage(role: 'assistant', content: '🔎 نتائج البحث عن «$q»:\n\n$r')));
      } catch (e) {
        setState(() => conv.messages
            .add(ChatMessage(role: 'assistant', content: '⚠️ $e')));
      }
      setState(() => _busy = false);
      widget.onChanged();
      _scrollDown();
      return;
    }
    if (text.startsWith('افتكر ') || text.startsWith('تذكر ')) {
      final note = text.replaceFirst(RegExp(r'^(افتكر |تذكر )'), '');
      final notes = await widget.store.loadNotes();
      notes.add(Note(
          id: DateTime.now().microsecondsSinceEpoch.toString(), text: note));
      await widget.store.saveNotes(notes);
      setState(() => conv.messages.add(ChatMessage(
          role: 'assistant', content: 'تمام، حفظتها في ذاكرتي 🦚')));
      setState(() => _busy = false);
      widget.onChanged();
      _scrollDown();
      return;
    }

    final reply = ChatMessage(role: 'assistant', content: '');
    setState(() => conv.messages.add(reply));
    try {
      final memory = await mem.contextFor(text);
      final api = MythosApi(
        baseUrl: await widget.store.baseUrl,
        apiKey: await widget.store.apiKey,
        model: await widget.store.model,
      );
      final tools = AgentTools(widget.store);
      final autoApprove = await widget.store.autoApprove;
      // V3 agent loop: model may request tools (JSON protocol), app runs
      // them and feeds results back, up to 5 rounds.
      for (var round = 0; round < 5; round++) {
        final history = conv.messages.sublist(0, conv.messages.length - 1);
        final answer = await api.complete(history, memoryContext: memory);
        final call = parseToolCall(answer);
        if (call == null) {
          reply.content = answer.isEmpty ? '(رد فارغ من النموذج)' : answer;
          break;
        }
        var approved = true;
        if (sensitiveTools.contains(call.name) && !autoApprove && mounted) {
          approved = await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(
                  title: Text('تنفيذ أداة: ${call.name}'),
                  content: Text('${call.args}\n\nتوافق؟ (تقدر تفعّل الموافقة التلقائية من الأدوات ← الوكيل)'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('لا')),
                    FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('نفّذ')),
                  ],
                ),
              ) ??
              false;
        }
        setState(() => reply.content =
            '🛠️ ${call.name} ${approved ? '…' : '(اترفضت)'}');
        _scrollDown();
        final result = approved
            ? await tools.execute(call)
            : 'المستخدم رفض تنفيذ الأداة.';
        conv.messages.insert(
            conv.messages.length - 1,
            ChatMessage(
                role: 'user',
                content: '[نتيجة الأداة ${call.name}]\n$result'));
        widget.onChanged();
        if (round == 4) {
          reply.content = 'وصلت لحد جولات الأدوات. آخر نتيجة:\n$result';
        }
      }
    } catch (e) {
      reply.content =
          '⚠️ مش قادر أوصل لميثوس على اللاب.\n$e\n\nاتأكد إن اللاب شغال، وPeacock Bridge شغال، والعنوان في الإعدادات صح، وإن الموبايل واللاب على نفس شبكة Tailscale.';
    }
    setState(() => _busy = false);
    widget.onChanged();
    _scrollDown();
  }

  /// جولة كاملة على سيرفر بيكوك ميثوس: الرد + خطوات الأدوات + المصادر
  /// + التقرير + طلبات الموافقة.
  Future<void> _sendViaServer(
      Conversation conv, String serverUrl, String text, LongMemory mem) async {
    final reply = ChatMessage(role: 'assistant', content: '');
    setState(() {
      conv.messages.add(reply);
      _liveStatus = 'ببعت الطلب للسيرفر…';
    });
    _scrollDown();
    try {
      final memory = await mem.contextFor(text);
      final client = ServerClient(
          baseUrl: serverUrl, token: await widget.store.serverToken);
      final history = conv.messages
          .sublist(0, conv.messages.length - 1)
          .where((m) => m.role != 'system')
          .toList();
      setState(() => _liveStatus = 'السيرفر بيشتغل على طلبك…');
      final r = await client.chat(history, memoryContext: memory);
      setState(() {
        reply.content =
            r.content.isEmpty ? '(السيرفر رجع رد فاضي)' : r.content;
        reply.meta = r.toMeta();
        _liveStatus = '';
      });
      await mem.archiveMessage(conv.id, 'assistant', reply.content);
    } catch (e) {
      setState(() {
        _liveStatus = '';
        reply.content = '⚠️ مش قادر أوصل لسيرفر بيكوك ميثوس.\n$e\n\n'
            'اتأكد إن server.js شغال على اللاب، والنفق مفتوح، والعنوان والتوكن في الإعدادات صح.';
      });
    }
    setState(() => _busy = false);
    widget.onChanged();
    _scrollDown();
  }

  Widget _stepChip(ServerStep s) {
    IconData icon;
    Color color;
    switch (s.status) {
      case 'ok':
        icon = Icons.check_circle;
        color = Colors.green;
        break;
      case 'err':
        icon = Icons.error;
        color = Colors.red;
        break;
      case 'wait':
        icon = Icons.hourglass_top;
        color = Colors.orange;
        break;
      default:
        icon = Icons.sync;
        color = Colors.blueGrey;
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            '${kServerToolAr[s.tool] ?? s.tool}'
            '${s.summary.isEmpty ? '' : ' — ${s.summary}'}',
            style: const TextStyle(fontSize: 12),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ]),
    );
  }

  /// خطوات الأدوات + المصادر + التقارير + كروت الموافقة تحت رد السيرفر.
  Widget _metaBlock(ChatMessage m) {
    final meta = m.meta;
    if (meta == null) return const SizedBox.shrink();
    final steps = ((meta['steps'] as List?) ?? [])
        .map((e) => ServerStep.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final sources =
        ((meta['sources'] as List?) ?? []).map((e) => e.toString()).toList();
    final files =
        ((meta['files'] as List?) ?? []).map((e) => e.toString()).toList();
    final approvals = ((meta['approvals'] as List?) ?? [])
        .map((e) => ServerApproval.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    if (steps.isEmpty && sources.isEmpty && files.isEmpty && approvals.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant, width: 0.6),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (steps.isNotEmpty) ...[
          Text('الخطوات اللي عملها (${steps.length})',
              style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          for (final s in steps) _stepChip(s),
        ],
        if (sources.isNotEmpty) ...[
          const SizedBox(height: 6),
          const Text('المصادر',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          for (final u in sources.take(8))
            SelectableText('• $u', style: const TextStyle(fontSize: 11)),
        ],
        if (files.isNotEmpty) ...[
          const SizedBox(height: 6),
          const Text('تقرير على اللاب',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          for (final f in files)
            SelectableText('📄 $f', style: const TextStyle(fontSize: 11)),
        ],
        if (approvals.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final a in approvals)
            ApprovalCard(
              key: ValueKey('approval-card-${a.id}'),
              store: widget.store,
              serverUrl: (m.meta?['server_url'] ?? '').toString(),
              approval: a,
              onStatus: (status) {
                // الحالة بتتحفظ في meta كمان، وإلا أي rebuild بيعمل كارت جديد
                // من الـ JSON القديم ويرجّعه pending تاني.
                a.status = status;
                final raw = (meta['approvals'] as List?) ?? [];
                for (final e in raw) {
                  if (e is Map && e['id'] == a.id) e['status'] = status;
                }
                widget.onChanged();
                if (mounted) setState(() {});
              },
            ),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final msgs = widget.conversation.messages;
    return Scaffold(
      appBar: AppBar(title: Text(widget.conversation.title)),
      body: Column(
        children: [
          Expanded(
            child: msgs.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'أهلًا بيك 🦚\nأنا بيكوك ميوز، شغال بنموذج بيكوك ميثوس 4.4 على لابك.\nاسألني أي حاجة، أو اطلب تنفيذ: بحث، ملفات، إيميل، كالندر…\n(ضغطة طويلة على ردي = نطق صوتي)',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                    itemCount: msgs.length,
                    itemBuilder: (_, i) {
                      final m = msgs[i];
                      final isUser = m.role == 'user';
                      return Column(
                        crossAxisAlignment: isUser
                            ? CrossAxisAlignment.start
                            : CrossAxisAlignment.end,
                        children: [
                          Align(
                            alignment: isUser
                                ? Alignment.centerLeft
                                : Alignment.centerRight,
                            child: Container(
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.of(context).size.width * 0.82),
                              decoration: BoxDecoration(
                                color: isUser
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: GestureDetector(
                                onLongPress: isUser
                                    ? null
                                    : () => PlatformBridge.speak(m.content),
                                child: SelectableText(
                                  m.content.isEmpty && _busy ? '…' : m.content,
                                  style: TextStyle(
                                      color: isUser
                                          ? Theme.of(
                                                  context)
                                              .colorScheme
                                              .onPrimary
                                          : null),
                                ),
                              ),
                            ),
                          ),
                          if (!isUser) _metaBlock(m),
                        ],
                      );
                    },
                  ),
          ),
          if (_busy)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(_liveStatus.isEmpty ? '…' : _liveStatus,
                        style: const TextStyle(fontSize: 12))),
              ]),
            ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('chat-input'),
                      controller: _input,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'اكتب رسالتك…',
                        border: OutlineInputBorder(
                            borderRadius:
                                BorderRadius.all(Radius.circular(24))),
                        contentPadding: EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                      ),
                    ),
                  ),
                  if (PlatformCaps.hasVoiceInput)
                    IconButton(
                      tooltip: 'إدخال صوتي',
                      onPressed: _busy
                        ? null
                          : () async {
                              final t = await PlatformBridge.voiceInput();
                              if (t != null && t.isNotEmpty) {
                                setState(() => _input.text = t);
                              }
                            },
                      icon: const Icon(Icons.mic),
                    ),
                  IconButton.filled(
                    key: const Key('chat-send'),
                    onPressed: _busy ? null : _send,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// كارت الموافقة: السيرفر بيوقف أي إجراء بيبعت أو بيمسح أو بيغيّر حاجة
/// لحد ما المستخدم يدوس «موافق». «رفض» مش بينفّذ أي حاجة خالص.
class ApprovalCard extends StatefulWidget {
  final Store store;
  final String serverUrl;
  final ServerApproval approval;
  final void Function(String status) onStatus;
  const ApprovalCard(
      {super.key,
      required this.store,
      required this.serverUrl,
      required this.approval,
      required this.onStatus});

  @override
  State<ApprovalCard> createState() => _ApprovalCardState();
}

class _ApprovalCardState extends State<ApprovalCard> {
  bool _working = false;
  String? _error;

  String get _approveLabel {
    switch (widget.approval.kind) {
      case 'mail_send':
        return 'موافق وأبعت';
      case 'calendar_delete':
        return 'موافق وامسح';
      case 'calendar_update':
        return 'موافق وعدّل';
      default:
        return 'موافق';
    }
  }

  String get _doneLabel {
    switch (widget.approval.kind) {
      case 'mail_send':
        return 'اتبعت ✅';
      case 'calendar_delete':
        return 'اتمسح ✅';
      case 'calendar_update':
        return 'اتعدّل ✅';
      default:
        return 'اتنفذ ✅';
    }
  }

  Future<void> _decide(bool approve) async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final url = widget.serverUrl.trim().isEmpty
          ? await widget.store.serverUrl
          : widget.serverUrl;
      final status = await ServerClient(
              baseUrl: url, token: await widget.store.serverToken)
          .decide(widget.approval.id, approve: approve);
      setState(() => widget.approval.status = status);
      widget.onStatus(status);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.approval;
    final scheme = Theme.of(context).colorScheme;
    final done = a.done;
    final denied = a.denied;
    final borderColor = done
        ? Colors.green
        : denied
            ? scheme.error
            : Colors.orange;
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: done
            ? Colors.green.withOpacity(0.08)
            : denied
                ? scheme.error.withOpacity(0.08)
                : Colors.orange.withOpacity(0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1.2),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(
              done
                  ? Icons.check_circle
                  : denied
                      ? Icons.block
                      : Icons.lock_clock,
              size: 18,
              color: borderColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text('محتاج موافقتك: ${a.title}',
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.bold)),
          ),
        ]),
        const SizedBox(height: 6),
        SelectableText(a.detail,
            style: const TextStyle(fontSize: 12, height: 1.35)),
        const SizedBox(height: 10),
        if (a.pending)
          Row(children: [
            Expanded(
              child: FilledButton(
                key: Key('approval-approve-${a.id}'),
                onPressed: _working ? null : () => _decide(true),
                child: _working
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(_approveLabel),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                key: Key('approval-reject-${a.id}'),
                onPressed: _working ? null : () => _decide(false),
                child: const Text('رفض'),
              ),
            ),
          ])
        else
          Text(
            done
                ? _doneLabel
                : denied
                    ? 'اترفض — مفيش حاجة اتنفذت'
                    : 'الحالة: ${a.status}',
            key: Key('approval-state-${a.id}'),
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: borderColor),
          ),
        if (_error != null) ...[
          const SizedBox(height: 6),
          Text('⚠️ $_error',
              style: TextStyle(fontSize: 11, color: scheme.error)),
        ],
      ]),
    );
  }
}
