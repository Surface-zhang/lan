// Apple HIG 视觉系统（macOS 桌面语言）。
// 依据 apple-design-foundations / platforms / navigation / controls：
// 系统字体栈、systemBlue 强调色、分组面板、6pt 控件圆角、极轻阴影、侧栏磨砂。
// 全部令牌为 getter：C.light 切换即时生效（浅色 = Apple Light，深色 = Apple Dark）。

import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

/// 统一工具栏高度（无原生标题栏，工具栏兼作窗口拖动区）。
const double kAppToolbarHeight = 58;

/// 桌面端主控件高度（顶栏按钮 / 搜索 / 分段控件统一用这个尺寸）。
const double kControlHeight = 32;

/// 侧栏宽度：展开态固定（不支持向右拖宽，只保留折叠/展开两种形态）。
const double kSidebarWidth = 198;

/// 折叠态图标栏宽度：只放图标，宽度按「图标 24 + 左右各 8 内距 + 行内边距」收紧，
/// 对齐 Flutter NavigationRail 的 72 默认值与 macOS 工具栏图标栏的紧凑感。
const double kSidebarCollapsedWidth = 72;

/// 检查器（右侧详情栏）宽度。
const double kInspectorWidth = 300;

/// 外观基调：白天 / 夜间。
/// 所有主题都归到这两类基调下，材质（标准 / 玻璃）只在基调内部做区分。
enum AppBase { light, dark }

/// 外观主题 = 基调 + 材质，共四种：
/// - [AppTheme.light]     白天 · 标准
/// - [AppTheme.glass]     白天 · 玻璃
/// - [AppTheme.dark]      夜间 · 标准
/// - [AppTheme.darkGlass] 夜间 · 玻璃
///
/// 玻璃 = 半透明毛玻璃材质（frosted glass，参考 Bilibili NEXT 桌面端），
/// 白天玻璃是浅色底 + 彩色极光背景，夜间玻璃是深色底 + 冷调极光背景。
enum AppTheme { light, glass, dark, darkGlass }

/// 设计令牌：颜色 / 字体 / 圆角 / 动效。
class C {
  /// 当前主题。玻璃态在配色上属于浅色（[light] 为 true），
  /// 只有材质与强调色走 [glass] 分支。
  static AppTheme theme = AppTheme.light;

  /// 当前基调：白天还是夜间。
  static AppBase get base =>
      (theme == AppTheme.dark || theme == AppTheme.darkGlass)
          ? AppBase.dark
          : AppBase.light;

  /// true = 浅色基底（白天模式：标准与玻璃都是）。
  static bool get light => base == AppBase.light;

  /// true = 夜间基底。
  static bool get dark => base == AppBase.dark;

  /// true = 玻璃材质（白天玻璃与夜间玻璃都是）。
  static bool get glass =>
      theme == AppTheme.glass || theme == AppTheme.darkGlass;

  // ── 字体：优先 SF Pro，Windows 上回退 Segoe UI ──
  static const String fontFamily = 'SF Pro Text';
  static const List<String> fontFallback = <String>[
    'SF Pro Text',
    'SF Pro Display',
    '-apple-system',
    'Segoe UI Variable Text',
    'Segoe UI',
    'Helvetica Neue',
    'Arial',
  ];

  // ── 窗口 ──
  static Color get windowTop => switch (theme) {
        AppTheme.dark => const Color(0xFF2E2E31),
        AppTheme.darkGlass => const Color(0xFF241F33),
        AppTheme.glass => const Color(0xFFE9DFFB),
        _ => const Color(0xFFF6F6F8),
      };
  static Color get windowBottom => switch (theme) {
        AppTheme.dark => const Color(0xFF232326),
        AppTheme.darkGlass => const Color(0xFF16141F),
        AppTheme.glass => const Color(0xFFDCEAFB),
        _ => const Color(0xFFE9E9ED),
      };

  /// 窗口底色渐变：玻璃主题多一档暖粉，形成极光感的柔和过渡。
  /// 饱和度比之前提一档：玻璃面板很薄，背景必须真有颜色，透出来才「亮」。
  static List<Color> get windowGradient => switch (theme) {
        AppTheme.dark => [const Color(0xFF2E2E31), const Color(0xFF232326)],
        AppTheme.darkGlass => const [
            Color(0xFF2A2140),
            Color(0xFF1B2138),
            Color(0xFF151A2C),
          ],
        AppTheme.glass => const [
            Color(0xFFEADFFD),
            Color(0xFFFDEBF3),
            Color(0xFFE1EDFE),
          ],
        _ => [const Color(0xFFF6F6F8), const Color(0xFFE9E9ED)],
      };

  /// 玻璃背景上的两团光斑（左上偏紫粉、右下偏蓝）。
  static Color get glowWarm =>
      light ? const Color(0xFFF3A6CF) : const Color(0xFF6B4A8C);
  static Color get glowCool =>
      light ? const Color(0xFF8FB7F3) : const Color(0xFF3C6BA8);

  static Color get contentBg => switch (theme) {
        AppTheme.dark => const Color(0xFF1C1C1E),
        AppTheme.darkGlass => const Color(0x00000000),
        // 玻璃主题不铺实色，让背景渐变透出来
        AppTheme.glass => const Color(0x00000000),
        _ => const Color(0xFFFFFFFF),
      };
  static Color get sidebarFill => switch (theme) {
        AppTheme.dark => const Color(0xF228282B),
        AppTheme.darkGlass => const Color(0x8C16161F),
        // 玻璃：白色只占一半，背景的紫粉要能明显透上来
        AppTheme.glass => const Color(0x84FFFFFF),
        _ => const Color(0xF2F6F6F8),
      };

  // ── 面板 / 分隔 ──
  static Color get panel => switch (theme) {
        AppTheme.dark => const Color(0xFF26262A),
        AppTheme.darkGlass => const Color(0xB31E1C28),
        AppTheme.glass => const Color(0xBCFFFFFF),
        _ => const Color(0xFFFFFFFF),
      };
  static Color get panelAlt => switch (theme) {
        AppTheme.dark => const Color(0xFF2C2C30),
        AppTheme.darkGlass => const Color(0xA6242330),
        AppTheme.glass => const Color(0x9EFFFFFF),
        _ => const Color(0xFFF7F7F9),
      };
  static Color get separator => switch (theme) {
        AppTheme.dark => const Color(0x2BFFFFFF),
        AppTheme.darkGlass => const Color(0x1FFFFFFF),
        // 玻璃上改用极淡的发丝线，硬分隔会破坏通透感
        AppTheme.glass => const Color(0x141D1D1F),
        _ => const Color(0x1F000000),
      };
  static Color get border => switch (theme) {
        AppTheme.dark => const Color(0x24FFFFFF),
        AppTheme.darkGlass => const Color(0x4DFFFFFF),
        // 白色高光边：玻璃块之间的「棱」。面板变薄后棱要更实一点才立得住
        AppTheme.glass => const Color(0xADFFFFFF),
        _ => const Color(0x14000000),
      };

  // ── 文字（Apple label 层级）──
  static Color get label => switch (theme) {
        AppTheme.dark => const Color(0xFFF5F5F7),
        AppTheme.darkGlass => const Color(0xFFF2EFF8),
        AppTheme.glass => const Color(0xFF221C2A),
        _ => const Color(0xFF1D1D1F),
      };
  static Color get secondary => switch (theme) {
        AppTheme.dark => const Color(0xFF9B9BA1),
        AppTheme.darkGlass => const Color(0xFFA9A2BC),
        AppTheme.glass => const Color(0xFF6B6478),
        _ => const Color(0xFF6E6E73),
      };
  static Color get tertiary => switch (theme) {
        AppTheme.dark => const Color(0xFF7C7C82),
        AppTheme.darkGlass => const Color(0xFF7E7794),
        AppTheme.glass => const Color(0xFF9A94A6),
        _ => const Color(0xFF97979C),
      };
  static Color get onAccent => const Color(0xFFFFFFFF);

  // ── 强调：macOS systemBlue / 玻璃主题的莓粉 ──
  static Color get accent => switch (theme) {
        AppTheme.dark => const Color(0xFF0A84FF),
        AppTheme.darkGlass => const Color(0xFFFF5C8A),
        AppTheme.glass => const Color(0xFFF2507E),
        _ => const Color(0xFF007AFF),
      };
  static Color get accentHover => switch (theme) {
        AppTheme.dark => const Color(0xFF2E94FF),
        AppTheme.darkGlass => const Color(0xFFFF7BA1),
        AppTheme.glass => const Color(0xFFFF6B94),
        _ => const Color(0xFF1A88FF),
      };
  static Color get accentPressed => switch (theme) {
        AppTheme.dark => const Color(0xFF0071E3),
        AppTheme.darkGlass => const Color(0xFFE8456F),
        AppTheme.glass => const Color(0xFFD83C6B),
        _ => const Color(0xFF0063D1),
      };
  static Color get accentSoft => switch (theme) {
        AppTheme.dark => const Color(0x2E0A84FF),
        AppTheme.darkGlass => const Color(0x33FF5C8A),
        AppTheme.glass => const Color(0x2EF2507E),
        _ => const Color(0x14007AFF),
      };

  /// 导航选中态：玻璃主题沿用参考图的「浅色胶囊 + 深色字」，不整块填色。
  static Color get navActiveFill => switch (theme) {
        AppTheme.dark => accent,
        AppTheme.darkGlass => const Color(0x3AFF5C8A),
        AppTheme.glass => const Color(0x38F2507E),
        _ => accent,
      };
  static Color get navActiveFg => switch (theme) {
        AppTheme.dark => onAccent,
        AppTheme.darkGlass => const Color(0xFFFF7BA1),
        AppTheme.glass => const Color(0xFFC22C58),
        _ => onAccent,
      };

  // ── 控件 ──
  static Color get control => switch (theme) {
        AppTheme.dark => const Color(0xFF333338),
        AppTheme.darkGlass => const Color(0x66272632),
        AppTheme.glass => const Color(0x8FFFFFFF),
        _ => const Color(0xFFFFFFFF),
      };
  static Color get controlHover => switch (theme) {
        AppTheme.dark => const Color(0xFF3A3A40),
        AppTheme.darkGlass => const Color(0x802E2D3A),
        AppTheme.glass => const Color(0xC2FFFFFF),
        _ => const Color(0xFFF4F4F6),
      };
  static Color get controlBorder => switch (theme) {
        AppTheme.dark => const Color(0x3DFFFFFF),
        AppTheme.darkGlass => const Color(0x40FFFFFF),
        AppTheme.glass => const Color(0x99FFFFFF),
        _ => const Color(0x1A000000),
      };
  static Color get hoverFill => switch (theme) {
        AppTheme.dark => const Color(0x14FFFFFF),
        AppTheme.darkGlass => const Color(0x1AFFFFFF),
        AppTheme.glass => const Color(0x16252030),
        _ => const Color(0x0A000000),
      };
  static Color get track => switch (theme) {
        AppTheme.dark => const Color(0x24FFFFFF),
        AppTheme.darkGlass => const Color(0x33FFFFFF),
        AppTheme.glass => const Color(0x4AFFFFFF),
        _ => const Color(0x10000000),
      };

  static Color get danger =>
      light ? const Color(0xFFFF3B30) : const Color(0xFFFF453A);
  static Color get dangerSoft =>
      light ? const Color(0x14FF3B30) : const Color(0x26FF453A);

  // ── 阴影：玻璃主题用带紫调的柔和大扩散，模拟厚度 ──
  static Color get shadow => switch (theme) {
        AppTheme.dark => const Color(0x66000000),
        AppTheme.darkGlass => const Color(0x73000000),
        AppTheme.glass => const Color(0x1F3B2C52),
        _ => const Color(0x1A000000),
      };
  static Color get artShadow => switch (theme) {
        AppTheme.dark => const Color(0x88000000),
        AppTheme.darkGlass => const Color(0x99000000),
        AppTheme.glass => const Color(0x243B2C52),
        _ => const Color(0x22000000),
      };

  // ── 圆角 ──
  static const double r6 = 6;
  static const double r8 = 8;
  static const double r10 = 10;
  static const double r12 = 12;

  /// 玻璃主题的卡片/面板圆角更大，才像悬浮的玻璃块。
  static double get cardRadius => glass ? 16 : r12;
  static double get panelRadius => glass ? 14 : r10;
  /// 搜索框在玻璃主题下是胶囊形。
  static double get fieldRadius => glass ? 17 : r6;

  // ── 动效：Apple 短促、缓出 ──
  static const Duration fast = Duration(milliseconds: 130);
  static const Duration normal = Duration(milliseconds: 190);
  static const Duration slide = Duration(milliseconds: 230);
  static const Curve ease = Curves.easeOutCubic;

  /// 通用文字样式（自动带上系统字体栈）。
  static TextStyle style(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color? color,
    double height = 1.32,
    double spacing = -0.1,
  }) {
    return TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color ?? label,
      height: height,
      letterSpacing: spacing,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
    );
  }

  // 语义排版（macOS 字阶）
  static TextStyle get largeTitle =>
      style(22, weight: FontWeight.w700, spacing: -0.3, height: 1.2);
  static TextStyle get title =>
      style(17, weight: FontWeight.w600, spacing: -0.25, height: 1.25);
  static TextStyle get headline => style(13, weight: FontWeight.w600);
  static TextStyle get body => style(13);
  static TextStyle get subhead =>
      style(12, weight: FontWeight.w500, color: secondary);
  static TextStyle get footnote => style(11, color: secondary, spacing: -0.05);
  static TextStyle get caption => style(10, weight: FontWeight.w500, color: tertiary, spacing: 0);
}

// ═══════════════════════════ 基础组件 ═══════════════════════════

enum AppleButtonKind { primary, secondary, plain, destructive }

/// macOS 按钮：默认按钮（accent 填充）/ 次按钮（描边白底）/ 纯文字 / 危险。
/// 圆角 6，常规高 30，13pt 字号（HIG 控件尺度）。
class AppleButton extends StatefulWidget {
  final String? label;
  final IconData? icon;
  final VoidCallback? onTap;
  final AppleButtonKind kind;
  final double height;
  final double fontSize;
  final bool block;

  const AppleButton({
    super.key,
    this.label,
    this.icon,
    required this.onTap,
    this.kind = AppleButtonKind.secondary,
    this.height = kControlHeight,
    this.fontSize = 13.5,
    this.block = false,
  });

  @override
  State<AppleButton> createState() => _AppleButtonState();
}

class _AppleButtonState extends State<AppleButton> {
  bool _hover = false;
  bool _press = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    Color bg;
    Color fg;
    Border? border;

    switch (widget.kind) {
      case AppleButtonKind.primary:
        bg = !enabled
            ? C.accent.withValues(alpha: 0.4)
            : _press
                ? C.accentPressed
                : _hover
                    ? C.accentHover
                    : C.accent;
        fg = C.onAccent;
      case AppleButtonKind.secondary:
        bg = _press
            ? (C.light ? const Color(0xFFE8E8EC) : const Color(0xFF2A2A2E))
            : _hover
                ? C.controlHover
                : C.control;
        fg = enabled ? C.label : C.tertiary;
        border = Border.all(color: C.controlBorder, width: 0.8);
      case AppleButtonKind.plain:
        bg = _press
            ? C.hoverFill
            : _hover
                ? C.hoverFill
                : Colors.transparent;
        fg = enabled ? C.accent : C.tertiary;
      case AppleButtonKind.destructive:
        bg = _press
            ? C.danger.withValues(alpha: 0.22)
            : _hover
                ? C.danger.withValues(alpha: 0.16)
                : C.dangerSoft;
        fg = C.danger;
        border = Border.all(
            color: C.danger.withValues(alpha: 0.26), width: 0.8);
    }

    final content = Row(
      mainAxisSize: widget.block ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[
          Icon(widget.icon, size: widget.fontSize + 2.5, color: fg),
          if (widget.label != null) const SizedBox(width: 6),
        ],
        if (widget.label != null)
          Flexible(
            child: Text(
              widget.label!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: C.style(
                widget.fontSize,
                weight: widget.kind == AppleButtonKind.primary
                    ? FontWeight.w600
                    : FontWeight.w500,
                color: fg,
                spacing: -0.05,
              ),
            ),
          ),
      ],
    );

    return MouseRegion(
      cursor: enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _press = false;
      }),
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _press = true) : null,
        onTapUp: enabled ? (_) => setState(() => _press = false) : null,
        onTapCancel: enabled ? () => setState(() => _press = false) : null,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: C.fast,
          curve: C.ease,
          height: widget.height,
          width: widget.block ? double.infinity : null,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(C.r6),
            border: border,
            boxShadow: widget.kind == AppleButtonKind.primary
                ? [
                    BoxShadow(
                      color: C.accent.withValues(alpha: 0.22),
                      blurRadius: 8,
                      offset: const Offset(0, 1.5),
                    ),
                  ]
                : null,
          ),
          child: content,
        ),
      ),
    );
  }
}

class AppleSegment<T> {
  final T value;
  final String? label;
  final IconData? icon;
  const AppleSegment(this.value, {this.label, this.icon});
}

/// macOS 分段控件：灰底轨道 + 白色选中段（带极轻投影）。
class AppleSegmented<T> extends StatelessWidget {
  final List<AppleSegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;

  const AppleSegmented({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.height = kControlHeight,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: C.track,
        borderRadius: BorderRadius.circular(C.r6 + 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final s in segments)
            _Segment(
              label: s.label,
              icon: s.icon,
              selected: s.value == value,
              height: height - 4,
              onTap: () => onChanged(s.value),
            ),
        ],
      ),
    );
  }
}

class _Segment extends StatefulWidget {
  final String? label;
  final IconData? icon;
  final bool selected;
  final double height;
  final VoidCallback onTap;

  const _Segment({
    required this.label,
    required this.icon,
    required this.selected,
    required this.height,
    required this.onTap,
  });

  @override
  State<_Segment> createState() => _SegmentState();
}

class _SegmentState extends State<_Segment> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: C.fast,
          curve: C.ease,
          height: widget.height,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected
                ? (C.light ? Colors.white : const Color(0xFF636366))
                : _hover
                    ? C.hoverFill
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(C.r6 - 1),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.13),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon,
                    size: 15,
                    color: selected ? C.label : C.secondary),
                if (widget.label != null) const SizedBox(width: 5),
              ],
              if (widget.label != null)
                Text(
                  widget.label!,
                  style: C.style(
                    12.5,
                    weight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? C.label : C.secondary,
                    spacing: -0.05,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// macOS 开关（NSSwitch 近似）：40×24 药丸轨道 + 白色圆钮。
class AppleSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const AppleSwitch({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: onChanged == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: AnimatedContainer(
          duration: C.normal,
          curve: C.ease,
          width: 40,
          height: 24,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: value ? C.accent : C.track,
            borderRadius: BorderRadius.circular(12),
          ),
          child: AnimatedAlign(
            duration: C.normal,
            curve: C.ease,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18),
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 分组面板（macOS 设置/检查器的 inset grouped 容器）。
class GroupPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsets? padding;
  const GroupPanel({super.key, required this.child, this.padding});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: C.panel,
        borderRadius: BorderRadius.circular(C.r10),
        border: Border.all(color: C.border, width: 0.8),
        boxShadow: [
          BoxShadow(
            color: C.shadow,
            blurRadius: 6,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// 检查器信息行：左标签 / 右值，行间 0.8px 发丝线（Apple 标准）。
/// 传入 [onTap] 时整行可点（例如路径行点一下直接跳转到该目录）。
class InfoRow extends StatefulWidget {
  final String label;
  final String value;
  final bool last;
  final VoidCallback? onTap;
  final Widget? trailing;
  final double labelWidth;

  const InfoRow(
    this.label,
    this.value, {
    super.key,
    this.last = false,
    this.onTap,
    this.trailing,
    this.labelWidth = 60,
  });

  @override
  State<InfoRow> createState() => _InfoRowState();
}

class _InfoRowState extends State<InfoRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: widget.onTap != null && _hover
            ? C.hoverFill
            : Colors.transparent,
        border: widget.last
            ? null
            : Border(
                bottom: BorderSide(color: C.separator, width: 0.8),
              ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: widget.labelWidth,
            child: Text(widget.label, style: C.style(12, color: C.secondary)),
          ),
          Expanded(
            child: Text(
              widget.value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: C.style(12, color: C.label),
            ),
          ),
          if (widget.trailing != null) ...[
            const SizedBox(width: 8),
            widget.trailing!,
          ],
        ],
      ),
    );
    if (widget.onTap == null) return row;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: row,
      ),
    );
  }
}

/// 空态：SF Symbols 式大图标 + 标题 + 说明。
Widget emptyState(String text, {IconData? icon, String? hint}) {
  return Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon ?? AppIcon.library, size: 46, color: C.tertiary),
        const SizedBox(height: 12),
        Text(text, style: C.style(13, weight: FontWeight.w600, color: C.secondary)),
        if (hint != null) ...[
          const SizedBox(height: 4),
          Text(hint, style: C.style(11, color: C.tertiary)),
        ],
      ],
    ),
  );
}

/// 名称派生的同色系封面渐变（无图卡片兜底）。Apple 风格：低饱和、柔和。
List<Color> coverGradient(String seed) {
  final h = seed.isEmpty ? 0 : (seed.hashCode.abs() % 360);
  if (C.light) {
    return [
      HSVColor.fromAHSV(1, h / 360.0, 0.16, 0.93).toColor(),
      HSVColor.fromAHSV(1, h / 360.0, 0.26, 0.78).toColor(),
    ];
  }
  return [
    HSVColor.fromAHSV(1, h / 360.0, 0.20, 0.42).toColor(),
    HSVColor.fromAHSV(1, h / 360.0, 0.30, 0.25).toColor(),
  ];
}

/// 0.8px 发丝分隔线。
Widget hairline({double? indent}) {
  return Container(
    height: 0.8,
    margin: EdgeInsets.only(left: indent ?? 0),
    color: C.separator,
  );
}

/// macOS 侧栏磨砂容器（vibrancy 近似）。玻璃主题下模糊更重、底色更透。
class SidebarMaterial extends StatelessWidget {
  final Widget child;
  const SidebarMaterial({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: C.glass ? 54 : 30,
          sigmaY: C.glass ? 54 : 30,
        ),
        child: ColoredBox(color: C.sidebarFill, child: child),
      ),
    );
  }
}

/// 玻璃主题的悬浮面板：磨砂 + 薄白 + 白色高光边 + 柔和投影。
/// 非玻璃主题直接返回原 widget，浅/深配色完全不受影响。
Widget glassPanel(Widget child, {double radius = 14}) {
  if (!C.glass) return child;
  return Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: C.border, width: 1),
      boxShadow: [
        BoxShadow(
          color: C.shadow,
          blurRadius: 26,
          offset: const Offset(0, 10),
        ),
      ],
    ),
    // 背后先磨砂再铺薄白：直接盖白会变成一块不透明的白板
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
      child: ColoredBox(color: C.panelAlt, child: child),
    ),
  );
}

/// 通用小图标（Material rounded 族，形态接近 SF Symbols）。
class AppIcon {
  static const library = Icons.sports_esports_rounded;
  static const favorites = Icons.star_border_rounded;
  static const recent = Icons.history_rounded;
  static const settings = Icons.settings_rounded;
  static const search = Icons.search_rounded;
  static const refresh = Icons.refresh_rounded;
  static const play = Icons.play_arrow_rounded;
  static const edit = Icons.edit_outlined;
  static const trash = Icons.delete_outline_rounded;
  static const folder = Icons.folder_rounded;
  static const close = Icons.close_rounded;
  static const expand = Icons.expand_more_rounded;
  static const collapse = Icons.expand_less_rounded;
  static const check = Icons.check_rounded;
  static const warning = Icons.error_outline_rounded;
  static const sun = Icons.light_mode_rounded;
  static const moon = Icons.dark_mode_rounded;
  static const glass = Icons.blur_on_rounded;
  static const plus = Icons.add_rounded;
  static const sidebarHide = Icons.keyboard_double_arrow_left_rounded;
  static const sidebarShow = Icons.keyboard_double_arrow_right_rounded;
  static const more = Icons.chevron_right_rounded;
  static const chevron = Icons.chevron_right_rounded;
  static const grid = Icons.grid_view_rounded;
  static const list = Icons.view_list_rounded;
  static const back = Icons.arrow_back_rounded;
  static const nightGlass = Icons.nightlight_round;
  static const star = Icons.star_rounded;
  static const extension = Icons.extension_rounded;
}
