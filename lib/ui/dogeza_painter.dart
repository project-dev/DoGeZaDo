import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../game/dogeza_game_controller.dart';

/// 土下座専用 CustomPainter
///
/// オリジナル版 `DogezaView.kt` と同じ 960x540（または title 画像サイズ以上）の
/// 論理キャンバスに描画し、実画面へアスペクト比維持で中央スケーリング描画する。
class DogezaPainter extends CustomPainter {
  const DogezaPainter({
    required this.images,
    required this.frameState,
  });

  /// 基準論理画面サイズ (BT-200 の 960x540 をベース)
  static const double baseWidth = 960.0;
  static const double baseHeight = 540.0;

  final Map<String, ui.Image> images;
  final DogezaFrameState frameState;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = Colors.black;
    canvas.drawRect(Offset.zero & size, bgPaint);

    if (size.width <= 0 || size.height <= 0) return;

    final titleImg = images['title'];
    final logicalWidth = math.max(
      baseWidth,
      (titleImg?.width ?? 0).toDouble(),
    );
    final logicalHeight = math.max(
      baseHeight,
      (titleImg?.height ?? 0).toDouble(),
    );

    final scale = math.min(
      size.width / logicalWidth,
      size.height / logicalHeight,
    );
    final scaledW = logicalWidth * scale;
    final scaledH = logicalHeight * scale;
    final offsetX = (size.width - scaledW) / 2.0;
    final offsetY = (size.height - scaledH) / 2.0;

    canvas.save();
    canvas.translate(offsetX, offsetY);
    canvas.scale(scale, scale);
    canvas.clipRect(Rect.fromLTWH(0, 0, logicalWidth, logicalHeight));

    // メイン画像の中央描画
    final mainImg = images[frameState.mainImageKey];
    if (mainImg != null) {
      _drawImageCenter(canvas, mainImg, logicalWidth, logicalHeight, 1.0);
    }

    // カウントダウン数字等のズーム重ね描画
    final overlayKey = frameState.overlayImageKey;
    if (overlayKey != null) {
      final overlayImg = images[overlayKey];
      if (overlayImg != null) {
        _drawImageCenter(
          canvas,
          overlayImg,
          logicalWidth,
          logicalHeight,
          frameState.overlayZoom ?? 1.0,
        );
      }
    }

    // 判定画面のスコア文字列描画 (論理座標 100, 30 / 白文字 / 60px)
    final scoreText = frameState.scoreText;
    if (scoreText != null) {
      final textPainter = TextPainter(
        text: TextSpan(
          text: scoreText,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 60.0,
            height: 1.0,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(canvas, const Offset(100.0, 30.0));
    }

    canvas.restore();
  }

  void _drawImageCenter(
    Canvas canvas,
    ui.Image image,
    double logicalWidth,
    double logicalHeight,
    double zoom,
  ) {
    final safeZoom = zoom <= 0.0 ? 0.01 : zoom;
    final scaledW = math.max(1.0, image.width * safeZoom);
    final scaledH = math.max(1.0, image.height * safeZoom);
    final dispX = (logicalWidth - scaledW) / 2.0;
    final dispY = (logicalHeight - scaledH) / 2.0;

    final srcRect = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final dstRect = Rect.fromLTWH(dispX, dispY, scaledW, scaledH);

    final paint = Paint()..filterQuality = FilterQuality.medium;
    canvas.drawImageRect(image, srcRect, dstRect, paint);
  }

  @override
  bool shouldRepaint(covariant DogezaPainter oldDelegate) {
    return true;
  }
}
