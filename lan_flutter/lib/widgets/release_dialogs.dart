// 发布相关三个弹窗：更新内容（历史折叠）/ 关于我们 / 检查更新（含下载与安装）。
// 外观沿用检查器的 macOS sheet 语言：AppleDialogFrame + 发丝线 + 右下角按钮。

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app_meta.dart';
import '../services/changelog.dart';
import '../services/update_service.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'detail_panel.dart' show AppleDialogFrame;

/// 更新内容：当前版本展开，历史版本默认折叠。
Future<void> showWhatsNew(
  BuildContext context, {
  required Changelog log,
  String? version,
}) {
  final v = version ?? log.latest;
  final entry = log.entryFor(v) ??
      (log.releases.isEmpty ? null : log.releases.first);
  return showDialog(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.18),
    builder: (_) => _WhatsNewDialog(log: log, version: v, entry: entry),
  );
}

class _WhatsNewDialog extends StatefulWidget {
  final Changelog log;
  final String version;
  final ChangeEntry? entry;
  const _WhatsNewDialog({
    required this.log,
    required this.version,
    required this.entry,
  });

  @override
  State<_WhatsNewDialog> createState() => _WhatsNewDialogState();
}

class _WhatsNewDialogState extends State<_WhatsNewDialog> {
  final Set<String> _opened = {};

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final history = widget.log.releases
        .where((e) => e.version != entry?.version && !e.isEmpty)
        .toList();

    return AppleDialogFrame(
      width: 470,
      opaque: true,
      title: '更新内容',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (entry == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text('暂无更新记录', style: C.style(12, color: C.secondary)),
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('v${entry.version}',
                    style: C.style(20, weight: FontWeight.w700)),
                const SizedBox(width: 8),
                if (entry.date.isNotEmpty)
                  Text(entry.date, style: C.style(11, color: C.tertiary)),
              ],
            ),
            if (entry.summary.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(entry.summary, style: C.style(11.5, color: C.secondary)),
            ],
            const SizedBox(height: 14),
            for (final section in entry.nonEmpty) ...[
              _SectionBlock(section: section),
              const SizedBox(height: 10),
            ],
          ],
          if (history.isNotEmpty) ...[
            hairline(),
            const SizedBox(height: 10),
            Text('历史版本',
                style: C.style(
                  11,
                  weight: FontWeight.w600,
                  color: C.tertiary,
                )),
            const SizedBox(height: 4),
            for (final old in history) _HistoryEntry(
              entry: old,
              open: _opened.contains(old.version),
              onTap: () => setState(() {
                if (!_opened.add(old.version)) _opened.remove(old.version);
              }),
            ),
          ],
        ],
      ),
      actions: [
        AppleButton(
          label: '打开发布页',
          onTap: () => UpdateService.openUrl(kReleasesUrl),
        ),
        AppleButton(
          label: '知道了',
          kind: AppleButtonKind.primary,
          onTap: () => Navigator.pop(context),
        ),
      ],
    );
  }
}

class _SectionBlock extends StatelessWidget {
  final ChangeSection section;
  const _SectionBlock({required this.section});

  @override
  Widget build(BuildContext context) {
    final color = switch (section.type) {
      ChangeSection.newKey => C.accent,
      ChangeSection.removeKey => C.danger,
      _ => C.secondary,
    };
    final icon = switch (section.type) {
      ChangeSection.newKey => AppIcon.plus,
      ChangeSection.improveKey => AppIcon.expand,
      ChangeSection.fixKey => AppIcon.check,
      ChangeSection.removeKey => AppIcon.close,
      _ => AppIcon.more,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 6),
            Text(
              section.label,
              style: C.style(12, weight: FontWeight.w600, color: color),
            ),
          ],
        ),
        const SizedBox(height: 5),
        for (final item in section.items)
          Padding(
            padding: const EdgeInsets.only(left: 19, bottom: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    width: 3,
                    height: 3,
                    decoration: BoxDecoration(
                      color: C.tertiary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    item,
                    style: C.style(11.5, color: C.label, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _HistoryEntry extends StatelessWidget {
  final ChangeEntry entry;
  final bool open;
  final VoidCallback onTap;
  const _HistoryEntry({
    required this.entry,
    required this.open,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  AnimatedRotation(
                    turns: open ? 0.25 : 0,
                    duration: C.fast,
                    curve: C.ease,
                    child: Icon(AppIcon.more, size: 12, color: C.tertiary),
                  ),
                  const SizedBox(width: 6),
                  Text('v${entry.version}',
                      style: C.style(12, weight: FontWeight.w600)),
                  const SizedBox(width: 6),
                  if (entry.date.isNotEmpty)
                    Text(entry.date,
                        style: C.style(10.5, color: C.tertiary)),
                  const Spacer(),
                  Expanded(
                    flex: 2,
                    child: Text(
                      entry.summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: C.style(10.5, color: C.tertiary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 0, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final s in entry.nonEmpty) _SectionBlock(section: s),
              ],
            ),
          ),
        ],
        hairline(),
      ],
    );
  }
}

/// 关于我们：版本、简介、仓库入口，以及更新历史与检查更新两个动作。
Future<void> showAbout(BuildContext context, {AppState? state}) => showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.18),
      builder: (_) => _AboutDialog(state: state),
    );

class _AboutDialog extends StatelessWidget {
  final AppState? state;
  const _AboutDialog({this.state});

  @override
  Widget build(BuildContext context) {
    return AppleDialogFrame(
      width: 400,
      opaque: true,
      title: '关于我们',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(height: 6),
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: C.accentSoft,
              borderRadius: BorderRadius.circular(C.r12),
            ),
            child: Icon(AppIcon.library, size: 30, color: C.accent),
          ),
          const SizedBox(height: 10),
          Text(kAppName, style: C.style(20, weight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text('v$kAppVersion · $kPlatformTag',
              style: C.style(11, color: C.tertiary)),
          const SizedBox(height: 12),
          Text(
            '$kAppTagline。把 Steam、Epic、WeGame 与本机游戏收进同一个库，'
            '一键启动，支持封面、收藏、分组、MOD 与三种外观。',
            textAlign: TextAlign.center,
            style: C.style(11.5, color: C.secondary, height: 1.5),
          ),
          const SizedBox(height: 14),
          hairline(),
          const SizedBox(height: 4),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => UpdateService.openUrl(kRepoUrl),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Text('项目主页', style: C.style(12, color: C.secondary)),
                    const Spacer(),
                    Text(
                      'github.com/$kRepoOwner/$kRepoName',
                      style: C.style(11, color: C.accent),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      actions: [
        AppleButton(
          label: '更新历史',
          onTap: () {
            Navigator.pop(context);
            // 有状态时直接切到更新历史页；否则退回弹窗形式
            final s = state;
            if (s != null) {
              s.setNav('changelog');
            }
          },
        ),
        AppleButton(
          label: '检查更新',
          kind: AppleButtonKind.primary,
          onTap: () {
            Navigator.pop(context);
            showUpdateCheck(context);
          },
        ),
      ],
    );
  }
}

/// 检查更新：检查中 / 已最新 / 有新版 / 下载中 / 已下载 / 失败。
Future<void> showUpdateCheck(BuildContext context) => showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.18),
      builder: (_) => const _CheckUpdateDialog(),
    );

enum _UpdatePhase { checking, upToDate, available, downloading, downloaded, failed }

class _CheckUpdateDialog extends StatefulWidget {
  const _CheckUpdateDialog();

  @override
  State<_CheckUpdateDialog> createState() => _CheckUpdateDialogState();
}

class _CheckUpdateDialogState extends State<_CheckUpdateDialog> {
  _UpdatePhase _phase = _UpdatePhase.checking;
  UpdateResult _result = UpdateResult(
    state: UpdateCheckState.failed,
    currentVersion: kAppVersion,
  );
  String _message = '';
  double _progress = 0;
  File? _downloaded;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    setState(() {
      _phase = _UpdatePhase.checking;
      _message = '';
      _progress = 0;
      _downloaded = null;
    });
    final r = await UpdateService.check();
    if (!mounted) return;
    setState(() {
      _result = r;
      _phase = switch (r.state) {
        UpdateCheckState.available => _UpdatePhase.available,
        UpdateCheckState.upToDate => _UpdatePhase.upToDate,
        UpdateCheckState.failed => _UpdatePhase.failed,
      };
      _message = r.message;
    });
  }

  Future<void> _download() async {
    final asset = _result.preferredAsset;
    if (asset == null) return;
    setState(() {
      _phase = _UpdatePhase.downloading;
      _progress = 0;
    });
    try {
      final f = await UpdateService.download(
        asset,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _downloaded = f;
        _phase = _UpdatePhase.downloaded;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = '下载失败：$e';
        _phase = _UpdatePhase.failed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppleDialogFrame(
      width: 420,
      opaque: true,
      title: '检查更新',
      content: SizedBox(
        height: 132,
        child: switch (_phase) {
          _UpdatePhase.checking => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(height: 12),
                  Text('正在连接 GitHub…',
                      style: C.style(12, color: C.secondary)),
                ],
              ),
            ),
          _UpdatePhase.upToDate => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(AppIcon.check, size: 28, color: C.accent),
                  const SizedBox(height: 8),
                  Text('已是最新版本',
                      style: C.style(14, weight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text('v${_result.latestVersion.isEmpty ? _result.currentVersion : _result.latestVersion}',
                      style: C.style(11, color: C.tertiary)),
                ],
              ),
            ),
          _UpdatePhase.available => _AvailableView(result: _result),
          _UpdatePhase.downloading => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '正在下载 v${_result.latestVersion}…',
                    style: C.style(12, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: _progress, minHeight: 5),
                  const SizedBox(height: 8),
                  Text('${(_progress * 100).round()}%',
                      style: C.style(11, color: C.tertiary)),
                ],
              ),
            ),
          _UpdatePhase.downloaded => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(AppIcon.check, size: 28, color: C.accent),
                  const SizedBox(height: 8),
                  Text('下载完成',
                      style: C.style(14, weight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(
                    _downloaded?.path ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: C.style(10.5, color: C.tertiary),
                  ),
                ],
              ),
            ),
          _UpdatePhase.failed => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(AppIcon.warning, size: 26, color: C.secondary),
                  const SizedBox(height: 8),
                  Text('检查失败',
                      style: C.style(13, weight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      _message.isEmpty ? '未知原因' : _message,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      style: C.style(
                        10.5,
                        color: C.secondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        },
      ),
      actions: [
        AppleButton(
          label: '发布页',
          onTap: () =>
              UpdateService.openUrl(_result.releaseUrl.isEmpty
                  ? kReleasesUrl
                  : _result.releaseUrl),
        ),
        if (_phase == _UpdatePhase.failed)
          AppleButton(label: '重试', onTap: _check),
        if (_phase == _UpdatePhase.available)
          AppleButton(
            label: '下载并安装',
            kind: AppleButtonKind.primary,
            onTap: _result.preferredAsset == null ? null : _download,
          ),
        if (_phase == _UpdatePhase.downloaded) ...[
          AppleButton(
            label: '打开所在文件夹',
            onTap: () {
              final f = _downloaded;
              if (f != null) UpdateService.revealFile(f);
            },
          ),
          AppleButton(
            label: '立即安装',
            kind: AppleButtonKind.primary,
            onTap: () {
              final f = _downloaded;
              if (f == null) return;
              UpdateService.runInstaller(f);
              Navigator.pop(context);
            },
          ),
        ],
      ],
    );
  }
}

class _AvailableView extends StatelessWidget {
  final UpdateResult result;
  const _AvailableView({required this.result});

  @override
  Widget build(BuildContext context) {
    final asset = result.preferredAsset;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: C.accentSoft,
              borderRadius: BorderRadius.circular(C.r6),
            ),
            child: Text(
              '新版本 v${result.latestVersion}',
              style: C.style(11, weight: FontWeight.w600, color: C.accent),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '当前 v${result.currentVersion}  →  v${result.latestVersion}',
            style: C.style(11.5, color: C.secondary),
          ),
          const SizedBox(height: 5),
          if (asset != null)
            Text(
              '${asset.name}${asset.sizeLabel.isEmpty ? '' : ' · ${asset.sizeLabel}'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: C.style(10.5, color: C.tertiary),
            )
          else
            Text('该版本未附带安装包，请到发布页下载',
                style: C.style(10.5, color: C.tertiary)),
        ],
      ),
    );
  }
}
