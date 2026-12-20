import 'package:flutter/material.dart';

import '../services/email_service.dart';
import '../services/store.dart';

/// Gmail/IMAP account: list/search/read + compose/send via SMTP.
/// Credentials are entered by the user and stored only on the phone.
class EmailScreen extends StatefulWidget {
  final Store store;
  const EmailScreen({super.key, required this.store});
  @override
  State<EmailScreen> createState() => _EmailScreenState();
}

class _EmailScreenState extends State<EmailScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _imap = TextEditingController(text: 'imap.gmail.com');
  final _smtp = TextEditingController(text: 'smtp.gmail.com');
  final _query = TextEditingController();
  List<EmailSummary> _list = [];
  String _status = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final a = await widget.store.loadEmailAccount();
    _email.text = a.email;
    _pass.text = a.password;
    _imap.text = a.imapHost;
    _smtp.text = a.smtpHost;
    if (mounted) setState(() {});
  }

  Future<void> _save() => widget.store
      .saveEmailAccount(_email.text, _pass.text, _imap.text, _smtp.text);

  Future<void> _search() async {
    await _save();
    setState(() {
      _busy = true;
      _status = 'جاري الاتصال بـIMAP…';
    });
    try {
      _list = await EmailService(widget.store)
          .searchSummaries(_query.text, limit: 20);
      _status = _list.isEmpty ? 'مفيش نتائج' : '${_list.length} إيميل';
    } catch (e) {
      _status = '⚠️ $e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _read(EmailSummary s) async {
    setState(() => _busy = true);
    String body;
    try {
      body = await EmailService(widget.store).read(s.uid);
    } catch (e) {
      body = '⚠️ $e';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(s.subject.isEmpty ? '(بدون موضوع)' : s.subject),
        content: SingleChildScrollView(child: SelectableText(body)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('قفل')),
        ],
      ),
    );
  }

  Future<void> _compose() async {
    final to = TextEditingController();
    final subject = TextEditingController();
    final body = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('إيميل جديد ✉️'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: to,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(labelText: 'إلى')),
            TextField(
                controller: subject,
                decoration: const InputDecoration(labelText: 'الموضوع')),
            TextField(
                controller: body,
                minLines: 4,
                maxLines: 10,
                decoration: const InputDecoration(labelText: 'النص')),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('ابعت')),
        ],
      ),
    );
    if (ok != true) return;
    await _save();
    setState(() {
      _busy = true;
      _status = 'جاري الإرسال SMTP…';
    });
    try {
      await EmailService(widget.store)
          .send(to: to.text.trim(), subject: subject.text, body: body.text);
      _status = 'اتبعث ✅';
    } catch (e) {
      _status = '⚠️ فشل الإرسال: $e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _field(TextEditingController c, String label,
          {bool obscure = false, bool ltr = true}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          obscureText: obscure,
          textDirection: ltr ? TextDirection.ltr : null,
          decoration:
              InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإيميل ✉️'), actions: [
        IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'إيميل جديد',
            onPressed: _busy ? null : _compose),
      ]),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                  'لـGmail: فعّل التحقق بخطوتين، وبعدين اعمل App Password من '
                  'myaccount.google.com/apppasswords وحطه هنا بدل كلمة سر الحساب '
                  '(كلمة السر العادية مش هتشتغل). البيانات بتتحفظ على موبايلك بس '
                  'ومش مشفرة، فاستخدم App Password تقدر تلغيه أي وقت. '
                  'النموذج يقدر يبحث ويقرأ إيميلك بأدوات email_search وemail_read.'),
            ),
          ),
          const SizedBox(height: 12),
          _field(_email, 'البريد الإلكتروني'),
          _field(_pass, 'App Password', obscure: true),
          _field(_imap, 'IMAP host'),
          _field(_smtp, 'SMTP host'),
          Row(children: [
            Expanded(
                child: TextField(
              controller: _query,
              decoration: const InputDecoration(
                  hintText: 'ابحث في الإيميل… (فاضي = الأحدث)',
                  border: OutlineInputBorder()),
              onSubmitted: (_) => _search(),
            )),
            const SizedBox(width: 8),
            FilledButton.icon(
                onPressed: _busy ? null : _search,
                icon: const Icon(Icons.search),
                label: const Text('بحث')),
          ]),
          if (_busy) const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(_status),
          const Divider(),
          for (final s in _list)
            Card(
              child: ListTile(
                leading: const Icon(Icons.mail_outline),
                title: Text(s.subject.isEmpty ? '(بدون موضوع)' : s.subject,
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text('${s.from}\n${s.date} · UID ${s.uid}',
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                onTap: () => _read(s),
              ),
            ),
        ],
      ),
    );
  }
}
