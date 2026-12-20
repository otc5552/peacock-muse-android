import 'package:flutter/material.dart';

import '../services/platform_bridge.dart';
import '../services/store.dart';

/// V3 agent control: background foreground-service, auto-approve tools,
/// accessibility / notification-listener / device-admin special access
/// with honest explanations, and quick data views (SMS/contacts/etc.
/// still need their runtime permissions from the permissions screen).
class AgentScreen extends StatefulWidget {
  final Store store;
  const AgentScreen({super.key, required this.store});
  @override
  State<AgentScreen> createState() => _AgentScreenState();
}

class _AgentScreenState extends State<AgentScreen> {
  bool _autoApprove = false;
  bool _a11y = false;
  bool _admin = false;
  String _output = '';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    _autoApprove = await widget.store.autoApprove;
    _a11y = await PlatformBridge.a11yRunning();
    _admin = await PlatformBridge.deviceAdminActive();
    if (mounted) setState(() {});
  }

  Future<void> _show(String title, Future<String> future) async {
    setState(() => _output = '$title…');
    final r = await future;
    if (mounted) setState(() => _output = '$title\n$r');
  }

  Widget _card(String title, String body, List<Widget> actions) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 6),
                Text(body),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الوكيل والصلاحيات الخاصة 🤖')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _card(
            'وكيل الخلفية (Foreground Service)',
            'خدمة بإشعار ثابت تخلي الوكيل عايش في الخلفية ويرجع بعد إعادة '
                'التشغيل لو أندرويد سمح. أندرويد يقدر يوقفها لو وفّرت بطارية بقوة.',
            [
              FilledButton.icon(
                  onPressed: () async {
                    await PlatformBridge.startAgentService();
                    _show('خدمة الخلفية', Future.value('اتشغلت ✅'));
                  },
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('تشغيل')),
              OutlinedButton.icon(
                  onPressed: () async {
                    await PlatformBridge.stopAgentService();
                    _show('خدمة الخلفية', Future.value('اتوقفت'));
                  },
                  icon: const Icon(Icons.stop),
                  label: const Text('إيقاف')),
            ],
          ),
          Card(
            child: SwitchListTile(
              title: const Text('موافقة تلقائية على أدوات النموذج'),
              subtitle: const Text(
                  'لو مقفولة، التطبيق يسألك قبل تنفيذ ترمينال/لاب/كتابة ملفات/قراءة SMS وإيميل. '
                  'لو مفتوحة، النموذج ينفذ مباشرة — على مسؤوليتك.'),
              value: _autoApprove,
              onChanged: (v) async {
                await widget.store.saveAutoApprove(v);
                _refresh();
              },
            ),
          ),
          _card(
            'خدمة الوصول (Accessibility) ${_a11y ? '✅ شغالة' : '⛔ مش مفعّلة'}',
            'أقوى صلاحية خاصة: تلاحظ أحداث الشاشة وتنفذ رجوع/رئيسية/إشعارات/قفل '
                'بطلب النموذج أو منك. لازم تفعّلها بنفسك من إعدادات أندرويد ← '
                'إمكانية الوصول ← بيكوك ميوز. دي مش تحكم كامل في التطبيقات التانية '
                'ولا root، وأندرويد يقدر يوقفها.',
            [
              FilledButton(
                  onPressed: () async {
                    await PlatformBridge.openA11ySettings();
                  },
                  child: const Text('فتح إعدادات الوصول')),
              OutlinedButton(
                  onPressed: () =>
                      _show('أحداث الوصول', PlatformBridge.a11yEvents()),
                  child: const Text('آخر الأحداث')),
              for (final (label, action) in [
                ('رجوع', 'back'),
                ('رئيسية', 'home'),
                ('إشعارات', 'notifications'),
                ('قفل', 'lock'),
              ])
                OutlinedButton(
                    onPressed: () async {
                      final ok = await PlatformBridge.a11yAction(action);
                      _show(action, Future.value(ok ? 'اتنفذ ✅' : 'مش مفعّلة ⛔'));
                      _refresh();
                    },
                    child: Text(label)),
            ],
          ),
          _card(
            'قراءة الإشعارات (Notification Listener)',
            'يلتقط عنوان ونص إشعارات التطبيقات التانية عشان النموذج يلخصها لك. '
                'لازم تفعّله من إعدادات أندرويد ← الوصول للإشعارات. '
                'البيانات بتتخزن على موبايلك بس (آخر ٥٠ إشعار).',
            [
              FilledButton(
                  onPressed: () =>
                      PlatformBridge.openNotificationListenerSettings(),
                  child: const Text('فتح إعدادات الإشعارات')),
              OutlinedButton(
                  onPressed: () => _show(
                      'الإشعارات الملتقطة', PlatformBridge.notificationsList()),
                  child: const Text('عرض الملتقط')),
            ],
          ),
          _card(
            'إدارة الجهاز (Device Admin) ${_admin ? '✅ مفعّلة' : '⛔ مش مفعّلة'}',
            'تسمح بقفل الجهاز فورًا عند طلبك. مش صلاحية مالك جهاز (Device Owner) '
                'ومش بتدي تحكم في حسابات أو تطبيقات تانية، وتقدر تلغيها من الإعدادات '
                '(ولازم تلغيها قبل حذف التطبيق).',
            [
              FilledButton(
                  onPressed: () async {
                    await PlatformBridge.requestDeviceAdmin();
                    _refresh();
                  },
                  child: const Text('طلب التفعيل')),
              OutlinedButton(
                  onPressed: () async {
                    final ok = await PlatformBridge.lockDevice();
                    _show('قفل الجهاز',
                        Future.value(ok ? 'اتقفل 🔒' : 'مش مفعّلة ⛔'));
                  },
                  child: const Text('اقفل الجهاز')),
            ],
          ),
          _card(
            'بيانات الجهاز',
            'قراءة SMS وجهات الاتصال والتقويم وسجل المكالمات — كل واحدة محتاجة '
                'صلاحيتها من شاشة الصلاحيات الأول، وأندرويد يقدر يرفض.',
            [
              OutlinedButton(
                  onPressed: () => _show('SMS', PlatformBridge.smsList(10)),
                  child: const Text('آخر SMS')),
              OutlinedButton(
                  onPressed: () =>
                      _show('جهات الاتصال', PlatformBridge.contactsSearch('')),
                  child: const Text('جهات الاتصال')),
              OutlinedButton(
                  onPressed: () =>
                      _show('التقويم', PlatformBridge.calendarList()),
                  child: const Text('التقويم')),
              OutlinedButton(
                  onPressed: () =>
                      _show('سجل المكالمات', PlatformBridge.callLog(10)),
                  child: const Text('المكالمات')),
              OutlinedButton(
                  onPressed: () =>
                      _show('الجهاز', PlatformBridge.deviceInfo()),
                  child: const Text('معلومات الجهاز')),
            ],
          ),
          if (_output.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SelectableText(_output),
              ),
            ),
        ],
      ),
    );
  }
}
