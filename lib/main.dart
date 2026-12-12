import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'ui/dogeza_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 横画面固定
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  // フルスクリーン（ステータスバー・ナビゲーションバー非表示）
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  // 画面常時点灯
  try {
    await WakelockPlus.enable();
  } catch (e) {
    debugPrint('Wakelock enable skipped: $e');
  }

  runApp(const DogezaApp());
}

class DogezaApp extends StatelessWidget {
  const DogezaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Dogeza',
      debugShowCheckedModeBanner: false,
      home: DogezaScreen(),
    );
  }
}
