import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// 教師データの読み込みコールバック（テスト時に差し替え可能）
typedef MasterAssetLoader = Future<String> Function(String assetPath);

/// 「土下座」推定クラス
///
/// オリジナル版 `DogezaEstimation.kt` のセンサーフィルタリング・波形正規化・
/// ピアソン相関係数による類似度算出アルゴリズムを忠実に移植。
class DogezaEstimation {
  DogezaEstimation({
    this.axis2Mode = true,
    MasterAssetLoader? assetLoader,
  }) : _assetLoader = assetLoader ?? rootBundle.loadString;

  /// ローパスフィルターの平滑化係数
  static const double lowPassAlpha = 0.2;

  /// 各軸の加速度を保存するバッファサイズ
  static const int accelerationBuffSize = 2048;

  /// 各軸の加速度バッファを正規化したデータのサイズ
  static const int normAccelerationDataSize = 128;

  /// 各軸の加速度を保存する閾値
  static const double threshAcceleration = 0.1;

  /// 2軸モード（true の場合は Y・Z 軸のみ使用）
  bool axis2Mode;

  final MasterAssetLoader _assetLoader;

  bool _isMasterLoaded = false;
  bool _isSensorActive = false;

  StreamSubscription<UserAccelerometerEvent>? _linearAccSub;
  StreamSubscription<AccelerometerEvent>? _rawAccSub;

  // 「起立」の教師データ
  final Float64List _masterKiritsuAccX = Float64List(normAccelerationDataSize);
  final Float64List _masterKiritsuAccY = Float64List(normAccelerationDataSize);
  final Float64List _masterKiritsuAccZ = Float64List(normAccelerationDataSize);

  // 「跪け」の教師データ
  final Float64List _masterHizamadukeAccX = Float64List(normAccelerationDataSize);
  final Float64List _masterHizamadukeAccY = Float64List(normAccelerationDataSize);
  final Float64List _masterHizamadukeAccZ = Float64List(normAccelerationDataSize);

  // 「土下座」の教師データ
  final Float64List _masterDogezaAccX = Float64List(normAccelerationDataSize);
  final Float64List _masterDogezaAccY = Float64List(normAccelerationDataSize);
  final Float64List _masterDogezaAccZ = Float64List(normAccelerationDataSize);

  // 各軸の加速度を保存するバッファ
  final Float64List _accelerationXBuff = Float64List(accelerationBuffSize);
  final Float64List _accelerationYBuff = Float64List(accelerationBuffSize);
  final Float64List _accelerationZBuff = Float64List(accelerationBuffSize);

  // 各軸の加速度バッファの使用数
  int _accelerationXBuffCnt = 0;
  int _accelerationYBuffCnt = 0;
  int _accelerationZBuffCnt = 0;

  // 各軸の加速度バッファを正規化したデータ
  final Float64List _normAccelerationXData = Float64List(normAccelerationDataSize);
  final Float64List _normAccelerationYData = Float64List(normAccelerationDataSize);
  final Float64List _normAccelerationZData = Float64List(normAccelerationDataSize);

  // 加速度を取得した前回時間 [ms]
  int _prevTimeOfAccelerationMs = 0;

  // 各軸の加速度
  double _accelerationX = 0.0;
  double _accelerationY = 0.0;
  double _accelerationZ = 0.0;

  // 各軸の速度
  double _velocityX = 0.0;
  double _velocityY = 0.0;
  double _velocityZ = 0.0;

  // 各軸の移動距離
  double _distanceX = 0.0;
  double _distanceY = 0.0;
  double _distanceZ = 0.0;

  /// 「起立」スコア (0.0〜1.0、値が大きいほど高得点)
  double scoreOfKiritsu = 0.0;

  /// 「跪け」スコア (0.0〜1.0、値が大きいほど高得点)
  double scoreOfHizamaduke = 0.0;

  /// 「土下座」スコア (0.0〜1.0、値が大きいほど高得点)
  double scoreOfDogeza = 0.0;

  bool get isMasterLoaded => _isMasterLoaded;
  bool get isSensorActive => _isSensorActive;

  /// 教師データのロード
  Future<void> loadAllMasterData() async {
    if (_isMasterLoaded) return;

    await Future.wait([
      _loadMasterData('assets/data/master_kiritsu_acc_x.txt', _masterKiritsuAccX),
      _loadMasterData('assets/data/master_kiritsu_acc_y.txt', _masterKiritsuAccY),
      _loadMasterData('assets/data/master_kiritsu_acc_z.txt', _masterKiritsuAccZ),
      _loadMasterData('assets/data/master_hizamaduke_acc_x.txt', _masterHizamadukeAccX),
      _loadMasterData('assets/data/master_hizamaduke_acc_y.txt', _masterHizamadukeAccY),
      _loadMasterData('assets/data/master_hizamaduke_acc_z.txt', _masterHizamadukeAccZ),
      _loadMasterData('assets/data/master_dogeza_acc_x.txt', _masterDogezaAccX),
      _loadMasterData('assets/data/master_dogeza_acc_y.txt', _masterDogezaAccY),
      _loadMasterData('assets/data/master_dogeza_acc_z.txt', _masterDogezaAccZ),
    ]);

    _isMasterLoaded = true;
  }

  /// センサー購読の開始（直線加速度センサーを優先し、利用不可なら加速度センサーにフォールバック）
  void startSensors() {
    if (_isSensorActive) return;
    resetSensorValue();

    try {
      _linearAccSub = userAccelerometerEventStream(
        samplingPeriod: SensorInterval.uiInterval,
      ).listen(
        (UserAccelerometerEvent event) {
          onAccelerationSample(
            event.x,
            event.y,
            event.z,
            event.timestamp.millisecondsSinceEpoch,
          );
        },
        onError: (Object error) {
          debugPrint('Linear accelerometer unavailable, falling back: $error');
          _fallbackToRawAccelerometer();
        },
        cancelOnError: true,
      );
      _isSensorActive = true;
    } catch (e) {
      debugPrint('Failed to subscribe linear accelerometer: $e');
      _fallbackToRawAccelerometer();
    }
  }

  void _fallbackToRawAccelerometer() {
    _linearAccSub?.cancel();
    _linearAccSub = null;
    if (_rawAccSub != null) return;

    try {
      _rawAccSub = accelerometerEventStream(
        samplingPeriod: SensorInterval.uiInterval,
      ).listen(
        (AccelerometerEvent event) {
          onAccelerationSample(
            event.x,
            event.y,
            event.z,
            event.timestamp.millisecondsSinceEpoch,
          );
        },
        onError: (Object error) {
          debugPrint('Raw accelerometer error: $error');
        },
        cancelOnError: true,
      );
      _isSensorActive = true;
    } catch (e) {
      debugPrint('Failed to subscribe raw accelerometer: $e');
      _isSensorActive = false;
    }
  }

  /// センサー購読の停止
  Future<void> stopSensors() async {
    _isSensorActive = false;
    await _linearAccSub?.cancel();
    _linearAccSub = null;
    await _rawAccSub?.cancel();
    _rawAccSub = null;
  }

  /// 加速度サンプル1件を処理する（ユニットテストから直接呼び出し可能）
  void onAccelerationSample(double x, double y, double z, int currentTimeMs) {
    if (_prevTimeOfAccelerationMs != 0) {
      // 前回取得からの経過時間 [s]
      final elapsedTime = (currentTimeMs - _prevTimeOfAccelerationMs) / 1000.0;

      // ノイズ対策のため、各軸の加速度に対してローパスフィルターを適用
      _accelerationX += (x - _accelerationX) * lowPassAlpha;
      _accelerationY += (y - _accelerationY) * lowPassAlpha;
      _accelerationZ += (z - _accelerationZ) * lowPassAlpha;

      // 各軸の速度
      _velocityX += _accelerationX * elapsedTime;
      _velocityY += _accelerationY * elapsedTime;
      _velocityZ += _accelerationZ * elapsedTime;

      // 各軸の移動距離
      _distanceX += _velocityX * elapsedTime;
      _distanceY += _velocityY * elapsedTime;
      _distanceZ += _velocityZ * elapsedTime;

      if (!axis2Mode) {
        if (_accelerationXBuffCnt < accelerationBuffSize &&
            _accelerationX.abs() >= threshAcceleration) {
          _accelerationXBuff[_accelerationXBuffCnt] = _accelerationX;
          _accelerationXBuffCnt++;
        }
      }
      if (_accelerationYBuffCnt < accelerationBuffSize &&
          _accelerationY.abs() >= threshAcceleration) {
        _accelerationYBuff[_accelerationYBuffCnt] = _accelerationY;
        _accelerationYBuffCnt++;
      }
      if (_accelerationZBuffCnt < accelerationBuffSize &&
          _accelerationZ.abs() >= threshAcceleration) {
        _accelerationZBuff[_accelerationZBuffCnt] = _accelerationZ;
        _accelerationZBuffCnt++;
      }
    }

    _prevTimeOfAccelerationMs = currentTimeMs;
  }

  /// 「起立」推定開始
  void startKiritsuEstimation() {
    resetSensorValue();
  }

  /// 「起立」推定停止
  void stopKiritsuEstimation() {
    scoreOfKiritsu = _evaluatePhase(
      masterX: _masterKiritsuAccX,
      masterY: _masterKiritsuAccY,
      masterZ: _masterKiritsuAccZ,
    );
  }

  /// 「跪け」推定開始
  void startHizamadukeEstimation() {
    resetSensorValue();
  }

  /// 「跪け」推定停止
  void stopHizamadukeEstimation() {
    scoreOfHizamaduke = _evaluatePhase(
      masterX: _masterHizamadukeAccX,
      masterY: _masterHizamadukeAccY,
      masterZ: _masterHizamadukeAccZ,
    );
  }

  /// 「土下座」推定開始
  void startDogezaEstimation() {
    resetSensorValue();
  }

  /// 「土下座」推定停止
  void stopDogezaEstimation() {
    scoreOfDogeza = _evaluatePhase(
      masterX: _masterDogezaAccX,
      masterY: _masterDogezaAccY,
      masterZ: _masterDogezaAccZ,
    );
  }

  /// 現在の各軸サンプル数を取得
  List<int> get bufferCounts => [
        _accelerationXBuffCnt,
        _accelerationYBuffCnt,
        _accelerationZBuffCnt,
      ];

  /// 現在の速度を取得
  List<double> get velocity => [_velocityX, _velocityY, _velocityZ];

  /// 現在の移動距離を取得
  List<double> get distance => [_distanceX, _distanceY, _distanceZ];

  /// 内部保持センサ値のリセット
  void resetSensorValue() {
    _accelerationXBuffCnt = 0;
    _accelerationYBuffCnt = 0;
    _accelerationZBuffCnt = 0;

    _prevTimeOfAccelerationMs = 0;

    _accelerationX = 0.0;
    _accelerationY = 0.0;
    _accelerationZ = 0.0;

    _velocityX = 0.0;
    _velocityY = 0.0;
    _velocityZ = 0.0;

    _distanceX = 0.0;
    _distanceY = 0.0;
    _distanceZ = 0.0;
  }

  double _evaluatePhase({
    required Float64List masterX,
    required Float64List masterY,
    required Float64List masterZ,
  }) {
    var score = 0.0;
    if (!axis2Mode) {
      score += calcSimilarityOfWave(
        _accelerationXBuff,
        _accelerationXBuffCnt,
        masterX,
        normAccelerationDataSize,
        _normAccelerationXData,
      );
    }
    score += calcSimilarityOfWave(
      _accelerationYBuff,
      _accelerationYBuffCnt,
      masterY,
      normAccelerationDataSize,
      _normAccelerationYData,
    );
    score += calcSimilarityOfWave(
      _accelerationZBuff,
      _accelerationZBuffCnt,
      masterZ,
      normAccelerationDataSize,
      _normAccelerationZData,
    );

    return score / (axis2Mode ? 2.0 : 3.0);
  }

  Future<bool> _loadMasterData(String assetPath, Float64List dest) async {
    try {
      final raw = await _assetLoader(assetPath);
      final lines = raw.split(RegExp(r'\r?\n'));
      var lineNum = 0;
      for (final line in lines) {
        if (lineNum >= normAccelerationDataSize) break;
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        dest[lineNum] = double.parse(trimmed);
        lineNum++;
      }
      if (lineNum == normAccelerationDataSize) {
        normalizeValue(dest, dest, normAccelerationDataSize);
        return true;
      }
    } catch (e) {
      debugPrint('Failed to load master data ($assetPath): $e');
    }
    return false;
  }

  /// センサ取得波形と教師データ波形の類似度を求める (0.0〜1.0、数値が大きいほど一致)
  @visibleForTesting
  static double calcSimilarityOfWave(
    Float64List sensorWave,
    int sensorWaveSize,
    Float64List masterWave,
    int masterWaveSize,
    Float64List normWave,
  ) {
    normalizeWave(sensorWave, sensorWaveSize, normWave, masterWaveSize);
    normalizeValue(normWave, normWave, masterWaveSize);
    final correlation = calcCorrelationOfWave(normWave, masterWave, masterWaveSize);
    return (correlation + 1.0) / 2.0;
  }

  /// 配列内の値を 0.0〜1.0 に正規化
  @visibleForTesting
  static void normalizeValue(
    Float64List src,
    Float64List dst,
    int size,
  ) {
    var minValue = double.infinity;
    var maxValue = -double.infinity;

    for (var i = 0; i < size; i++) {
      final v = src[i];
      if (v < minValue) minValue = v;
      if (v > maxValue) maxValue = v;
    }

    final range = maxValue - minValue;
    for (var i = 0; i < size; i++) {
      dst[i] = range != 0.0 ? (src[i] - minValue) / range : 0.0;
    }
  }

  /// 波形の長さを `normSize` 点に等間隔リサンプリング
  @visibleForTesting
  static void normalizeWave(
    Float64List src,
    int srcSize,
    Float64List norm,
    int normSize,
  ) {
    if (srcSize <= 0) {
      for (var i = 0; i < normSize; i++) {
        norm[i] = 0.0;
      }
      return;
    }

    final srcStep = (normSize + 1) != 0 ? srcSize / (normSize + 1) : 0.0;
    var srcIdx = srcStep;
    for (var dstIdx = 0; dstIdx < normSize; dstIdx++) {
      final idx = srcIdx.toInt().clamp(0, srcSize - 1);
      norm[dstIdx] = src[idx];
      srcIdx += srcStep;
    }
  }

  /// 2つの波形のピアソン相関係数を計算 (-1.0〜+1.0)
  @visibleForTesting
  static double calcCorrelationOfWave(
    Float64List wave1,
    Float64List wave2,
    int size,
  ) {
    var mean1 = 0.0;
    var mean2 = 0.0;
    for (var i = 0; i < size; i++) {
      mean1 += wave1[i];
      mean2 += wave2[i];
    }
    mean1 /= size;
    mean2 /= size;

    var covariance = 0.0;
    var sd1 = 0.0;
    var sd2 = 0.0;
    for (var i = 0; i < size; i++) {
      final d1 = wave1[i] - mean1;
      final d2 = wave2[i] - mean2;
      covariance += d1 * d2;
      sd1 += d1 * d1;
      sd2 += d2 * d2;
    }

    return covariance / (math.sqrt(sd1) * math.sqrt(sd2) + 0.000001);
  }
}
