import 'package:flutter/material.dart';
import '../services/mythos_api.dart';
import '../services/store.dart';

class SettingsScreen extends StatefulWidget {
  final Store store;
  const SettingsScreen({super.key, required this.store});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _url = TextEditingController();
  final _key = TextEditingController();
  final _model = TextEditingController();
  String _status = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _url.text = await widget.store.baseUrl;
    _key.text = await widget.store.apiKey;
    _model.text = await widget.store.model;
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    await widget.store.saveSettings(_url.text, _key.text, _model.text);
    setState(() => _status = 'اتحفظت الإعدادات ✅');
  }

  Future<void> _test() async {
    await _save();
    setState(() => _status = 'بجرب الاتصال بميثوس…');
    final ok = await MythosApi(
            baseUrl: _url.text, apiKey: _key.text, model: _model.text)
        .ping();
    setState(() => _status = ok
        ? 'الاتصال ناجح ✅ ميثوس بيرد'
        : 'الاتصال فشل ❌ اتأكد إن اللاب وllama-server شغالين وTailscale متصل والبورت صح');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('اتصال نموذج بيكوك ميثوس 4.4 على اللاب',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
              'شغّل llama-server على اللاب بعنوان يسمح بالاتصال من الشبكة، مثال:\n'
              'llama-server -m Peacock-Mythos-4.4.gguf --host 0.0.0.0 --port 8080\n'
              'وبعدين حط عنوان اللاب على Tailscale هنا، مثال:\n'
              'http://100.111.86.87:8080/v1\n'
              'لو السيرفر بيطلب مفتاح (--api-key) حطه تحت، ولو لا سيبه فاضي.'),
          const SizedBox(height: 16),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
                labelText: 'عنوان السيرفر (Base URL)',
                hintText: 'http://100.111.86.87:8080/v1',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _key,
            obscureText: true,
            decoration: const InputDecoration(
                labelText: 'مفتاح API (اختياري)',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _model,
            decoration: const InputDecoration(
                labelText: 'اسم النموذج',
                hintText: 'peacock-mythos-4.4',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
                child: FilledButton(
                    onPressed: _save, child: const Text('حفظ'))),
            const SizedBox(width: 12),
            Expanded(
                child: OutlinedButton(
                    onPressed: _test, child: const Text('اختبار الاتصال'))),
          ]),
          const SizedBox(height: 12),
          Text(_status),
          const Divider(height: 40),
          const Text(
              'بيكوك ميوز 🦚\nنموذج بيكوك ميثوس 4.4\nتطوير الدكتور مصطفى أحمد فرغلي إبراهيم\nدكتوراه في تطوير نماذج الذكاء الاصطناعي ومهندس بناء أنظمة معقدة ذكية'),
        ],
      ),
    );
  }
}
