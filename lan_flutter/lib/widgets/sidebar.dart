// 侧栏（macOS 源列表）：品牌标识 + 分组导航 + 底部工具。
// 依据 apple-design-navigation/sidebars：两级层级、选中态整行 accent 填充、
// 窄窗口自动收起、底部不放关键操作。

import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import '../theme.dart';
import 'window_controls.dart';

class Sidebar extends StatelessWidget {
  final AppState state;

  /// 窄窗口由外壳强制收起（与用户手动收起合并生效）。
  final bool compact;

  const Sidebar({super.key, required this.state, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final collapsed = state.sidebarCollapsed || compact;
    return SidebarMaterial(
      child: Column(
        children: [
          // 以实际可用宽度判断顶部标识形态，折叠/展开动画中间帧也不会溢出
          LayoutBuilder(
            builder: (context, box) =>
                _BrandHeader(collapsed: collapsed || box.maxWidth < 176),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                // 折叠动画期间以实际宽度决定是否显示文字，避免中间帧溢出
                final compact = collapsed || box.maxWidth < 120;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4),
                    _SectionLabel('游戏库', compact: compact),
                    _NavItem(
                      state: state,
                      navKey: 'library',
                      label: '游戏库',
                      icon: AppIcon.library,
                      compact: compact,
                      // 分库默认展开，右侧箭头可收起/展开
                      trailing: compact
                          ? null
                          : _Disclosure(
                              expanded: state.libraryExpanded,
                              active: state.nav == 'library',
                              onTap: state.toggleLibraryExpanded,
                            ),
                    ),
                    // 游戏库向下展开来源子项（Steam / Epic / 本地…）
                    if (!compact)
                      AnimatedSize(
                        duration: C.normal,
                        curve: C.ease,
                        alignment: Alignment.topCenter,
                        child: state.libraryExpanded
                            ? _SourceGroup(state: state)
                            : const SizedBox(
                                width: double.infinity, height: 0),
                      ),
                    _NavItem(
                      state: state,
                      navKey: 'favorites',
                      label: '收藏',
                      icon: AppIcon.favorites,
                      compact: compact,
                    ),
                    _NavItem(
                      state: state,
                      navKey: 'recent',
                      label: '最近',
                      icon: AppIcon.recent,
                      compact: compact,
                    ),
                    const SizedBox(height: 14),
                    _SectionLabel('系统', compact: compact),
                    _NavItem(
                      state: state,
                      navKey: 'settings',
                      label: '设置',
                      icon: AppIcon.settings,
                      compact: compact,
                    ),
                    const Spacer(),
                    _Footer(state: state, compact: compact),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 侧栏顶部：应用 logo + 名称（品牌标识，不再使用窗口红绿灯）。
class _BrandHeader extends StatelessWidget {
  final bool collapsed;
  const _BrandHeader({required this.collapsed});

  @override
  Widget build(BuildContext context) {
    if (collapsed) {
      // 折叠态：居中的 logo，鼠标悬停提示名称；该区域也可拖动窗口
      return WindowDragArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 17, 0, 13),
          child: Tooltip(
            message: 'lan',
            waitDuration: const Duration(milliseconds: 500),
            child: const Center(child: _BrandLogo(size: 44)),
          ),
        ),
      );
    }
    return WindowDragArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 15, 12, 13),
        child: Row(
          children: [
            const _BrandLogo(size: 44),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'lan',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: C.style(16,
                        weight: FontWeight.w600,
                        color: C.label,
                        spacing: -0.3,
                        height: 1.1),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '游戏启动器',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: C.style(11, color: C.tertiary, spacing: 0),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 应用 logo：优先用打包进来的 logo.png，缺失时回退到圆角色块 + 手柄字形
/// （跟随深浅主题的 systemBlue 渐变）。
class _BrandLogo extends StatelessWidget {
  final double size;
  const _BrandLogo({this.size = 26});

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/logo.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      // 资源缺失时不报错，退回旧的绘制样式
      errorBuilder: (context, error, stack) => _FallbackLogo(size: size),
    );
  }
}

/// 兜底 logo：渐变圆角方块 + 手柄图标。
class _FallbackLogo extends StatelessWidget {
  final double size;
  const _FallbackLogo({required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [C.accentHover, C.accent],
        ),
        borderRadius: BorderRadius.circular(size * 0.26),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.22),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: C.accent.withValues(alpha: 0.34),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Icon(AppIcon.library, size: size * 0.56, color: Colors.white),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  final bool compact;
  const _SectionLabel(this.text, {required this.compact});

  @override
  Widget build(BuildContext context) {
    if (compact) return const SizedBox(height: 10);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 12, 5),
      child: Text(
        text,
        style: C.style(11.5, weight: FontWeight.w600, color: C.tertiary),
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  final AppState state;
  final String navKey;
  final String label;
  final IconData icon;
  final bool compact;

  /// 行尾附加控件（如游戏库的分库展开箭头）；折叠态不显示。
  final Widget? trailing;

  const _NavItem({
    required this.state,
    required this.navKey,
    required this.label,
    required this.icon,
    required this.compact,
    this.trailing,
  });

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    // 「设置」下辖的更新历史页也保持设置项高亮
    final active = widget.state.nav == widget.navKey ||
        (widget.navKey == 'settings' && widget.state.nav == 'changelog');
    final compact = widget.compact;
    return Padding(
      // 收起态行宽 72-2*8=56，图标 24 在其中居中，左右留白对称不显空
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10),
      child: Tooltip(
        message: compact ? widget.label : '',
        waitDuration: const Duration(milliseconds: 500),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            onTap: () => widget.state.setNav(widget.navKey),
            child: AnimatedContainer(
              duration: C.fast,
              curve: C.ease,
              height: compact ? 44 : 34,
              margin: EdgeInsets.only(bottom: compact ? 4 : 3),
              padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 10),
              decoration: BoxDecoration(
                color: active
                    ? C.navActiveFill
                    : _hover
                        ? C.hoverFill
                        : Colors.transparent,
                borderRadius: BorderRadius.circular(C.r8),
              ),
              child: Row(
                mainAxisAlignment: compact
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                children: [
                  Icon(
                    widget.icon,
                    // 收起态只靠图形辨认，图标放大到 24，与 56 宽的行底更配
                    size: compact ? 24 : 17,
                    color: active ? C.navActiveFg : C.secondary,
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: C.style(
                          13.5,
                          weight:
                              active ? FontWeight.w600 : FontWeight.w400,
                          color: active ? C.navActiveFg : C.label,
                        ),
                      ),
                    ),
                    if (widget.trailing != null) widget.trailing!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 游戏库行尾的分库展开箭头（macOS 源列表 disclosure）：默认展开，点一下收起。
class _Disclosure extends StatefulWidget {
  final bool expanded;

  /// 所在行是否处于选中态（选中时行底是 accent 蓝，箭头随之变白）。
  final bool active;
  final VoidCallback onTap;

  const _Disclosure({
    required this.expanded,
    required this.active,
    required this.onTap,
  });

  @override
  State<_Disclosure> createState() => _DisclosureState();
}

class _DisclosureState extends State<_Disclosure> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    final baseColor = active
        ? C.navActiveFg.withValues(alpha: 0.88)
        : C.tertiary;
    final color = _hover
        ? (active ? C.navActiveFg : C.secondary)
        : baseColor;
    return Tooltip(
      message: widget.expanded ? '收起分库' : '展开分库',
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: C.fast,
            curve: C.ease,
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              // 选中行里用 accent 浮层，普通行沿用面板灰
              color: _hover ? C.accentSoft : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
            ),
            child: AnimatedRotation(
              // 向右箭头旋转 90° 即「已展开」的向下箭头
              turns: widget.expanded ? 0.25 : 0,
              duration: C.fast,
              curve: C.ease,
              child: Icon(AppIcon.chevron, size: 16, color: color),
            ),
          ),
        ),
      ),
    );
  }
}

/// 游戏库下的来源子项（替代内容区里的来源分段控件）。
class _SourceGroup extends StatelessWidget {
  final AppState state;
  const _SourceGroup({required this.state});

  /// 固定顺序；除「全部」外，只有该来源下至少有一款游戏才显示。
  static const List<String> _order = ['all', 'steam', 'wegame', 'epic', 'local'];
  static const Map<String, String> _labels = {
    'all': '全部',
    'steam': 'Steam',
    'wegame': 'WeGame',
    'epic': 'Epic',
    'local': '本地',
  };

  @override
  Widget build(BuildContext context) {
    final keys = <String>[
      'all',
      for (final k in _order.skip(1))
        if (state.countBySource(k) > 0) k,
    ];
    return Padding(
      padding: const EdgeInsets.only(left: 32, right: 10, bottom: 4),
      child: Column(
        children: [
          for (final k in keys)
            _SourceRow(
              label: _labels[k]!,
              count: state.countBySource(k),
              selected: state.nav == 'library' && state.sourceFilter == k,
              onTap: () {
                if (state.nav != 'library') state.setNav('library');
                state.setSourceFilter(k);
              },
              // 卡片拖到这里 = 归入该库分组（'all' 表示恢复真实来源）
              onDropGame: (gameId) => state.moveToLibrary(gameId, k),
            ),
        ],
      ),
    );
  }
}

class _SourceRow extends StatefulWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  /// 卡片被拖到本行时调用（参数是游戏 id）。
  final void Function(String gameId)? onDropGame;

  const _SourceRow({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.onDropGame,
  });

  @override
  State<_SourceRow> createState() => _SourceRowState();
}

class _SourceRowState extends State<_SourceRow> {
  bool _hover = false;

  /// 卡片正悬停在本行上方（准备归入这个库）。
  bool _dropActive = false;

  @override
  Widget build(BuildContext context) {
    final sel = widget.selected;
    final row = _row(sel, _dropActive);
    if (widget.onDropGame == null) return row;
    return DragTarget<String>(
      onWillAcceptWithDetails: (_) => true,
      onMove: (_) {
        if (!_dropActive) setState(() => _dropActive = true);
      },
      onLeave: (_) {
        if (_dropActive) setState(() => _dropActive = false);
      },
      onAcceptWithDetails: (details) {
        setState(() => _dropActive = false);
        widget.onDropGame!(details.data);
      },
      builder: (context, candidate, rejected) =>
          _row(sel, _dropActive || candidate.isNotEmpty),
    );
  }

  Widget _row(bool sel, bool dropActive) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: C.fast,
          curve: C.ease,
          height: 30,
          margin: const EdgeInsets.only(bottom: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: dropActive
                ? C.accent.withValues(alpha: 0.22)
                : sel
                    ? C.accent.withValues(alpha: 0.14)
                    : _hover
                        ? C.hoverFill
                        : Colors.transparent,
            borderRadius: BorderRadius.circular(C.r6),
            border: dropActive
                ? Border.all(color: C.accent, width: 1)
                : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: C.style(
                    12.5,
                    weight: sel || dropActive ? FontWeight.w600 : FontWeight.w400,
                    color: sel || dropActive ? C.accent : C.secondary,
                  ),
                ),
              ),
              Text(
                '${widget.count}',
                style: C.style(
                  11,
                  color: sel || dropActive
                      ? C.accent.withValues(alpha: 0.75)
                      : C.tertiary,
                  spacing: 0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 底部：外观切换 + 收起侧栏。
class _Footer extends StatelessWidget {
  final AppState state;
  final bool compact;

  const _Footer({required this.state, required this.compact});

  /// 当前主题的图标与名称（点击循环切换：白天 → 白天玻璃 → 夜间 → 夜间玻璃）。
  static IconData themeIcon(AppTheme t) => switch (t) {
        AppTheme.light => AppIcon.sun,
        AppTheme.glass => AppIcon.glass,
        AppTheme.dark => AppIcon.moon,
        AppTheme.darkGlass => AppIcon.nightGlass,
      };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: Column(
        children: [
          hairline(indent: compact ? 0 : 0),
          const SizedBox(height: 8),
          if (compact)
            // 折叠态：两个图标上下排列，避免 44px 内宽放不下
            Column(
              children: [
                _FooterButton(
                  icon: _Footer.themeIcon(state.theme),
                  label: state.themeLabel,
                  compact: true,
                  tooltip: '外观：${state.themeLabel}（点击切换）',
                  onTap: state.cycleTheme,
                ),
                const SizedBox(height: 2),
                _IconAction(
                  icon: AppIcon.sidebarShow,
                  tooltip: '展开侧栏',
                  onTap: state.toggleSidebar,
                ),
              ],
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _FooterButton(
                  icon: _Footer.themeIcon(state.theme),
                  label: state.themeLabel,
                  compact: false,
                  tooltip: '外观：${state.themeLabel}（点击切换）',
                  onTap: state.cycleTheme,
                ),
                _IconAction(
                  icon: AppIcon.sidebarHide,
                  tooltip: '收起侧栏',
                  onTap: state.toggleSidebar,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _FooterButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool compact;
  final String? tooltip;
  final VoidCallback onTap;

  const _FooterButton({
    required this.icon,
    required this.label,
    required this.compact,
    required this.onTap,
    this.tooltip,
  });

  @override
  State<_FooterButton> createState() => _FooterButtonState();
}

class _FooterButtonState extends State<_FooterButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final body = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: C.fast,
          height: widget.compact ? 38 : 34,
          padding: EdgeInsets.symmetric(horizontal: widget.compact ? 10 : 10),
          decoration: BoxDecoration(
            color: _hover ? C.hoverFill : Colors.transparent,
            borderRadius: BorderRadius.circular(C.r6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: widget.compact ? 22 : 17, color: C.secondary),
              if (!widget.compact) ...[
                const SizedBox(width: 6),
                Text(widget.label, style: C.style(12.5, color: C.secondary)),
              ],
            ],
          ),
        ),
      ),
    );
    if (widget.tooltip == null) return body;
    return Tooltip(
      message: widget.tooltip!,
      waitDuration: const Duration(milliseconds: 500),
      child: body,
    );
  }
}

class _IconAction extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _IconAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  State<_IconAction> createState() => _IconActionState();
}

class _IconActionState extends State<_IconAction> {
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
          child: AnimatedContainer(
            duration: C.fast,
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: _hover ? C.hoverFill : Colors.transparent,
              borderRadius: BorderRadius.circular(C.r6),
            ),
            child: Icon(widget.icon, size: 22, color: C.secondary),
          ),
        ),
      ),
    );
  }
}
