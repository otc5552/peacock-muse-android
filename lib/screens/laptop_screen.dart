import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../services/store.dart';

/// Laptop control over Tailscale.
/// - Status: probes the Peacock/Mythos HTTP service on the laptop.
/// - Commands: POSTs {"command": "..."} to a configurable agent endpoint
///   (placeholder contract for a Peacock Codex/agent service on the laptop;
///   until that service exists the request will simply fail honestly).
/// - Wake: Wake-on-LAN magic packet (needs the laptop MAC + WoL enabled
///   in BIOS/Windows; over Tailscale it only works if a device on the home
///   LAN relays it — shown as-is, no fake success).
/// - SSH: shows the exact ssh command; an in-app SSH client is future work.
class LaptopScreen extends StatefulWidget {
  final Store store;
  const LaptopScreen({super.key, required this.store});
  @override
  State<LaptopScreen> createState() => _LaptopScreenState();
}

class _LaptopScreenState extends State<LaptopScreen> {
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _path = TextEditingController();
  final _mac = TextEditingController();
  final _command = TextEditingController();
  String _status = 'لم يتم الفحص بعد';
  String _output = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _host.text = await widget.store.laptopHost;
    _port.text = await widget.store.laptopPort;
    _path.text = await widget.store.laptopAgentPath;
    _mac.text = await widget.store.laptopMac;
    if (mounted) setState(() {});
  }

  Future<void> _save() => widget.store
      .saveLaptop(_host.text, _port.text, _path.text, _mac.text);

  Uri _uri(String path) =>
      Uri.parse('http://${_host.text.trim()}:${_port.text.trim()}$path');

  Future<void> _checkStatus() async {
    await _save();
    setState(() {
      _busy = true;
      _status = 'جاري الفحص…';
    });
    // Probe common health/model endpoints; report exactly what answered.
    for (final path in ['/health', '/v1/models', '/models', '/']) {
      try {
        final r = await http
            .get(_uri(path))
            .timeout(const Duration(seconds: 6));
        if (!mounted) return;
        setState(() {
          _status = 'اللاب يرد على $path — HTTP ${r.statusCode}';
          _output = r.body.length > 600 ? r.body.substring(0, 600) : r.body;
          _busy = false;
        });
        return;
      } catch (_) {
        continue;
      }
    }
    if (!mounted) return;
    setState(() {
      _status = 'لا رد من ${_host.text}:${_port.text} — تأكد أن اللاب شغال، '
          'وTailscale متصل، وخدمة ميثوس/بيكوك تعمل على هذا البورت.';
      _busy = false;
    });
  }

  Future<void> _sendCommand() async {
    final cmd = _command.text.trim();
    if (cmd.isEmpty) return;
    await _save();
    setState(() {
      _busy = true;
      _output = 'إرسال: $cmd …';
    });
    try {
      final r = await http
          .post(_uri(_path.text.trim()),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'command': cmd}))
          .timeout(const Duration(seconds: 30));
      if (!mounted) return;
      setState(() {
        _output = 'HTTP ${r.statusCode}\n${r.body}';
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _output = 'فشل الإرسال: $e\n'
            'هذا المسار يحتاج خدمة وكيل (agent) شغالة على اللاب تستقبل '
            'POST ${_path.text} — لسه مش موجودة افتراضيًا.';
        _busy = false;
      });
    }
  }

  Future<void> _wake() async {
    await _save();
    final mac = _mac.text.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
    if (mac.length != 12) {
      setState(() => _output = 'اكتب MAC اللاب بصيغة AA:BB:CC:DD:EE:FF');
      return;
    }
    final bytes = <int>[];
    for (var i = 0; i < 6; i++) {
      bytes.add(0xFF);
    }
    final macBytes = [
      for (var i = 0; i < 12; i += 2)
        int.parse(mac.substring(i, i + 2), radix: 16)
    ];
    for (var i = 0; i < 16; i++) {
      bytes.addAll(macBytes);
    }
    try {
      final socket =
          await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      socket.send(bytes, InternetAddress('255.255.255.255'), 9);
      socket.close();
      setState(() => _output =
          'أُرسلت حزمة Wake-on-LAN على الشبكة المحلية للموبايل. '
          'تنجح فقط لو الموبايل على نفس شبكة البيت وWoL مفعّل في اللاب.');
    } catch (e) {
      setState(() => _output = 'فشل إرسال WoL: $e');
    }
  }

  @override
  void dispose() {
    for (final c in [_host, _port, _path, _mac, _command]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(TextEditingController c, String label, {String? hint}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
              labelText: label, hintText: hint, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('التحكم في اللاب عبر Tailscale 💻',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        _field(_host, 'عنوان اللاب (Tailscale IP)', hint: '100.111.86.87'),
        _field(_port, 'بورت خدمة بيكوك/ميثوس', hint: '8080'),
        _field(_path, 'مسار أوامر الوكيل', hint: '/agent/command'),
        _field(_mac, 'MAC اللاب (اختياري لـ Wake-on-LAN)',
            hint: 'AA:BB:CC:DD:EE:FF'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: _busy ? null : _checkStatus,
            icon: const Icon(Icons.monitor_heart),
            label: const Text('فحص الحالة'),
          ),
          OutlinedButton.icon(
            onPressed: _busy ? null : _wake,
            icon: const Icon(Icons.power_settings_new),
            label: const Text('إيقاظ WoL'),
          ),
        ]),
        const SizedBox(height: 10),
        Text(_status),
        const Divider(height: 32),
        const Text('إرسال أمر لوكيل اللاب',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        _field(_command, 'الأمر', hint: 'افتح بيكوك كودكس / شغّل ميثوس…'),
        FilledButton.icon(
          onPressed: _busy ? null : _sendCommand,
          icon: const Icon(Icons.send),
          label: const Text('إرسال'),
        ),
        const Divider(height: 32),
        SelectableText(
          'SSH من أي ترمينال:\nssh smartech@${_host.text.trim()}',
          textDirection: TextDirection.ltr,
          style: const TextStyle(fontFamily: 'monospace'),
        ),
        const SizedBox(height: 8),
        const Text(
            'ملحوظة: عميل SSH داخل التطبيق لسه مش مضاف؛ التحكم الحالي HTTP + WoL + معلومات SSH.'),
        if (_output.isNotEmpty) ...[
          const Divider(height: 32),
          SelectableText(_output,
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
        ],
      ],
    );
  }
}
