// 右侧检查器（macOS Inspector）：封面 + 标题 + 主操作 + 分组信息 + 更多信息（含 MOD 开关）。
// 对话框统一改为 macOS sheet 语言：分组表单 + 右下角按钮。

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/game.dart';
import '../services/sidecar.dart';
import '../state/app_state.dart';
import '../theme.dart';

class DetailPanel extends StatefulWidget {
  final AppState state;
  const DetailPanel({super.key, required this.state});

  @override
  State<DetailPanel> createState() => _DetailPanelState();
}

class _DetailPanelState extends State<DetailPanel> {
  bool _more = false;

  @override
  void didUpdateWidget(covariant DetailPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.selected?.id != widget.state.selected?.id) {
      _more = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.state.selected;
    final state = widget.state;
    return ColoredBox(
      // 玻璃主题的面板底由外层 glassPanel 提供，这里保持透明露出玻璃
      color: C.glass ? const Color(0x00FFFFFF) : C.panelAlt,
      child: g == null
          ? emptyState('选择一款游戏', icon: AppIcon.library, hint: '详情会显示在这里')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 标题条：不写字，只留右侧关闭按钮（macOS 检查器同样无标题）
                SizedBox(
                  height: 36,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
                    child: Row(
                      children: [
                        const Spacer(),
                        _IconButton(
                          icon: AppIcon.close,
                          tooltip: '关闭检查器',
                          onTap: state.deselect,
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                    child: _InspectorBody(
                      key: ValueKey('${g.id}:$_more'),
                      game: g,
                      state: state,
                      more: _more,
                      onToggleMore: () => setState(() => _more = !_more),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _InspectorBody extends StatelessWidget {
  final Game game;
  final AppState state;
  final bool more;
  final VoidCallback onToggleMore;

  const _InspectorBody({
    super.key,
    required this.game,
    required this.state,
    required this.more,
    required this.onToggleMore,
  });

  String get _launchedLabel {
    final ts = game.lastLaunchedAt;
    if (ts.isEmpty) return '从未启动';
    return ts.length >= 10 ? ts.substring(0, 10) : ts;
  }

  String get _locationLabel {
    final raw =
        game.installDir.isNotEmpty ? game.installDir : game.launchTarget;
    return raw.isEmpty ? '—' : raw;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── 封面 ──
        ClipRRect(
          borderRadius: BorderRadius.circular(C.r10),
          child: AspectRatio(
            aspectRatio: 2.14,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (game.coverPath.isNotEmpty &&
                    File(game.coverPath).existsSync())
                  Image.file(
                    File(game.coverPath),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => _gradient(),
                  )
                else
                  _gradient(),
                // 左侧图标压角（类似 App Store 详情）
                if (game.iconPath.isNotEmpty &&
                    File(game.iconPath).existsSync())
                  Positioned(
                    left: 10,
                    bottom: 10,
                    child: Container(
                      width: 46,
                      height: 46,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.18),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Image.file(
                        File(game.iconPath),
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, _, _) => const SizedBox.expand(),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // ── 标题 ──
        Text(
          game.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: C.title,
        ),
        const SizedBox(height: 3),
        Text(
          '${game.sourceLabel} · ${game.sizeLabel.isEmpty ? "体积计算中" : game.sizeLabel}',
          style: C.footnote,
        ),
        const SizedBox(height: 12),
        // ── 主操作 ──
        AppleButton(
          label: state.launching
              ? '正在启动…'
              : state.launchError
                  ? '启动失败，点击重试'
                  : '启动游戏',
          icon: AppIcon.play,
          kind: AppleButtonKind.primary,
          height: 32,
          block: true,
          onTap: () => state.launch(game),
        ),
        if (state.launchMsg.isNotEmpty) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                state.launchError ? AppIcon.warning : AppIcon.check,
                size: 11,
                color: state.launchError ? C.danger : C.secondary,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  state.launchMsg,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: C.style(10.5,
                      color: state.launchError ? C.danger : C.secondary,
                      spacing: 0),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: AppleButton(
                label: game.isFavorite ? '已收藏' : '收藏',
                icon: game.isFavorite ? AppIcon.star : AppIcon.favorites,
                height: 32,
                fontSize: 13,
                onTap: () => state.toggleFavorite(game),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: AppleButton(
                label: '编辑',
                icon: AppIcon.edit,
                height: 32,
                fontSize: 13,
                onTap: () => showEditDialog(context, state, game),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: AppleButton(
                label: '删除',
                kind: AppleButtonKind.destructive,
                height: 32,
                fontSize: 13,
                onTap: () => _confirmDelete(context, state, game),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // ── 信息分组 ──
        _GroupLabel('信息'),
        GroupPanel(
          child: Column(
            children: [
              InfoRow('位置', _locationLabel),
              InfoRow('启动方式',
                  game.launchMethod == 'protocol' ? '平台协议' : '直接运行'),
              InfoRow('安装体积',
                  game.sizeLabel.isEmpty ? '计算中…' : game.sizeLabel),
              InfoRow('最近启动', _launchedLabel, last: true),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // ── 更多信息（可展开）──
        _GroupLabel('更多'),
        GroupPanel(
          child: Column(
            children: [
              _DisclosureRow(
                label: '更多信息',
                open: more,
                onTap: onToggleMore,
              ),
              if (more) ...[
                hairline(indent: 12),
                InfoRow('ID', game.id),
                if (game.launchArgs.isNotEmpty)
                  InfoRow('启动参数', game.launchArgs),
                _ActionRow(
                  icon: AppIcon.folder,
                  label: '打开安装目录',
                  onTap: () {
                    final dir = game.installDir;
                    if (dir.isNotEmpty) {
                      Process.run('explorer.exe', [dir]);
                    }
                  },
                ),
                hairline(indent: 12),
                // MOD 开关
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Icon(AppIcon.extension,
                          size: 14,
                          color: game.modDir.isNotEmpty
                              ? C.accent
                              : C.secondary),
                      const SizedBox(width: 6),
                      Text('MOD', style: C.style(12, color: C.label)),
                      const Spacer(),
                      if (game.modDir.isNotEmpty) ...[
                        Text('已启用',
                            style: C.style(11,
                                weight: FontWeight.w600, color: C.accent)),
                        const SizedBox(width: 6),
                      ],
                      AppleSwitch(
                        value: game.modDir.isNotEmpty,
                        onChanged: (v) async {
                          if (v) {
                            final dir = await Sidecar.pickDirectory();
                            if (dir.isNotEmpty) {
                              await state.setModDir(game, dir);
                            }
                          } else {
                            await state.setModDir(game, '');
                          }
                        },
                      ),
                    ],
                  ),
                ),
                if (game.modDir.isNotEmpty) ...[
                  hairline(indent: 12),
                  InfoRow('目录', game.modDir, last: true),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: AppleButton(
                            label: '打开',
                            icon: AppIcon.folder,
                            height: 30,
                            fontSize: 12.5,
                            onTap: () {
                              if (game.modDir.isNotEmpty) {
                                Process.run('explorer.exe', [game.modDir]);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: AppleButton(
                            label: '更换',
                            height: 30,
                            fontSize: 12.5,
                            onTap: () async {
                              final dir = await Sidecar.pickDirectory();
                              if (dir.isNotEmpty) {
                                await state.setModDir(game, dir);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _gradient() {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: coverGradient(game.name),
        ),
      ),
      child: Center(
        child: Text(
          (game.name.isEmpty ? '?' : game.name[0]).toUpperCase(),
          style: C.style(44,
              weight: FontWeight.w700,
              color: Colors.white.withValues(alpha: 0.9),
              spacing: 0),
        ),
      ),
    );
  }

  void _confirmDelete(BuildContext context, AppState state, Game g) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.16),
      builder: (ctx) => AppleDialogFrame(
        width: 380,
        title: '删除游戏',
        content: Text(
          '要从库中移除「${g.name}」吗？\n游戏文件不会被删除。',
          style: C.style(12.5, color: C.secondary, height: 1.45),
        ),
        actions: [
          AppleButton(
            label: '取消',
            height: 32,
            onTap: () => Navigator.pop(ctx),
          ),
          AppleButton(
            label: '删除',
            kind: AppleButtonKind.destructive,
            height: 32,
            onTap: () {
              Navigator.pop(ctx);
              state.remove(g.id);
            },
          ),
        ],
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final String text;
  const _GroupLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 6),
      child: Text(text,
          style: C.style(11, weight: FontWeight.w600, color: C.tertiary)),
    );
  }
}

class _DisclosureRow extends StatelessWidget {
  final String label;
  final bool open;
  final VoidCallback onTap;

  const _DisclosureRow({
    required this.label,
    required this.open,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Text(label, style: C.style(12, color: C.label)),
              const Spacer(),
              AnimatedRotation(
                turns: open ? 0.25 : 0,
                duration: C.fast,
                curve: C.ease,
                child: Icon(AppIcon.more, size: 14, color: C.tertiary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  State<_ActionRow> createState() => _ActionRowState();
}

class _ActionRowState extends State<_ActionRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: _hover ? C.hoverFill : Colors.transparent,
            border: Border(bottom: BorderSide(color: C.separator, width: 0.8)),
          ),
          child: Row(
            children: [
              Icon(widget.icon, size: 14, color: C.secondary),
              const SizedBox(width: 6),
              Text(widget.label, style: C.style(12, color: C.label)),
              const Spacer(),
              Icon(AppIcon.more, size: 12, color: C.tertiary),
            ],
          ),
        ),
      ),
    );
  }
}

class _IconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _IconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  State<_IconButton> createState() => _IconButtonState();
}

class _IconButtonState extends State<_IconButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: _hover ? C.hoverFill : Colors.transparent,
              borderRadius: BorderRadius.circular(C.r6),
            ),
            child: Icon(widget.icon, size: 15, color: C.secondary),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════ macOS Sheet 对话框 ═══════════════════════

/// 居中 sheet：标题 + 内容 + 发丝线分隔的按钮行。
class AppleDialogFrame extends StatelessWidget {
  final String title;
  final Widget content;
  final List<Widget> actions;
  final double width;

  const AppleDialogFrame({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.width = 480,
  });

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height - 160;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: width,
        constraints: BoxConstraints(maxHeight: maxH),
        decoration: BoxDecoration(
          color: C.panel,
          borderRadius: BorderRadius.circular(C.r12),
          border: Border.all(color: C.border, width: 0.8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: C.light ? 0.18 : 0.5),
              blurRadius: 40,
              offset: const Offset(0, 18),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
              child: Text(title, style: C.style(15, weight: FontWeight.w600)),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                child: content,
              ),
            ),
            hairline(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  for (int i = 0; i < actions.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    actions[i],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 打开「添加游戏」sheet（工具栏 + 设置页共用）。
Future<void> showAddGame(BuildContext context, AppState state) {
  return showEditDialog(context, state, null);
}

// ── 编辑/添加对话框 ──

Future<void> showEditDialog(
    BuildContext context, AppState state, Game? game) async {
  final name = TextEditingController(text: game?.name ?? '');
  final target = TextEditingController(text: game?.launchTarget ?? '');
  final args = TextEditingController(text: game?.launchArgs ?? '');
  final workdir = TextEditingController(text: game?.workDir ?? '');
  final cover = TextEditingController(text: game?.iconPath ?? '');
  String? installDir = game?.installDir;
  Game? picked;

  final ok = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.16),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialog) => AppleDialogFrame(
        title: game == null ? '添加游戏' : '编辑游戏',
        width: 480,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (game == null) ...[
              _field('名称', name),
              const SizedBox(height: 4),
              AppleButton(
                label: '从文件管理器选取应用',
                icon: AppIcon.folder,
                kind: AppleButtonKind.primary,
                height: 32,
                block: true,
                onTap: () async {
                  final p = await Sidecar.pickFile(kind: 'exe');
                  if (p.isEmpty) return;
                  target.text = p;
                  if (name.text.isEmpty) {
                    final base = p.split(r'\').last;
                    name.text = base.endsWith('.exe')
                        ? base.substring(0, base.length - 4)
                        : base;
                  }
                  final i = p.lastIndexOf(r'\');
                  if (i > 0) {
                    if (workdir.text.isEmpty) {
                      workdir.text = p.substring(0, i);
                    }
                    installDir ??= p.substring(0, i);
                  }
                  setDialog(() {});
                },
              ),
              const SizedBox(height: 8),
              // 已选应用回显
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: C.panelAlt,
                  borderRadius: BorderRadius.circular(C.r6),
                ),
                child: Row(
                  children: [
                    Icon(
                      target.text.isEmpty
                          ? Icons.add_circle_outline_rounded
                          : AppIcon.check,
                      size: 13,
                      color: target.text.isEmpty ? C.tertiary : C.accent,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        target.text.isEmpty ? '尚未选择应用' : target.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: C.style(
                          11.5,
                          color: target.text.isEmpty
                              ? C.secondary
                              : C.label,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (state.softwares.isNotEmpty) ...[
                const SizedBox(height: 14),
                _CandidatePanel(
                  state: state,
                  picked: () => picked,
                  onPick: (c) {
                    picked = c;
                    name.text = c.name;
                    target.text = c.launchTarget;
                    workdir.text = c.workDir;
                    installDir =
                        c.installDir.isNotEmpty ? c.installDir : null;
                    cover.text = c.iconPath;
                    setDialog(() {});
                  },
                ),
              ],
            ] else ...[
              _field('名称', name),
              _field('启动目标', target, buttons: [
                ('选取', () async {
                  final p = await Sidecar.pickFile(kind: 'exe');
                  if (p.isEmpty) return;
                  target.text = p;
                  if (name.text.isEmpty) {
                    final base = p.split(r'\').last;
                    name.text = base.endsWith('.exe')
                        ? base.substring(0, base.length - 4)
                        : base;
                  }
                  if (workdir.text.isEmpty) {
                    final i = p.lastIndexOf(r'\');
                    if (i > 0) workdir.text = p.substring(0, i);
                  }
                }),
                ('目录', () async {
                  final dir = await Sidecar.pickDirectory();
                  if (dir.isEmpty) return;
                  installDir = dir;
                  final exe = await Sidecar.findMainExe(dir);
                  if (exe.isNotEmpty) {
                    target.text = exe;
                    if (name.text.isEmpty) {
                      final base = dir.endsWith(r'\')
                          ? dir.substring(0, dir.length - 1)
                          : dir;
                      name.text = base.split(r'\').last;
                    }
                    if (workdir.text.isEmpty) {
                      final i = exe.lastIndexOf(r'\');
                      if (i > 0) workdir.text = exe.substring(0, i);
                    }
                  }
                }),
              ]),
              _field('启动参数', args),
              _field('工作目录', workdir, buttons: [
                ('浏览', () async {
                  final p = await Sidecar.pickDirectory();
                  if (p.isNotEmpty) workdir.text = p;
                }),
              ]),
              _field('封面/图标', cover, buttons: [
                ('浏览', () async {
                  final p = await Sidecar.pickFile(kind: 'cover');
                  if (p.isNotEmpty) cover.text = p;
                }),
              ]),
            ],
          ],
        ),
        actions: [
          AppleButton(
            label: '取消',
            height: 32,
            onTap: () => Navigator.pop(ctx, false),
          ),
          AppleButton(
            label: '保存',
            kind: AppleButtonKind.primary,
            height: 32,
            onTap: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    ),
  );

  if (ok != true) return;
  if (name.text.isEmpty || target.text.isEmpty) return;

  final base = picked ??
      game ??
      buildLocalGame(name.text, target.text, installDir ?? target.text);
  base.name = name.text;
  final saved = Game(
    id: base.id,
    name: name.text,
    source: base.source,
    installDir: installDir ?? base.installDir,
    launchMethod: 'executable',
    launchTarget: target.text,
    launchArgs: args.text,
    workDir: workdir.text,
    iconPath: cover.text,
    coverPath: base.coverPath,
    externalId: base.externalId,
    isFavorite: base.isFavorite,
    lastLaunchedAt: base.lastLaunchedAt,
    userEdited: true,
    installSize: base.installSize,
  );
  await state.saveGame(saved);
}

/// 可添加应用候选：对话框底部两列网格，点选直接填表。
class _CandidatePanel extends StatelessWidget {
  final AppState state;
  final Game? Function() picked;
  final void Function(Game c) onPick;

  const _CandidatePanel({
    required this.state,
    required this.picked,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('可添加的应用（点击直接加入）', style: C.footnote),
        const SizedBox(height: 6),
        GroupPanel(
          padding: const EdgeInsets.all(6),
          child: SizedBox(
            height: 150,
            child: GridView.builder(
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                childAspectRatio: 3.4,
              ),
              itemCount: state.softwares.length,
              itemBuilder: (context, i) {
                final c = state.softwares[i];
                final sel = picked()?.id == c.id;
                return _CandidateTile(
                  game: c,
                  selected: sel,
                  onTap: () => onPick(c),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _CandidateTile extends StatefulWidget {
  final Game game;
  final bool selected;
  final VoidCallback onTap;

  const _CandidateTile({
    required this.game,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_CandidateTile> createState() => _CandidateTileState();
}

class _CandidateTileState extends State<_CandidateTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final sel = widget.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: C.fast,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: sel
                ? C.accent
                : _hover
                    ? C.hoverFill
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(C.r6),
          ),
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: sel
                      ? Colors.white.withValues(alpha: 0.22)
                      : C.track,
                  borderRadius: BorderRadius.circular(4.5),
                ),
                child: Text(
                  (widget.game.name.isEmpty
                          ? '?'
                          : widget.game.name[0])
                      .toUpperCase(),
                  style: C.style(10,
                      weight: FontWeight.w700,
                      color: sel ? Colors.white : C.secondary,
                      spacing: 0),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  widget.game.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: C.style(12,
                      weight: sel ? FontWeight.w600 : FontWeight.w400,
                      color: sel ? C.onAccent : C.label),
                ),
              ),
              if (sel) const Icon(AppIcon.check, size: 12, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _field(String label, TextEditingController controller,
    {List<(String, VoidCallback)>? buttons}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: C.footnote),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Container(
                height: 32,
                decoration: BoxDecoration(
                  color: C.light ? Colors.white : C.panelAlt,
                  borderRadius: BorderRadius.circular(C.r6),
                  border: Border.all(color: C.controlBorder, width: 0.8),
                ),
                child: Center(
                  child: TextField(
                    controller: controller,
                    cursorColor: C.accent,
                    style: C.style(12.5),
                    decoration: const InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    ),
                  ),
                ),
              ),
            ),
            for (final (text, cb) in buttons ?? const <(String, VoidCallback)>[])
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: AppleButton(
                  label: text,
                  height: 30,
                  fontSize: 12.5,
                  onTap: cb,
                ),
              ),
          ],
        ),
      ],
    ),
  );
}
