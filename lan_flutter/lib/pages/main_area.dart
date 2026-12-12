// 主内容区：大标题 + 计数 + 来源分段筛选 + 自适应网格/列表 + 底部状态行。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/game.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/game_card.dart';
import '../widgets/game_list.dart';
import '../widgets/topbar.dart';

class MainArea extends StatelessWidget {
  final AppState state;
  final BoxConstraints constraints;
  const MainArea({super.key, required this.state, required this.constraints});

  /// 卡片宽高比（宽 / 高）：竖版大卡，接近 Steam 封面 2:3，尽量少留空。
  static const double _cardRatio = 0.78;

  /// 网格间距与内边距（与 GridView.padding 一致，供尺寸推算用）。
  static const double _gridGap = 10;
  static const double _gridPadH = 28; // 左右各 14
  static const double _gridPadV = 16; // 上 2 + 下 14（底部留点呼吸，卡片投影不被切）

  /// 卡片网格尺寸：列数按宽度决定，行高按剩余高度取整，
  /// 保证首屏最后一行是完整的——不会永远露着「下一行的上半截」。
  ///
  /// - 列数：内容宽 200 一档（最少 2 列，最多 6 列）；
  /// - 行数：取「放得下的完整行数」和「数据实际需要的行数」的较小值；
  /// - 行高：由行数均分可用高度，比理想行高矮时压扁卡片（下限 120），
  ///   比理想行高更高时不动——卡片不会被拉大成怪比例。
  static _GridLayout _layoutFor(double width, double height, int count) {
    final availW = width - _gridPadH;
    final availH = height - _gridPadV;
    final cols = availW < 380 ? 2 : (availW / 200).floor().clamp(2, 6);
    // 窗口被拖到极窄/极矮时，可用宽高可能是负数或接近 0，
    // 这里兜住下限，避免算出 0/负的行高（Infinity 会让 ceil 直接抛异常）。
    final cellW = math.max(1.0, (availW - (cols - 1) * _gridGap) / cols);
    var cellH = math.max(1.0, cellW / _cardRatio);
    if (availH <= 0 || count <= 0) {
      return _GridLayout(cols: cols, cellH: cellH);
    }

    final needRows = math.max(1, (count / cols).ceil());
    final fitRows = math.max(1, (availH / (cellH + _gridGap)).ceil());
    final rows = math.min(needRows, fitRows);
    final rowH = (availH - (rows - 1) * _gridGap) / rows;
    if (rowH < cellH) cellH = math.max(rowH, 120);
    return _GridLayout(cols: cols, cellH: cellH);
  }

  @override
  Widget build(BuildContext context) {
    final games = state.visible;
    final firstScan = state.scanning && !state.everScanned;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(state: state, width: constraints.maxWidth),
        Expanded(
          child: firstScan
              ? LayoutBuilder(
                  builder: (context, box) {
                    // 骨架屏按「一直有下一页」算，行数交给可用高度
                    final lay = _layoutFor(
                        box.maxWidth, box.maxHeight, 1 << 20);
                    return _ScrollFade(
                      builder: (c) => _Skeleton(
                        cols: lay.cols,
                        cellH: lay.cellH,
                        controller: c,
                      ),
                    );
                  },
                )
              : games.isEmpty
                  ? emptyState(
                      state.launchError && state.launchMsg.isNotEmpty
                          ? state.launchMsg
                          : state.nav == 'favorites'
                              ? '还没有收藏的游戏'
                              : '没有找到游戏',
                      icon: state.nav == 'favorites'
                          ? AppIcon.favorites
                          : AppIcon.library,
                      hint: state.nav == 'favorites'
                          ? '在游戏卡片上点星标即可收藏'
                          : '点右上角「添加」或重新扫描',
                    )
                  : state.viewMode == 'list'
                      ? _ScrollFade(
                          builder: (c) => Padding(
                            padding: const EdgeInsets.fromLTRB(6, 0, 14, 0),
                            child: GameList(
                              controller: c,
                              games: games,
                              selectedId: state.selected?.id,
                              onTap: state.select,
                              onStarTap: state.toggleFavorite,
                            ),
                          ),
                        )
                      : _ScrollFade(
                          builder: (c) => LayoutBuilder(
                            builder: (context, box) {
                              final lay = _layoutFor(box.maxWidth,
                                  box.maxHeight, games.length);
                              return GridView.builder(
                                controller: c,
                                padding: const EdgeInsets.fromLTRB(
                                    14, 2, 14, 14),
                                // 预取半屏，快速滚动时不会先露白再补图
                                scrollCacheExtent:
                                    const ScrollCacheExtent.viewport(0.5),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: lay.cols,
                                  mainAxisSpacing: _gridGap,
                                  crossAxisSpacing: _gridGap,
                                  // 行高直接给像素值：高度不够时略微压扁，
                                  // 保证首屏最后一行是完整的
                                  mainAxisExtent: lay.cellH,
                                ),
                                itemCount: games.length,
                                itemBuilder: (context, i) => LayoutBuilder(
                                  builder: (context, cell) => _card(
                                    games[i],
                                    Size(cell.maxWidth, cell.maxHeight),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
        ),
        if (state.launchMsg.isNotEmpty && state.viewMode == 'card')
          _StatusLine(state: state),
      ],
    );
  }

  Widget _card(Game g, Size cellSize) {
    return GameCard(
      game: g,
      cellSize: cellSize,
      selected: state.selected?.id == g.id,
      onTap: () => state.select(g),
      onStarTap: () => state.toggleFavorite(g),
      // 拖到另一张卡上：交换顺序（只动库内顺序，不动游戏文件）
      onReorder: (dragId, targetId, before) =>
          state.reorderGame(dragId, targetId, before: before),
      onDragStart: () => state.beginDrag(g.id),
      onDragEnd: state.endDrag,
    );
  }
}

/// 滚动区顶部柔化边缘：内容滚到标题区下沿时淡出到窗口底色，
/// 而不是一条硬边把卡片拦腰截断（macOS 的 scroll edge 效果）。
class _ScrollFade extends StatefulWidget {
  /// 传入控制器供内部滚动视图使用。
  final Widget Function(ScrollController) builder;

  const _ScrollFade({required this.builder});

  /// 渐隐带高度。
  static const double fadeHeight = 22;

  @override
  State<_ScrollFade> createState() => _ScrollFadeState();
}

class _ScrollFadeState extends State<_ScrollFade> {
  final ScrollController _c = ScrollController();

  /// 是否已离开顶部：只有能滚、且滚走了才显示边缘渐隐。
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onScroll);
  }

  void _onScroll() {
    final v = _c.hasClients && _c.offset > 1;
    if (v != _scrolled) setState(() => _scrolled = v);
  }

  @override
  void dispose() {
    _c.removeListener(_onScroll);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 与窗口顶部渐变同色：内容区背景在标题下方就是这个色调，
    // 渐隐层因此看不出接缝。
    final edge = switch (C.theme) {
      AppTheme.dark => const Color(0xFF2C2C2F),
      // 取内容区顶部实际呈现的色调（极光 + 光晕叠加后的均值）
      AppTheme.glass => const Color(0xFFF8E9F6),
      AppTheme.darkGlass => const Color(0xFF2B2440),
      AppTheme.light => const Color(0xFFF4F4F7),
    };
    return Stack(
      children: [
        Positioned.fill(child: widget.builder(_c)),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: _ScrollFade.fadeHeight,
          child: IgnorePointer(
            child: AnimatedOpacity(
              key: const ValueKey('scroll-edge-fade'),
              opacity: _scrolled ? 1 : 0,
              duration: const Duration(milliseconds: 160),
              curve: C.ease,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [edge, edge.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 内容标题区：Large Title + 数量；右侧来源分段筛选（窄窗时换行）。
class _Header extends StatelessWidget {
  final AppState state;
  final double width;
  const _Header({required this.state, required this.width});

  @override
  Widget build(BuildContext context) {
    final title = switch (state.nav) {
      'favorites' => '收藏',
      'recent' => '最近',
      _ => '游戏库',
    };
    final count = state.visible.length;
    final subtitle = state.query.trim().isEmpty
        ? '$count 款游戏'
        : '$count 个结果';

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: C.largeTitle),
        const SizedBox(height: 2),
        Text(subtitle, style: C.footnote),
      ],
    );

    final viewSwitch = AppleSegmented<String>(
      value: state.viewMode,
      onChanged: state.setViewMode,
      segments: const [
        AppleSegment('card', icon: AppIcon.grid),
        AppleSegment('list', icon: AppIcon.list),
      ],
    );

    final controls = Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.end,
      children: [
        viewSwitch,
        SortPopupButton(state: state, compact: width < 520),
      ],
    );

    // 打开检查器后内容区会变窄，但「排序 / 视图」仍应与标题并列，
    // 只有真的放不下（窄窗）才退化成上下两行。
    final inline = width >= 460;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: inline
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading,
                const SizedBox(width: 12),
                Expanded(
                  child: Align(
                    alignment: Alignment.topRight,
                    // 标题行高 22×1.2≈26，控件高 32：上移 3px 让两者视觉居中对齐
                    child: Transform.translate(
                      offset: const Offset(0, -3),
                      child: controls,
                    ),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading,
                const SizedBox(height: 10),
                controls,
              ],
            ),
    );
  }
}

/// 底部状态行（启动反馈）。
class _StatusLine extends StatelessWidget {
  final AppState state;
  const _StatusLine({required this.state});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Row(
        children: [
          Icon(
            state.launchError ? AppIcon.warning : AppIcon.check,
            size: 12,
            color: state.launchError ? C.danger : C.secondary,
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              state.launchMsg,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: C.style(
                11,
                color: state.launchError ? C.danger : C.secondary,
                spacing: 0,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 卡片网格尺寸（列数与行高），由 MainArea 内部按可用宽高推算。
class _GridLayout {
  final int cols;
  final double cellH;
  const _GridLayout({required this.cols, required this.cellH});
}

/// 首次扫描骨架屏：Apple 风格的浅灰占位 + 轻微呼吸。
class _Skeleton extends StatelessWidget {
  final int cols;
  final double cellH;
  final ScrollController? controller;
  const _Skeleton({
    required this.cols,
    required this.cellH,
    this.controller,
  });

  @override
  Widget build(BuildContext context) {
    return GridView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols,
        mainAxisSpacing: MainArea._gridGap,
        crossAxisSpacing: MainArea._gridGap,
        mainAxisExtent: cellH,
      ),
      children: List.generate(cols * 3, (_) => const _SkeletonCard()),
    );
  }
}

class _SkeletonCard extends StatefulWidget {
  const _SkeletonCard();

  @override
  State<_SkeletonCard> createState() => _SkeletonCardState();
}

class _SkeletonCardState extends State<_SkeletonCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))
        ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = 0.06 + 0.05 * _c.value;
        final fill = C.label.withValues(alpha: t);
        // 与大图卡片一致：整卡铺底 + 左下两条占位文字
        return Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(C.r12),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 11,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 9,
                    width: 92,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Container(
                    height: 7,
                    width: 58,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
