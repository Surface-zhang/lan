// 设置页（macOS 设置窗格风格）：inset grouped 分组 + 行内开关 + 右侧计数。

import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/detail_panel.dart';

class SettingsPage extends StatelessWidget {
  final AppState state;
  const SettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    for (final g in state.games) {
      counts[g.sourceLabel] = (counts[g.sourceLabel] ?? 0) + 1;
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        Text('设置', style: C.largeTitle),
        const SizedBox(height: 2),
        Text('游戏库、扫描来源与外观', style: C.footnote),
        const SizedBox(height: 18),

        _GroupTitle('游戏库'),
        GroupPanel(
          child: Column(
            children: [
              _Row(
                icon: AppIcon.plus,
                title: '添加游戏',
                subtitle: '从文件管理器选取应用，或点选自动识别的本机程序',
                trailing: AppleButton(
                  label: '添加',
                  kind: AppleButtonKind.primary,
                  height: 32,
                  fontSize: 13,
                  onTap: () => showAddGame(context, state),
                ),
              ),
              _Row(
                icon: AppIcon.refresh,
                title: '重新扫描',
                subtitle: state.scanning
                    ? '正在扫描 Steam / Epic / 本地快捷方式…'
                    : '自动识别已安装的游戏与软件',
                trailing: AppleButton(
                  label: state.scanning ? '扫描中…' : '扫描',
                  height: 32,
                  fontSize: 13,
                  onTap: state.scanning ? null : state.scan,
                ),
                last: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        _GroupTitle('扫描来源'),
        GroupPanel(
          child: Column(
            children: [
              for (final (label, desc, key) in const [
                ('Steam', '读取注册表与 libraryfolders.vdf', 'steam'),
                ('Epic', '读取 Epic 启动器安装清单', 'epic'),
                ('本地', '快捷方式与注册表卸载项', 'local'),
              ])
                _SourceRow(
                  label: label,
                  desc: desc,
                  count: counts[label] ?? 0,
                  status: state.progress[
                          key == 'local' ? 'local-shortcut' : key]
                      ?.status,
                  last: label == '本地',
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        _GroupTitle('外观'),
        GroupPanel(
          child: Column(
            children: [
              _Row(
                icon: switch (state.theme) {
                  AppTheme.light => AppIcon.sun,
                  AppTheme.dark => AppIcon.moon,
                  AppTheme.glass => AppIcon.glass,
                },
                title: '外观风格',
                subtitle: switch (state.theme) {
                  AppTheme.light => '浅色（Apple Light）',
                  AppTheme.dark => '深色（Apple Dark）',
                  AppTheme.glass => '玻璃（半透明毛玻璃 + 彩色底）',
                },
                trailing: AppleSegmented<AppTheme>(
                  value: state.theme,
                  height: 30,
                  onChanged: state.setTheme,
                  segments: const [
                    AppleSegment(AppTheme.light, label: '浅色'),
                    AppleSegment(AppTheme.dark, label: '深色'),
                    AppleSegment(AppTheme.glass, label: '玻璃'),
                  ],
                ),
                last: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        _GroupTitle('数据'),
        GroupPanel(
          child: Column(
            children: [
              InfoRow('游戏库', '%APPDATA%\\LanGameLauncher\\games.json',
                  last: false, labelWidth: 68),
              InfoRow('候选软件', '%APPDATA%\\LanGameLauncher\\softwares.json',
                  last: true, labelWidth: 68),
            ],
          ),
        ),
      ],
    );
  }
}

class _GroupTitle extends StatelessWidget {
  final String text;
  const _GroupTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 6),
      child: Text(text,
          style: C.style(11, weight: FontWeight.w600, color: C.tertiary)),
    );
  }
}

class _Row extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final bool last;

  const _Row({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.last = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(bottom: BorderSide(color: C.separator, width: 0.8)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: C.secondary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: C.style(13, color: C.label)),
                const SizedBox(height: 1),
                Text(subtitle, style: C.style(11, color: C.secondary)),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 12),
            trailing!,
          ],
        ],
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  final String label;
  final String desc;
  final int count;
  final String? status;
  final bool last;

  const _SourceRow({
    required this.label,
    required this.desc,
    required this.count,
    required this.status,
    required this.last,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(bottom: BorderSide(color: C.separator, width: 0.8)),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: C.accentSoft,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              label[0],
              style: C.style(11,
                  weight: FontWeight.w700, color: C.accent, spacing: 0),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: C.style(13, color: C.label)),
                const SizedBox(height: 1),
                Text(
                  status != null && status!.isNotEmpty ? status! : desc,
                  style: C.style(11, color: C.secondary),
                ),
              ],
            ),
          ),
          Text('$count 款', style: C.style(12, color: C.secondary)),
        ],
      ),
    );
  }
}
