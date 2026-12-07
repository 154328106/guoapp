import 'package:flutter_test/flutter_test.dart';

import 'package:duanju_app/series_seasons.dart';

void main() {
  test('系列多季货架解析：两季、标出当前季、按季号排序', () {
    final shelf = SeriesSeasonShelf.fromJson({
      'title': '灵葫仙缘：凡夫问道',
      'items': [
        {
          'seriesId': '7703596559572667454',
          'title': '灵葫仙缘：凡夫问道',
          'cover': 'https://example.invalid/a.heic',
          'season': 1,
          'unit': '季',
          'label': '第一季',
          'episodes': '1000',
          'onlineDate': '11-02',
          'releaseStatus': 'finished',
          'current': true,
        },
        {
          'seriesId': '7713639188150619161',
          'title': '灵葫仙缘：凡夫问道第二季',
          'season': 2,
          'unit': '季',
          'label': '第二季',
          'episodes': '327',
          'onlineDate': '11-30',
          'releaseStatus': 'ongoing',
          'current': false,
        },
      ],
    });
    expect(shelf.hasSeasons, isTrue);
    expect(shelf.items.length, 2);
    expect(shelf.current?.label, '第一季');
    expect(shelf.items[1].episodeLabel, '共 327 集');
    expect(shelf.items[1].dateLabel, '11-30 上线');
    expect(shelf.items[1].finished, isFalse);

    final drama = shelf.items[1].toDrama();
    expect(drama.id, 'hongguo:7713639188150619161');
    expect(drama.source, 'hongguo');
    expect(drama.sourceId, '7713639188150619161');
    expect(drama.episodes, 327);
    expect(drama.title, '灵葫仙缘：凡夫问道第二季');
  });

  test('只有一季时不展示系列多季', () {
    final shelf = SeriesSeasonShelf.fromJson({
      'title': '单季剧',
      'items': [
        {'seriesId': '1', 'title': '单季剧', 'label': '第一季', 'current': true},
      ],
    });
    expect(shelf.hasSeasons, isFalse);
  });

  test('空响应不报错', () {
    final shelf = SeriesSeasonShelf.fromJson(const {});
    expect(shelf.items, isEmpty);
    expect(shelf.hasSeasons, isFalse);
    expect(shelf.current, isNull);
  });
}
