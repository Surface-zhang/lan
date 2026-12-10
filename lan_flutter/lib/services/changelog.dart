// 更新日志：读打包进 assets 的 changelog.json（离线可用），
// 需要时再从 GitHub raw 拉一份最新的覆盖（失败静默回落本地）。

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

import '../app_meta.dart';
import 'version_utils.dart';

/// 一条变更项的类型：新增 / 优化 / 修复 / 移除。
class ChangeSection {
  final String type;
  final List<String> items;
  const ChangeSection(this.type, this.items);

  static const newKey = 'new';
  static const improveKey = 'improve';
  static const fixKey = 'fix';
  static const removeKey = 'remove';

  String get label => switch (type) {
        newKey => '新增',
        improveKey => '优化',
        fixKey => '修复',
        removeKey => '移除',
        _ => '变更',
      };

  static ChangeSection fromJson(Map<String, dynamic> m) {
    final raw = m['items'];
    return ChangeSection(
      (m['type'] ?? 'change').toString(),
      raw is List
          ? raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
          : const <String>[],
    );
  }
}

/// 一个版本的更新内容。
class ChangeEntry {
  final String version;
  final String date;
  final String summary;
  final List<ChangeSection> sections;

  const ChangeEntry({
    required this.version,
    this.date = '',
    this.summary = '',
    this.sections = const [],
  });

  bool get isEmpty => sections.every((s) => s.items.isEmpty);

  /// 是否只是占位（发布脚本没写内容时提示用）。
  List<ChangeSection> get nonEmpty =>
      sections.where((s) => s.items.isNotEmpty).toList();

  static ChangeEntry fromJson(Map<String, dynamic> m) {
    final raw = m['sections'];
    return ChangeEntry(
      version: (m['version'] ?? '').toString(),
      date: (m['date'] ?? '').toString(),
      summary: (m['summary'] ?? '').toString(),
      sections: raw is List
          ? raw
              .whereType<Map>()
              .map((e) => ChangeSection.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const <ChangeSection>[],
    );
  }
}

/// 整份更新日志：按版本从新到旧。
class Changelog {
  final String latest;
  final List<ChangeEntry> releases;

  const Changelog({required this.latest, required this.releases});

  static const empty = Changelog(latest: '', releases: []);

  ChangeEntry? entryFor(String version) {
    for (final r in releases) {
      if (r.version == version) return r;
    }
    return null;
  }

  /// 当前版本之后的所有版本（给「更新内容」列表用）：
  /// 返回 [当前版本之后的新版本们, 当前版本或最近一条]。
  List<ChangeEntry> get history {
    final out = <ChangeEntry>[];
    for (final r in releases) {
      if (r.isEmpty) continue;
      out.add(r);
    }
    return out;
  }

  static Changelog parse(String source) {
    final m = jsonDecode(source);
    if (m is! Map) return empty;
    final raw = m['releases'];
    final list = raw is List
        ? raw
            .whereType<Map>()
            .map((e) => ChangeEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <ChangeEntry>[];
    // 兜底按版本倒序，配置文件写错顺序也不会乱
    list.sort((a, b) => compareVersions(b.version, a.version));
    return Changelog(
      latest: (m['latest'] ?? (list.isEmpty ? '' : list.first.version))
          .toString(),
      releases: list,
    );
  }

  static Changelog? _cache;
  static Changelog get cached => _cache ?? empty;

  /// 本地 assets 版本：永远可用，启动弹窗用它（不阻塞网络）。
  static Future<Changelog> loadLocal() async {
    if (_cache != null) return _cache!;
    try {
      final s = await rootBundle.loadString('assets/changelog.json');
      _cache = parse(s);
    } catch (_) {
      _cache = empty;
    }
    return _cache!;
  }

  /// 拉远端最新（用于「关于 → 更新内容」里补充发布后的新条目）。
  /// 私有仓库 / 无网络时直接回落本地，不打扰用户。
  static Future<Changelog> load({bool refresh = false}) async {
    final local = await loadLocal();
    if (!refresh || Platform.environment.containsKey('FLUTTER_TEST')) {
      return local;
    }
    final remote = await fetchRemote();
    if (remote == null || remote.releases.isEmpty) return local;
    _cache = remote;
    return remote;
  }

  /// 直接抓 GitHub raw 上的 changelog.json，失败返回 null。
  static Future<Changelog?> fetchRemote({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(Uri.parse(kChangelogRawUrl));
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      req.headers.set(HttpHeaders.userAgentHeader, 'lan/$kAppVersion');
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final parsed = parse(body);
      return parsed.releases.isEmpty ? null : parsed;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
