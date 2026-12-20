import 'package:flutter/material.dart';

import '../services/store.dart';
import 'agent_screen.dart';
import 'email_screen.dart';
import 'files_screen.dart';
import 'memory_screen.dart';
import 'permissions_screen.dart';
import 'research_screen.dart';
import 'settings_screen.dart';

/// Tools tab: entry points to files, permissions, memory, settings.
class ToolsScreen extends StatelessWidget {
  final Store store;
  const ToolsScreen({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    final items = <(IconData, String, String, Widget)>[
      (Icons.folder, 'مدير الملفات', 'تصفح ملفات الجهاز المسموح بها',
          const FilesScreen()),
      (Icons.lock, 'الصلاحيات', 'كاميرا، ميكروفون، موقع، إشعارات، ملفات',
          const PermissionsScreen()),
      (Icons.psychology, 'الذاكرة الطويلة', 'يفتكر شغلك ويومك + يوميات وتذكيرات',
          MemoryScreen(store: store)),
      (Icons.settings, 'إعدادات النموذج', 'عنوان ميثوس والمفتاح واسم النموذج',
          SettingsScreen(store: store)),
      (Icons.smart_toy, 'الوكيل', 'خلفية، وصول، إشعارات، إدارة جهاز، بيانات',
          AgentScreen(store: store)),
      (Icons.travel_explore, 'البحث العميق', 'بحث متعدد المصادر بمراجع ومقارنة',
          ResearchScreen(store: store)),
      (Icons.mail, 'الإيميل', 'Gmail/IMAP: بحث وقراءة وإرسال',
          EmailScreen(store: store)),
    ];
    return GridView.count(
      crossAxisCount: 2,
      padding: const EdgeInsets.all(16),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      children: [
        for (final (icon, title, subtitle, page) in items)
          Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => page)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 40),
                    const SizedBox(height: 10),
                    Text(title,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                        textAlign: TextAlign.center),
                    const SizedBox(height: 4),
                    Text(subtitle,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
