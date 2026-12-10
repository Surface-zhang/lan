// 游戏卡片（App Store 大图卡片）：整卡封面铺底 + 底部渐变压暗 + 文字叠加。
// 12pt 圆角 / 选中 accent 描边与光晕 / hover 轻微放大并显示播放按钮。

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/game.dart';
import '../theme.dart';

class GameCard extends StatefulWidget {
  final Game game;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onStarTap;

  /// 网格单元尺寸：拖拽浮层按这个尺寸 1:1 跟随光标。
  final Size cellSize;

  /// 拖拽落位：把 dragId 放到 targetId 之前/之后。
  final void Function(String dragId, String targetId, bool before) onReorder;

  /// 开始/结束拖拽（用于让侧栏进入「可投放」状态）。
  final VoidCallback? onDragStart;
  final VoidCallback? onDragEnd;

  const GameCard({
    super.key,
    required this.game,
    required this.selected,
    required this.onTap,
    required this.onStarTap,
    this.cellSize = const Size(220, 280),
    required this.onReorder,
    this.onDragStart,
    this.onDragEnd,
  });

  @override
  State<GameCard> createState() => _GameCardState();
}

class _GameCardState extends State<GameCard> {
  bool _hover = false;

  /// 拖拽经过本卡：显示插入位置指示（左/右）。
  bool _dropHover = false;
  bool _dropBefore = true;

  /// 路径存在性缓存：滚动时新进入视口的卡片都要判断封面/图标是否存在，
  /// 每帧同步 IO 会拖慢滚动（超过上限整体清空，代价可控）。
  static final Map<String, bool> _existsCache = {};

  static bool _exists(String p) {
    if (p.isEmpty) return false;
    final hit = _existsCache[p];
    if (hit != null) return hit;
    if (_existsCache.length > 1200) _existsCache.clear();
    final v = File(p).existsSync();
    _existsCache[p] = v;
    return v;
  }

  String? _file(Game g, String p) => _exists(p) ? p : null;

  String? _cover(Game g) => _file(g, g.coverPath);

  String? _icon(Game g) => _file(g, g.iconPath);

  /// 图片上叠加文字时的柔和投影，保证亮色封面下也能读。
  static List<Shadow> get _textShadow => [
        Shadow(
          color: Colors.black.withValues(alpha: 0.45),
          blurRadius: 6,
          offset: const Offset(0, 1),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != widget.game.id,
      onMove: (details) {
        final box = context.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize) return;
        final before = box.globalToLocal(details.offset).dx < box.size.width / 2;
        if (!_dropHover || before != _dropBefore) {
          setState(() {
            _dropHover = true;
            _dropBefore = before;
          });
        }
      },
      onLeave: (_) {
        if (_dropHover) setState(() => _dropHover = false);
      },
      onAcceptWithDetails: (details) {
        setState(() => _dropHover = false);
        widget.onReorder(details.data, widget.game.id, _dropBefore);
      },
      builder: (context, candidate, rejected) {
        final body = _body(context);
        final size = widget.cellSize;
        return Draggable<String>(
          data: widget.game.id,
          maxSimultaneousDrags: 1,
          onDragStarted: widget.onDragStart,
          onDragEnd: (_) => widget.onDragEnd?.call(),
          onDraggableCanceled: (_, _) => widget.onDragEnd?.call(),
          feedback: SizedBox(
            width: size.width,
            height: size.height,
            child: Material(
              type: MaterialType.transparency,
              child: Transform.scale(
                scale: 1.03,
                child: Opacity(opacity: 0.94, child: body),
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.30, child: body),
          child: Stack(
            fit: StackFit.expand,
            children: [
              body,
              // 插入指示条（拖拽经过时出现，左半 → 插到本卡之前）
              if (_dropHover || candidate.isNotEmpty)
                Positioned(
                  top: 6,
                  bottom: 6,
                  left: _dropBefore ? 2 : null,
                  right: _dropBefore ? null : 2,
                  child: Container(
                    width: 3.5,
                    decoration: BoxDecoration(
                      color: C.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context) {
    final g = widget.game;
    final cover = _cover(g);
    final icon = _icon(g);
    final selected = widget.selected;

    // 按卡片物理像素宽解码封面：大图不再按原分辨率进显存
    // （1920 宽封面每张约 8 MB 纹理，滚动时会明显掉帧）。
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final coverW = (widget.cellSize.width * dpr).clamp(240, 960).round();

    // 窗口压矮时卡片会被压成横版：这时竖版封面套「居中留白」会变成
    // 中间一张小图、两侧糊底，很割裂；横版直接铺满裁切更像电影海报。
    final wide = widget.cellSize.width > widget.cellSize.height * 1.05;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: C.fast,
          curve: C.ease,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(C.cardRadius),
            border: C.glass
                // 玻璃卡片：白色高光棱 + 选中时换成 accent 实边
                ? Border.all(
                    color: selected
                        ? C.accent
                        : (_hover
                            ? const Color(0xE6FFFFFF)
                            : const Color(0x8CFFFFFF)),
                    width: selected ? 2 : 1.2,
                  )
                : Border.all(
                    color: selected
                        ? C.accent
                        : _hover
                            ? (C.light
                                ? const Color(0x2E000000)
                                : const Color(0x42FFFFFF))
                            : (C.light
                                ? const Color(0x12000000)
                                : const Color(0x24FFFFFF)),
                    width: selected ? 2 : 0.8,
                  ),
            boxShadow: [
              if (C.glass)
                BoxShadow(
                  color: selected
                      ? C.accent.withValues(alpha: 0.30)
                      : C.artShadow,
                  blurRadius: selected ? 22 : (_hover ? 26 : 16),
                  offset: Offset(0, _hover ? 10 : 6),
                )
              else
                BoxShadow(
                  color: selected
                      ? C.accent.withValues(alpha: 0.26)
                      : Colors.black.withValues(alpha: _hover ? 0.18 : 0.09),
                  blurRadius: selected ? 18 : (_hover ? 18 : 9),
                  offset: Offset(0, _hover ? 6 : 2),
                ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(
                selected ? C.cardRadius - 1.6 : C.cardRadius - 0.6),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // ── 封面：整张完整显示（不裁切、不缩放动画），
                //    两侧/上下空隙用同一张图的低分辨率模糊铺底 ──
                if (cover != null) ...[
                  if (wide)
                    Image.file(
                      File(cover),
                      fit: BoxFit.cover,
                      cacheWidth: coverW,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.low,
                      errorBuilder: (_, _, _) => const SizedBox.expand(),
                    )
                  else ...[
                    Image.file(
                      File(cover),
                      fit: BoxFit.cover,
                      cacheWidth: 40,
                      filterQuality: FilterQuality.low,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const SizedBox.expand(),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(color: Color(0xB3000000)),
                    ),
                    Image.file(
                      File(cover),
                      fit: BoxFit.contain,
                      // 解码到卡片实际像素宽（约 1:1 绘制），省显存也省解码
                      cacheWidth: coverW,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.low,
                      errorBuilder: (_, _, _) => const SizedBox.expand(),
                    ),
                  ],
                ]
                // 只有图标：深色底 + 居中图标，避免小图标被裁成模糊色块
                else if (icon != null) ...[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: C.light
                            ? const [Color(0xFF55555C), Color(0xFF2E2E33)]
                            : const [Color(0xFF3A3A40), Color(0xFF232327)],
                      ),
                    ),
                  ),
                  Center(
                    child: Container(
                      width: 104,
                      height: 104,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.28),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Image.file(
                        File(icon),
                        fit: BoxFit.cover,
                        cacheWidth: (104 * dpr).clamp(120, 320).round(),
                        filterQuality: FilterQuality.low,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const SizedBox.expand(),
                      ),
                    ),
                  ),
                ]
                // 无图：名称派生渐变，压暗后保证白字可读
                else ...[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: coverGradient(g.name),
                      ),
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(color: Color(0x61000000)),
                  ),
                  Align(
                    alignment: const Alignment(0, -0.3),
                    child: Text(
                      (g.name.isEmpty ? '?' : g.name[0]).toUpperCase(),
                      style: C.style(
                        52,
                        weight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.62),
                        spacing: 0,
                      ),
                    ),
                  ),
                ],

                // ── 底部渐变：让叠加文字始终可读 ──
                const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.44, 0.74, 1.0],
                        colors: [
                          Color(0x00000000),
                          Color(0x52000000),
                          Color(0xB8000000),
                        ],
                      ),
                    ),
                  ),
                ),

                // ── hover 提亮 + 播放 ──
                AnimatedOpacity(
                  duration: C.fast,
                  opacity: _hover ? 1 : 0,
                  child: IgnorePointer(
                    child: Container(
                      color: Colors.black.withValues(alpha: 0.10),
                      alignment: Alignment.center,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.94),
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.24),
                              blurRadius: 10,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: const Icon(AppIcon.play,
                            size: 26, color: Color(0xFF1D1D1F)),
                      ),
                    ),
                  ),
                ),

                // ── 名称 + 元信息（压在图片底部）──
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 10,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        g.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: C.style(
                          13.5,
                          weight: FontWeight.w600,
                          color: Colors.white,
                          spacing: -0.1,
                          height: 1.15,
                        ).copyWith(shadows: _textShadow),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              g.sourceLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: C.style(
                                10.5,
                                color: Colors.white.withValues(alpha: 0.82),
                                spacing: 0,
                              ).copyWith(shadows: _textShadow),
                            ),
                          ),
                          if (g.sizeLabel.isNotEmpty)
                            Text(
                              g.sizeLabel,
                              style: C.style(
                                10.5,
                                color: Colors.white.withValues(alpha: 0.68),
                                spacing: 0,
                              ).copyWith(shadows: _textShadow),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),

                // ── 收藏（悬停或已收藏时显示）──
                if (g.isFavorite || _hover)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: widget.onStarTap,
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.36),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            g.isFavorite ? AppIcon.star : AppIcon.favorites,
                            size: 17,
                            color: g.isFavorite
                                ? const Color(0xFFFFCC00)
                                : Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
