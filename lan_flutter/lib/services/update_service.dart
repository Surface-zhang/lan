// 检查更新：问 GitHub 要 latest release，比版本号，必要时下载并安装。
// 只依赖 dart:io 的 HttpClient，不引入额外依赖。
//
// 私有仓库匿名访问会 404 —— 此时给出可读的原因，并允许用个人 token：
//   环境变量 LAN_GITHUB_TOKEN，或 %APPDATA%\LanGameLauncher\github_token.txt

import 'dart:convert';
import 'dart:io';

import '../app_meta.dart';
import 'version_utils.dart';

/// 一个 release 资产（安装包 / 便携包）。
class UpdateAsset {
  final String name;
  final String url;
  final int size;

  const UpdateAsset({required this.name, required this.url, this.size = 0});

  String get sizeLabel {
    if (size <= 0) return '';
    final mb = size / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  bool get isSetup => name.endsWith('-setup.exe');
  bool get isPortable => name.endsWith('-portable.zip');
}

enum UpdateCheckState {
  /// 已是最新
  upToDate,

  /// 有新版本
  available,

  /// 检查失败（网络 / 私有仓库 / 无 release）
  failed,
}

class UpdateResult {
  final UpdateCheckState state;
  final String currentVersion;
  final String latestVersion;
  final String releaseUrl;
  final String publishedAt;
  final List<UpdateAsset> assets;
  final String message;

  const UpdateResult({
    required this.state,
    required this.currentVersion,
    this.latestVersion = '',
    this.releaseUrl = '',
    this.publishedAt = '',
    this.assets = const [],
    this.message = '',
  });

  bool get hasUpdate => state == UpdateCheckState.available;

  /// 优先给安装包；没有就退便携包。
  UpdateAsset? get preferredAsset {
    for (final a in assets) {
      if (a.isSetup) return a;
    }
    for (final a in assets) {
      if (a.isPortable) return a;
    }
    return assets.isEmpty ? null : assets.first;
  }
}

class UpdateService {
  /// 可选的 GitHub token（私有仓库 / 提高限流额度时用）。
  static String? readToken() {
    final env = Platform.environment['LAN_GITHUB_TOKEN'];
    if (env != null && env.trim().isNotEmpty) return env.trim();
    try {
      final appData = Platform.environment['APPDATA'];
      if (appData == null) return null;
      final f = File('$appData\\LanGameLauncher\\github_token.txt');
      if (!f.existsSync()) return null;
      final t = f.readAsStringSync().trim();
      return t.isEmpty ? null : t;
    } catch (_) {
      return null;
    }
  }

  /// 下载目录：%LOCALAPPDATA%\LanGameLauncher\updates
  static Directory updatesDir() {
    final local = Platform.environment['LOCALAPPDATA'];
    final base = (local == null || local.isEmpty)
        ? Directory.systemTemp.path
        : '$local\\LanGameLauncher';
    return Directory('$base\\updates');
  }

  static Future<UpdateResult> check({
    String currentVersion = kAppVersion,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return UpdateResult(
        state: UpdateCheckState.failed,
        currentVersion: currentVersion,
        message: '测试环境不联网',
      );
    }
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(Uri.parse(kLatestReleaseApi));
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'lan/$currentVersion');
      final token = readToken();
      if (token != null) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      final res = await req.close().timeout(timeout);

      if (res.statusCode == 404 || res.statusCode == 401 || res.statusCode == 403)
      {
        // 私有仓库或无权限：换一条能给出下载入口的失败提示
        final body = await res.transform(utf8.decoder).join();
        return UpdateResult(
          state: UpdateCheckState.failed,
          currentVersion: currentVersion,
          releaseUrl: kReleasesUrl,
          message: _explain(res.statusCode, body),
        );
      }
      if (res.statusCode != 200) {
        return UpdateResult(
          state: UpdateCheckState.failed,
          currentVersion: currentVersion,
          releaseUrl: kReleasesUrl,
          message: 'GitHub 返回 ${res.statusCode}',
        );
      }

      final body = await res.transform(utf8.decoder).join();
      final m = jsonDecode(body);
      if (m is! Map) {
        return UpdateResult(
          state: UpdateCheckState.failed,
          currentVersion: currentVersion,
          releaseUrl: kReleasesUrl,
          message: '返回内容无法解析',
        );
      }

      final tag = (m['tag_name'] ?? '').toString();
      final latest = tag.startsWith('v') ? tag.substring(1) : tag;
      final assets = <UpdateAsset>[];
      final rawAssets = m['assets'];
      if (rawAssets is List) {
        for (final a in rawAssets.whereType<Map>()) {
          final name = (a['name'] ?? '').toString();
          final url = (a['browser_download_url'] ?? '').toString();
          final size = a['size'] is int ? a['size'] as int : 0;
          if (name.isEmpty || url.isEmpty) continue;
          assets.add(UpdateAsset(name: name, url: url, size: size));
        }
      }

      final available = isNewerVersion(latest, currentVersion);
      return UpdateResult(
        state: available
            ? UpdateCheckState.available
            : UpdateCheckState.upToDate,
        currentVersion: currentVersion,
        latestVersion: latest,
        releaseUrl: m['html_url']?.toString() ?? kReleasesUrl,
        publishedAt: (m['published_at'] ?? '').toString(),
        assets: assets,
      );
    } catch (e) {
      return UpdateResult(
        state: UpdateCheckState.failed,
        currentVersion: currentVersion,
        releaseUrl: kReleasesUrl,
        message: '连接 GitHub 失败：${_short(e)}',
      );
    } finally {
      client.close(force: true);
    }
  }

  static String _explain(int code, String body) {
    if (code == 401 || code == 403) return '需要授权（GitHub token 无效或无权限）';
    if (body.contains('Not Found')) {
      return '仓库当前为私有，无法免登录检查。可改用「打开发布页」手动下载。'
          '（想自动检查与下载：把仓库设为公开，或在本机放置只读 token）';
    }
    return 'GitHub 返回 $code';
  }

  static String _short(Object e) {
    final s = e.toString();
    return s.length > 90 ? '${s.substring(0, 90)}…' : s;
  }

  /// 下载资产到 updates 目录，返回本地文件。onProgress 为 0..1。
  static Future<File> download(
    UpdateAsset asset, {
    void Function(double progress)? onProgress,
  }) async {
    final dir = updatesDir()..createSync(recursive: true);
    final target = File('${dir.path}\\${asset.name}');
    final part = File('${target.path}.part');

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await client.getUrl(Uri.parse(asset.url));
      req.headers.set(HttpHeaders.userAgentHeader, 'lan/$kAppVersion');
      final token = readToken();
      if (token != null) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      final res = await req.close();
      if (res.statusCode != 200) {
        throw HttpException('下载失败：HTTP ${res.statusCode}');
      }
      final total = res.contentLength > 0
          ? res.contentLength
          : (asset.size > 0 ? asset.size : 0);
      final sink = part.openWrite();
      var received = 0;
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) onProgress?.call(received / total);
        }
      } finally {
        await sink.close();
      }
      if (target.existsSync()) target.deleteSync();
      part.renameSync(target.path);
      onProgress?.call(1);
      return target;
    } finally {
      client.close(force: true);
      if (part.existsSync()) {
        try {
          part.deleteSync();
        } catch (_) {}
      }
    }
  }

  /// 用系统默认程序打开链接（Windows 走 explorer，等价于双击）。
  static void openUrl(String url) {
    if (url.isEmpty) return;
    if (Platform.isWindows) {
      Process.run('explorer.exe', [url]);
    } else {
      Process.run('open', [url]);
    }
  }

  /// 打开文件所在文件夹并选中它。
  static void revealFile(File f) {
    if (Platform.isWindows) {
      Process.run('explorer.exe', ['/select,${f.path}']);
    } else {
      Process.run('open', ['-R', f.path]);
    }
  }

  /// 静默/正常启动安装包（NSIS 会先 taskkill lan.exe）。
  static Future<void> runInstaller(File f) async {
    await Process.start(f.path, const [], mode: ProcessStartMode.detached);
  }
}
