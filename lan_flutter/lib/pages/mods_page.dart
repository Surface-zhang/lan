// MOD 站分页：列出游戏库的游戏，点开即在软件内读取该游戏的 MOD 列表。
// 数据源：N 网（需 API Key）+ 雷霆站（免 key）；香蕉网无公开列表接口，保留跳转。

import 'package:material_ui/material_ui.dart';

import '../models/game.dart';
import '../services/mod_service.dart';
import '../services/ui_settings.dart';
import '../services/update_service.dart';
import '../state/app_state.dart';
import '../theme.dart';

/// 一个 MOD 站点入口（保留给「站点首页」跳转区）。
class ModSite {
  final String name;
  final String short;
  final String host;
  final String subtitle;
  final String home;
  final String Function(String query) search;

  const ModSite({
    required this.name,
    required this.short,
    required this.host,
    required this.subtitle,
    required this.home,
    required this.search,
  });
}

String _nexusSearch(String q) =>
    'https://www.nexusmods.com/search?g=${Uri.encodeComponent(q)}';
String _bananaSearch(String q) =>
    'https://gamebanana.com/search?_sSearchString=${Uri.encodeComponent(q)}';
String _thunderSearch(String q) =>
    'https://thunderstore.io/?q=${Uri.encodeComponent(q)}';

/// 可直接读取数据的站点。
enum ModSource { nexus, thunder }

const List<ModSite> kModSites = [
  ModSite(
    name: 'N 网',
    short: 'N',
    host: 'nexusmods.com',
    subtitle: '规模最大的综合 MOD 社区，覆盖数千款单机',
    home: 'https://www.nexusmods.com/',
    search: _nexusSearch,
  ),
  ModSite(
    name: '香蕉网',
    short: '蕉',
    host: 'gamebanana.com',
    subtitle: '二次元与 FNF 类模组活跃，分类齐全',
    home: 'https://gamebanana.com/',
    search: _bananaSearch,
  ),
  ModSite(
    name: '雷霆站',
    short: '雷',
    host: 'thunderstore.io',
    subtitle: '打包式 MOD 平台，深岩银河、戴森球计划等热门',
    home: 'https://thunderstore.io/',
    search: _thunderSearch,
  ),
];

class ModsPage extends StatefulWidget {
  final AppState state;
  const ModsPage({super.key, required this.state});

  @override
  State<ModsPage> createState() => _ModsPageState();
}

class _ModsPageState extends State<ModsPage> {
  final TextEditingController _query = TextEditingController();

  String _apiKey = '';
  String? _openId;
  ModSource _source = ModSource.nexus;
  bool _loading = false;
  ModResult? _result;
  String? _error;

  /// 简单内存缓存：同一游戏 + 数据源只抓一次。
  final Map<String, ModResult> _cache = {};

  @override
  void initState() {
    super.initState();
    loadNexusApiKey().then((v) {
      if (mounted) setState(() => _apiKey = v);
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  String get _clean => _query.text.trim();

  void _openSite(ModSite site, String query) {
    UpdateService.openUrl(query.isEmpty ? site.home : site.search(query));
  }

  Future<void> _select(Game game, ModSource source) async {
    final key = '${game.id}:${source.name}';
    setState(() {
      _openId = game.id;
      _source = source;
      _error = null;
      final cached = _cache[key];
      _result = cached;
      _loading = cached == null;
    });
    if (_cache.containsKey(key)) return;

    try {
      final result = source == ModSource.nexus
          ? await ModService.fetchNexus(game.name, _apiKey)
          : await ModService.fetchThunderstore(game.name);
      if (!mounted) return;
      _cache[key] = result;
      setState(() {
        _result = result;
        _loading = false;
      });
    } on ModServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '读取失败：$e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final games = widget.state.games;
    final clean = _clean;
    final openGame = games.where((g) => g.id == _openId).cast<Game?>().firstOrNull;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        Text('MOD 站', style: C.largeTitle),
        const SizedBox(height: 2),
        Text('点游戏直接读取 MOD 列表，无需跳转浏览器', style: C.footnote),
        const SizedBox(height: 18),

        // ── 手输游戏名（库外游戏，仍走跳转搜索）──
        GroupPanel(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Icon(AppIcon.search, size: 16, color: C.tertiary),
                const SizedBox(width: 9),
                Expanded(
                  child: TextField(
                    controller: _query,
                    onChanged: (_) => setState(() {}),
                    style: C.style(13, color: C.label),
                    decoration: InputDecoration(
                      hintText: '库外游戏：输入名字后点下方站点搜索',
                      hintStyle: C.style(12, color: C.tertiary),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
                if (clean.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      _query.clear();
                      setState(() {});
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(AppIcon.close, size: 13, color: C.tertiary),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (clean.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('搜索「$clean」', style: C.style(11, color: C.secondary)),
          const SizedBox(height: 6),
          GroupPanel(
            child: _SiteChips(
              sites: kModSites,
              onOpen: (site) => _openSite(site, clean),
            ),
          ),
        ],

        const SizedBox(height: 18),
        _GroupTitle('我的游戏 · ${games.length}'),
        if (games.isEmpty)
          GroupPanel(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Text('游戏库还没有游戏，先在「游戏库」扫描或添加吧',
                  style: C.style(12, color: C.secondary)),
            ),
          )
        else
          GroupPanel(
            child: Column(
              children: [
                for (var i = 0; i < games.length; i++) ...[
                  _GameRow(
                    game: games[i],
                    expanded: games[i].id == _openId,
                    onTap: () => _select(games[i], _source),
                  ),
                  if (games[i].id == _openId && openGame != null)
                    _ModListPanel(
                      game: openGame,
                      source: _source,
                      onSource: (s) => _select(openGame, s),
                      loading: _loading,
                      result: _result,
                      error: _error,
                      hasNexusKey: _apiKey.trim().isNotEmpty,
                      onOpen: (url) => UpdateService.openUrl(url),
                      onGotoSettings: () => widget.state.setNav('settings'),
                    ),
                ],
              ],
            ),
          ),

        const SizedBox(height: 18),
        _GroupTitle('站点首页'),
        GroupPanel(
          child: Column(
            children: [
              for (var i = 0; i < kModSites.length; i++)
                _SiteRow(
                  site: kModSites[i],
                  last: i == kModSites.length - 1,
                  onTap: () => _openSite(kModSites[i], ''),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'MOD 数据来自第三方站点，请遵循各站规则；N 网需在设置里填 API Key。',
          style: C.style(11, color: C.secondary),
        ),
      ],
    );
  }
}

class _GroupTitle extends StatelessWidget {
  final String text;
  const _GroupTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 2, bottom: 6),
        child: Text(text,
            style: C.style(11,
                weight: FontWeight.w600, color: C.tertiary)),
      );
}

/// 游戏行：点整行展开/收起该游戏的 MOD 列表。
class _GameRow extends StatefulWidget {
  final Game game;
  final bool expanded;
  final VoidCallback onTap;
  const _GameRow(
      {required this.game, required this.expanded, required this.onTap});

  @override
  State<_GameRow> createState() => _GameRowState();
}

class _GameRowState extends State<_GameRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          color: _hover ? C.hoverFill : null,
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: C.accentSoft,
                  borderRadius: BorderRadius.circular(C.r6),
                ),
                child: Text(
                  widget.game.name.isEmpty
                      ? '?'
                      : widget.game.name[0].toUpperCase(),
                  style: C.style(12,
                      weight: FontWeight.w700, color: C.accent),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.game.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: C.style(12.5,
                      color: widget.expanded ? C.accent : C.label),
                ),
              ),
              AnimatedRotation(
                turns: widget.expanded ? 0.25 : 0,
                duration: C.fast,
                child: Icon(AppIcon.more, size: 14, color: C.tertiary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 展开后的 MOD 列表：数据源切换 + 加载/空/错误态 + 条目。
class _ModListPanel extends StatelessWidget {
  final Game game;
  final ModSource source;
  final void Function(ModSource source) onSource;
  final bool loading;
  final ModResult? result;
  final String? error;
  final bool hasNexusKey;
  final void Function(String url) onOpen;
  final VoidCallback onGotoSettings;

  const _ModListPanel({
    required this.game,
    required this.source,
    required this.onSource,
    required this.loading,
    required this.result,
    required this.error,
    required this.hasNexusKey,
    required this.onOpen,
    required this.onGotoSettings,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: C.panelAlt,
        border: Border(
          top: BorderSide(color: C.separator, width: 0.8),
          bottom: BorderSide(color: C.separator, width: 0.8),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 9),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: AppleSegmented<ModSource>(
              value: source,
              height: 28,
              onChanged: onSource,
              segments: const [
                AppleSegment(ModSource.nexus, label: 'N 网'),
                AppleSegment(ModSource.thunder, label: '雷霆站'),
              ],
            ),
          ),
          const SizedBox(height: 9),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 22),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(13, 4, 13, 14),
              child: _Hint(
                icon: AppIcon.warning,
                text: error!,
                action: !hasNexusKey && source == ModSource.nexus
                    ? '去设置填 Key'
                    : '重试',
                onAction: () {
                  if (!hasNexusKey && source == ModSource.nexus) {
                    onGotoSettings();
                  } else {
                    onSource(source);
                  }
                },
              ),
            )
          else if (result == null || result!.items.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(13, 2, 13, 14),
              child: _Hint(
                icon: AppIcon.search,
                text: '没有找到「${game.name}」的 MOD',
                action: '去站点搜索',
                onAction: () => onOpen(source == ModSource.nexus
                    ? _nexusSearch(game.name)
                    : _thunderSearch(game.name)),
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              child: Text(
                '${result!.source} · ${result!.items.length} 个 MOD',
                style: C.style(10.5, color: C.tertiary),
              ),
            ),
            const SizedBox(height: 4),
            for (var i = 0; i < result!.items.length && i < 30; i++)
              _ModRow(item: result!.items[i], onTap: onOpen),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}


class _Hint extends StatelessWidget {
  final IconData icon;
  final String text;
  final String action;
  final VoidCallback onAction;
  const _Hint({
    required this.icon,
    required this.text,
    required this.action,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: C.panel,
          borderRadius: BorderRadius.circular(C.r8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: C.tertiary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(text, style: C.style(11.5, color: C.secondary)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: AppleButton(
                label: action,
                height: 28,
                fontSize: 11.5,
                onTap: onAction,
              ),
            ),
          ],
        ),
      );
}

class _ModRow extends StatefulWidget {
  final ModItem item;
  final void Function(String url) onTap;
  const _ModRow({required this.item, required this.onTap});

  @override
  State<_ModRow> createState() => _ModRowState();
}

class _ModRowState extends State<_ModRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: () => widget.onTap(item.url),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          color: _hover ? C.hoverFill : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: C.style(12,
                          weight: FontWeight.w600, color: C.label),
                    ),
                    if (item.summary.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        item.summary.replaceAll(RegExp(r'\s+'), ' '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: C.style(10.5, color: C.tertiary),
                      ),
                    ],
                    const SizedBox(height: 3),
                    Text(
                      [
                        item.author,
                        item.downloadsLabel,
                        item.ratingLabel,
                      ].where((s) => s.isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: C.style(10, color: C.tertiary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(AppIcon.more, size: 13, color: C.tertiary),
            ],
          ),
        ),
      ),
    );
  }
}

/// 站点首页的三胶囊按钮（库外游戏搜索用）。
class _SiteChips extends StatelessWidget {
  final List<ModSite> sites;
  final void Function(ModSite site) onOpen;
  const _SiteChips({required this.sites, required this.onOpen});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          children: [
            for (final site in sites) ...[
              Expanded(
                child: AppleButton(
                  label: '${site.short} · ${site.name}',
                  height: 28,
                  fontSize: 11,
                  onTap: () => onOpen(site),
                ),
              ),
              if (site != sites.last) const SizedBox(width: 6),
            ],
          ],
        ),
      );
}

/// 站点首页行。
class _SiteRow extends StatefulWidget {
  final ModSite site;
  final bool last;
  final VoidCallback onTap;
  const _SiteRow(
      {required this.site, required this.last, required this.onTap});

  @override
  State<_SiteRow> createState() => _SiteRowState();
}

class _SiteRowState extends State<_SiteRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            color: _hover ? C.hoverFill : null,
            border: widget.last
                ? null
                : Border(bottom: BorderSide(color: C.separator, width: 0.8)),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: C.accentSoft,
                  borderRadius: BorderRadius.circular(C.r8),
                ),
                child: Text(widget.site.short,
                    style: C.style(15,
                        weight: FontWeight.w700, color: C.accent)),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(widget.site.name,
                            style: C.style(13, color: C.label)),
                        const SizedBox(width: 7),
                        Text(widget.site.host,
                            style: C.style(11, color: C.tertiary)),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.site.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: C.style(11, color: C.secondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(AppIcon.more, size: 14, color: C.tertiary),
            ],
          ),
        ),
      ),
    );
  }
}
