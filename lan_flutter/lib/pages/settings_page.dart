// 设置页（macOS 设置窗格风格）：inset grouped 分组 + 行内开关 + 右侧计数。
// 顶部有搜索框：按关键词过滤设置项，设置项变多后仍能快速定位。

import 'package:material_ui/material_ui.dart';

import '../app_meta.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/detail_panel.dart';
import '../widgets/release_dialogs.dart';

class SettingsPage extends StatefulWidget {
  final AppState state;
  const SettingsPage({super.key, required this.state});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final TextEditingController _query = TextEditingController();
  String _keyword = '';

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// 关键词匹配：标题、副标题与关键词都能命中。
  static bool _matches(_SettingItem item, String kw) {
    if (kw.isEmpty) return true;
    final hay = '${item.title} ${item.subtitle} ${item.keywords.join(' ')}';
    return hay.toLowerCase().contains(kw.toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final kw = _keyword.trim();

    final groups = <_SettingGroup>[
      _SettingGroup('游戏库', [
        _SettingItem(
          icon: AppIcon.plus,
          title: '添加游戏',
          subtitle: '从文件管理器选取应用，或点选自动识别的本机程序',
          keywords: const ['添加', '新建', '导入', 'add'],
          trailing: (c, s) => AppleButton(
            label: '添加',
            kind: AppleButtonKind.primary,
            height: 32,
            fontSize: 13,
            onTap: () => showAddGame(c, s),
          ),
        ),
        _SettingItem(
          icon: AppIcon.refresh,
          title: '重新扫描',
          subtitle: state.scanning
              ? '正在扫描 Steam / Epic / 本地快捷方式…'
              : '自动识别已安装的游戏与软件',
          keywords: const ['扫描', '刷新', '检测', 'scan'],
          trailing: (c, s) => AppleButton(
            label: s.scanning ? '扫描中…' : '扫描',
            height: 32,
            fontSize: 13,
            onTap: s.scanning ? null : s.scan,
          ),
        ),
      ]),
      _SettingGroup('外观', [
        _SettingItem(
          icon: AppIcon.sun,
          title: '白天模式',
          subtitle: '浅色基底，白天使用更清晰',
          keywords: const ['外观', '主题', '白天', '浅色', 'light'],
          trailing: (c, s) => _ModePicker(
            base: AppBase.light,
            current: s.theme,
            onChanged: s.setTheme,
          ),
        ),
        _SettingItem(
          icon: AppIcon.moon,
          title: '夜间模式',
          subtitle: '深色基底，夜间使用更护眼',
          keywords: const ['外观', '主题', '夜间', '深色', 'dark', '玻璃'],
          trailing: (c, s) => _ModePicker(
            base: AppBase.dark,
            current: s.theme,
            onChanged: s.setTheme,
          ),
        ),
      ]),
      _SettingGroup('关于', [
        _SettingItem(
          icon: AppIcon.refresh,
          title: '检查更新',
          subtitle: '当前版本 v$kAppVersion，检查 GitHub 上的新版本',
          keywords: const ['更新', '升级', '版本', 'update'],
          trailing: (c, s) => AppleButton(
            label: '检查',
            height: 32,
            fontSize: 13,
            onTap: () => showUpdateCheck(c),
          ),
        ),
        _SettingItem(
          icon: AppIcon.library,
          title: '关于我们',
          subtitle: '版本信息与项目主页',
          keywords: const ['关于', '版本', '主页', 'about'],
          trailing: (c, s) => AppleButton(
            label: '查看',
            height: 32,
            fontSize: 13,
            onTap: () => showAbout(c, state: s),
          ),
        ),
        _SettingItem(
          icon: AppIcon.more,
          title: '更新历史',
          subtitle: '各版本的新增、优化、修复与移除',
          keywords: const ['历史', '更新', '日志', 'changelog'],
          trailing: (c, s) => AppleButton(
            key: const ValueKey('changelog-entry'),
            label: '查看',
            height: 32,
            fontSize: 13,
            onTap: () => s.setNav('changelog'),
          ),
        ),
      ]),
    ];

    // 按关键词过滤：命中的组才显示，组内全部为空则整组隐藏
    final visible = <_SettingGroup>[
      for (final g in groups)
        if (g.items.any((i) => _matches(i, kw)))
          _SettingGroup(
            g.title,
            [for (final i in g.items) if (_matches(i, kw)) i],
          ),
    ];

    final empty = visible.isEmpty;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        Text('设置', style: C.largeTitle),
        const SizedBox(height: 2),
        Text('游戏库与外观', style: C.footnote),
        const SizedBox(height: 14),
        _SearchField(
          controller: _query,
          onChanged: (v) => setState(() => _keyword = v),
        ),
        const SizedBox(height: 16),

        if (empty)
          Padding(
            padding: const EdgeInsets.only(top: 60),
            child: Center(
              child: Text('没有匹配的设置项', style: C.style(12, color: C.secondary)),
            ),
          )
        else
          for (var gi = 0; gi < visible.length; gi++) ...[
            _GroupTitle(visible[gi].title),
            GroupPanel(
              child: Column(
                children: [
                  for (var ii = 0; ii < visible[gi].items.length; ii++)
                    _Row(
                      icon: visible[gi].items[ii].icon,
                      title: visible[gi].items[ii].title,
                      subtitle: visible[gi].items[ii].subtitle,
                      trailing: visible[gi].items[ii].trailing(context, state),
                      last: ii == visible[gi].items.length - 1,
                    ),
                ],
              ),
            ),
            if (gi != visible.length - 1) const SizedBox(height: 18),
          ],
      ],
    );
  }
}

/// 基调内的材质选择器：标准 / 玻璃 两档。
///
/// 只在该基调内部高亮——当前是夜间主题时，白天那一行整体呈现未激活态，
/// 不会出现「白天也选了标准」的误解。
class _ModePicker extends StatelessWidget {
  final AppBase base;
  final AppTheme current;
  final ValueChanged<AppTheme> onChanged;

  const _ModePicker({
    required this.base,
    required this.current,
    required this.onChanged,
  });

  AppTheme get _standard =>
      base == AppBase.light ? AppTheme.light : AppTheme.dark;
  AppTheme get _glass =>
      base == AppBase.light ? AppTheme.glass : AppTheme.darkGlass;

  @override
  Widget build(BuildContext context) {
    final active = (current == _standard || current == _glass);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Variant(
          label: '标准',
          icon: base == AppBase.light ? AppIcon.sun : AppIcon.moon,
          selected: current == _standard,
          enabled: active,
          onTap: () => onChanged(_standard),
        ),
        const SizedBox(width: 6),
        _Variant(
          label: '玻璃',
          icon: base == AppBase.light ? AppIcon.glass : AppIcon.nightGlass,
          selected: current == _glass,
          enabled: active,
          onTap: () => onChanged(_glass),
        ),
      ],
    );
  }
}

/// 单个材质档位的小按钮。
class _Variant extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _Variant({
    required this.label,
    required this.icon,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected
        ? C.onAccent
        : (enabled ? C.secondary : C.tertiary.withValues(alpha: 0.55));
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: C.fast,
          curve: C.ease,
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? C.accent : (enabled ? C.control : C.controlHover),
            borderRadius: BorderRadius.circular(C.r6),
            border: Border.all(
              color: selected ? C.accent : C.controlBorder,
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: fg),
              const SizedBox(width: 5),
              Text(label, style: C.style(12, weight: FontWeight.w600, color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 一个设置项：标题 + 说明 + 右侧控件。
/// trailing 用构建函数，因为控件内容常依赖当前状态。
class _SettingItem {
  final IconData icon;
  final String title;
  final String subtitle;
  final List<String> keywords;
  final Widget Function(BuildContext context, AppState state) trailing;

  const _SettingItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.keywords = const [],
  });
}

/// 一个设置分组。
class _SettingGroup {
  final String title;
  final List<_SettingItem> items;
  const _SettingGroup(this.title, this.items);
}

/// 设置页顶部的搜索框：输入即过滤下方设置项。
class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  const _SearchField({required this.controller, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 32,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: C.style(12.5, color: C.label),
        decoration: InputDecoration(
          hintText: '搜索设置项…',
          hintStyle: C.style(12.5, color: C.tertiary),
          prefixIcon: Icon(AppIcon.search, size: 14, color: C.tertiary),
          prefixIconConstraints:
              const BoxConstraints(minWidth: 30, minHeight: 30),
          filled: true,
          fillColor: C.control,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(C.fieldRadius),
            borderSide: BorderSide(color: C.controlBorder),
          ),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        ),
      ),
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
      child: Text(
        text,
        style: C.style(11, weight: FontWeight.w600, color: C.tertiary),
      ),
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
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    );
  }
}
