// 列表视图（macOS 表格）：列头 + 34px 行高 + 发丝线 + 选中整行 accent 填充。

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/game.dart';
import '../theme.dart';

class GameList extends StatelessWidget {
  final List<Game> games;
  final String? selectedId;
  final void Function(Game) onTap;
  final void Function(Game) onStarTap;

  /// 与外部滚动渐隐/位置保持共用。
  final ScrollController? controller;

  const GameList({
    super.key,
    required this.games,
    required this.selectedId,
    required this.onTap,
    required this.onStarTap,
    this.controller,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // 列头
        Padding(
          padding: const EdgeInsets.fromLTRB(44, 0, 26, 4),
          child: Row(
            children: [
              Expanded(child: Text('名称', style: _headStyle)),
              SizedBox(
                width: 82,
                child: Text('来源', style: _headStyle),
              ),
              SizedBox(
                width: 82,
                child: Text('体积',
                    textAlign: TextAlign.right, style: _headStyle),
              ),
              SizedBox(
                width: 96,
                child: Text('最近启动',
                    textAlign: TextAlign.right, style: _headStyle),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: controller,
            padding: const EdgeInsets.only(bottom: 8),
            scrollCacheExtent: const ScrollCacheExtent.viewport(0.5),
            itemCount: games.length,
            itemBuilder: (context, i) => _Row(
              game: games[i],
              selected: games[i].id == selectedId,
              first: i == 0,
              onTap: () => onTap(games[i]),
              onStarTap: () => onStarTap(games[i]),
            ),
          ),
        ),
      ],
    );
  }

  static TextStyle get _headStyle =>
      C.style(11, weight: FontWeight.w500, color: C.secondary, spacing: 0);
}

class _Row extends StatefulWidget {
  final Game game;
  final bool selected;
  final bool first;
  final VoidCallback onTap;
  final VoidCallback onStarTap;

  const _Row({
    required this.game,
    required this.selected,
    required this.first,
    required this.onTap,
    required this.onStarTap,
  });

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    final active = widget.selected;
    final fg = active ? C.onAccent : C.label;
    final sub = active
        ? Colors.white.withValues(alpha: 0.78)
        : C.secondary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Column(
          children: [
            if (!widget.first && !active && !_hover)
              Padding(
                padding: const EdgeInsets.only(left: 44),
                child: hairline(),
              ),
            AnimatedContainer(
              duration: C.fast,
              curve: C.ease,
              height: 34,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              padding: const EdgeInsets.fromLTRB(8, 0, 6, 0),
              decoration: BoxDecoration(
                color: active
                    ? C.accent
                    : _hover
                        ? C.hoverFill
                        : Colors.transparent,
                borderRadius: BorderRadius.circular(C.r6),
              ),
              child: Row(
                children: [
                  // 图标
                  Container(
                    width: 20,
                    height: 20,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4.5),
                      color: C.light
                          ? const Color(0xFFEDEDF0)
                          : const Color(0xFF333338),
                    ),
                    child: g.iconPath.isNotEmpty
                        ? Image.file(
                            File(g.iconPath),
                            fit: BoxFit.cover,
                            // 20pt 的小图标不需要按原图解码
                            cacheWidth:
                                (20 * MediaQuery.devicePixelRatioOf(context))
                                    .clamp(32, 96)
                                    .round(),
                            filterQuality: FilterQuality.low,
                            errorBuilder: (_, _, _) => _letter(g, sub),
                          )
                        : _letter(g, sub),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      g.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: C.style(13,
                          weight:
                              active ? FontWeight.w600 : FontWeight.w400,
                          color: fg),
                    ),
                  ),
                  SizedBox(
                    width: 82,
                    child: Text(g.sourceLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: C.style(12, color: sub, spacing: 0)),
                  ),
                  SizedBox(
                    width: 82,
                    child: Text(
                      g.sizeLabel.isEmpty ? '—' : g.sizeLabel,
                      textAlign: TextAlign.right,
                      style: C.style(12, color: sub, spacing: 0),
                    ),
                  ),
                  SizedBox(
                    width: 96,
                    child: Text(
                      g.lastLaunchedAt.isEmpty
                          ? '未启动'
                          : _time(g.lastLaunchedAt),
                      textAlign: TextAlign.right,
                      style: C.style(12, color: sub, spacing: 0),
                    ),
                  ),
                  const SizedBox(width: 2),
                  // 收藏
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: widget.onStarTap,
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: Icon(
                          g.isFavorite ? AppIcon.star : AppIcon.favorites,
                          size: 14,
                          color: g.isFavorite
                              ? (active
                                  ? Colors.white
                                  : const Color(0xFFFFB300))
                              : (_hover || active ? sub : Colors.transparent),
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
    );
  }

  Widget _letter(Game g, Color color) {
    return Center(
      child: Text(
        (g.name.isEmpty ? '?' : g.name[0]).toUpperCase(),
        style: C.style(10, weight: FontWeight.w600, color: color, spacing: 0),
      ),
    );
  }

  String _time(String iso) {
    final t = DateTime.tryParse(iso);
    if (t == null) return iso;
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return '刚刚';
    if (d.inHours < 1) return '${d.inMinutes} 分钟前';
    if (d.inDays < 1) return '${d.inHours} 小时前';
    if (d.inDays < 30) return '${d.inDays} 天前';
    return '${t.year}-${t.month}-${t.day}';
  }
}
