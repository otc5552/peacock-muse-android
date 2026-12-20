import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/agent_tools.dart';
import '../services/mythos_api.dart';
import '../services/platform_bridge.dart';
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

    // أدوات بسيطة بأوامر صريحة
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
      final notes = await widget.store.loadNotes();
      final memory = notes.map((n) => '- ${n.text}').join('\n');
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
                        'أهلًا بيك 🦚\nأنا بيكوك ميوز، شغال بنموذج بيكوك ميثوس 4.4 على لابك.\nاسألني أي حاجة، أو اطلب تنفيذ: بحث، ملفات، ترمينال، أوامر لاب، إيميل…\n(ضغطة طويلة على ردي = نطق صوتي)',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    itemCount: msgs.length,
                    itemBuilder: (_, i) {
                      final m = msgs[i];
                      final isUser = m.role == 'user';
                      return Align(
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
                                    ? Theme.of(context).colorScheme.onPrimary
                                    : null),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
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
