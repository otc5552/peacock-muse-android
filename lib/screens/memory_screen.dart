import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/store.dart';

class MemoryScreen extends StatefulWidget {
  final Store store;
  const MemoryScreen({super.key, required this.store});
  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  List<Note> _notes = [];
  List<Reminder> _reminders = [];
  final _noteInput = TextEditingController();
  final _reminderInput = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _notes = await widget.store.loadNotes();
    _reminders = await widget.store.loadReminders();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الذاكرة والتذكيرات')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('🧠 ذاكرة بيكوك ميوز',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const Text('الملاحظات دي بتتبعت للنموذج مع كل محادثة عشان يفتكرك.'),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: _noteInput,
                    decoration: const InputDecoration(
                        hintText: 'حاجة عايزه يفتكرها…',
                        border: OutlineInputBorder()))),
            IconButton(
                icon: const Icon(Icons.add),
                onPressed: () async {
                  if (_noteInput.text.trim().isEmpty) return;
                  _notes.add(Note(
                      id: DateTime.now().microsecondsSinceEpoch.toString(),
                      text: _noteInput.text.trim()));
                  _noteInput.clear();
                  await widget.store.saveNotes(_notes);
                  setState(() {});
                }),
          ]),
          ..._notes.map((n) => ListTile(
                title: Text(n.text),
                trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      _notes.remove(n);
                      await widget.store.saveNotes(_notes);
                      setState(() {});
                    }),
              )),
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
          const Text(
              'ملحوظة: التذكيرات محفوظة محليًا داخل التطبيق حاليًا، وإشعارات النظام هتتضاف في نسخة لاحقة.'),
        ],
      ),
    );
  }
}
