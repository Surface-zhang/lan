// MOD 数据服务：从 N 网 / 雷霆站的公开接口抓取游戏对应的 MOD 列表。
// 只依赖 dart:io 的 HttpClient，不引入新包。
//
// - N 网：需要用户自己的 API key（请求头 apikey），覆盖广。
// - 雷霆站：无需鉴权，但只覆盖它自己的游戏社区。
// - 游戏名 → 站点标识：N 网用 games.json（需 key）映射游戏域名；
//   雷霆站用社区列表按名字模糊匹配。

import 'dart:convert';
import 'dart:io';

/// 一条 MOD 记录（两站统一后的结构）。
class ModItem {
  final String name;
  final String author;
  final String summary;
  final int downloads;
  final double rating;
  final String url;
  final String thumbnail;

  const ModItem({
    required this.name,
    required this.author,
    required this.summary,
    this.downloads = 0,
    this.rating = 0,
    required this.url,
    this.thumbnail = '',
  });

  String get downloadsLabel {
    // 雷霆站部分接口下载量为 -1（未公开），不显示
    if (downloads < 0) return '';
    if (downloads >= 1000000) {
      return '${(downloads / 1000000).toStringAsFixed(1)}M 下载';
    }
    if (downloads >= 1000) {
      return '${(downloads / 1000).toStringAsFixed(1)}K 下载';
    }
    return '$downloads 下载';
  }

  String get ratingLabel =>
      rating > 0 && rating <= 5 ? '评分 ${rating.toStringAsFixed(1)}' : '';
}

/// 抓取结果：条目 + 数据来源说明。
class ModResult {
  final List<ModItem> items;
  final String source;

  const ModResult(this.items, this.source);
}

/// 数据不可用时的可读原因。
class ModServiceException implements Exception {
  final String message;
  const ModServiceException(this.message);

  @override
  String toString() => message;
}

class ModService {
  static const Duration _timeout = Duration(seconds: 30);

  /// N 网：先按游戏名找到游戏域名，再搜该游戏的 MOD。
  /// [gameName] 是启动器库里的显示名（可能是中文）。
  static Future<ModResult> fetchNexus(
    String gameName,
    String apiKey, {
    HttpClient? client,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw const ModServiceException('请先在设置里填写 N 网 API Key');
    }
    final http = client ?? HttpClient()..connectionTimeout = _timeout;
    try {
      final games = await _getJson(
        http,
        'https://api.nexusmods.com/v1/games.json',
        apiKey: apiKey,
      );
      final domain = _matchNexusDomain(games, gameName);
      if (domain.isEmpty) {
        throw ModServiceException('N 网没有找到「$gameName」对应的游戏');
      }
      final uri = Uri.https('api.nexusmods.com',
          '/v1/games/$domain/mods', {'name': gameName});
      final raw = await _getJson(http, uri.toString(), apiKey: apiKey);
      final list = raw is List ? raw : <dynamic>[];
      final items = list.whereType<Map<String, dynamic>>().map(_parseNexus).toList();
      return ModResult(items, 'N 网 · $domain');
    } on ModServiceException {
      rethrow;
    } on SocketException {
      throw const ModServiceException('网络不可达，检查网络或代理后重试');
    } catch (e) {
      throw ModServiceException('N 网读取失败：$e');
    } finally {
      if (client == null) http.close();
    }
  }

  /// 雷霆站：按名字匹配社区标识，再拉该社区的 MOD 包。
  static Future<ModResult> fetchThunderstore(
    String gameName, {
    HttpClient? client,
  }) async {
    final http = client ?? HttpClient()..connectionTimeout = _timeout;
    try {
      final communities = await _getJson(
        http,
        'https://thunderstore.io/api/experimental/community/?limit=1000',
      );
      final results = communities is Map
          ? (communities['results'] as List? ?? const [])
          : const [];
      final identifier = _matchThunderstoreCommunity(results, gameName);
      if (identifier.isEmpty) {
        throw ModServiceException('雷霆站没有「$gameName」的社区');
      }
      // 必须用社区专属路径 /c/<id>/api/v1/package/：
      // 通用 experimental 接口忽略 community 参数，返回全站最新包（拿不到目标游戏）。
      final raw = await _getJson(
        http,
        'https://thunderstore.io/c/$identifier/api/v1/package/',
      );
      final list = raw is List ? raw : const [];
      final items = list
          .whereType<Map<String, dynamic>>()
          .map(_parseThunder)
          .where((m) => m.name.isNotEmpty)
          .take(40)
          .toList();
      return ModResult(items, '雷霆站 · $identifier');
    } on ModServiceException {
      rethrow;
    } on SocketException {
      throw const ModServiceException('网络不可达，检查网络或代理后重试');
    } catch (e) {
      throw ModServiceException('雷霆站读取失败：$e');
    } finally {
      if (client == null) http.close();
    }
  }

  /// N 网游戏域名匹配：优先英文原名/去符号，其次中文名映射表。
  /// games.json 是 [{id, name, domain_name, ...}] 结构。
  static String matchNexusDomainFromGames(
    dynamic games,
    String gameName,
  ) =>
      _matchNexusDomain(games, gameName);

  static String _matchNexusDomain(dynamic raw, String gameName) {
    if (raw is! List) return '';
    final q = _norm(gameName);
    if (q.isEmpty) return '';
    // 常见中文名 → N 网英文域名（补上搜索不到的情况）
    const zh = {
      '黑神话': 'blackmythwukong',
      '悟空': 'blackmythwukong',
      '艾尔登法环': 'eldenring',
      '上古卷轴': 'skyrimspecialedition',
      '辐射': 'fallout4',
      '赛博朋克': 'cyberpunk2077',
      '博德之门': 'baldursgate3',
      '星露谷': 'stardewvalley',
    };
    String? zhDomain;
    zh.forEach((k, v) {
      if (gameName.contains(k)) zhDomain = v;
    });

    for (final g in raw) {
      if (g is! Map) continue;
      final domain = (g['domain_name'] ?? '').toString();
      final name = (g['name'] ?? '').toString();
      if (domain.isEmpty) continue;
      if (_norm(name) == q || _norm(domain) == q) return domain;
      if (zhDomain != null && domain == zhDomain) return domain;
    }
    return '';
  }

  /// 雷霆站社区匹配：按规范化名字精确/包含匹配。
  static String matchThunderstoreCommunity(
    dynamic communities,
    String gameName,
  ) =>
      _matchThunderstoreCommunity(communities, gameName);

  static String _matchThunderstoreCommunity(dynamic raw, String gameName) {
    if (raw is! List) return '';
    final q = _norm(gameName);
    if (q.isEmpty) return '';
    for (final c in raw) {
      if (c is! Map) continue;
      final id = (c['identifier'] ?? '').toString();
      final name = (c['name'] ?? '').toString();
      if (_norm(name) == q || _norm(id) == q) return id;
    }
    for (final c in raw) {
      if (c is! Map) continue;
      final id = (c['identifier'] ?? '').toString();
      final name = (c['name'] ?? '').toString();
      if (_norm(name).contains(q) || _norm(id).contains(q)) return id;
    }
    return '';
  }

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\u4e00-\u9fa5]'), '');

  static ModItem _parseNexus(Map<String, dynamic> j) {
    final links = (j['links'] as Map?) ?? const {};
    return ModItem(
      name: (j['name'] ?? '').toString(),
      author: (j['author'] ?? '').toString(),
      summary: (j['summary'] ?? '').toString(),
      downloads: _toInt(j['downloads']),
      rating: _toDouble(j['average_rating']),
      url: 'https://www.nexusmods.com${links['modpage'] ?? ''}',
      thumbnail: (j['picture_url'] ?? '').toString(),
    );
  }

  static ModItem _parseThunder(Map<String, dynamic> j) {
    final latest = (j['latest'] as Map?) ?? const {};
    return ModItem(
      name: (j['name'] ?? '').toString(),
      author: (j['owner'] ?? '').toString(),
      summary: (latest['description'] ?? '').toString(),
      downloads: _toInt(j['downloads'] ?? j['total_downloads']),
      rating: _toDouble(j['rating_score']),
      url: (j['package_url'] ?? '').toString(),
    );
  }

  static int _toInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  static double _toDouble(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  static Future<dynamic> _getJson(
    HttpClient client,
    String url, {
    String apiKey = '',
  }) async {
    final req = await client.getUrl(Uri.parse(url));
    if (apiKey.isNotEmpty) req.headers.add('apikey', apiKey);
    req.headers.add('accept', 'application/json');
    req.headers.add('user-agent', 'lan-launcher/0.1');
    final res = await req.close().timeout(_timeout);
    final body = await utf8.decoder.bind(res).join();
    if (res.statusCode != 200) {
      if (res.statusCode == 401) {
        throw const ModServiceException('N 网 API Key 无效或已过期');
      }
      if (res.statusCode == 429) {
        throw const ModServiceException('请求太频繁，稍后再试（站点限流）');
      }
      throw ModServiceException('站点返回 HTTP ${res.statusCode}');
    }
    return jsonDecode(body);
  }
}
