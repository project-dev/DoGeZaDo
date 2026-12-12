import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../game/dogeza_game_controller.dart';
import '../services/dogeza_audio_service.dart';
import '../services/dogeza_estimation.dart';
import 'dogeza_painter.dart';

/// 土下座アプリのメインゲーム画面
class DogezaScreen extends StatefulWidget {
  const DogezaScreen({
    super.key,
    this.controller,
  });

  /// テスト等で外部からコントローラを注入する場合に指定
  final DogezaGameController? controller;

  /// 使用する全画像アセットのキーとパス対応表
  static const Map<String, String> imageAssets = {
    'title': 'assets/images/title.png',
    'kiritsu': 'assets/images/kiritsu.png',
    'hizamaduke': 'assets/images/hizamaduke.png',
    'dogeza': 'assets/images/dogeza.png',
    'omotewoage': 'assets/images/omotewoage.png',
    '0': 'assets/images/num0.png',
    '1': 'assets/images/num1.png',
    '2': 'assets/images/num2.png',
    '3': 'assets/images/num3.png',
    '4': 'assets/images/num4.png',
    '5': 'assets/images/num5.png',
    '6': 'assets/images/num6.png',
    '7': 'assets/images/num7.png',
    '8': 'assets/images/num8.png',
    '9': 'assets/images/num9.png',
    'lv1': 'assets/images/lv1.png',
    'lv2': 'assets/images/lv2.png',
    'lv3': 'assets/images/lv3.png',
    'lv4': 'assets/images/lv4.png',
    'lv5': 'assets/images/lv5.png',
  };

  @override
  State<DogezaScreen> createState() => _DogezaScreenState();
}

class _DogezaScreenState extends State<DogezaScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final DogezaGameController _controller;
  late final bool _ownsController;
  Ticker? _ticker;
  final Map<String, ui.Image> _images = {};
  bool _isReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
    } else {
      _controller = DogezaGameController(
        estimation: DogezaEstimation(),
        audio: DogezaAudioService(),
      );
      _ownsController = true;
    }

    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    await Future.wait([
      _loadAllImages(),
      _controller.initialize(),
    ]);
    if (!mounted) return;

    await _controller.onResume();
    if (!mounted) return;

    _ticker = createTicker((_) {
      if (mounted) {
        _controller.tick();
      }
    })
      ..start();

    setState(() {
      _isReady = true;
    });
  }

  Future<void> _loadAllImages() async {
    final entries = DogezaScreen.imageAssets.entries.toList();
    final loaded = await Future.wait(
      entries.map((entry) async {
        final data = await rootBundle.load(entry.value);
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        final frame = await codec.getNextFrame();
        return MapEntry(entry.key, frame.image);
      }),
    );

    if (!mounted) {
      for (final entry in loaded) {
        entry.value.dispose();
      }
      return;
    }

    _images.addEntries(loaded);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isReady) return;
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
        );
        unawaited(_controller.onResume());
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        unawaited(_controller.onPause());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    for (final img in _images.values) {
      img.dispose();
    }
    _images.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _isReady ? _controller.onTap : null,
        child: SizedBox.expand(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              return CustomPaint(
                painter: DogezaPainter(
                  images: _images,
                  frameState: _controller.frameState,
                ),
                size: Size.infinite,
              );
            },
          ),
        ),
      ),
    );
  }
}
