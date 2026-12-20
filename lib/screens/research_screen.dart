import 'package:flutter/material.dart';

import '../services/deep_research.dart';
import '../services/long_memory.dart';
import '../services/mythos_api.dart';
import '../services/store.dart';

/// V4 deep research screen: multi-query search + page reading +
/// synthesis with citations. Result can be saved to long-term memory.
class ResearchScreen extends StatefulWidget {
  final Store store;
  const ResearchScreen({super.key, required this.store});
  @override
  State<ResearchScreen> createState() => _ResearchScreenState();
}

class _ResearchScreenState extends State<ResearchScreen> {
  final _input = TextEditingController();
  bool _busy = false;
  String _status = '';
  String _result = '';

  Future<void> _run() async {
    final q = _input.text.trim();
    if (q.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _result = '';
      _status = 'ببدأ البحث العميق…';
    });
    final api = MythosApi(
      baseUrl: await widget.store.baseUrl,
      apiKey: await widget.store.apiKey,
      model: await widget.store.model,
    );
    final research = DeepResearch(api: api);
    try {
      final r = await research.run(q, onProgress: (s) {
        if (mounted) setState(() => _status = s);
      });
      if (mounted) setState(() => _result = r);
    } catch (e) {
      if (mounted) setState(() => _result = '⚠️ البحث فشل: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('البحث العميق 🔬')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const Text(
                'بيبحث بكذا صياغة، يقرأ أهم الصفحات، ويقارن ويلخّص بالمصادر [1][2]. بياخد وقت أطول من البحث العادي.'),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      hintText: 'سؤال البحث…',
                      border: OutlineInputBorder()),
                  onSubmitted: (_) => _run(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                  onPressed: _busy ? null : _run,
                  child: const Text('ابحث')),
            ]),
            if (_busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              Text(_status),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: _result.isEmpty
                  ? const Center(child: Text('نتيجة البحث هتظهر هنا بالمصادر.'))
                  : SingleChildScrollView(
                      child: SelectableText(_result)),
            ),
            if (_result.isNotEmpty && !_busy)
              FilledButton.tonalIcon(
                icon: const Icon(Icons.psychology),
                label: const Text('احفظ النتيجة في الذاكرة الطويلة'),
                onPressed: () async {
                  final text = _result.length > 1500
                      ? _result.substring(0, 1500)
                      : _result;
                  await LongMemory().add('general',
                      'بحث عميق عن «${_input.text.trim()}»: $text',
                      source: 'manual');
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('اتحفظت في الذاكرة 🦚')));
                  }
                },
              ),
          ],
        ),
      ),
    );
  }
}
