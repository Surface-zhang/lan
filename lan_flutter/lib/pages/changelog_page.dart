// 更新历史页：完整列出各版本的新增 / 优化 / 修复 / 移除。
// 数据来自打包进 assets 的 changelog.json，必要时从 GitHub raw 补最新。
// 与「检查更新」分工：这里只读历史，不做版本比较，也不下载。

import 'package:material_ui/material_ui.dart';

import '../app_meta.dart';
import '../services/changelog.dart';
import '../state/app_state.dart';
import '../theme.dart';

class ChangelogPage extends StatefulWidget {
  final AppState? state;
  const ChangelogPage({super.key, this.state});

  @override
  State<ChangelogPage> createState() => _ChangelogPageState();
}

class _ChangelogPageState extends State<ChangelogPage> {
  Changelog? _log;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // 先显示本地打包的那份（离线可用），再尝试用远端补最新
    final local = await Changelog.loadLocal();
    if (!mounted) return;
    setState(() {
      _log = local;
      _loading = false;
    });
    final remote = await Changelog.fetchRemote();
    if (!mounted || remote == null) return;
    setState(() => _log = remote);
  }

  @override
  Widget build(BuildContext context) {
    final log = _log;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        Row(
          children: [
            if (widget.state != null) ...[
              _BackButton(onTap: () => widget.state!.setNav('settings')),
              const SizedBox(width: 8),
            ],
            Text('更新历史', style: C.largeTitle),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          log == null || log.releases.isEmpty
              ? '加载中…'
              : '共 ${log.releases.length} 个版本 · 当前 v$kAppVersion',
          style: C.footnote,
        ),
        const SizedBox(height: 18),
        if (_loading && log == null)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (log == null || log.releases.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Center(
              child: Text('暂无更新记录', style: C.style(12, color: C.secondary)),
            ),
          )
        else
          for (final entry in log.releases) ...[
            _VersionBlock(entry: entry, isCurrent: entry.version == kAppVersion),
            const SizedBox(height: 12),
          ],
      ],
    );
  }
}

/// 顶部返回按钮：把用户送回设置页。
class _BackButton extends StatelessWidget {
  final VoidCallback onTap;
  const _BackButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: C.hoverFill,
            borderRadius: BorderRadius.circular(C.r6),
          ),
          child: Icon(AppIcon.back, size: 16, color: C.secondary),
        ),
      ),
    );
  }
}

/// 一个版本的完整记录：版本号、日期、概述，以及各分类条目。
class _VersionBlock extends StatelessWidget {
  final ChangeEntry entry;
  final bool isCurrent;

  const _VersionBlock({required this.entry, required this.isCurrent});

  @override
  Widget build(BuildContext context) {
    final sections = entry.nonEmpty;
    return Container(
      decoration: BoxDecoration(
        color: C.panel,
        borderRadius: BorderRadius.circular(C.r10),
        border: Border.all(color: C.border, width: 0.8),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('v${entry.version}',
                  style: C.style(15, weight: FontWeight.w700)),
              if (isCurrent) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: C.accentSoft,
                    borderRadius: BorderRadius.circular(C.r6),
                  ),
                  child: Text('当前版本',
                      style: C.style(10.5, weight: FontWeight.w600, color: C.accent)),
                ),
              ],
              const Spacer(),
              if (entry.date.isNotEmpty)
                Text(entry.date, style: C.style(11, color: C.tertiary)),
            ],
          ),
          if (entry.summary.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(entry.summary, style: C.style(11.5, color: C.secondary)),
          ],
          if (sections.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final s in sections) ...[
              _Section(section: s),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final ChangeSection section;
  const _Section({required this.section});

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
            Text(section.label,
                style: C.style(12, weight: FontWeight.w600, color: color)),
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
                  child: Text(item,
                      style: C.style(11.5, color: C.label, height: 1.4)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
