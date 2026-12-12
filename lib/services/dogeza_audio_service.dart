import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// 音声再生の抽象インターフェース（テスト時に差し替え可能）
abstract class DogezaAudioPort {
  Future<void> initialize();
  Future<void> startBgm();
  Future<void> stopBgm();
  Future<void> playSe(String key);
  Future<void> dispose();
}

/// BGM（ループ）および効果音・ボイスの再生を管理するサービス
class DogezaAudioService implements DogezaAudioPort {
  static const String _bgmAsset = 'audio/dogeza.mp3';

  static const Map<String, String> seAssets = {
    'kiritsu': 'audio/v01_kiritsu.mp3',
    'hizamazuke': 'audio/v02_hizamazuke.mp3',
    'dogeza': 'audio/v03_dogeza.mp3',
    'omotewoage': 'audio/v04_omotewoage.mp3',
    'lv1': 'audio/v10_zakowa.mp3',
    'lv2': 'audio/v11_kutihodo.mp3',
    'lv3': 'audio/v12_tedare.mp3',
    'lv4': 'audio/v13_henotuppari.mp3',
    'lv5': 'audio/v14_appare.mp3',
    'taiko': 'audio/taiko.mp3',
  };

  AudioPlayer? _bgmPlayer;
  final Map<String, AudioPlayer> _sePlayers = {};
  bool _initialized = false;

  static final AudioContext _bgmAudioContext = AudioContext(
    android: AudioContextAndroid(
      isSpeakerphoneOn: false,
      stayAwake: false,
      contentType: AndroidContentType.music,
      usageType: AndroidUsageType.game,
      audioFocus: AndroidAudioFocus.none,
    ),
    iOS: AudioContextIOS(
      category: AVAudioSessionCategory.playback,
      options: const {
        AVAudioSessionOptions.mixWithOthers,
      },
    ),
  );

  static final AudioContext _seAudioContext = AudioContext(
    android: AudioContextAndroid(
      isSpeakerphoneOn: false,
      stayAwake: false,
      contentType: AndroidContentType.sonification,
      usageType: AndroidUsageType.game,
      audioFocus: AndroidAudioFocus.none,
    ),
    iOS: AudioContextIOS(
      category: AVAudioSessionCategory.playback,
      options: const {
        AVAudioSessionOptions.mixWithOthers,
      },
    ),
  );

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    try {
      final bgm = AudioPlayer(playerId: 'dogeza_bgm');
      await bgm.setAudioContext(_bgmAudioContext);
      await bgm.setReleaseMode(ReleaseMode.loop);
      await bgm.setVolume(0.5);
      _bgmPlayer = bgm;

      for (final entry in seAssets.entries) {
        final player = AudioPlayer(playerId: 'dogeza_se_${entry.key}');
        await player.setAudioContext(_seAudioContext);
        await player.setPlayerMode(PlayerMode.lowLatency);
        await player.setReleaseMode(ReleaseMode.stop);
        await player.setVolume(1.0);
        await player.setSource(AssetSource(entry.value));
        _sePlayers[entry.key] = player;
      }
    } catch (e) {
      debugPrint('Failed to initialize audio service: $e');
    }
  }

  @override
  Future<void> startBgm() async {
    try {
      if (!_initialized) {
        await initialize();
      }
      final bgm = _bgmPlayer;
      if (bgm == null) return;
      await bgm.stop();
      await bgm.setReleaseMode(ReleaseMode.loop);
      await bgm.setVolume(0.5);
      await bgm.play(AssetSource(_bgmAsset));
    } catch (e) {
      debugPrint('Failed to start BGM: $e');
    }
  }

  @override
  Future<void> stopBgm() async {
    try {
      await _bgmPlayer?.stop();
    } catch (e) {
      debugPrint('Failed to stop BGM: $e');
    }
  }

  @override
  Future<void> playSe(String key) async {
    final asset = seAssets[key];
    if (asset == null) return;
    try {
      final player = _sePlayers[key];
      if (player != null) {
        await player.stop();
        await player.play(AssetSource(asset));
      }
    } catch (e) {
      debugPrint('Failed to play SE ($key): $e');
    }
  }

  @override
  Future<void> dispose() async {
    _initialized = false;
    try {
      await _bgmPlayer?.stop();
      await _bgmPlayer?.dispose();
    } catch (_) {}
    _bgmPlayer = null;

    for (final player in _sePlayers.values) {
      try {
        await player.stop();
        await player.dispose();
      } catch (_) {}
    }
    _sePlayers.clear();
  }
}
