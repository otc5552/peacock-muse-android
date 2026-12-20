import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

/// Basic file manager: browses directories the OS lets this app see.
/// Without "all files access" Android restricts this to app/media folders.
class FilesScreen extends StatefulWidget {
  const FilesScreen({super.key});
  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  String _path = '/storage/emulated/0';
  List<FileSystemEntity> _entries = [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _open(_path);
  }

  Future<void> _open(String path) async {
    setState(() {
      _loading = true;
      _error = null;
      _path = path;
    });
    try {
      final list = await Directory(path).list(followLinks: false).toList();
      list.sort((a, b) {
        final ad = a is Directory, bd = b is Directory;
        if (ad != bd) return ad ? -1 : 1;
        return a.path.toLowerCase().compareTo(b.path.toLowerCase());
      });
      if (!mounted) return;
      setState(() {
        _entries = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _entries = [];
        _error = 'لا يمكن قراءة هذا المجلد ($e).\n'
            'جرّب منح صلاحية "إدارة كل الملفات" من شاشة الصلاحيات.';
        _loading = false;
      });
    }
  }

  Future<void> _roots() async {
    final roots = <String>['/storage/emulated/0'];
    try {
      final ext = await getExternalStorageDirectory();
      if (ext != null) roots.add(ext.path);
      final docs = await getApplicationDocumentsDirectory();
      roots.add(docs.path);
    } catch (_) {}
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => ListView(
        shrinkWrap: true,
        children: [
          for (final r in roots)
            ListTile(
              leading: const Icon(Icons.folder),
              title: Text(r, textDirection: TextDirection.ltr),
              onTap: () {
                Navigator.pop(context);
                _open(r);
              },
            ),
        ],
      ),
    );
  }

  String _size(File f) {
    try {
      final b = f.lengthSync();
      if (b < 1024) return '$b B';
      if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
      return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final parent = Directory(_path).parent.path;
    return Scaffold(
      appBar: AppBar(
        title: const Text('الملفات 📁'),
        actions: [
          IconButton(
              icon: const Icon(Icons.storage),
              tooltip: 'المجلدات الرئيسية',
              onPressed: _roots),
          IconButton(
              icon: const Icon(Icons.lock_open),
              tooltip: 'طلب صلاحية الملفات',
              onPressed: () async {
                await Permission.manageExternalStorage.request();
                _open(_path);
              }),
        ],
      ),
      body: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.arrow_upward),
            title: Text(_path, textDirection: TextDirection.ltr),
            subtitle: const Text('اضغط للصعود للمجلد الأعلى'),
            onTap: parent != _path ? () => _open(parent) : null,
          ),
          const Divider(height: 1),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Text(_error!, textAlign: TextAlign.center)))
                    : ListView.builder(
                        itemCount: _entries.length,
                        itemBuilder: (_, i) {
                          final e = _entries[i];
                          final name = e.path.split('/').last;
                          final isDir = e is Directory;
                          return ListTile(
                            leading: Icon(isDir
                                ? Icons.folder
                                : Icons.insert_drive_file_outlined),
                            title: Text(name, textDirection: TextDirection.ltr),
                            subtitle: isDir
                                ? null
                                : Text(_size(e as File),
                                    textDirection: TextDirection.ltr),
                            onTap: isDir
                                ? () => _open(e.path)
                                : () => showDialog<void>(
                                      context: context,
                                      builder: (_) => AlertDialog(
                                        title: Text(name),
                                        content: SelectableText(
                                            '${e.path}\n${_size(e as File)}',
                                            textDirection: TextDirection.ltr),
                                        actions: [
                                          TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(context),
                                              child: const Text('تمام')),
                                        ],
                                      ),
                                    ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
