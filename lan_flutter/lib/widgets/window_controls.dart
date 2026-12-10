// 无标题栏窗口的自绘控件：右上角最小化/最大化/关闭，以及任意可拖动区域。
//
// 拖动用 Listener.onPointerDown 而非手势，避免原生移动循环打断 Flutter 的
// 手势竞技场，留下"指针一直按下"的幽灵手势。

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../services/window_frame.dart';
import '../theme.dart';

/// 可拖动区域：鼠标按下即交给系统移动窗口；系统会自动把双击识别为最大化。
class WindowDragArea extends StatelessWidget {
  final Widget? child;
  const WindowDragArea({super.key, this.child});

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => startWindowDrag(),
      child: child ?? const SizedBox.expand(),
    );
  }
}

/// 窗口四边与四角的缩放热区。
///
/// 客户区已铺满整个窗口矩形（见 win32_window.cpp 的 WM_NCCALCSIZE），
/// 系统原本的非客户区缩放手柄被 Flutter 视图盖住了，所以这里贴一圈透明
/// 热区：按下时把 HT 命中码发给窗口，仍然走系统自带的缩放循环。
class WindowResizeFrame extends StatelessWidget {
  /// 最大化时不该还能拉伸。
  final bool enabled;

  const WindowResizeFrame({super.key, this.enabled = true});

  // 边缘厚度：右侧窄一点，免得压住贴边的滚动条。
  static const double _edge = 5;
  static const double _edgeRight = 4;
  static const double _corner = 12;

  Widget _zone(ResizeEdge edge, MouseCursor cursor) {
    return MouseRegion(
      cursor: cursor,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => startWindowResize(edge),
        child: const SizedBox.expand(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!enabled || !Platform.isWindows) return const SizedBox.shrink();
    return Stack(
      children: [
        // 边（先铺边，再把角压在上面）
        Positioned(
          left: _corner,
          right: _corner,
          top: 0,
          height: _edge,
          child: _zone(ResizeEdge.top, SystemMouseCursors.resizeUpDown),
        ),
        Positioned(
          left: _corner,
          right: _corner,
          bottom: 0,
          height: _edge,
          child: _zone(ResizeEdge.bottom, SystemMouseCursors.resizeUpDown),
        ),
        Positioned(
          left: 0,
          top: _corner,
          bottom: _corner,
          width: _edge,
          child: _zone(ResizeEdge.left, SystemMouseCursors.resizeLeftRight),
        ),
        Positioned(
          right: 0,
          top: _corner,
          bottom: _corner,
          width: _edgeRight,
          child: _zone(ResizeEdge.right, SystemMouseCursors.resizeLeftRight),
        ),
        // 角
        Positioned(
          left: 0,
          top: 0,
          width: _corner,
          height: _corner,
          child: _zone(ResizeEdge.topLeft, SystemMouseCursors.resizeUpLeft),
        ),
        Positioned(
          right: 0,
          top: 0,
          width: _corner,
          height: _corner,
          child: _zone(ResizeEdge.topRight, SystemMouseCursors.resizeUpRight),
        ),
        Positioned(
          left: 0,
          bottom: 0,
          width: _corner,
          height: _corner,
          child: _zone(ResizeEdge.bottomLeft, SystemMouseCursors.resizeDownLeft),
        ),
        Positioned(
          right: 0,
          bottom: 0,
          width: _corner,
          height: _corner,
          child:
              _zone(ResizeEdge.bottomRight, SystemMouseCursors.resizeDownRight),
        ),
      ],
    );
  }
}

/// 窗口按钮的固定尺寸与间距（写死，避免随窗口宽度伸缩）。
const double _kBtnWidth = 38;
const double _kBtnHeight = 32;
const double _kBtnGap = 3;

/// 右上角窗口按钮组（最小化 / 最大化·还原 / 关闭）。
class WindowControls extends StatefulWidget {
  const WindowControls({super.key});

  @override
  State<WindowControls> createState() => _WindowControlsState();
}

class _WindowControlsState extends State<WindowControls> {
  bool _maximized = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _maximized = isWindowMaximized();
    // widget 测试环境不轮询（避免残留 Timer）；窗口也可能通过双击拖动区、
    // Win+↑ 等方式最大化，轮询保持图标正确。
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    _timer = Timer.periodic(const Duration(milliseconds: 600), (_) {
      final v = isWindowMaximized();
      if (v != _maximized && mounted) setState(() => _maximized = v);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _WinButton(
          icon: Icons.remove_rounded,
          tooltip: '最小化',
          onTap: minimizeWindow,
        ),
        const SizedBox(width: _kBtnGap),
        _WinButton(
          icon: _maximized
              ? Icons.filter_none_rounded
              : Icons.crop_square_rounded,
          tooltip: _maximized ? '还原' : '最大化',
          onTap: toggleMaximizeWindow,
        ),
        const SizedBox(width: _kBtnGap),
        _WinButton(
          icon: Icons.close_rounded,
          tooltip: '关闭',
          danger: true,
          onTap: closeWindow,
        ),
      ],
    );
  }
}

class _WinButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final bool danger;
  final VoidCallback onTap;

  const _WinButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.danger = false,
  });

  @override
  State<_WinButton> createState() => _WinButtonState();
}

class _WinButtonState extends State<_WinButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final hoverBg = widget.danger
        ? const Color(0xFFE0453C)
        : C.hoverFill;
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: C.fast,
            width: _kBtnWidth,
            height: _kBtnHeight,
            decoration: BoxDecoration(
              color: _hover ? hoverBg : Colors.transparent,
              borderRadius: BorderRadius.circular(C.r6),
            ),
            child: Icon(
              widget.icon,
              size: 16,
              color: _hover && widget.danger ? Colors.white : C.secondary,
            ),
          ),
        ),
      ),
    );
  }
}
