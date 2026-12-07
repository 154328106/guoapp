import 'models.dart';

/// 红果「系列多季」货架里的一季。
class SeriesSeason {
  const SeriesSeason({
    required this.seriesId,
    required this.title,
    required this.label,
    this.cover = '',
    this.season = 1,
    this.unit = '季',
    this.episodes = '',
    this.onlineDate = '',
    this.releaseStatus = '',
    this.current = false,
  });

  final String seriesId;
  final String title;
  final String cover;
  final String label;
  final int season;
  final String unit;
  final String episodes;
  final String onlineDate;
  final String releaseStatus;
  final bool current;

  bool get finished => releaseStatus == 'finished' || releaseStatus == 'completed';

  String get episodeLabel {
    if (episodes.isEmpty || episodes == '0') return '集数未知';
    return '共 $episodes 集';
  }

  String get dateLabel {
    if (onlineDate.isEmpty) return '';
    return '$onlineDate 上线';
  }

  factory SeriesSeason.fromJson(Map<String, dynamic> json) => SeriesSeason(
    seriesId: json['seriesId'] as String? ?? '',
    title: json['title'] as String? ?? '',
    cover: json['cover'] as String? ?? '',
    label: json['label'] as String? ?? '第1季',
    season: json['season'] is int
        ? json['season'] as int
        : int.tryParse('${json['season']}') ?? 1,
    unit: json['unit'] as String? ?? '季',
    episodes: json['episodes']?.toString() ?? '',
    onlineDate: json['onlineDate'] as String? ?? '',
    releaseStatus: json['releaseStatus'] as String? ?? '',
    current: json['current'] == true,
  );

  Drama toDrama() => Drama(
    id: 'hongguo:$seriesId',
    source: 'hongguo',
    sourceId: seriesId,
    title: title,
    cover: cover,
    episodes: int.tryParse(episodes) ?? 0,
    onlineDate: onlineDate,
    releaseStatus: releaseStatus,
  );
}

/// 详情页「系列多季」区块数据：同一部剧的各季，按季号升序。
class SeriesSeasonShelf {
  const SeriesSeasonShelf({required this.baseTitle, required this.items});

  final String baseTitle;
  final List<SeriesSeason> items;

  bool get hasSeasons => items.length > 1;

  SeriesSeason? get current {
    for (final item in items) {
      if (item.current) return item;
    }
    return items.isEmpty ? null : items.first;
  }

  factory SeriesSeasonShelf.fromJson(Map<String, dynamic> json) =>
      SeriesSeasonShelf(
        baseTitle: json['title'] as String? ?? '',
        items: (json['items'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => SeriesSeason.fromJson(Map<String, dynamic>.from(item)))
            .toList(),
      );
}
