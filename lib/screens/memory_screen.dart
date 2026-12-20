import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/long_memory.dart';
import '../services/mythos_api.dart';
import '../services/store.dart';

/// V4 memory browser: long-term facts by category with TF-IDF search,
/// edit/delete, export/import, daily journal, plus local reminders.
/// The append-only conversation archive is never deleted from here.
class MemoryScreen extends StatefulWidget {
  final Store store;
  const MemoryScreen({super.key, required this.store});
  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  final _mem = LongMemory();
  List<MemoryItem> _items = [];
  Map<String, dynamic> _journal = {};
  List<Reminder> _reminders = [];
  int _archive = 0;
  String _category = 'all';
  String _query = '';
  final _addInput = TextEditingController();
  final _reminderInput = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // Migrate V1-V3 notes into long-term memory once (dedup makes it safe).
    if ((await _mem.all()).isEmpty) {
      for (final n in await widget.store.loadNotes()) {
        await _mem.add('general', n.text, source: 'manual');
      }
    }
    _items = await _mem.all(reload: true);
    _journal = await _mem.journalAll();
    _archive = await _mem.archiveCount();
    _reminders = await widget.store.loadReminders();
    if (mounted) setState(() {});
  }

  Future<List<MemoryItem>> get _visible async {
    var list = _items;
    if (_category != 'all') {
      list = list.where((m) => m.category == _category).toList();
    }
    if (_query.trim().isNotEmpty) {
      final ranked = await _mem.search(_query, topK: 100);
      final ids = ranked.map((m) => m.id).toSet();
      list = ranked.where((m) => ids.contains(m.id) && list.contains(m)).toList();
    } else {
      list = [...list]..sort((a, b) => b.at.compareTo(a.at));
    }
    return list;
  }

  Future<void> _editItem(MemoryItem m) async {
    final ctrl = TextEditingController(text: m.text);
    var cat = m.category;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('تعديل ذكرى'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: ctrl, minLines: 2, maxLines: 6),
            DropdownButton<String>(
              value: cat,
              isExpanded: true,
              items: memoryCategories.entries
                  .map((e) =>
                      DropdownMenuItem(value: e.key, child: Text(e.value)))
                  .toList(),
              onChanged: (v) => setLocal(() => cat = v ?? cat),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok == true) {
      m.text = ctrl.text.trim();
      m.category = cat;
      await _mem.update(m);
      await _load();
    }
  }

  Future<void> _exportImport(bool export) async {
    final ctrl = TextEditingController(
        text: '/storage/emulated/0/Download/peacock-memory.json');
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(export ? 'تصدير الذاكرة' : 'استيراد الذاكرة'),
        content: TextField(
            controller: ctrl,
            decoration: const InputDecoration(labelText: 'مسار الملف')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(export ? 'صدّر' : 'استورد')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final msg = export
          ? 'اتصدّرت الذاكرة إلى ${await _mem.exportTo(ctrl.text.trim())}'
          : 'اتستوردت ${await _mem.importFrom(ctrl.text.trim())} ذكرى جديدة';
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('⚠️ $e')));
      }
    }
  }

  Future<void> _summarizeDay(String day, Map entry) async {
    final api = MythosApi(
      baseUrl: await widget.store.baseUrl,
      apiKey: await widget.store.apiKey,
      model: await widget.store.model,
    );
    final topics = (entry['topics'] as List?)?.join('\n- ') ?? '';
    try {
      final s = await api.complete([
        ChatMessage(
            role: 'user',
            content:
                'لخّص يوم المستخدم ($day) في 3-5 سطور بالعربية المصرية اعتمادًا على مواضيع محادثاته:\n- $topics')
      ]);
      await _mem.saveJournalSummary(day, s.trim());
    } catch (e) {
      await _mem.saveJournalSummary(
          day, 'اتكلم في ${entry['messages'] ?? 0} رسالة عن: $topics');
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final days = _journal.keys.toList()..sort((a, b) => b.compareTo(a));
    return Scaffold(
      appBar: AppBar(
        title: const Text('الذاكرة الطويلة 🧠'),
        actions: [
          IconButton(
              icon: const Icon(Icons.upload_file),
              tooltip: 'تصدير',
              onPressed: () => _exportImport(true)),
          IconButton(
              icon: const Icon(Icons.download),
              tooltip: 'استيراد',
              onPressed: () => _exportImport(false)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
              'بيفتكر شغلك ويومك وتفضيلاتك تلقائيًا من الشات، وبيسترجع اللي يخص كل سؤال. '
              'عندك ${_items.length} ذكرى، وأرشيف محادثات كامل $_archive رسالة (مش بيتمسح أبدًا). '
              'كل حاجة على موبايلك بس.'),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
                hintText: 'ابحث في ذاكرته… (بحث ذكي TF-IDF)',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder()),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, children: [
            ChoiceChip(
                label: const Text('الكل'),
                selected: _category == 'all',
                onSelected: (_) => setState(() => _category = 'all')),
            for (final e in memoryCategories.entries)
              ChoiceChip(
                  label: Text(e.value),
                  selected: _category == e.key,
                  onSelected: (_) => setState(() => _category = e.key)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: _addInput,
                    decoration: const InputDecoration(
                        hintText: 'ضيف ذكرى يدويًا…',
                        border: OutlineInputBorder()))),
            IconButton(
                icon: const Icon(Icons.add),
                onPressed: () async {
                  if (_addInput.text.trim().isEmpty) return;
                  await _mem.add(
                      _category == 'all' ? 'general' : _category,
                      _addInput.text.trim(),
                      source: 'manual');
                  _addInput.clear();
                  await _load();
                }),
          ]),
          FutureBuilder<List<MemoryItem>>(
            future: _visible,
            builder: (_, snap) {
              final list = snap.data ?? [];
              if (list.isEmpty) {
                return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('مفيش ذكريات هنا لسه — اتكلم معاه وهيبدأ يفتكر.'));
              }
              return Column(
                children: list
                    .map((m) => ListTile(
                          leading: Text(
                              (memoryCategories[m.category] ?? '🧠')
                                  .split(' ')
                                  .first),
                          title: Text(m.text),
                          subtitle: Text(
                              '${memoryCategories[m.category] ?? m.category} • ${m.at.toIso8601String().substring(0, 10)} • ${m.source}'),
                          onTap: () => _editItem(m),
                          trailing: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                await _mem.delete(m.id);
                                await _load();
                              }),
                        ))
                    .toList(),
              );
            },
          ),
          const Divider(height: 40),
          const Text('📔 اليوميات',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          if (days.isEmpty) const Text('اليوميات بتتبني تلقائيًا من محادثاتك.'),
          for (final day in days.take(14))
            Builder(builder: (_) {
              final entry =
                  Map<String, dynamic>.from(_journal[day] as Map? ?? {});
              return ListTile(
                title: Text(day),
                subtitle: Text(entry['summary']?.toString() ??
                    '${entry['messages'] ?? 0} رسالة — لسه مفيش ملخص'),
                trailing: IconButton(
                    icon: const Icon(Icons.auto_awesome),
                    tooltip: 'لخّص اليوم بميثوس',
                    onPressed: () => _summarizeDay(day, entry)),
              );
            }),
          const Divider(height: 40),
          const Text('⏰ تذكيرات محلية',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: _reminderInput,
                    decoration: const InputDecoration(
                        hintText: 'تذكير جديد…',
                        border: OutlineInputBorder()))),
            IconButton(
                icon: const Icon(Icons.add_alarm),
                onPressed: () async {
                  if (_reminderInput.text.trim().isEmpty) return;
                  final now = DateTime.now();
                  final date = await showDatePicker(
                      context: context,
                      initialDate: now,
                      firstDate: now,
                      lastDate: now.add(const Duration(days: 365)));
                  if (date == null || !mounted) return;
                  final time = await showTimePicker(
                      context: context, initialTime: TimeOfDay.now());
                  if (time == null) return;
                  _reminders.add(Reminder(
                      id: DateTime.now().microsecondsSinceEpoch.toString(),
                      text: _reminderInput.text.trim(),
                      when: DateTime(date.year, date.month, date.day,
                          time.hour, time.minute)));
                  _reminderInput.clear();
                  await widget.store.saveReminders(_reminders);
                  setState(() {});
                }),
          ]),
          ..._reminders.map((r) => CheckboxListTile(
                value: r.done,
                title: Text(r.text,
                    style: TextStyle(
                        decoration:
                            r.done ? TextDecoration.lineThrough : null)),
                subtitle: Text(r.when.toString().substring(0, 16)),
                onChanged: (v) async {
                  r.done = v ?? false;
                  await widget.store.saveReminders(_reminders);
                  setState(() {});
                },
              )),
        ],
      ),
    );
  }
}
