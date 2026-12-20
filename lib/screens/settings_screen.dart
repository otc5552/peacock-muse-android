import 'package:flutter/material.dart';
import '../services/mythos_api.dart';
import '../services/platform_caps.dart';
import '../services/server_client.dart';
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
  final _serverUrl = TextEditingController();
  final _serverToken = TextEditingController();
  String _status = '';
  String _serverStatus = '';
  ServerHealth? _health;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _url.text = await widget.store.baseUrl;
    _key.text = await widget.store.apiKey;
    _model.text = await widget.store.model;
    _serverUrl.text = await widget.store.serverUrl;
    _serverToken.text = await widget.store.serverToken;
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    await widget.store.saveSettings(_url.text, _key.text, _model.text);
    await widget.store.saveServer(_serverUrl.text, _serverToken.text);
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

  Future<void> _testServer() async {
    await _save();
    setState(() {
      _testing = true;
      _serverStatus = 'بكلم السيرفر…';
      _health = null;
    });
    try {
      final h = await ServerClient(
              baseUrl: _serverUrl.text, token: _serverToken.text)
          .health();
      setState(() {
        _health = h;
        _serverStatus = 'الاتصال بالسيرفر ناجح ✅ ${h.tools.length} أداة متاحة';
      });
    } catch (e) {
      setState(() =>
          _serverStatus = 'الاتصال فشل ❌ اتأكد إن server.js شغال على اللاب '
              'وإن العنوان والتوكن صح.\n$e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Widget _toolChip(String tool) {
    final ar = kServerToolAr[tool] ?? tool;
    return Chip(
      avatar: const Icon(Icons.build, size: 16),
      label: Text('$ar · $tool', style: const TextStyle(fontSize: 12)),
      visualDensity: VisualDensity.compact,
    );
  }

  @override
  Widget build(BuildContext context) {
    final h = _health;
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (PlatformCaps.missingFeaturesNote.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(PlatformCaps.missingFeaturesNote,
                  style: const TextStyle(fontSize: 12)),
            ),
            const SizedBox(height: 12),
          ],
          const Text('سيرفر بيكوك ميثوس (اللي على اللاب)',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
              'السيرفر هو اللي عنده البحث والقراءة والمتصفح والإيميل والكالندر '
              'والموافقات. شغّله على اللاب بـ:\n'
              'node server.js\n'
              'وبعدين افتح نفق لو الموبايل مش على نفس الشبكة:\n'
              'cloudflared tunnel --url http://localhost:8787\n'
              'وحط العنوان اللي النفق طلعه هنا مع التوكن من config.json.'),
          const SizedBox(height: 16),
          TextField(
            key: const Key('server-url'),
            controller: _serverUrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
                labelText: 'عنوان السيرفر (Base URL)',
                hintText: 'https://xxxx.trycloudflare.com',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('server-token'),
            controller: _serverToken,
            obscureText: true,
            decoration: const InputDecoration(
                labelText: 'توكن السيرفر',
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
                    key: const Key('server-test'),
                    onPressed: _testing ? null : _testServer,
                    child: const Text('اختبار اتصال السيرفر'))),
          ]),
          const SizedBox(height: 12),
          Text(_serverStatus, key: const Key('server-status')),
          if (h != null) ...[
            const SizedBox(height: 8),
            Text('السيرفر: ${h.name} v${h.version} · الموديل: ${h.model}',
                style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in h.tools) _toolChip(t),
            ]),
            const SizedBox(height: 8),
            Text(
              'الإيميل: ${h.mailEnabled ? 'مفعّل (${h.mailAddress})' : 'مقفول'}\n'
              'الكالندر: ${h.calendarEnabled ? 'مفعّل (${h.calendarAddress}) — ${h.calendarTimezone}' : 'مقفول'}',
              style: const TextStyle(fontSize: 12),
            ),
          ],
          const Divider(height: 40),
          const Text('اتصال نموذج بيكوك ميثوس 4.4 على اللاب',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
              'شغّل llama-server على اللاب بعنوان يسمح بالاتصال من الشبكة، مثال:\n'
              'llama-server -m Peacock-Mythos-4.4.gguf --host 0.0.0.0 --port 8080\n'
              'وبعدين حط عنوان اللاب على Tailscale هنا، مثال:\n'
              'http://<عنوان اللاب>:8080/v1\n'
              'لو السيرفر بيطلب مفتاح (--api-key) حطه تحت، ولو لا سيبه فاضي.\n'
              '(ده اتصال مباشر بالنموذج من غير سيرفر الوكيل — سيبته زي ما هو.)'),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              'مهم: الاتصال المباشر بـ llama-server بيديك الشات بس، من غير أدوات. '
              'الأدوات كلها (البحث، قراءة الصفحات، الإيميل، الكالندر، المستندات) '
              'موجودة في سيرفر بيكوك ميثوس فوق — عشان تستخدمها، اضبط عنوان السيرفر '
              'والتوكن في القسم الأول.',
              style: TextStyle(fontSize: 12),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
                labelText: 'عنوان السيرفر (Base URL)',
                hintText: 'http://100.x.y.z:8080/v1',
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
