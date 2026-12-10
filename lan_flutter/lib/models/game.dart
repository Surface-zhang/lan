// Game 数据模型 —— 字段与 Python 端 launcher/models.py 保持一致。

class Game {
  final String id;
  String name;
  final String source; // steam / epic / local
  final String installDir;
  final String launchMethod; // protocol / executable
  final String launchTarget;
  final String launchArgs;
  final String workDir;
  final String iconPath;
  final String coverPath;
  final String externalId;
  bool isFavorite;
  final String lastLaunchedAt;
  final bool userEdited;
  final int installSize;

  /// 手动拖拽排序位次（1 起，0 = 未参与手动排序）。
  int sortIndex;

  /// 用户把卡片拖到别的库分组（steam / epic / wegame / local），空 = 按真实来源。
  String manualSource;

  final String modDir; // MOD 目录（用户自选），空表示未设置

  Game({
    required this.id,
    required this.name,
    required this.source,
    this.installDir = '',
    this.launchMethod = 'protocol',
    this.launchTarget = '',
    this.launchArgs = '',
    this.workDir = '',
    this.iconPath = '',
    this.coverPath = '',
    this.externalId = '',
    this.isFavorite = false,
    this.lastLaunchedAt = '',
    this.userEdited = false,
    this.installSize = 0,
    this.sortIndex = 0,
    this.manualSource = '',
    this.modDir = '',
  });

  factory Game.fromJson(Map<String, dynamic> j) => Game(
        id: j['id'] as String,
        name: (j['name'] ?? '') as String,
        source: (j['source'] ?? 'local') as String,
        installDir: (j['install_dir'] ?? '') as String,
        launchMethod: (j['launch_method'] ?? 'protocol') as String,
        launchTarget: (j['launch_target'] ?? '') as String,
        launchArgs: (j['launch_args'] ?? '') as String,
        workDir: (j['work_dir'] ?? '') as String,
        iconPath: (j['icon_path'] ?? '') as String,
        coverPath: (j['cover_path'] ?? '') as String,
        externalId: (j['external_id'] ?? '') as String,
        isFavorite: (j['is_favorite'] ?? false) as bool,
        lastLaunchedAt: (j['last_launched_at'] ?? '') as String,
        userEdited: (j['user_edited'] ?? false) as bool,
        installSize: (j['install_size'] ?? 0) as int,
        sortIndex: (j['sort_index'] ?? 0) as int,
        manualSource: (j['manual_source'] ?? '') as String,
        modDir: (j['mod_dir'] ?? '') as String,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'source': source,
        'install_dir': installDir,
        'launch_method': launchMethod,
        'launch_target': launchTarget,
        'launch_args': launchArgs,
        'work_dir': workDir,
        'icon_path': iconPath,
        'cover_path': coverPath,
        'external_id': externalId,
        'is_favorite': isFavorite,
        'last_launched_at': lastLaunchedAt,
        'user_edited': userEdited,
        'install_size': installSize,
        'sort_index': sortIndex,
        'manual_source': manualSource,
        'mod_dir': modDir,
      };

  /// 复制并覆盖指定字段（modDir 等用户附加数据的更新入口）。
  Game copyWith({String? modDir}) => Game(
        id: id,
        name: name,
        source: source,
        installDir: installDir,
        launchMethod: launchMethod,
        launchTarget: launchTarget,
        launchArgs: launchArgs,
        workDir: workDir,
        iconPath: iconPath,
        coverPath: coverPath,
        externalId: externalId,
        isFavorite: isFavorite,
        lastLaunchedAt: lastLaunchedAt,
        userEdited: userEdited,
        installSize: installSize,
        sortIndex: sortIndex,
        manualSource: manualSource,
        modDir: modDir ?? this.modDir,
      );

  /// 分组用的来源：手动归组优先，否则按真实来源。
  String get librarySource =>
      manualSource.isNotEmpty ? manualSource : source.toLowerCase();

  String get sourceLabel => switch (librarySource) {
        'steam' => 'Steam',
        'epic' => 'Epic',
        'wegame' => 'WeGame',
        _ => '本地',
      };

  String get sizeLabel {
    if (installSize <= 0) return '';
    const gb = 1024 * 1024 * 1024;
    final mb = 1024 * 1024;
    if (installSize >= gb) return '${(installSize / gb).toStringAsFixed(1)} GB';
    if (installSize >= mb) return '${(installSize / mb).round()} MB';
    return '$installSize B';
  }
}
