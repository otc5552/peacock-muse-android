import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:peacock_muse/main.dart' as app;

/// E2E: التطبيق الحقيقي → سيرفر بيكوك ميثوس (عن طريق نفق) → رد فيه خطوات
/// أدوات + كارت موافقة، وبعدين «رفض» ولازم السيرفر ما ينفّذش أي حاجة.
///
/// بيتشغل من GitHub Actions على محاكي أندرويد:
///   flutter drive --driver=test_driver/integration_test.dart \
///     --target=integration_test/server_flow_test.dart -d emulator-5554 \
///     --dart-define=PM_URL=... --dart-define=PM_TOKEN=...
const kServerUrl =
    String.fromEnvironment('PM_URL', defaultValue: 'http://10.0.2.2:8787');
const kServerToken =
    String.fromEnvironment('PM_TOKEN', defaultValue: 'citoken');
const kPrompt = String.fromEnvironment('PM_PROMPT',
    defaultValue: 'امسح حدث الاختبار من الكالندر');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// استنى لحد ما عنصر يظهر (الشاشة فيها سبينر بيلف، فمش بنستخدم pumpAndSettle).
  Future<void> waitFor(WidgetTester tester, Finder f,
      {int seconds = 90, String? label}) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 400));
      if (f.evaluate().isNotEmpty) return;
    }
    throw Exception('مفيش ظهور لـ ${label ?? f.description} بعد $seconds ثانية');
  }

  testWidgets('اتصال بالسيرفر + كارت موافقة + رفض', (tester) async {
    await binding.convertFlutterSurfaceToImage();
    app.main();
    await tester.pump(const Duration(seconds: 2));

    // 1) الإعدادات: عنوان السيرفر + التوكن، واختبار الاتصال لازم يعرض الأدوات
    await tester.tap(find.byIcon(Icons.settings));
    await waitFor(tester, find.byKey(const Key('server-url')),
        label: 'خانة عنوان السيرفر');
    await tester.pump(const Duration(milliseconds: 800));
    await tester.enterText(find.byKey(const Key('server-url')), kServerUrl);
    await tester.enterText(find.byKey(const Key('server-token')), kServerToken);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('server-test')));
    await waitFor(tester, find.textContaining('الاتصال بالسيرفر ناجح'),
        seconds: 90, label: 'نجاح الاتصال بالسيرفر');
    // قائمة الإعدادات طويلة وبتتبني بالتحميل، فبنسحب لحد ما كروت الأدوات تظهر
    await tester.dragUntilVisible(
        find.textContaining('calendar_delete'),
        find.byType(ListView).first,
        const Offset(0, -160),
        maxIteration: 40);
    await tester.drag(find.byType(ListView).first, const Offset(0, -260));
    await tester.pump(const Duration(seconds: 2));
    await binding.takeScreenshot('01-connection-test');

    // 2) محادثة جديدة وطلب بيحتاج موافقة
    // pageBack بيدور على زرار إنجليزي، والقائمة عربية — بنعمل pop مباشرة
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pump(const Duration(seconds: 1));
    await waitFor(tester, find.text('محادثة جديدة'), label: 'زر محادثة جديدة');
    await tester.tap(find.text('محادثة جديدة'));
    await waitFor(tester, find.byKey(const Key('chat-input')),
        label: 'خانة الرسالة');
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byKey(const Key('chat-input')), kPrompt);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('chat-send')));

    // 3) كارت الموافقة جوه الشات
    final reject = find.widgetWithText(OutlinedButton, 'رفض');
    await waitFor(tester, reject, seconds: 180, label: 'كارت الموافقة');
    await tester.ensureVisible(reject);
    await tester.pump(const Duration(seconds: 2));
    await binding.takeScreenshot('02-approval-card');

    // 4) رفض → السيرفر مينفّذش حاجة
    await tester.ensureVisible(reject);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(reject);
    await waitFor(tester, find.textContaining('اترفض'), seconds: 90,
        label: 'حالة الرفض');
    await tester.pump(const Duration(seconds: 1));
    await binding.takeScreenshot('03-rejected');
  });
}
