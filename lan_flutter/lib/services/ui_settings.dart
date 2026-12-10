// UI 偏好持久化：%APPDATA%\LanGameLauncher\ui_settings.json
// 存浅色模式开关与侧栏分库展开状态；测试环境跳过文件读写。

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../theme.dart' show AppTheme;

String? _settingsPathForTest;

@visibleForTesting
void setSettingsPathForTest(String? path) => _settingsPathForTest = path;

File? _settingsFile() {
  if (_settingsPathForTest != null) return File(_settingsPathForTest!);
  if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
  final appData = Platform.environment['APPDATA'];
  if (appData == null || appData.isEmpty) return null;
  return File('$appData\\LanGameLauncher\\ui_settings.json');
}

Map<String, dynamic> _read() {
  final f = _settingsFile();
  if (f == null) return {};
  try {
    if (!f.existsSync()) return {};
    final m = jsonDecode(f.readAsStringSync());
    return m is Map ? Map<String, dynamic>.from(m) : {};
  } catch (_) {
    return {};
  }
}

/// 合并写入一个键，保留其余偏好。
void _writeKey(String key, Object? value) {
  final f = _settingsFile();
  if (f == null) return;
  try {
    final m = _read();
    m[key] = value;
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(jsonEncode(m));
  } catch (_) {
    // 写入失败不致命：偏好退化为会话内生效
  }
}

Future<bool> loadLightSetting() async {
  // 默认浅色（Apple Light）
  final m = _read();
  return m['light'] is bool ? m['light'] as bool : true;
}

Future<void> saveLightSetting(bool v) async => _writeKey('light', v);

/// 外观主题：'light' / 'dark' / 'glass'。
/// 兼容旧版本只存 `light` 布尔值的情形。
Future<AppTheme> loadTheme() async {
  final m = _read();
  final s = m['theme'];
  if (s is String) {
    for (final t in AppTheme.values) {
      if (t.name == s) return t;
    }
  }
  return m['light'] is bool && !(m['light'] as bool)
      ? AppTheme.dark
      : AppTheme.light;
}

Future<void> saveTheme(String name) async => _writeKey('theme', name);

/// 侧栏「游戏库」的分库列表：默认展开。
Future<bool> loadLibraryExpanded() async {
  final m = _read();
  return m['libraryExpanded'] is bool ? m['libraryExpanded'] as bool : true;
}

Future<void> saveLibraryExpanded(bool v) async =>
    _writeKey('libraryExpanded', v);

/// 侧栏是否收起：默认展开，记住上次的形态。
Future<bool> loadSidebarCollapsed() async {
  final m = _read();
  return m['sidebarCollapsed'] is bool ? m['sidebarCollapsed'] as bool : false;
}

Future<void> saveSidebarCollapsed(bool v) async =>
    _writeKey('sidebarCollapsed', v);

/// 上次启动看到的版本号：版本变化时弹一次「更新内容」。
Future<String> loadLastSeenVersion() async {
  final v = _read()['lastSeenVersion'];
  return v is String ? v : '';
}

Future<void> saveLastSeenVersion(String version) async =>
    _writeKey('lastSeenVersion', version);

/// N 网 API Key（用户自己在 nexusmods.com 申请，用于 MOD 数据直读）。
Future<String> loadNexusApiKey() async {
  final v = _read()['nexusApiKey'];
  return v is String ? v : '';
}

Future<void> saveNexusApiKey(String key) async =>
    _writeKey('nexusApiKey', key);
