import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'models/models.dart';
import 'screens/browser_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/laptop_screen.dart';
import 'screens/memory_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/terminal_screen.dart';
import 'screens/tools_screen.dart';
import 'services/platform_bridge.dart';
import 'services/platform_caps.dart';
import 'services/store.dart';

void main() => runApp(const PeacockMuseApp());

class PeacockMuseApp extends StatelessWidget {
  const PeacockMuseApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Peacock Muse',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF00695C),
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF00695C),
        brightness: Brightness.dark,
      ),
      themeMode: ThemeMode.system,
      home: const ShellScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  final bool embedded;
  const HomeScreen({super.key, this.embedded = false});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _store = Store();
  List<Conversation> _convs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _convs = await _store.loadConversations();
    if (mounted) setState(() {});
    // Share-intent receiver: text shared from another app opens a chat.
    final shared = await PlatformBridge.getSharedText();
    if (shared != null && shared.isNotEmpty && mounted) {
      final conv = Conversation(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          title: 'مشاركة واردة');
      setState(() => _convs.insert(0, conv));
      _persist();
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ChatScreen(
              store: _store,
              conversation: conv,
              initialText: shared,
              onChanged: () {
                _persist();
                if (mounted) setState(() {});
              })));
    }
  }

  Future<void> _persist() => _store.saveConversations(_convs);

  void _open(Conversation conv) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ChatScreen(
            store: _store,
            conversation: conv,
            onChanged: () {
              _persist();
              if (mounted) setState(() {});
            })));
  }

  void _newChat() {
    final conv = Conversation(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: 'محادثة جديدة');
    setState(() => _convs.insert(0, conv));
    _persist();
    _open(conv);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: Padding(
          padding: const EdgeInsets.all(8),
          child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset('assets/logo.png', fit: BoxFit.cover)),
        ),
        title: const Text('بيكوك ميوز 🦚'),
        actions: [
          IconButton(
              icon: const Icon(Icons.psychology),
              tooltip: 'الذاكرة والتذكيرات',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => MemoryScreen(store: _store)))),
          IconButton(
              icon: const Icon(Icons.settings),
              tooltip: 'الإعدادات',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => SettingsScreen(store: _store)))),
        ],
      ),
      body: _convs.isEmpty
          ? const Center(
              child: Text('ابدأ أول محادثة مع بيكوك ميوز 🦚',
                  style: TextStyle(fontSize: 18)))
          : ListView.builder(
              itemCount: _convs.length,
              itemBuilder: (_, i) {
                final c = _convs[i];
                return ListTile(
                  leading: const Icon(Icons.chat_bubble_outline),
                  title: Text(c.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                      c.messages.isEmpty
                          ? 'محادثة فاضية'
                          : c.messages.last.content,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () {
                        setState(() => _convs.removeAt(i));
                        _persist();
                      }),
                  onTap: () => _open(c),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newChat,
        icon: const Icon(Icons.add),
        label: const Text('محادثة جديدة'),
      ),
    );
  }
}


/// V2 shell: chat / browser / terminal / laptop / tools bottom navigation.
class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});
  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  int _index = 0;
  final _store = Store();
  static const _titles = [
    'بيكوك ميوز 🦚',
    'المتصفح 🌐',
    'الترمينال ⌨️',
    'اللاب 💻',
    'الأدوات 🧰',
  ];

  String get _title => PlatformCaps.hasWebView
      ? _titles[_index]
      : ['بيكوك ميوز 🦚', 'الترمينال ⌨️', 'اللاب 💻', 'الأدوات 🧰'][_index];

  @override
  Widget build(BuildContext context) {
    // ويندوز: مفيش WebView، فالتاب بيختفي بدل ما يفتح صفحة فاضية.
    final showBrowser = PlatformCaps.hasWebView;
    final pages = [
      const HomeScreen(embedded: true),
      if (showBrowser) const BrowserScreen(),
      const TerminalScreen(),
      LaptopScreen(store: _store),
      ToolsScreen(store: _store),
    ];
    return Scaffold(
      appBar: _index == 0
          ? null
          : AppBar(title: Text(_title)),
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.chat), label: 'الشات'),
          if (showBrowser)
            const NavigationDestination(icon: Icon(Icons.language), label: 'المتصفح'),
          const NavigationDestination(icon: Icon(Icons.terminal), label: 'ترمينال'),
          const NavigationDestination(icon: Icon(Icons.laptop), label: 'اللاب'),
          const NavigationDestination(icon: Icon(Icons.build), label: 'أدوات'),
        ],
      ),
    );
  }
}
