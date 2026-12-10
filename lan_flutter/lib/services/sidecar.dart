// Sidecar 服务：包装 Python scanner_cli.py 的进程调用。
//
// 协议见 E:/work/lan/scanner_cli.py 的模块注释：
// - stdout 永远只有一行结果 JSON；
// - scan 命令的进度事件走 stderr 的 NDJSON（逐行）。

import 'dart:async';
import 'dart:convert';
import 'dart:io';

class ScanOutput {
  final List<Map<String, dynamic>> games;
  final List<Map<String, dynamic>> softwares;
  final List<Map<String, dynamic>> errors;
  ScanOutput(this.games, this.softwares, this.errors);
}

class SidecarException implements Exception {
  final String message;
  SidecarException(this.message);
  @override
  String toString() => message;
}

class Sidecar {
  /// 容错 UTF-8 解码器：脏字节只影响该字符，不会抛异常打断整条管道。
  static const _utf8 = Utf8Decoder(allowMalformed: true);
  /// 显式指定的 Python 项目目录（开发调试用）。
  static String? get _envDir {
    final v = Platform.environment['LAN_SIDECAR_DIR']?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  /// 打包版随包分发的 sidecar：exe 同级的 sidecar 子目录下的 scanner_cli.exe。
  static String? get _packagedExe {
    try {
      final dir = File(Platform.resolvedExecutable).parent.path;
      for (final name in const ['scanner_cli.exe', 'lan_sidecar.exe']) {
        final path = '$dir\\sidecar\\$name';
        if (File(path).existsSync()) return path;
      }
    } catch (_) {/* 解析失败按开发模式处理 */}
    return null;
  }

  static String get _appDir => File(Platform.resolvedExecutable).parent.path;

  /// 开发期指向 Python 项目目录；打包版为 exe 同级目录。
  static String get root => _envDir ?? (_packagedExe != null ? _appDir : r'E:\work\lan');

  static String? _pythonExe;

  /// 解析可用的 Python 解释器。
  /// WindowsApps 里常有同名假 python（运行就弹商店、退出码非 0），
  /// 所以先用 where.exe 枚举全部候选，再逐个用 --version 实测。
  static Future<String> python() async {
    final cached = _pythonExe;
    if (cached != null) return cached;
    final candidates = <String>[
      if (Platform.environment['LAN_PYTHON'] != null)
        Platform.environment['LAN_PYTHON']!,
      'py',
    ];
    try {
      final r = await Process.run('where', ['python']);
      if (r.exitCode == 0) {
        candidates.addAll((r.stdout as String)
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty));
      }
    } catch (_) {/* where 不可用就直接试候选 */}
    for (final cmd in candidates) {
      try {
        final r = await Process.run(cmd, ['--version']);
        if (r.exitCode == 0) {
          _pythonExe = cmd;
          return cmd;
        }
      } catch (_) {/* 换下一个候选 */}
    }
    throw SidecarException('找不到可用的 Python，请安装并加入 PATH');
  }

  /// 解析一次调用该用哪个可执行文件、哪些参数、在哪个目录跑。
  ///
  /// 三种情形：
  /// - 环境变量 LAN_SIDECAR_DIR：开发期直接跑 python scanner_cli.py；
  /// - 随包 sidecar 存在：直接跑 scanner_cli.exe，参数原样透传；
  /// - 都没有：回落到开发目录，仍用系统 Python。
  static Future<({String exe, List<String> args, String cwd})> _command(
      List<String> args) async {
    final env = _envDir;
    if (env != null) {
      return (exe: await python(), args: ['scanner_cli.py', ...args], cwd: env);
    }
    final packaged = _packagedExe;
    if (packaged != null) {
      return (exe: packaged, args: args, cwd: _appDir);
    }
    return (
      exe: await python(),
      args: ['scanner_cli.py', ...args],
      cwd: r'E:\work\lan',
    );
  }

  static Future<Map<String, dynamic>> _run(List<String> args) async {
    final cmd = await _command(args);
    // 不指定 stdoutEncoding，直接拿原始字节：打包版 sidecar 曾经在中文名上
    // 吐出过非法字节，容错解码只损坏那一个字符，不会让整段 JSON 解析失败。
    final result = await Process.run(
      cmd.exe,
      cmd.args,
      workingDirectory: cmd.cwd,
      stdoutEncoding: null,
      stderrEncoding: null,
    );
    final out = _utf8.convert(result.stdout as List<int>).trim();
    final err = _utf8.convert(result.stderr as List<int>).trim();
    if (out.isEmpty) {
      throw SidecarException(err.split('\n').last);
    }
    return jsonDecode(out) as Map<String, dynamic>;
  }

  /// 完整扫描；[onProgress] 收到 {"event":"progress", provider,status,count,detail}。
  static Future<ScanOutput> scan(
      {void Function(Map<String, dynamic>)? onProgress}) async {
    final cmd = await _command(const ['scan']);
    final process = await Process.start(
      cmd.exe,
      cmd.args,
      workingDirectory: cmd.cwd,
    );
    if (onProgress != null) {
      process.stderr
          .transform(_utf8)
          .transform(const LineSplitter())
          .listen((line) {
        try {
          final m = jsonDecode(line);
          if (m is Map<String, dynamic> && m['event'] == 'progress') {
            onProgress(m);
          }
        } catch (_) {/* 非 JSON 行忽略 */}
      });
    }
    final out = await process.stdout.transform(_utf8).join();
    final code = await process.exitCode;
    if (out.trim().isEmpty || code != 0) {
      throw SidecarException('扫描进程异常退出（exit=$code）');
    }
    final data = jsonDecode(out.trim()) as Map<String, dynamic>;
    return ScanOutput(
      List<Map<String, dynamic>>.from(data['games'] as List),
      List<Map<String, dynamic>>.from((data['softwares'] ?? []) as List),
      List<Map<String, dynamic>>.from((data['errors'] ?? []) as List),
    );
  }

  static Future<List<Map<String, dynamic>>> setFavorite(
      String id, bool value) async {
    final data = await _run(['favorite', '--id', id, '--value', value ? '1' : '0']);
    return List<Map<String, dynamic>>.from(data['games'] as List);
  }

  static Future<List<Map<String, dynamic>>> markLaunched(String id) async {
    final data = await _run(['launched', '--id', id]);
    return List<Map<String, dynamic>>.from(data['games'] as List);
  }

  static Future<List<Map<String, dynamic>>> delete(String id) async {
    final data = await _run(['delete', '--id', id]);
    return List<Map<String, dynamic>>.from(data['games'] as List);
  }

  static Future<List<Map<String, dynamic>>> setModDir(
      String id, String dir) async {
    final data = await _run(['set-mod-dir', '--id', id, '--dir', dir]);
    if (data['ok'] == false) {
      throw SidecarException((data['error'] ?? '设置 MOD 目录失败').toString());
    }
    return List<Map<String, dynamic>>.from(data['games'] as List);
  }

  /// 按给定顺序重排游戏库（只改库内顺序，不动游戏文件）。
  static Future<List<Map<String, dynamic>>> reorder(List<String> ids) async {
    final data = await _run(['reorder', '--ids', ...ids]);
    return List<Map<String, dynamic>>.from(data['games'] as List);
  }

  /// 把条目归到指定库分组；[source] 传空串表示恢复真实来源。
  static Future<List<Map<String, dynamic>>> setManualSource(
      String id, String source) async {
    final data = await _run(['set-source', '--id', id, '--source', source]);
    if (data['ok'] == false) {
      throw SidecarException((data['error'] ?? '移动失败').toString());
    }
    return List<Map<String, dynamic>>.from(data['games'] as List);
  }

  static Future<List<Map<String, dynamic>>> save(GameJson game) async {
    final data = await _run(['save', '--game', jsonEncode(game.toJson())]);
    return List<Map<String, dynamic>>.from(data['games'] as List);
  }

  /// 启动游戏；失败抛 SidecarException。
  static Future<String> launch(String id) async {
    final data = await _run(['launch', '--id', id]);
    if (data['ok'] != true) {
      throw SidecarException((data['error'] ?? '启动失败').toString());
    }
    return (data['display'] ?? '').toString();
  }

  /// 弹原生目录选择框；返回空串表示取消。
  static Future<String> pickDirectory() async {
    final data = await _run(['pick', '--kind', 'dir']);
    return (data['path'] ?? '').toString();
  }

  /// 弹原生文件选择框选 exe / 封面。
  static Future<String> pickFile({required String kind}) async {
    final data = await _run(['pick', '--kind', kind]);
    return (data['path'] ?? '').toString();
  }

  /// 目录 → 主程序识别。
  static Future<String> findMainExe(String dir) async {
    final data = await _run(['find-main-exe', '--dir', dir]);
    return (data['exe'] ?? '').toString();
  }
}

/// save 命令的入参（字段名与 Python Game.to_dict() 一致）。
class GameJson {
  final Map<String, dynamic> data;
  GameJson(Map<String, dynamic> game) : data = game;
  Map<String, dynamic> toJson() => data;
}
