import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// بيشغّل integration_test على المحاكي وبيحفظ سكرين شوتس اللي الاختبار بيطلبها
/// في مجلد screenshots/ على جهاز الـ CI.
Future<void> main() async {
  await integrationDriver(
    onScreenshot: (String name, List<int> bytes,
        [Map<String, Object?>? args]) async {
      final dir = Directory('screenshots');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final file = File('screenshots/$name.png');
      await file.writeAsBytes(bytes);
      // ignore: avoid_print
      print('screenshot saved: ${file.path} (${bytes.length} bytes)');
      return true;
    },
  );
}
