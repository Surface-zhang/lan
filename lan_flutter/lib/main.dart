// Lan Game Launcher — Flutter 版主界面（Apple HIG / macOS 语言）。
// 结构：全高侧栏源列表 | 统一工具栏 + 内容 | 检查器（宽屏分栏，窄屏悬浮层）。

import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';

import 'app_meta.dart';
import 'pages/changelog_page.dart';
import 'pages/main_area.dart';
import 'pages/settings_page.dart';
import 'services/acrylic.dart';
import 'services/changelog.dart';
import 'services/ui_settings.dart';
import 'services/window_frame.dart';
import 'state/app_state.dart';
import 'theme.dart';
import 'widgets/detail_panel.dart';
import 'widgets/release_dialogs.dart';
import 'widgets/sidebar.dart';
import 'widgets/topbar.dart';
import 'widgets/window_controls.dart';

void main() {
  runApp(const LanApp());
}

class LanApp extends StatefulWidget {
  const LanApp({super.key});

  @override
  State<LanApp> createState() => _LanAppState();
}

class _LanAppState extends State<LanApp> {
  final AppState _state = AppState();
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();
  bool? _lastDark;

  @override
  void initState() {
    super.initState();
    // 一次读回外观：主题优先，旧版本只存 light 布尔值也能兼容
    loadTheme().then((t) {
      if (!mounted) return;
      _state.restoreTheme(t);
    });
    loadLibraryExpanded().then((v) {
      if (!mounted) return;
      _state.restoreLibraryExpanded(v);
    });
    loadSidebarCollapsed().then((v) {
      if (!mounted) return;
      _state.restoreSidebarCollapsed(v);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      syncWindowChrome(!C.light);
      _state.initialLoad();
      _maybeShowWhatsNew();
    });
  }

  /// 版本变化后弹一次更新内容；首次启动也会看到这一版都做了什么。
  /// 测试环境跳过，避免任何弹窗干扰 widget test。
  Future<void> _maybeShowWhatsNew() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    final seen = await loadLastSeenVersion();
    if (seen == kAppVersion) return;
    await saveLastSeenVersion(kAppVersion);
    final log = await Changelog.load();
    final ctx = _navKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    showWhatsNew(ctx, log: log, version: kAppVersion);
  }

  ThemeData _buildTheme() {
    final base = ColorScheme.fromSeed(
      seedColor: C.accent,
      brightness: C.light ? Brightness.light : Brightness.dark,
    ).copyWith(
      primary: C.accent,
      onPrimary: C.onAccent,
      surface: C.contentBg,
      onSurface: C.label,
      error: C.danger,
    );

    return ThemeData(
      brightness: C.light ? Brightness.light : Brightness.dark,
      useMaterial3: true,
      colorScheme: base,
      fontFamily: C.fontFamily,
      fontFamilyFallback: C.fontFallback,
      scaffoldBackgroundColor: C.glass ? C.windowGradient.first : C.windowBottom,
      splashFactory: NoSplash.splashFactory,
      visualDensity: VisualDensity.compact,
      dividerColor: C.separator,
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: C.accent,
        selectionColor: C.accent.withValues(alpha: 0.22),
        selectionHandleColor: C.accent,
      ),
      iconTheme: IconThemeData(color: C.label, size: 16),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 450),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: C.glass
              ? const Color(0xF2FBFAFF)
              : (C.light ? const Color(0xFFF3F3F5) : const Color(0xFF3A3A3E)),
          borderRadius: BorderRadius.circular(C.r6),
          border: Border.all(color: C.border, width: 0.8),
          boxShadow: [
            BoxShadow(
              color: C.shadow,
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        textStyle: C.style(11, color: C.label, spacing: 0),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: C.panel,
        surfaceTintColor: Colors.transparent,
        elevation: 14,
        shadowColor: Colors.black.withValues(alpha: C.light ? 0.22 : 0.6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(C.r8),
          side: BorderSide(color: C.border, width: 0.8),
        ),
        menuPadding: const EdgeInsets.symmetric(vertical: 5),
        labelTextStyle: WidgetStatePropertyAll(C.style(13)),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(7),
        radius: const Radius.circular(4),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          final hovered = states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged);
          return C.label.withValues(alpha: hovered ? 0.34 : 0.20);
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 主题切换时同步原生标题栏（深浅）与 Acrylic 底色
    final dark = !C.light;
    if (_lastDark != dark) {
      _lastDark = dark;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => syncWindowChrome(dark));
    }
    return AnimatedBuilder(
      animation: _state,
      builder: (context, _) => MaterialApp(
        title: 'lan',
        navigatorKey: _navKey,
        debugShowCheckedModeBanner: false,
        theme: _buildTheme(),
        home: HomeShell(state: _state),
      ),
    );
  }
}

class HomeShell extends StatelessWidget {
  final AppState state;
  const HomeShell({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final collapsed = state.sidebarCollapsed || width < 1040;
    // 宽屏：检查器占一列；窄屏（如 200% DPI 缩放）：检查器悬浮在内容之上
    final overlayInspector = width < 900;
    final showDetail = state.selected != null &&
        state.nav != 'settings' &&
        state.nav != 'changelog';

    return Scaffold(
      body: Stack(
        children: [
          AnimatedBuilder(
            animation: state,
            builder: (context, _) => _Backdrop(
              child: Stack(
            children: [
              Row(
                children: [
                  AnimatedContainer(
                    duration: C.slide,
                    curve: C.ease,
                    // 玻璃主题：侧栏内缩成一块悬浮玻璃，留出背景呼吸
                    width: (collapsed ? kSidebarCollapsedWidth : kSidebarWidth) +
                        (C.glass ? 20 : 0),
                    padding: C.glass
                        ? const EdgeInsets.fromLTRB(10, 10, 10, 10)
                        : EdgeInsets.zero,
                    child: C.glass
                        ? _glassSidebar(
                            Sidebar(state: state, compact: width < 1040))
                        : Sidebar(state: state, compact: width < 1040),
                  ),
                  if (!C.glass) Container(width: 0.8, color: C.separator),
                  Expanded(
                    child: Column(
                      children: [
                        // 顶栏横跨内容区与检查器：窗口按钮永远贴窗口右边，
                        // 检查器内容从顶栏下方开始，与游戏库起点对齐。
                        _WindowBar(state: state),
                        hairline(),
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(
                                child: LayoutBuilder(
                                  builder: (context, box) => switch (state.nav) {
                                        'settings' =>
                                          SettingsPage(state: state),
                                        'changelog' => ChangelogPage(state: state),
                                        _ => MainArea(
                                            state: state, constraints: box),
                                      },
                                ),
                              ),
                              if (!overlayInspector)
                                AnimatedContainer(
                                  duration: C.slide,
                                  curve: C.ease,
                                  width: showDetail
                                      ? kInspectorWidth + (C.glass ? 10 : 0)
                                      : 0,
                                  child: ClipRect(
                                    child: OverflowBox(
                                      minWidth: kInspectorWidth +
                                          (C.glass ? 10 : 0),
                                      maxWidth: kInspectorWidth +
                                          (C.glass ? 10 : 0),
                                      alignment: Alignment.centerLeft,
                                      child: Row(
                                        children: [
                                          if (!C.glass)
                                            Container(
                                                width: 0.8,
                                                color: C.separator),
                                          Expanded(
                                            child: Padding(
                                              padding: C.glass
                                                  ? const EdgeInsets.fromLTRB(
                                                      0, 10, 10, 10)
                                                  : EdgeInsets.zero,
                                              child: glassPanel(
                                                DetailPanel(state: state),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (overlayInspector)
                AnimatedPositioned(
                  duration: C.slide,
                  curve: C.ease,
                  // 从工具栏下方开始：保留顶部的窗口拖动区与自绘窗口按钮
                  top: kAppToolbarHeight + 1 + (C.glass ? 10 : 0),
                  bottom: C.glass ? 10 : 0,
                  right: showDetail ? (C.glass ? 10 : 0) : -(kInspectorWidth + 2),
                  width: kInspectorWidth,
                  child: C.glass
                      ? glassPanel(DetailPanel(state: state), radius: 16)
                      : Container(
                          decoration: BoxDecoration(
                            color: C.panelAlt,
                            border: Border(
                              left: BorderSide(
                                  color: C.separator, width: 0.8),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                    alpha: C.light ? 0.14 : 0.4),
                                blurRadius: 24,
                                offset: const Offset(-6, 0),
                              ),
                            ],
                          ),
                          child: DetailPanel(state: state),
                        ),
                ),
            ],
              ),
            ),
          ),
          // 客户区铺满窗口后，系统自带的缩放手柄被 Flutter 视图盖住，
          // 这一层补上四边四角的热区，拉伸行为与原生边框一致。
          Positioned.fill(
            child: WindowResizeFrame(enabled: !isWindowMaximized()),
          ),
        ],
      ),
    );
  }
}

/// 窗口底色：浅/深是上下渐变；玻璃主题换成三色极光渐变 + 两团柔光斑，
/// 让半透明面板后面始终有东西可透。
class _Backdrop extends StatelessWidget {
  final Widget child;
  const _Backdrop({required this.child});

  @override
  Widget build(BuildContext context) {
    if (!C.glass) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: C.windowGradient,
          ),
        ),
        child: child,
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: C.windowGradient,
              ),
            ),
          ),
        ),
        Positioned(top: -170, left: -90, child: _Glow(color: C.glowWarm, size: 620)),
        Positioned(bottom: -230, right: -120, child: _Glow(color: C.glowCool, size: 720)),
        child,
      ],
    );
  }
}

/// 侧栏玻璃外壳：圆角 + 高光边 + 投影，填充与模糊由 SidebarMaterial 提供。
Widget _glassSidebar(Widget child) {
  return Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: C.border, width: 1),
      boxShadow: [
        BoxShadow(
          color: C.shadow,
          blurRadius: 30,
          offset: const Offset(0, 12),
        ),
      ],
    ),
    child: child,
  );
}

/// 柔光斑：径向渐变圆形，无模糊滤镜开销。
/// 由白色核心向外过渡到彩色：读起来是「光」，而不是在背景上盖一层灰色。
class _Glow extends StatelessWidget {
  final Color color;
  final double size;
  const _Glow({required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              Colors.white.withValues(alpha: 0.38),
              color.withValues(alpha: 0.46),
              color.withValues(alpha: 0),
            ],
            stops: const [0.0, 0.34, 1.0],
          ),
        ),
      ),
    );
  }
}

/// 顶栏：游戏库工具栏 / 设置页的拖动条 + 窗口按钮。
/// 它横跨内容区与检查器整宽，所以三个窗口按钮始终贴在窗口右边。
class _WindowBar extends StatelessWidget {
  final AppState state;
  const _WindowBar({required this.state});

  @override
  Widget build(BuildContext context) {
    if (state.nav != 'settings' && state.nav != 'changelog') {
      return TopBar(state: state);
    }
    return SizedBox(
      height: kAppToolbarHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 2, 0),
        child: Row(
          children: const [
            Expanded(child: WindowDragArea()),
            WindowControls(),
          ],
        ),
      ),
    );
  }
}
