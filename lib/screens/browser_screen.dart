import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// In-app browser tab (WebView). Note: this is a normal Android WebView —
/// it does not have the automation/session powers of a desktop browser agent.
class BrowserScreen extends StatefulWidget {
  const BrowserScreen({super.key});
  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  late final WebViewController _controller;
  final _urlCtrl = TextEditingController(text: 'https://duckduckgo.com');
  double _progress = 0;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) => setState(() => _progress = p / 100),
        onPageStarted: (url) => setState(() {
          _loading = true;
          _urlCtrl.text = url;
        }),
        onPageFinished: (url) => setState(() {
          _loading = false;
          _urlCtrl.text = url;
        }),
        onWebResourceError: (e) {
          if (mounted && e.isForMainFrame == true) {
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('خطأ تحميل: ${e.description}')));
          }
        },
      ))
      ..loadRequest(Uri.parse('https://duckduckgo.com'));
  }

  void _go() {
    var text = _urlCtrl.text.trim();
    if (text.isEmpty) return;
    if (!text.contains('.') || text.contains(' ')) {
      text =
          'https://duckduckgo.com/?q=${Uri.encodeQueryComponent(text)}';
    } else if (!text.startsWith('http://') && !text.startsWith('https://')) {
      text = 'https://$text';
    }
    _controller.loadRequest(Uri.parse(text));
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
          child: Row(
            children: [
              IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: 'رجوع',
                  onPressed: () async {
                    if (await _controller.canGoBack()) {
                      _controller.goBack();
                    }
                  }),
              IconButton(
                  icon: const Icon(Icons.arrow_forward),
                  tooltip: 'تقدم',
                  onPressed: () async {
                    if (await _controller.canGoForward()) {
                      _controller.goForward();
                    }
                  }),
              IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: 'تحديث',
                  onPressed: () => _controller.reload()),
              Expanded(
                child: TextField(
                  controller: _urlCtrl,
                  keyboardType: TextInputType.url,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    hintText: 'رابط أو كلمة بحث…',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _go(),
                ),
              ),
              IconButton(
                  icon: const Icon(Icons.search),
                  tooltip: 'اذهب',
                  onPressed: _go),
            ],
          ),
        ),
        if (_loading) LinearProgressIndicator(value: _progress),
        Expanded(child: WebViewWidget(controller: _controller)),
      ],
    );
  }
}
