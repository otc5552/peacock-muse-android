import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../services/platform_bridge.dart';

/// Built-in shell: runs commands with Android's /system/bin/sh inside this
/// app's sandbox (app UID, app files + whatever storage permission allows).
/// It is NOT a full Linux environment — no apt/pkg, no root. For a real
/// Linux userland, install Termux and use the Termux buttons below.
class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key});
  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<String> _lines = [
    'Peacock Shell 🦚 — /system/bin/sh داخل sandbox التطبيق',
    'اكتب help لعرض أوامر سريعة. بيئة لينكس كاملة = تطبيق Termux.',
    '',
  ];
  final List<String> _history = [];
  int _historyIndex = -1;
  String _cwd = '/';
  Process? _running;
  bool _termuxInstalled = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      _cwd = dir.path;
    } catch (_) {
      _cwd = '/storage/emulated/0';
    }
    _termuxInstalled = await PlatformBridge.isAppInstalled('com.termux');
    if (mounted) setState(() {});
  }

  void _append(String text) {
    if (!mounted) return;
    setState(() => _lines.addAll(const LineSplitter().convert(text)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _run(String raw) async {
    final cmd = raw.trim();
    if (cmd.isEmpty || _running != null) return;
    _history.add(cmd);
    _historyIndex = _history.length;
    _append('\$ $cmd');
    _input.clear();

    if (cmd == 'clear') {
      setState(() => _lines.clear());
      return;
    }
    if (cmd == 'help') {
      _append('أمثلة: ls -la | pwd | id | uname -a | df -h | '
          'cat /proc/meminfo | ping -c 3 1.1.1.1 | cd <مجلد> | clear');
      return;
    }
    if (cmd == 'cd' || cmd.startsWith('cd ')) {
      var target = cmd.length > 2 ? cmd.substring(3).trim() : '/storage/emulated/0';
      if (!target.startsWith('/')) target = '$_cwd/$target';
      final dir = Directory(target);
      if (await dir.exists()) {
        _cwd = await dir.resolveSymbolicLinks();
        _append(_cwd);
      } else {
        _append('cd: لا يوجد مجلد: $target');
      }
      if (mounted) setState(() {});
      return;
    }

    try {
      final proc = await Process.start('/system/bin/sh', ['-c', cmd],
          workingDirectory: _cwd,
          environment: {...Platform.environment, 'HOME': _cwd, 'PWD': _cwd});
      _running = proc;
      if (mounted) setState(() {});
      final outSub = proc.stdout
          .transform(utf8.decoder)
          .listen((chunk) => _append(chunk.trimRight()));
      final errSub = proc.stderr
          .transform(utf8.decoder)
          .listen((chunk) => _append(chunk.trimRight()));
      final code = await proc.exitCode;
      await outSub.cancel();
      await errSub.cancel();
      _append('[exit $code]');
    } catch (e) {
      _append('خطأ تشغيل: $e');
    } finally {
      _running = null;
      if (mounted) setState(() {});
    }
  }

  Future<void> _termuxRun() async {
    final cmd = _input.text.trim();
    if (cmd.isEmpty) {
      _append('اكتب أمرًا أولًا ثم اضغط زر Termux.');
      return;
    }
    final error = await PlatformBridge.runTermuxCommand(cmd);
    _append(error == null
        ? 'أُرسل إلى Termux: $cmd (المخرجات داخل Termux)'
        : 'Termux: $error');
  }

  @override
  void dispose() {
    _running?.kill();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(_cwd,
                    textDirection: TextDirection.ltr,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              ),
              TextButton.icon(
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(_termuxInstalled ? 'فتح Termux' : 'Termux غير مثبت'),
                onPressed: _termuxInstalled
                    ? () => PlatformBridge.launchApp('com.termux')
                    : null,
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.all(8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(10),
            ),
            child: ListView.builder(
              controller: _scroll,
              itemCount: _lines.length,
              itemBuilder: (_, i) => SelectableText(
                _lines[i],
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                    color: Color(0xFF9CCC65),
                    fontFamily: 'monospace',
                    fontSize: 13),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.keyboard_arrow_up),
                tooltip: 'الأمر السابق',
                onPressed: _history.isEmpty
                    ? null
                    : () {
                        _historyIndex =
                            (_historyIndex - 1).clamp(0, _history.length - 1);
                        _input.text = _history[_historyIndex];
                      },
              ),
              Expanded(
                child: TextField(
                  controller: _input,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    hintText: 'ls -la',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: _run,
                ),
              ),
              IconButton(
                icon: Icon(_running != null ? Icons.stop : Icons.play_arrow),
                tooltip: _running != null ? 'إيقاف' : 'تشغيل',
                onPressed: () {
                  if (_running != null) {
                    _running!.kill();
                  } else {
                    _run(_input.text);
                  }
                },
              ),
              IconButton(
                icon: const Icon(Icons.terminal),
                tooltip: 'تشغيل داخل Termux',
                onPressed: _termuxInstalled ? _termuxRun : null,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
