// 工具栏（macOS 统一工具栏）：搜索 + 刷新 + 添加。
// 视图分段与排序在内容标题区（见 main_area），避免窄窗口工具栏挤压。

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HardwareKeyboard, KeyDownEvent, LogicalKeyboardKey;

import '../state/app_state.dart';
import '../theme.dart';
import 'detail_panel.dart' show showAddGame;
import 'window_controls.dart';

class TopBar extends StatefulWidget {
  final AppState state;
  const TopBar({super.key, required this.state});

  @override
  State<TopBar> createState() => _TopBarState();
}

class _TopBarState extends State<TopBar> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
    // 全局快捷键：Ctrl+F 聚焦搜索，Esc 清空并退出搜索
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    final kb = HardwareKeyboard.instance;
    if (e.logicalKey == LogicalKeyboardKey.keyF &&
        (kb.isControlPressed || kb.isMetaPressed)) {
      _focus.requestFocus();
      _controller.selection = TextSelection.collapsed(
        offset: _controller.text.length,
      );
      setState(() {});
      return true;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape && _focus.hasFocus) {
      if (_controller.text.isNotEmpty) {
        _controller.clear();
        widget.state.setQuery('');
      }
      _focus.unfocus();
      setState(() {});
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return LayoutBuilder(
      builder: (context, box) {
        final showAddLabel = box.maxWidth >= 380;
        final showRefresh = box.maxWidth >= 300;
        // 固定宽度而非 Flexible：搜索框若参与 flex 分配，它用不完的配额会
        // 留在行尾没人接收，右侧那组按钮就会被顶到左边去。
        final searchWidth = (box.maxWidth * 0.36).clamp(140.0, 360.0);
        return Container(
          height: kAppToolbarHeight,
          // 顶部留白让控件相对窗口顶边下沉；右侧 2 让窗口按钮紧贴窗口右边
          padding: const EdgeInsets.fromLTRB(14, 13, 2, 0),
          child: Row(
            children: [
              SizedBox(
                width: searchWidth,
                child: _SearchField(
                  controller: _controller,
                  focus: _focus,
                  onChanged: state.setQuery,
                ),
              ),
              // 中间空白同时是窗口拖动区（双击可最大化）
              const Expanded(child: WindowDragArea()),
              const SizedBox(width: 10),
              if (showRefresh) ...[
                _ToolbarIcon(
                  icon: AppIcon.refresh,
                  tooltip: '重新扫描',
                  busy: state.scanning,
                  onTap: state.scanning ? null : state.scan,
                ),
                const SizedBox(width: 8),
              ],
              AppleButton(
                label: showAddLabel ? '添加' : null,
                icon: AppIcon.plus,
                kind: AppleButtonKind.primary,
                height: kControlHeight,
                onTap: () => showAddGame(context, state),
              ),
              // 自绘窗口按钮（原生标题栏已去掉），固定 8px 间距贴右
              const SizedBox(width: 8),
              const WindowControls(),
            ],
          ),
        );
      },
    );
  }
}

class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged;

  const _SearchField({
    required this.controller,
    required this.focus,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final focused = focus.hasFocus;
    // 整块药丸都是点击目标：点图标/内边距也能聚焦并把光标放进输入框
    return MouseRegion(
      cursor: SystemMouseCursors.text,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          focus.requestFocus();
          controller.selection = TextSelection.collapsed(
            offset: controller.text.length,
          );
        },
        child: AnimatedContainer(
          duration: C.fast,
          height: kControlHeight,
          decoration: BoxDecoration(
            // 玻璃主题：白色半透明胶囊；浅/深主题保持凹槽底
            color: C.glass ? C.control : C.track,
            borderRadius: BorderRadius.circular(C.fieldRadius),
            border: Border.all(
              color: focused
                  ? C.accent
                  : (C.glass ? C.controlBorder : Colors.transparent),
              width: 0.9,
            ),
            boxShadow: focused
                ? [
                    BoxShadow(
                      color: C.accent.withValues(alpha: 0.28),
                      blurRadius: 0,
                      spreadRadius: 2.4,
                    ),
                  ]
                : C.glass
                    ? [
                        BoxShadow(
                          color: C.shadow,
                          blurRadius: 14,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
          ),
          child: Row(
            children: [
              SizedBox(width: C.glass ? 13 : 9),
              Icon(AppIcon.search, size: 15, color: C.tertiary),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focus,
                  onChanged: onChanged,
                  cursorColor: C.accent,
                  style: C.style(13.5, color: C.label, spacing: -0.05),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: '搜索游戏…',
                    hintStyle: C.style(13.5, color: C.tertiary),
                    contentPadding: const EdgeInsets.symmetric(vertical: 7),
                  ),
                ),
              ),
              if (controller.text.isNotEmpty)
                GestureDetector(
                  onTap: () {
                    controller.clear();
                    onChanged('');
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    child: Icon(AppIcon.close, size: 14, color: C.tertiary),
                  ),
                ),
              const SizedBox(width: 2),
            ],
          ),
        ),
      ),
    );
  }
}

/// macOS 弹出按钮：当前排序 + 双箭头，点开原生风格菜单。
/// 供内容标题区使用（导出以便与筛选/视图控件并排）。
class SortPopupButton extends StatefulWidget {
  final AppState state;
  final bool compact;
  const SortPopupButton({super.key, required this.state, this.compact = false});

  @override
  State<SortPopupButton> createState() => _SortPopupButtonState();
}

class _SortPopupButtonState extends State<SortPopupButton> {
  final _key = GlobalKey();
  bool _hover = false;
  bool _open = false;

  static const _labels = {
    'library': '库顺序',
    'name': '名称',
    'size': '体积',
    'recent': '最近启动',
  };

  Future<void> _toggle() async {
    if (_open) return;
    _open = true;
    setState(() {});
    try {
      final box = _key.currentContext?.findRenderObject() as RenderBox?;
      final overlay =
          Overlay.of(context).context.findRenderObject() as RenderBox?;
      if (box == null || overlay == null) return;
      final pos = box.localToGlobal(Offset.zero, ancestor: overlay);
      final choice = await showMenu<String>(
        context: context,
        position: RelativeRect.fromLTRB(
          pos.dx,
          pos.dy + box.size.height + 4,
          overlay.size.width - pos.dx - box.size.width,
          0,
        ),
        items: [
          for (final e in _labels.entries)
            PopupMenuItem<String>(
              value: e.key,
              height: 28,
              child: Row(
                children: [
                  SizedBox(
                    width: 16,
                    child: widget.state.sortKey == e.key
                        ? Icon(Icons.check_rounded,
                            size: 13, color: C.accent)
                        : null,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    e.value,
                    style: C.style(13,
                        weight: widget.state.sortKey == e.key
                            ? FontWeight.w600
                            : FontWeight.w400),
                  ),
                ],
              ),
            ),
        ],
      );
      if (choice != null) widget.state.setSortKey(choice);
    } finally {
      _open = false;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: _key,
        onTap: _toggle,
        child: AnimatedContainer(
          duration: C.fast,
          height: kControlHeight,
          padding: EdgeInsets.only(left: compact ? 8 : 11, right: 7),
          decoration: BoxDecoration(
            color: _hover || _open ? C.controlHover : C.control,
            borderRadius: BorderRadius.circular(C.fieldRadius),
            border: Border.all(color: C.controlBorder, width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!compact)
                Text(
                  _labels[widget.state.sortKey] ?? '排序',
                  style: C.style(12.5, color: C.label, spacing: -0.05),
                ),
              if (!compact) const SizedBox(width: 4),
              Icon(Icons.unfold_more_rounded, size: 15, color: C.secondary),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolbarIcon extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final bool busy;
  final VoidCallback? onTap;

  const _ToolbarIcon({
    required this.icon,
    required this.tooltip,
    this.busy = false,
    required this.onTap,
  });

  @override
  State<_ToolbarIcon> createState() => _ToolbarIconState();
}

class _ToolbarIconState extends State<_ToolbarIcon> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: widget.onTap == null
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: C.fast,
            width: kControlHeight,
            height: kControlHeight,
            decoration: BoxDecoration(
              color: _hover ? C.controlHover : Colors.transparent,
              borderRadius: BorderRadius.circular(C.r6),
            ),
            child: widget.busy
                ? const Padding(
                    padding: EdgeInsets.all(8),
                    child: CircularProgressIndicator(strokeWidth: 1.6),
                  )
                : Icon(widget.icon, size: 17, color: C.secondary),
          ),
        ),
      ),
    );
  }
}
