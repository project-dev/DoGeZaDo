import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../models/dogeza_rank.dart';
import '../models/scene_status.dart';
import '../services/dogeza_audio_service.dart';
import '../services/dogeza_estimation.dart';

/// 1フレームあたりの描画指示モデル
class DogezaFrameState {
  const DogezaFrameState({
    required this.mainImageKey,
    this.overlayImageKey,
    this.overlayZoom,
    this.scoreText,
  });

  /// 背景／メインとして中央描画する画像キー
  final String mainImageKey;

  /// カウントダウン数字など、ズーム付きで重ねて中央描画する画像キー
  final String? overlayImageKey;

  /// 重ね画像の拡大率
  final double? overlayZoom;

  /// 判定画面に表示する得点文字列
  final String? scoreText;
}

/// 土下座ゲームのメイン制御コントローラ
///
/// オリジナル版 `MainActivity.kt` のゲームループ・状態遷移・タイマー・
/// タップ制御・スコア計算を忠実に再現する。
class DogezaGameController extends ChangeNotifier {
  DogezaGameController({
    required this.estimation,
    required this.audio,
    math.Random? random,
    int Function()? nowMs,
  })  : _random = random ?? math.Random(),
        _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch);

  /// タイマー更新間隔 [ms]
  static const int timerUpdateMs = 1000;

  /// 起立時間 [ms]
  static const int timerRiseMs = 5000;

  /// 跪く時間 [ms]
  static const int timerDownMs = 5000;

  /// 土下座基本時間 [ms]
  static const int timerDogezaMs = 5000;

  /// 面を上げ時間 [ms]
  static const int timerRiseFaceMs = 5000;

  /// 判定画面でタップ復帰を有効化するまでの待機時間 [ms]
  static const int judgeTapEnableDelayMs = 3000;

  static const int countDogeza = timerDogezaMs ~/ timerUpdateMs;

  final DogezaEstimation estimation;
  final DogezaAudioPort audio;
  final math.Random _random;
  final int Function() _nowMs;

  SceneStatus _status = SceneStatus.init;
  int _startTimeMs = 0;
  int _timerOffsetMs = 0;
  bool _isTapEnable = true;
  bool _rankSePlayed = false;
  double _score = 0.0;
  DogezaRank? _rank;

  DogezaFrameState _frameState = const DogezaFrameState(mainImageKey: 'title');

  SceneStatus get status => _status;
  bool get isTapEnable => _isTapEnable;
  double get score => _score;
  DogezaRank? get rank => _rank;
  DogezaFrameState get frameState => _frameState;

  /// 初期ロード（教師データ・音声）
  Future<void> initialize() async {
    await Future.wait([
      estimation.loadAllMasterData(),
      audio.initialize(),
    ]);
  }

  /// アプリ復帰・画面開始時処理（`MainActivity.onResume` 相当）
  Future<void> onResume() async {
    _status = SceneStatus.init;
    _isTapEnable = true;
    _rank = null;
    _rankSePlayed = false;
    _frameState = const DogezaFrameState(mainImageKey: 'title');

    estimation.startSensors();
    await audio.startBgm();
    notifyListeners();
  }

  /// アプリ一時停止時処理（`MainActivity.onPause` 相当）
  Future<void> onPause() async {
    await audio.stopBgm();
    await estimation.stopSensors();
  }

  /// 画面シングルタップ処理
  void onTap() {
    if (!_isTapEnable) return;

    switch (_status) {
      case SceneStatus.init:
        _status = SceneStatus.riseStart;
        _isTapEnable = false;
        unawaited(audio.playSe('taiko'));
        notifyListeners();
      case SceneStatus.judge:
        _status = SceneStatus.init;
        _isTapEnable = false;
        _rank = null;
        notifyListeners();
      default:
        break;
    }
  }

  /// 毎フレーム呼ばれる更新処理（約 60fps）
  void tick() {
    final now = _nowMs();
    switch (_status) {
      case SceneStatus.init:
        _onStatusInit();
      case SceneStatus.riseStart:
        _onStatusRiseStart(now);
      case SceneStatus.riseTimer:
        _onStatusRiseTimer(now);
      case SceneStatus.downTimer:
        _onStatusDownTimer(now);
      case SceneStatus.dogezaTimer:
        _onStatusDogezaTimer(now);
      case SceneStatus.riseFaceTimer:
        _onStatusRiseFaceTimer(now);
      case SceneStatus.judge:
        _onStatusJudge(now);
    }
    notifyListeners();
  }

  bool _isOverTime(int nowMs, int durationMs) => nowMs - _startTimeMs >= durationMs;

  int _getSpanMs(int nowMs) => nowMs - _startTimeMs;

  int _getSpanSec(int nowMs) => ((nowMs - _startTimeMs) / 1000.0).floor();

  void _onStatusInit() {
    _isTapEnable = true;
    _frameState = const DogezaFrameState(mainImageKey: 'title');
  }

  void _onStatusRiseStart(int nowMs) {
    _startTimeMs = nowMs;
    _status = SceneStatus.riseTimer;
    _frameState = const DogezaFrameState(mainImageKey: 'kiritsu');

    estimation.startKiritsuEstimation();
    unawaited(audio.playSe('kiritsu'));
  }

  void _onStatusRiseTimer(int nowMs) {
    if (_isOverTime(nowMs, timerRiseMs)) {
      _status = SceneStatus.downTimer;
      estimation.stopKiritsuEstimation();
      estimation.startHizamadukeEstimation();
      _startTimeMs = nowMs;
      unawaited(audio.playSe('hizamazuke'));
      _frameState = const DogezaFrameState(mainImageKey: 'kiritsu');
    } else {
      final spanMs = _getSpanMs(nowMs);
      final spanSec = _getSpanSec(nowMs);
      final zoom = (spanMs - spanSec * 1000) / 1000.0;
      final countdownNum = 3 - spanSec;
      _frameState = DogezaFrameState(
        mainImageKey: 'kiritsu',
        overlayImageKey:
            countdownNum >= 0 && countdownNum <= 9 ? '$countdownNum' : null,
        overlayZoom: zoom,
      );
    }
  }

  void _onStatusDownTimer(int nowMs) {
    if (_isOverTime(nowMs, timerDownMs)) {
      _status = SceneStatus.dogezaTimer;
      // 土下座カウント計算（5秒 + 0〜4秒の乱数）
      _timerOffsetMs = _random.nextInt(countDogeza) * 1000;
      estimation.stopHizamadukeEstimation();
      estimation.startDogezaEstimation();
      _startTimeMs = nowMs;
      unawaited(audio.playSe('dogeza'));
      _frameState = const DogezaFrameState(mainImageKey: 'hizamaduke');
    } else {
      final spanMs = _getSpanMs(nowMs);
      final spanSec = _getSpanSec(nowMs);
      final zoom = (spanMs - spanSec * 1000) / 1000.0;
      final countdownNum = 3 - spanSec;
      _frameState = DogezaFrameState(
        mainImageKey: 'hizamaduke',
        overlayImageKey:
            countdownNum >= 0 && countdownNum <= 9 ? '$countdownNum' : null,
        overlayZoom: zoom,
      );
    }
  }

  void _onStatusDogezaTimer(int nowMs) {
    _frameState = const DogezaFrameState(mainImageKey: 'dogeza');

    if (_isOverTime(nowMs, timerDogezaMs + _timerOffsetMs)) {
      _startTimeMs = nowMs;
      _status = SceneStatus.riseFaceTimer;
      estimation.stopDogezaEstimation();
      unawaited(audio.playSe('omotewoage'));
    }
  }

  void _onStatusRiseFaceTimer(int nowMs) {
    _frameState = const DogezaFrameState(mainImageKey: 'omotewoage');

    if (_isOverTime(nowMs, timerRiseFaceMs)) {
      _startTimeMs = nowMs;
      _status = SceneStatus.judge;
      _rankSePlayed = false;
    }
  }

  void _onStatusJudge(int nowMs) {
    if (_rank == null) {
      _score = DogezaRank.calculateScore(
        kiritsuScore: estimation.scoreOfKiritsu,
        hizamadukeScore: estimation.scoreOfHizamaduke,
        dogezaScore: estimation.scoreOfDogeza,
      );
      _rank = DogezaRank.fromScore(_score);
    }

    final currentRank = _rank!;
    if (!_rankSePlayed) {
      _rankSePlayed = true;
      unawaited(audio.playSe(currentRank.soundKey));
    }

    if (_isOverTime(nowMs, judgeTapEnableDelayMs)) {
      _isTapEnable = true;
    }

    final intScore = _score.floor().toString().padLeft(3);
    _frameState = DogezaFrameState(
      mainImageKey: currentRank.imageKey,
      scoreText: 'あなたの得点：$intScore 点',
    );
  }

  @override
  void dispose() {
    unawaited(estimation.stopSensors());
    unawaited(audio.dispose());
    super.dispose();
  }
}
