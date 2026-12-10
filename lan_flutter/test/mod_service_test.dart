// MOD 数据服务：游戏名映射、字段解析、缓存无关的单测（不联网）。

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_game_launcher/services/mod_service.dart';

void main() {
  group('游戏名 → N 网游戏域名', () {
    const games = [
      {'domain_name': 'stardewvalley', 'name': 'Stardew Valley'},
      {'domain_name': 'warframe', 'name': 'Warframe'},
      {'domain_name': 'cyberpunk2077', 'name': 'Cyberpunk 2077'},
      {'domain_name': 'blackmythwukong', 'name': 'Black Myth: Wukong'},
    ];

    test('英文名规范化后精确匹配', () {
      expect(ModService.matchNexusDomainFromGames(games, 'Stardew Valley'),
          'stardewvalley');
      expect(ModService.matchNexusDomainFromGames(games, 'WARFRAME'),
          'warframe');
    });

    test('带标点的英文名也能匹配', () {
      expect(
          ModService.matchNexusDomainFromGames(games, 'Cyberpunk 2077!'),
          'cyberpunk2077');
    });

    test('中文名走内置映射表', () {
      expect(ModService.matchNexusDomainFromGames(games, '黑神话：悟空'),
          'blackmythwukong');
    });

    test('查不到返回空', () {
      expect(ModService.matchNexusDomainFromGames(games, '不存在的游戏'), '');
      expect(ModService.matchNexusDomainFromGames(null, 'Warframe'), '');
    });
  });

  group('游戏名 → 雷霆站社区标识', () {
    const communities = [
      {'identifier': 'deep-rock-galactic', 'name': 'Deep Rock Galactic'},
      {'identifier': 'dyson-sphere-program', 'name': 'Dyson Sphere Program'},
      {'identifier': 'stardew-valley', 'name': 'Stardew Valley'},
    ];

    test('精确匹配优先', () {
      expect(
          ModService.matchThunderstoreCommunity(
              communities, 'Deep Rock Galactic'),
          'deep-rock-galactic');
    });

    test('包含匹配兜底', () {
      expect(
          ModService.matchThunderstoreCommunity(communities, 'Dyson Sphere'),
          'dyson-sphere-program');
    });

    test('无社区返回空', () {
      expect(ModService.matchThunderstoreCommunity(communities, 'Warframe'),
          '');
    });
  });

  group('ModItem 展示', () {
    test('下载量格式化', () {
      const a = ModItem(
          name: 'x', author: 'y', summary: '', url: '', downloads: 2500000);
      expect(a.downloadsLabel, '2.5M 下载');
      const b = ModItem(
          name: 'x', author: 'y', summary: '', url: '', downloads: 12300);
      expect(b.downloadsLabel, '12.3K 下载');
      const c = ModItem(
          name: 'x', author: 'y', summary: '', url: '', downloads: 42);
      expect(c.downloadsLabel, '42 下载');
    });

    test('评分标签', () {
      const a = ModItem(
          name: 'x', author: 'y', summary: '', url: '', rating: 4.567);
      expect(a.ratingLabel, '评分 4.6');
      const b = ModItem(name: 'x', author: 'y', summary: '', url: '');
      expect(b.ratingLabel, '');
    });
  });
}