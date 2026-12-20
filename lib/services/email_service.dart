import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/models.dart';
import 'store.dart';

/// Minimal IMAP (SSL 993) + SMTP (implicit TLS 465) client over dart:io —
/// no third-party mail dependency, so it builds on Flutter 3.24.5 as-is.
/// Credentials come only from the user's own settings, stored locally in
/// SharedPreferences (NOT encrypted — use a Gmail App Password, never the
/// main account password; see the email screen instructions).

class EmailSummary {
  final int uid;
  final String from, subject, date;
  EmailSummary(this.uid, this.from, this.subject, this.date);
  @override
  String toString() => 'UID $uid | $date\nمن: $from\nالموضوع: $subject';
}

class _LineConn {
  final SecureSocket socket;
  final _buf = StringBuffer();
  final _waiters = <Completer<String>>[];
  late StreamSubscription _sub;
  _LineConn(this.socket) {
    _sub = socket
        .map((b) => utf8.decode(b, allowMalformed: true))
        .listen((chunk) {
      _buf.write(chunk);
      _pump();
    }, onError: (_) {}, onDone: _pump);
  }
  void _pump() {
    while (_waiters.isNotEmpty) {
      final s = _buf.toString();
      final idx = s.indexOf('\n');
      if (idx < 0) return;
      final line = s.substring(0, idx).replaceAll('\r', '');
      _buf.clear();
      _buf.write(s.substring(idx + 1));
      _waiters.removeAt(0).complete(line);
    }
  }

  Future<String> line() {
    final c = Completer<String>();
    _waiters.add(c);
    _pump();
    return c.future.timeout(const Duration(seconds: 30));
  }

  void send(String s) => socket.write('$s\r\n');
  Future<void> close() async {
    await _sub.cancel();
    socket.destroy();
  }
}

class EmailService {
  final Store store;
  EmailService(this.store);

  Future<EmailAccount> account() => store.loadEmailAccount();

  String _q(String s) => '"${s.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';

  Future<_LineConn> _imapLogin(EmailAccount a) async {
    final socket = await SecureSocket.connect(a.imapHost, a.imapPort,
        timeout: const Duration(seconds: 20));
    final c = _LineConn(socket);
    await c.line(); // greeting
    c.send('a1 LOGIN ${_q(a.email)} ${_q(a.password)}');
    while (true) {
      final l = await c.line();
      if (l.startsWith('a1 OK')) break;
      if (l.startsWith('a1 NO') || l.startsWith('a1 BAD')) {
        await c.close();
        throw Exception('فشل تسجيل دخول IMAP: $l\n'
            'لـGmail لازم App Password (مش كلمة سر الحساب) وتفعيل IMAP.');
      }
    }
    c.send('a2 SELECT INBOX');
    while (true) {
      final l = await c.line();
      if (l.startsWith('a2 OK')) break;
      if (l.startsWith('a2 NO') || l.startsWith('a2 BAD')) {
        await c.close();
        throw Exception('تعذر فتح INBOX: $l');
      }
    }
    return c;
  }

  Future<List<String>> _cmd(_LineConn c, String tag, String cmd) async {
    c.send('$tag $cmd');
    final lines = <String>[];
    while (true) {
      final l = await c.line();
      if (l.startsWith('$tag OK')) return lines;
      if (l.startsWith('$tag NO') || l.startsWith('$tag BAD')) {
        throw Exception('IMAP $cmd فشل: $l');
      }
      lines.add(l);
    }
  }

  String _decodeHeader(String s) {
    // RFC2047 encoded-words (=?UTF-8?B?...?= / ?Q?)
    return s.replaceAllMapped(
        RegExp(r'=\?[^?]+\?([BQbq])\?([^?]*)\?='), (m) {
      try {
        if (m.group(1)!.toUpperCase() == 'B') {
          return utf8.decode(base64Decode(m.group(2)!), allowMalformed: true);
        }
        final q = m.group(2)!.replaceAll('_', ' ');
        final bytes = <int>[];
        for (var i = 0; i < q.length; i++) {
          if (q[i] == '=' && i + 2 < q.length) {
            bytes.add(int.parse(q.substring(i + 1, i + 3), radix: 16));
            i += 2;
          } else {
            bytes.add(q.codeUnitAt(i));
          }
        }
        return utf8.decode(bytes, allowMalformed: true);
      } catch (_) {
        return m.group(0)!;
      }
    });
  }

  /// Search INBOX (subject/from/body via IMAP SEARCH TEXT; empty = recent).
  Future<List<EmailSummary>> searchSummaries(String query,
      {int limit = 10}) async {
    final a = await account();
    if (!a.configured) {
      throw Exception('الإيميل مش مضبوط — افتح الأدوات ← الإيميل وحط حسابك وApp Password.');
    }
    final c = await _imapLogin(a);
    try {
      final criteria =
          query.trim().isEmpty ? 'ALL' : 'TEXT ${_q(query.trim())}';
      final searchLines = await _cmd(c, 'a3', 'UID SEARCH $criteria');
      final uids = <int>[];
      for (final l in searchLines) {
        if (l.contains('SEARCH')) {
          uids.addAll(l
              .split(RegExp(r'\s+'))
              .map(int.tryParse)
              .whereType<int>());
        }
      }
      final take = uids.reversed.take(limit).toList();
      if (take.isEmpty) return [];
      final fetchLines = await _cmd(c, 'a4',
          'UID FETCH ${take.join(',')} (UID BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)])');
      final out = <EmailSummary>[];
      var uid = 0;
      var from = '', subject = '', date = '';
      void flush() {
        if (uid > 0) out.add(EmailSummary(uid, from, subject, date));
        from = subject = date = '';
      }

      for (final l in fetchLines) {
        final m = RegExp(r'UID (\d+)').firstMatch(l);
        if (l.startsWith('* ') && m != null) {
          flush();
          uid = int.parse(m.group(1)!);
        } else if (l.toLowerCase().startsWith('from:')) {
          from = _decodeHeader(l.substring(5).trim());
        } else if (l.toLowerCase().startsWith('subject:')) {
          subject = _decodeHeader(l.substring(8).trim());
        } else if (l.toLowerCase().startsWith('date:')) {
          date = l.substring(5).trim();
        }
      }
      flush();
      out.sort((x, y) => y.uid.compareTo(x.uid));
      return out;
    } finally {
      c.send('a9 LOGOUT');
      await c.close();
    }
  }

  Future<String> search(String query, {int limit = 10}) async {
    final list = await searchSummaries(query, limit: limit);
    if (list.isEmpty) return 'مفيش إيميلات مطابقة لـ«$query»';
    return list.join('\n\n');
  }

  /// Read one message by UID (headers + text body, truncated).
  Future<String> read(int uid) async {
    final a = await account();
    if (!a.configured) throw Exception('الإيميل مش مضبوط في شاشة الإيميل.');
    final c = await _imapLogin(a);
    try {
      final lines = await _cmd(c, 'a3',
          'UID FETCH $uid (BODY.PEEK[HEADER.FIELDS (FROM TO SUBJECT DATE)] BODY.PEEK[TEXT])');
      var text = lines.join('\n');
      text = text
          .replaceAll(RegExp(r'^\* \d+ FETCH.*$', multiLine: true), '')
          .replaceAll(RegExp(r'^\)\s*$', multiLine: true), '')
          .replaceAll(RegExp(r'=\r?\n'), '')
          .trim();
      // Best-effort quoted-printable / base64 body cleanup stays readable
      // for plain-text mail; HTML mail shows markup stripped lightly.
      text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');
      if (text.length > 6000) text = text.substring(0, 6000);
      return _decodeHeader(text);
    } finally {
      c.send('a9 LOGOUT');
      await c.close();
    }
  }

  /// Send via SMTP implicit TLS (465) with AUTH LOGIN.
  Future<void> send(
      {required String to, required String subject, required String body}) async {
    final a = await account();
    if (!a.configured) throw Exception('الإيميل مش مضبوط في شاشة الإيميل.');
    final socket = await SecureSocket.connect(a.smtpHost, a.smtpPort,
        timeout: const Duration(seconds: 20));
    final c = _LineConn(socket);
    Future<String> expect(String code) async {
      var l = await c.line();
      while (l.length > 3 && l[3] == '-') {
        l = await c.line();
      }
      if (!l.startsWith(code)) throw Exception('SMTP: $l');
      return l;
    }

    try {
      await expect('220');
      c.send('EHLO peacock-muse');
      await expect('250');
      c.send('AUTH LOGIN');
      await expect('334');
      c.send(base64Encode(utf8.encode(a.email)));
      await expect('334');
      c.send(base64Encode(utf8.encode(a.password)));
      await expect('235');
      c.send('MAIL FROM:<${a.email}>');
      await expect('250');
      c.send('RCPT TO:<$to>');
      await expect('250');
      c.send('DATA');
      await expect('354');
      final msg = StringBuffer()
        ..writeln('From: ${a.email}')
        ..writeln('To: $to')
        ..writeln(
            'Subject: =?UTF-8?B?${base64Encode(utf8.encode(subject))}?=')
        ..writeln('MIME-Version: 1.0')
        ..writeln('Content-Type: text/plain; charset=UTF-8')
        ..writeln('Content-Transfer-Encoding: base64')
        ..writeln()
        ..writeln(base64Encode(utf8.encode(body)))
        ..write('.');
      c.send(msg.toString());
      await expect('250');
      c.send('QUIT');
    } finally {
      await c.close();
    }
  }
}
