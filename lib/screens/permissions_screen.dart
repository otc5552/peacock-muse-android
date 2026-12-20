import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

/// Runtime permissions with honest explanations.
/// Android only grants what the OS allows an app: there is no permission
/// that gives an app another platform's (e.g. Muse's) powers, root, or
/// control over other apps.
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});
  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _Perm {
  final Permission permission;
  final String title;
  final String why;
  final IconData icon;
  const _Perm(this.permission, this.title, this.why, this.icon);
}

const _perms = <_Perm>[
  _Perm(Permission.camera, 'الكاميرا',
      'لتصوير/مسح صور يطلبها المساعد منك. لا تعمل في الخلفية.', Icons.camera_alt),
  _Perm(Permission.microphone, 'الميكروفون',
      'للأوامر الصوتية والإملاء داخل التطبيق.', Icons.mic),
  _Perm(Permission.locationWhenInUse, 'الموقع (أثناء الاستخدام)',
      'لإجابات مرتبطة بمكانك عند طلبك فقط.', Icons.location_on),
  _Perm(Permission.notification, 'الإشعارات',
      'للتذكيرات وتنبيهات اكتمال المهام.', Icons.notifications),
  _Perm(Permission.photos, 'الصور', 'لعرض/إرفاق صور من المعرض.', Icons.photo),
  _Perm(Permission.videos, 'الفيديو', 'لعرض/إرفاق فيديوهات من الجهاز.',
      Icons.video_library),
  _Perm(Permission.audio, 'الصوت', 'للوصول لملفات صوتية على الجهاز.',
      Icons.audiotrack),
  _Perm(Permission.storage, 'التخزين (أندرويد قديم)',
      'لتصفح الملفات على إصدارات أندرويد الأقدم؛ الأحدث يستخدم الصور/الفيديو/الصوت.',
      Icons.folder),
  _Perm(Permission.manageExternalStorage, 'إدارة كل الملفات',
      'لتصفح كل مجلدات التخزين في مدير الملفات. أندرويد يطلب تفعيلها من الإعدادات.',
      Icons.folder_special),
  _Perm(Permission.sms, 'الرسائل النصية SMS',
      'لقراءة آخر الرسائل وتلخيصها عند طلبك (أداة sms_list).', Icons.sms),
  _Perm(Permission.contacts, 'جهات الاتصال',
      'للبحث في جهات اتصالك عند طلبك.', Icons.contacts),
  _Perm(Permission.calendarFullAccess, 'التقويم',
      'لقراءة أحداث تقويمك وتلخيص يومك.', Icons.calendar_month),
  _Perm(Permission.phone, 'الهاتف وسجل المكالمات',
      'لقراءة سجل المكالمات عند طلبك.', Icons.call),
  _Perm(Permission.locationAlways, 'الموقع دائمًا',
      'موقع في الخلفية؛ أندرويد يطلبها بخطوة منفصلة من الإعدادات.', Icons.my_location),
  _Perm(Permission.ignoreBatteryOptimizations, 'تجاهل توفير البطارية',
      'عشان وكيل الخلفية ما يتقتلش بسرعة.', Icons.battery_charging_full),
  _Perm(Permission.scheduleExactAlarm, 'منبهات دقيقة',
      'لتذكيرات في وقتها بالضبط.', Icons.alarm),
  _Perm(Permission.systemAlertWindow, 'الظهور فوق التطبيقات',
      'نوافذ عائمة للمساعد؛ تفعيل من الإعدادات.', Icons.layers),
  _Perm(Permission.requestInstallPackages, 'تثبيت تطبيقات',
      'لتثبيت APK من داخل التطبيق بموافقتك كل مرة.', Icons.install_mobile),
  _Perm(Permission.bluetoothConnect, 'بلوتوث',
      'للاتصال بأجهزة بلوتوث مقترنة.', Icons.bluetooth),
];

class _PermissionsScreenState extends State<PermissionsScreen> {
  final Map<Permission, PermissionStatus> _status = {};

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    for (final p in _perms) {
      _status[p.permission] = await p.permission.status;
    }
    if (mounted) setState(() {});
  }

  String _label(PermissionStatus? s) {
    if (s == null) return '…';
    if (s.isGranted || s.isLimited) return 'ممنوحة ✅';
    if (s.isPermanentlyDenied || s.isRestricted) return 'مرفوضة نهائيًا ⛔';
    return 'غير ممنوحة';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الصلاحيات 🔐')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                  'الإنترنت صلاحية عادية مفعّلة دائمًا في التطبيق. باقي الصلاحيات '
                  'يمنحها أندرويد بموافقتك فقط، ولا توجد صلاحية تمنح التطبيق '
                  'قدرات منصة أخرى أو تحكمًا في تطبيقات تانية أو root.'),
            ),
          ),
          const SizedBox(height: 8),
          for (final p in _perms)
            Card(
              child: ListTile(
                leading: Icon(p.icon),
                title: Text(p.title),
                subtitle: Text('${p.why}\nالحالة: ${_label(_status[p.permission])}'),
                isThreeLine: true,
                trailing: FilledButton(
                  onPressed: () async {
                    final s = await p.permission.request();
                    if (s.isPermanentlyDenied) {
                      await openAppSettings();
                    }
                    _refresh();
                  },
                  child: const Text('طلب'),
                ),
              ),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () async {
              await openAppSettings();
              _refresh();
            },
            icon: const Icon(Icons.settings),
            label: const Text('فتح إعدادات التطبيق في أندرويد'),
          ),
        ],
      ),
    );
  }
}
