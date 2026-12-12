import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dogeza/game/dogeza_game_controller.dart';
import 'package:dogeza/models/dogeza_rank.dart';
import 'package:dogeza/models/scene_status.dart';
import 'package:dogeza/services/dogeza_audio_service.dart';
import 'package:dogeza/services/dogeza_estimation.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAudioService implements DogezaAudioPort {
  final List<String> playedSe = [];
  bool bgmPlaying = false;
  bool initialized = false;
  bool disposed = false;

  @override
  Future<void> initialize() async {
    initialized = true;
  }

  @override
  Future<void> startBgm() async {
    bgmPlaying = true;
  }

  @override
  Future<void> stopBgm() async {
    bgmPlaying = false;
  }

  @override
  Future<void> playSe(String key) async {
    playedSe.add(key);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

void main() {
  group('DogezaRank', () {
    test('calculateScore matches original formula and clamping', () {
      // 全フェーズ 0.5 の場合は raw = 50 -> (50 - 50) * 3.6 = 0
      expect(
        DogezaRank.calculateScore(
          kiritsuScore: 0.5,
          hizamadukeScore: 0.5,
          dogezaScore: 0.5,
        ),
        closeTo(0.0, 1e-6),
      );

      // 全フェーズ 1.0 の場合は raw = 100 -> 180 -> 100.0 にクランプ
      expect(
        DogezaRank.calculateScore(
          kiritsuScore: 1.0,
          hizamadukeScore: 1.0,
          dogezaScore: 1.0,
        ),
        100.0,
      );

      // 全フェーズ 0.0 の場合は下限 0.0 にクランプ
      expect(
        DogezaRank.calculateScore(
          kiritsuScore: 0.0,
          hizamadukeScore: 0.0,
          dogezaScore: 0.0,
        ),
        0.0,
      );

      // 重み配分 (0.1 / 0.2 / 0.7): raw = 70 -> (70 - 50) * 3.6 = 72.0
      expect(
        DogezaRank.calculateScore(
          kiritsuScore: 0.7,
          hizamadukeScore: 0.7,
          dogezaScore: 0.7,
        ),
        closeTo(72.0, 1e-6),
      );
    });

    test('fromScore maps thresholds accurately', () {
      expect(DogezaRank.fromScore(0.0).imageKey, 'lv1');
      expect(DogezaRank.fromScore(30.0).imageKey, 'lv1');
      expect(DogezaRank.fromScore(30.1).imageKey, 'lv2');
      expect(DogezaRank.fromScore(50.1).imageKey, 'lv3');
      expect(DogezaRank.fromScore(70.1).imageKey, 'lv4');
      expect(DogezaRank.fromScore(90.1).imageKey, 'lv5');
      expect(DogezaRank.fromScore(100.0).label, '仙人級');
    });
  });

  group('DogezaEstimation', () {
    test('similarity is near 1.0 for identical waves and near 0.0 for inverted', () {
      const size = DogezaEstimation.normAccelerationDataSize;
      final wave = Float64List(size);
      final inverted = Float64List(size);
      for (var i = 0; i < size; i++) {
        wave[i] = math.sin(i * 2 * math.pi / size);
        inverted[i] = -wave[i];
      }

      final master = Float64List.fromList(wave);
      DogezaEstimation.normalizeValue(master, master, size);

      final normBuf = Float64List(size);
      final sameSim = DogezaEstimation.calcSimilarityOfWave(
        wave,
        size,
        master,
        size,
        normBuf,
      );
      final invSim = DogezaEstimation.calcSimilarityOfWave(
        inverted,
        size,
        master,
        size,
        normBuf,
      );

      expect(sameSim, greaterThan(0.99));
      expect(invSim, lessThan(0.01));
    });

    test('handles empty sensor buffer safely without throwing', () {
      const size = DogezaEstimation.normAccelerationDataSize;
      final emptyBuf = Float64List(DogezaEstimation.accelerationBuffSize);
      final master = Float64List(size);
      final normBuf = Float64List(size);

      final sim = DogezaEstimation.calcSimilarityOfWave(
        emptyBuf,
        0,
        master,
        size,
        normBuf,
      );
      expect(sim, closeTo(0.5, 1e-6));
    });

    test('loads real master data assets and records filtered samples', () async {
      final estimation = DogezaEstimation(
        assetLoader: (path) => File(path).readAsString(),
      );
      await estimation.loadAllMasterData();
      expect(estimation.isMasterLoaded, isTrue);

      estimation.startDogezaEstimation();
      for (var i = 0; i < 60; i++) {
        estimation.onAccelerationSample(
          0.5,
          math.sin(i * 0.2) * 2.0,
          math.cos(i * 0.2) * 2.0,
          1000 + i * 50,
        );
      }
      // 2軸モードでは X は蓄積されず Y, Z のみ蓄積される
      expect(estimation.bufferCounts[0], 0);
      expect(estimation.bufferCounts[1], greaterThan(0));
      expect(estimation.bufferCounts[2], greaterThan(0));

      estimation.stopDogezaEstimation();
      expect(estimation.scoreOfDogeza, inInclusiveRange(0.0, 1.0));
    });
  });

  group('DogezaGameController', () {
    test('runs full game flow from init to judge and returns to init', () async {
      var nowMs = 10000;
      final audio = _FakeAudioService();
      final estimation = DogezaEstimation(
        assetLoader: (path) => File(path).readAsString(),
      );
      final controller = DogezaGameController(
        estimation: estimation,
        audio: audio,
        random: math.Random(0),
        nowMs: () => nowMs,
      );

      await controller.initialize();
      expect(audio.initialized, isTrue);
      expect(controller.status, SceneStatus.init);

      // タップで開始
      controller.onTap();
      expect(controller.status, SceneStatus.riseStart);
      expect(audio.playedSe, ['taiko']);

      // 起立開始 -> 起立タイマー
      controller.tick();
      expect(controller.status, SceneStatus.riseTimer);
      expect(audio.playedSe.last, 'kiritsu');

      // 起立カウントダウン 0.5 秒時点は数字 "3" ズーム 0.5
      nowMs += 500;
      controller.tick();
      expect(controller.frameState.mainImageKey, 'kiritsu');
      expect(controller.frameState.overlayImageKey, '3');
      expect(controller.frameState.overlayZoom, closeTo(0.5, 1e-6));

      // 5秒経過で跪けへ遷移
      nowMs += 4500;
      controller.tick();
      expect(controller.status, SceneStatus.downTimer);
      expect(audio.playedSe.last, 'hizamazuke');

      // 5秒経過で土下座へ遷移
      nowMs += 5000;
      controller.tick();
      expect(controller.status, SceneStatus.dogezaTimer);
      expect(audio.playedSe.last, 'dogeza');

      // 最大 9秒以上経過で面を上げへ遷移
      nowMs += 9500;
      controller.tick();
      expect(controller.status, SceneStatus.riseFaceTimer);
      expect(audio.playedSe.last, 'omotewoage');

      // 5秒経過で判定へ遷移
      nowMs += 5000;
      controller.tick();
      expect(controller.status, SceneStatus.judge);

      // 判定フレーム実行（スコア計算＋ランクボイス再生）
      controller.tick();
      expect(controller.rank, isNotNull);
      expect(controller.frameState.scoreText, contains('あなたの得点：'));
      expect(controller.isTapEnable, isFalse);

      // 3秒待機前はタップ無効
      controller.onTap();
      expect(controller.status, SceneStatus.judge);

      // 3秒経過後にタップ有効化 -> タイトルへ戻る
      nowMs += 3000;
      controller.tick();
      expect(controller.isTapEnable, isTrue);

      controller.onTap();
      expect(controller.status, SceneStatus.init);
    });
  });
}
