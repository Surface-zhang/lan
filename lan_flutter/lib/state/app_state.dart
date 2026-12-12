// 全局应用状态：游戏库、扫描进度、筛选排序、选中项与启动反馈。

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import '../models/game.dart';
import '../services/sidecar.dart';
import '../services/ui_settings.dart';
import '../theme.dart' show C, AppTheme;

class ProviderProgress {
  final String provider;
  String status;
  int count;
  String detail;
  ProviderProgress(this.provider, this.status, this.count, this.detail);

  String get label => switch (provider) {
        'steam' => 'Steam 库',
        'epic' => 'Epic 库',
        'local-shortcut' => '快捷方式',
        'local-registry' => '注册表',
        _ => provider,
      };
}

class AppState extends ChangeNotifier {
  List<Game> games = [];

  /// 自动识别出的软件候选：不在游戏库，等用户在「添加游戏」里手动挑入库。
  List<Game> softwares = [];
  Map<String, ProviderProgress> progress = {};
  List<Map<String, dynamic>> scanErrors = [];
  bool scanning = false;
  bool everScanned = false;

  String nav = 'library'; // library / favorites / recent / settings
  bool sidebarCollapsed = false;

  /// 侧栏「游戏库」下的分库列表：默认展开，可手动收起（持久化）。
  bool libraryExpanded = true;

  String query = '';
  String sourceFilter = 'all';
  String sortKey = 'library'; // library / name / recent / size
  String viewMode = 'card'; // card 卡片网格 / list 文字列表
  Game? selected;

  bool lightMode = true;

  /// 当前外观主题（白天标准 / 白天玻璃 / 夜间标准 / 夜间玻璃），与 [C.theme] 同步。
  AppTheme theme = AppTheme.light;

  /// 当前主题的中文名（侧栏与设置页显示用）。
  String get themeLabel => switch (theme) {
        AppTheme.light => '白天',
        AppTheme.glass => '白天玻璃',
        AppTheme.dark => '夜间',
        AppTheme.darkGlass => '夜间玻璃',
      };

  bool launching = false;
  String launchMsg = '';
  bool launchError = false;

  /// 首次冷启动：库为空时立刻扫描并显示骨架屏。
  /// flutter_test 环境下跳过（冒烟测试不能拉真实子进程）。
  Future<void> initialLoad() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    await scan();
  }

  Future<void> scan() async {
    if (scanning) return;
    scanning = true;
    progress = {};
    notifyListeners();
    try {
      final out = await Sidecar.scan(
        onProgress: (m) {
          final p = m['provider'] as String;
          progress[p] = ProviderProgress(p, (m['status'] ?? '') as String,
              (m['count'] ?? 0) as int, (m['detail'] ?? '') as String);
          notifyListeners();
        },
      );
      games = out.games.map(Game.fromJson).toList();
      final knownIds = games.map((g) => g.id).toSet();
      softwares = out.softwares
          .map(Game.fromJson)
          .where((s) => !knownIds.contains(s.id))
          .toList();
      scanErrors = out.errors;
      if (selected != null) {
        final still = games.where((g) => g.id == selected!.id).toList();
        selected = still.isEmpty ? null : still.first;
      }
      everScanned = true;
    } catch (e) {
      // SidecarException 之外的（如 ProcessException）也要让用户看到原因
      launchMsg = '扫描失败：$e';
      launchError = true;
      everScanned = true;
    } finally {
      scanning = false;
      notifyListeners();
    }
  }

  /// 当前导航/筛选/排序下的可见游戏。
  List<Game> get visible {
    var list = games;
    if (nav == 'favorites') {
      list = list.where((g) => g.isFavorite).toList();
    } else if (nav == 'recent') {
      list = list.where((g) => g.lastLaunchedAt.isNotEmpty).toList()
        ..sort((a, b) =>
            b.lastLaunchedAt.compareTo(a.lastLaunchedAt));
    }
    if (sourceFilter != 'all') {
      list = list.where((g) => _matchSource(g, sourceFilter)).toList();
    }
    final q = query.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((g) => g.name.toLowerCase().contains(q)).toList();
    }
    if (sortKey == 'library') {
      // 手动排序：sort_index 升序；未参与排序的（0）排在最前，保持库顺序
      list = [...list]..sort((a, b) => a.sortIndex.compareTo(b.sortIndex));
    } else if (sortKey == 'name') {
      list = [...list]..sort((a, b) => a.name.compareTo(b.name));
    } else if (sortKey == 'size') {
      list = [...list]..sort((a, b) => b.installSize - a.installSize);
    } else if (sortKey == 'recent') {
      list = [...list]..sort((a, b) =>
          b.lastLaunchedAt.compareTo(a.lastLaunchedAt));
    }
    return list;
  }

  /// 来源归类：steam / epic / wegame 是平台来源，其余（快捷方式、注册表等）算「本地」。
  static bool _matchSource(Game g, String key) {
    final s = g.librarySource;
    if (key == 'local') {
      return s != 'steam' && s != 'epic' && s != 'wegame';
    }
    return s == key;
  }

  /// 浮层拖拽时当前被拖的卡片 id（卡片与来源行据此高亮/淡出）。
  String? draggingId;

  void beginDrag(String id) {
    draggingId = id;
    notifyListeners();
  }

  void endDrag() {
    if (draggingId == null) return;
    draggingId = null;
    notifyListeners();
  }

  /// 拖拽排序：把 [dragId] 放到 [targetId] 的前/后，并持久化。
  /// 只调整库内顺序，游戏文件一律不动。
  Future<void> reorderGame(
      String dragId, String targetId, {bool before = true}) async {
    if (dragId == targetId) return;
    final order = [...games]..sort((a, b) => a.sortIndex.compareTo(b.sortIndex));
    final from = order.indexWhere((g) => g.id == dragId);
    if (from < 0) return;
    final moved = order.removeAt(from);
    var to = order.indexWhere((g) => g.id == targetId);
    if (to < 0) {
      order.insert(from, moved);
      return;
    }
    if (!before) to += 1;
    order.insert(to, moved);
    for (var i = 0; i < order.length; i++) {
      order[i].sortIndex = i + 1;
    }
    games = order;
    // 手动拖过就按库顺序看，否则看不见结果
    sortKey = 'library';
    notifyListeners();
    await _persistOrder();
  }

  /// 把卡片拖到侧栏某个库分组下（只改归组，不动游戏文件）。
  /// [key] 为 'all' 时清除手动归组，回到真实来源。
  Future<void> moveToLibrary(String gameId, String key) async {
    final target = key == 'all' ? '' : key;
    final idx = games.indexWhere((g) => g.id == gameId);
    if (idx < 0) return;
    if (games[idx].manualSource == target) return;
    games[idx].manualSource = target;
    notifyListeners();
    try {
      final library = await Sidecar.setManualSource(gameId, target);
      games = library.map(Game.fromJson).toList();
      if (selected?.id == gameId) {
        final updated = games.where((x) => x.id == gameId).toList();
        if (updated.isNotEmpty) selected = updated.first;
      }
      // 只有归入某个库才报一句（说明卡片去了哪儿）。拖回「全部游戏」时
      // 卡片已经出现在原来的分组里，再用「已恢复真实来源」解释一遍纯属噪音。
      launchMsg = target.isEmpty ? '' : '已移入 ${_libraryLabel(target)} 库';
      launchError = false;
      notifyListeners();
    } on SidecarException catch (e) {
      launchMsg = e.message;
      launchError = true;
      notifyListeners();
    }
  }

  static String _libraryLabel(String key) => switch (key) {
        'steam' => 'Steam',
        'epic' => 'Epic',
        'wegame' => 'WeGame',
        'local' => '本地',
        _ => key,
      };

  Future<void> _persistOrder() async {
    try {
      final library = await Sidecar.reorder(games.map((g) => g.id).toList());
      games = library.map(Game.fromJson).toList();
      notifyListeners();
    } on SidecarException catch (e) {
      launchMsg = e.message;
      launchError = true;
      notifyListeners();
    }
  }

  /// 某个来源下的数量（侧栏子项显示用）。
  int countBySource(String key) => key == 'all'
      ? games.length
      : games.where((g) => _matchSource(g, key)).length;

  void setNav(String nav) {
    this.nav = nav;
    selected = null;
    notifyListeners();
  }

  Future<void> toggleSidebar() async {
    sidebarCollapsed = !sidebarCollapsed;
    notifyListeners();
    await saveSidebarCollapsed(sidebarCollapsed);
  }

  /// 启动时恢复上次的侧栏形态（不写回文件）。
  void restoreSidebarCollapsed(bool v) {
    if (sidebarCollapsed == v) return;
    sidebarCollapsed = v;
    notifyListeners();
  }

  /// 收起/展开侧栏分库。收起时不保留看不见的来源筛选，避免列表被隐形过滤。
  Future<void> toggleLibraryExpanded() async {
    libraryExpanded = !libraryExpanded;
    if (!libraryExpanded && sourceFilter != 'all') sourceFilter = 'all';
    notifyListeners();
    await saveLibraryExpanded(libraryExpanded);
  }

  /// 启动时恢复上次的分库展开状态（不写回文件）。
  void restoreLibraryExpanded(bool v) {
    if (libraryExpanded == v) return;
    libraryExpanded = v;
    notifyListeners();
  }

  void setQuery(String q) {
    query = q;
    notifyListeners();
  }

  void setSourceFilter(String f) {
    sourceFilter = f;
    notifyListeners();
  }

  void setSortKey(String key) {
    sortKey = key;
    notifyListeners();
  }

  void setViewMode(String mode) {
    viewMode = mode;
    notifyListeners();
  }

  /// 切换外观主题：同步全局调色板并持久化。
  Future<void> setTheme(AppTheme t) async {
    if (theme == t) return;
    theme = t;
    lightMode = t != AppTheme.dark && t != AppTheme.darkGlass;
    C.theme = t;
    notifyListeners();
    await saveTheme(t.name);
  }

  /// 侧栏底部按钮：白天 → 白天玻璃 → 夜间 → 夜间玻璃 → 白天。
  Future<void> cycleTheme() => setTheme(switch (theme) {
        AppTheme.light => AppTheme.glass,
        AppTheme.glass => AppTheme.dark,
        AppTheme.dark => AppTheme.darkGlass,
        AppTheme.darkGlass => AppTheme.light,
      });

  /// 兼容旧的「深色外观」开关。
  Future<void> setLightMode(bool v) =>
      setTheme(v ? AppTheme.light : AppTheme.dark);

  /// 启动时恢复上次的主题（不写回文件）。
  void restoreTheme(AppTheme t) {
    theme = t;
    lightMode = t != AppTheme.dark && t != AppTheme.darkGlass;
    C.theme = t;
    notifyListeners();
  }

  void select(Game? g) {
    selected = g;
    launching = false;
    launchMsg = '';
    launchError = false;
    notifyListeners();
  }

  /// 关闭详情栏（第三栏）。
  void deselect() => select(null);

  /// 设置游戏 MOD 目录（用户自选文件夹）。
  Future<void> setModDir(Game g, String dir) async {
    try {
      final library = await Sidecar.setModDir(g.id, dir);
      games = library.map(Game.fromJson).toList();
      if (selected?.id == g.id) {
        final updated = games.where((x) => x.id == g.id).toList();
        if (updated.isNotEmpty) selected = updated.first;
      }
      notifyListeners();
    } on SidecarException catch (e) {
      launchMsg = e.message;
      launchError = true;
      notifyListeners();
    }
  }

  Future<void> toggleFavorite(Game g) async {
    try {
      final library = await Sidecar.setFavorite(g.id, !g.isFavorite);
      games = library.map(Game.fromJson).toList();
      if (selected?.id == g.id) {
        final updated = games.where((x) => x.id == g.id).toList();
        if (updated.isNotEmpty) selected = updated.first;
      }
      notifyListeners();
    } on SidecarException catch (e) {
      launchMsg = e.message;
      launchError = true;
      notifyListeners();
    }
  }

  Future<void> remove(String id) async {
    final library = await Sidecar.delete(id);
    games = library.map(Game.fromJson).toList();
    if (selected?.id == id) selected = null;
    notifyListeners();
  }

  Future<void> launch(Game g) async {
    launching = true;
    launchMsg = '正在启动 ${g.name}…';
    launchError = false;
    notifyListeners();
    try {
      final display = await Sidecar.launch(g.id);
      launchMsg = '已启动：$display';
      launching = false;
      final library = await Sidecar.markLaunched(g.id);
      games = library.map(Game.fromJson).toList();
      final updated = games.where((x) => x.id == g.id).toList();
      if (updated.isNotEmpty) selected = updated.first;
    } on SidecarException catch (e) {
      launching = false;
      launchMsg = e.message;
      launchError = true;
    }
    notifyListeners();
  }

  Future<void> saveGame(Game g) async {
    final library = await Sidecar.save(GameJson(g.toJson()));
    games = library.map(Game.fromJson).toList();
    final saved = games.where((x) => x.id == g.id).toList();
    selected = saved.isEmpty ? null : saved.first;
    // 已入库的候选不再出现在「添加」候选池
    softwares.removeWhere((s) => games.any((x) => x.id == s.id));
    notifyListeners();
  }
}

/// 由安装目录构造一个「添加游戏」用的本地条目。
Game buildLocalGame(String name, String exe, String installDir) {
  final norm = installDir.replaceAll('/', r'\').toLowerCase();
  return Game(
    id: 'local:$norm',
    name: name,
    source: 'local',
    installDir: installDir,
    launchMethod: 'executable',
    launchTarget: exe,
    workDir: exe.contains(r'\') ? exe.substring(0, exe.lastIndexOf(r'\')) : '',
    userEdited: true,
  );
}
