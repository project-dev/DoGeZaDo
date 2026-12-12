/// 土下座ランク定義とスコア計算ロジック
class DogezaRank {
  const DogezaRank({
    required this.threshold,
    required this.imageKey,
    required this.soundKey,
    required this.label,
  });

  /// このスコアより大きい場合に該当する閾値 (`threshold < score`)
  final double threshold;

  /// 表示するランク画像キー (`lv1`〜`lv5`)
  final String imageKey;

  /// 再生するランクボイスキー (`lv1`〜`lv5`)
  final String soundKey;

  /// ランク名
  final String label;

  /// 降順のランク一覧（オリジナル版 MainActivity.kt の mScoreMap / mScoreImgMap に準拠）
  static const List<DogezaRank> ranks = [
    DogezaRank(threshold: 90.0, imageKey: 'lv5', soundKey: 'lv5', label: '仙人級'),
    DogezaRank(threshold: 70.0, imageKey: 'lv4', soundKey: 'lv4', label: '超人級'),
    DogezaRank(threshold: 50.0, imageKey: 'lv3', soundKey: 'lv3', label: '凡人級'),
    DogezaRank(threshold: 30.0, imageKey: 'lv2', soundKey: 'lv2', label: '平民級'),
    DogezaRank(threshold: -1.0, imageKey: 'lv1', soundKey: 'lv1', label: 'サル級'),
  ];

  /// 起立・跪け・土下座の各スコア (0.0〜1.0) から最終スコア (0.0〜100.0) を算出する
  static double calculateScore({
    required double kiritsuScore,
    required double hizamadukeScore,
    required double dogezaScore,
  }) {
    var score = 0.0;
    score += 100.0 * 0.1 * kiritsuScore; // 起立
    score += 100.0 * 0.2 * hizamadukeScore; // 跪け
    score += 100.0 * 0.7 * dogezaScore; // 土下座
    score -= 50.0;
    score *= 3.6;

    if (score >= 100.0) {
      return 100.0;
    }
    if (score < 0.0) {
      return 0.0;
    }
    return score;
  }

  /// 最終スコアから該当ランクを判定する
  static DogezaRank fromScore(double score) {
    for (final rank in ranks) {
      if (rank.threshold < score) {
        return rank;
      }
    }
    return ranks.last;
  }
}
