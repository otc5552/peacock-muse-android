class ChatMessage {
  final String role; // user | assistant | system
  String content;
  final DateTime at;

  /// Server turn details (tool steps, source links, report paths, approvals)
  /// kept with the message so the chat can redraw them after a restart.
  Map<String, dynamic>? meta;

  ChatMessage({required this.role, required this.content, DateTime? at, this.meta})
      : at = at ?? DateTime.now();
  Map<String, dynamic> toJson() => {
        'role': role,
        'content': content,
        'at': at.toIso8601String(),
        if (meta != null) 'meta': meta,
      };
  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
      role: j['role'] as String,
      content: j['content'] as String,
      at: DateTime.tryParse(j['at'] ?? ''),
      meta: j['meta'] == null
          ? null
          : Map<String, dynamic>.from(j['meta'] as Map));
}

class Conversation {
  final String id;
  String title;
  final List<ChatMessage> messages;
  Conversation({required this.id, required this.title, List<ChatMessage>? messages})
      : messages = messages ?? [];
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'messages': messages.map((m) => m.toJson()).toList()
      };
  factory Conversation.fromJson(Map<String, dynamic> j) => Conversation(
        id: j['id'] as String,
        title: j['title'] as String? ?? 'محادثة',
        messages: ((j['messages'] as List?) ?? [])
            .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class Note {
  final String id;
  String text;
  final DateTime at;
  Note({required this.id, required this.text, DateTime? at}) : at = at ?? DateTime.now();
  Map<String, dynamic> toJson() =>
      {'id': id, 'text': text, 'at': at.toIso8601String()};
  factory Note.fromJson(Map<String, dynamic> j) => Note(
      id: j['id'] as String,
      text: j['text'] as String,
      at: DateTime.tryParse(j['at'] ?? ''));
}

class Reminder {
  final String id;
  String text;
  DateTime when;
  bool done;
  Reminder({required this.id, required this.text, required this.when, this.done = false});
  Map<String, dynamic> toJson() =>
      {'id': id, 'text': text, 'when': when.toIso8601String(), 'done': done};
  factory Reminder.fromJson(Map<String, dynamic> j) => Reminder(
      id: j['id'] as String,
      text: j['text'] as String,
      when: DateTime.tryParse(j['when'] ?? '') ?? DateTime.now(),
      done: j['done'] as bool? ?? false);
}

class EmailAccount {
  final String email, password, imapHost, smtpHost;
  final int imapPort, smtpPort;
  EmailAccount({
    required this.email,
    required this.password,
    this.imapHost = 'imap.gmail.com',
    this.imapPort = 993,
    this.smtpHost = 'smtp.gmail.com',
    this.smtpPort = 465,
  });
  bool get configured => email.isNotEmpty && password.isNotEmpty;
}
