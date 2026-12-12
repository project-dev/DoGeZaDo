/// ゲーム状態列挙型
///
/// オリジナル版 (Android/Kotlin) の SceneStatus を忠実に移植。
enum SceneStatus {
  /// 初期状態（タイトル画面）
  init,

  /// 起立開始状態
  riseStart,

  /// 起立タイマー待ち状態
  riseTimer,

  /// 跪くタイマー待ち状態
  downTimer,

  /// 土下座状態
  dogezaTimer,

  /// 面を上げ状態
  riseFaceTimer,

  /// 判定状態（スコア・ランク表示）
  judge,
}
