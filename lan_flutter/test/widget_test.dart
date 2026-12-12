// 冒烟测试 + 添加对话框候选区测试。
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lan_game_launcher/main.dart';
import 'package:lan_game_launcher/models/game.dart';
import 'package:lan_game_launcher/pages/main_area.dart';
import 'package:lan_game_launcher/state/app_state.dart';
import 'package:lan_game_launcher/theme.dart';
import 'package:lan_game_launcher/widgets/detail_panel.dart';
import 'package:lan_game_launcher/widgets/game_card.dart';
import 'package:lan_game_launcher/widgets/sidebar.dart';
import 'package:lan_game_launcher/widgets/topbar.dart';
import 'package:lan_game_launcher/widgets/window_controls.dart';

void main() {
  test('卡片可归到别的库分组，真实来源不变', () {
    final g = Game(
      id: 'steam:1',
      name: 'Warframe',
      source: 'steam',
      manualSource: 'wegame',
    );
    expect(g.source, 'steam'); // 启动来源不受影响
    expect(g.librarySource, 'wegame');
    expect(g.sourceLabel, 'WeGame');

    final state = AppState()..games = [g];
    expect(state.countBySource('wegame'), 1);
    expect(state.countBySource('steam'), 0);
    expect(state.countBySource('local'), 0);
  });

  test('手动排序位次决定库顺序', () {
    final a = Game(id: 'a', name: 'A', source: 'steam', sortIndex: 3);
    final b = Game(id: 'b', name: 'B', source: 'steam', sortIndex: 1);
    final c = Game(id: 'c', name: 'C', source: 'steam', sortIndex: 2);
    final state = AppState()..games = [a, b, c];
    expect(state.visible.map((g) => g.id).toList(), ['b', 'c', 'a']);
  });

  testWidgets('卡片拖拽到另一张卡上触发重排', (tester) async {
    final a = Game(id: 'a', name: 'Alpha', source: 'steam');
    final b = Game(id: 'b', name: 'Beta', source: 'steam');
    final calls = <String>[];
    void onReorder(String dragId, String targetId, bool before) =>
        calls.add('$dragId>$targetId:$before');

    await tester.binding.setSurfaceSize(const Size(640, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Row(
          children: [
            SizedBox(
              width: 300,
              height: 300,
              child: GameCard(
                game: a,
                selected: false,
                onTap: () {},
                onStarTap: () {},
                cellSize: const Size(300, 300),
                onReorder: onReorder,
              ),
            ),
            SizedBox(
              width: 300,
              height: 300,
              child: GameCard(
                game: b,
                selected: false,
                onTap: () {},
                onStarTap: () {},
                cellSize: const Size(300, 300),
                onReorder: onReorder,
              ),
            ),
          ],
        ),
      ),
    ));
    await tester.pump();

    await tester.drag(find.byType(GameCard).first, const Offset(300, 2));
    await tester.pumpAndSettle();

    expect(calls, isNotEmpty, reason: '拖到第二张卡上应触发重排');
    expect(calls.first, 'a>b:true');
  });

  testWidgets('侧栏分库默认展开，点箭头可收起', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState()
      ..games = [Game(id: 'steam:1', name: 'Warframe', source: 'steam')]
      ..everScanned = true;
    expect(state.libraryExpanded, isTrue);

    await tester.pumpWidget(MaterialApp(home: HomeShell(state: state)));
    await tester.pump(const Duration(milliseconds: 260));

    // 默认展开：侧栏里的 Steam 分库子项可见
    final steamRow = find.descendant(
      of: find.byType(Sidebar),
      matching: find.text('Steam'),
    );
    expect(steamRow, findsOneWidget);
    expect(find.byTooltip('收起分库'), findsOneWidget);

    await tester.tap(find.byTooltip('收起分库'));
    await tester.pumpAndSettle();

    expect(state.libraryExpanded, isFalse);
    expect(steamRow, findsNothing); // 子项收起
    expect(find.byTooltip('展开分库'), findsOneWidget);

    // 再点一次恢复展开
    await tester.tap(find.byTooltip('展开分库'));
    await tester.pumpAndSettle();
    expect(state.libraryExpanded, isTrue);
    expect(steamRow, findsOneWidget);
  });

  testWidgets('收起侧栏：图标栏收窄到 72，图标放大到 24', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState()
      ..games = [Game(id: 'steam:1', name: 'Warframe', source: 'steam')]
      ..everScanned = true;

    // 与生产结构一致：外层监听 state 重建 HomeShell，宽度才会跟着折叠态变
    await tester.pumpWidget(AnimatedBuilder(
      animation: state,
      builder: (_, _) => MaterialApp(home: HomeShell(state: state)),
    ));
    await tester.pump(const Duration(milliseconds: 260));
    expect(tester.getSize(find.byType(Sidebar)).width,
        closeTo(kSidebarWidth, 0.6));

    await tester.tap(find.byTooltip('收起侧栏'));
    await tester.pumpAndSettle();

    expect(state.sidebarCollapsed, isTrue);
    // 收窄到图标栏宽度（72），不再留 96 那种大片空白
    expect(tester.getSize(find.byType(Sidebar)).width,
        closeTo(kSidebarCollapsedWidth, 0.6));    // 收起态只靠图形辨认，导航图标放大到 24
    final icons = tester.widgetList<Icon>(find.descendant(
      of: find.byType(Sidebar),
      matching: find.byType(Icon),
    ));
    final navIcons = icons.where((i) => i.size == 24).length;
    expect(navIcons, greaterThanOrEqualTo(4),
        reason: '游戏库/收藏/最近/设置四个导航图标都应是 24');

    // 文字标签隐藏，悬停提示顶上
    expect(
      find.descendant(of: find.byType(Sidebar), matching: find.text('收藏')),
      findsNothing,
    );
    expect(find.byTooltip('展开侧栏'), findsOneWidget);
  });

  test('收起分库时清掉看不见的来源筛选', () async {    final state = AppState()
      ..games = [Game(id: 'steam:1', name: 'Warframe', source: 'steam')]
      ..setSourceFilter('steam');
    expect(state.visible.length, 1);

    await state.toggleLibraryExpanded();
    expect(state.libraryExpanded, isFalse);
    expect(state.sourceFilter, 'all');
  });

  testWidgets('滚离顶部才出现顶部柔化边缘，滚回后消失', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState()
      ..games = List.generate(
          40, (i) => Game(id: 'g$i', name: 'Game $i', source: 'steam'))
      ..everScanned = true;

    await tester.pumpWidget(MaterialApp(home: HomeShell(state: state)));
    await tester.pump(const Duration(milliseconds: 300));

    double fadeOpacity() => tester
        .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('scroll-edge-fade')))
        .opacity;

    final position = tester
        .state<ScrollableState>(find.descendant(
          of: find.byType(GridView),
          matching: find.byType(Scrollable),
        ))
        .position;

    // 停在顶部：不该有渐隐带，否则卡片顶边会被无端压暗
    expect(fadeOpacity(), 0);

    position.jumpTo(120);
    await tester.pump(const Duration(milliseconds: 20));
    expect(fadeOpacity(), 1);

    position.jumpTo(0);
    await tester.pump(const Duration(milliseconds: 20));
    expect(fadeOpacity(), 0);
  });

  test('外观主题循环：白天 → 白天玻璃 → 夜间 → 夜间玻璃，令牌同步', () async {
    C.theme = AppTheme.light;
    final state = AppState();
    addTearDown(() => C.theme = AppTheme.light);

    expect(state.themeLabel, '白天');
    await state.cycleTheme();
    expect(state.theme, AppTheme.glass);
    expect(state.themeLabel, '白天玻璃');
    // 玻璃属于白天基底，但材质开关独立
    expect(C.light, isTrue);
    expect(C.glass, isTrue);
    // 玻璃主题有自己的强调色（莓粉），不再用系统蓝
    expect(C.accent, isNot(const Color(0xFF007AFF)));

    await state.cycleTheme();
    expect(state.theme, AppTheme.dark);
    expect(state.themeLabel, '夜间');
    expect(C.light, isFalse);
    expect(C.glass, isFalse);

    await state.cycleTheme();
    expect(state.theme, AppTheme.darkGlass);
    expect(state.themeLabel, '夜间玻璃');
    // 夜间玻璃：夜间基底 + 玻璃材质
    expect(C.light, isFalse);
    expect(C.dark, isTrue);
    expect(C.glass, isTrue);

    await state.cycleTheme();
    expect(state.theme, AppTheme.light);
    expect(C.glass, isFalse);
  });

  testWidgets('app builds', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const LanApp());
    await tester.pump();
  });

  testWidgets('顶栏右侧窗口按钮贴住窗口右边缘', (tester) async {
    tester.view.physicalSize = const Size(2528, 1440);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    // 三种主题都要贴右：搜索框若重新变回 flex 子项，它用不完的配额会留在
    // 行尾，把这组按钮顶到左边去。
    for (final theme in AppTheme.values) {
      final state = AppState();
      state.restoreTheme(theme);
      await tester.pumpWidget(MaterialApp(home: HomeShell(state: state)));
      await tester.pump(const Duration(milliseconds: 200));

      final width = tester.getRect(find.byType(HomeShell)).width;
      final controls = tester.getRect(find.byType(WindowControls));
      expect(controls.right, closeTo(width - 2, 0.5),
          reason: '${theme.name}: 右侧按钮距窗口右边应只有 2 逻辑像素');
    }
  });

  testWidgets('topbar nav switches to settings page', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const LanApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    // 设置页内容出现；搜索框/排序随 settingsMode 隐藏
    expect(find.text('添加游戏'), findsWidgets);
    // 外观拆成白天 / 夜间两大类
    expect(find.text('白天模式'), findsOneWidget);
    expect(find.text('夜间模式'), findsOneWidget);
    // 扫描来源与数据路径两节已移除
    expect(find.text('扫描来源'), findsNothing);
    expect(find.text('数据'), findsNothing);
    expect(find.text('搜索游戏…'), findsNothing);
    expect(find.text('卡片 · 库顺序'), findsNothing);
  });

  testWidgets('add dialog shows software candidates', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState()
      ..softwares = [
        Game(
            id: 'local-reg:qq',
            name: 'QQ',
            source: 'local',
            launchTarget: r'D:\QQ\QQ.exe'),
        Game(
            id: 'local-reg:tb',
            name: '图吧工具箱',
            source: 'local',
            launchTarget: r'D:\图吧工具箱\图吧工具箱2026.exe'),
      ];

    BuildContext? ctx;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (c) {
        ctx = c;
        return const Scaffold(body: SizedBox());
      }),
    ));
    await tester.pump();
    // ignore: unawaited_futures
    showEditDialog(ctx!, state, null);
    await tester.pumpAndSettle();

    expect(find.text('可添加的应用（点击直接加入）'), findsOneWidget);
    expect(find.text('QQ'), findsOneWidget);
    expect(find.text('图吧工具箱'), findsOneWidget);

    // 点候选项：把软件填进表单（保存走 sidecar，这里只验证填表不抛异常）
    await tester.tap(find.text('QQ'));
    await tester.pumpAndSettle();
    // 名称字段与候选面板各出现一次
    expect(find.text('QQ'), findsNWidgets(2));
  });

  testWidgets('打开检查器后排序与视图控件仍与标题并列', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;

    final games = List.generate(
      6,
      (i) => Game(id: 'steam:$i', name: 'Game $i', source: 'steam'),
    );
    final state = AppState()
      ..games = games
      ..everScanned = true
      ..selected = games.first; // 选中 → 检查器占一列，内容区变窄

    await tester.pumpWidget(MaterialApp(home: HomeShell(state: state)));
    await tester.pump(const Duration(milliseconds: 260));

    final titleRect = tester.getRect(find.descendant(
      of: find.byType(MainArea),
      matching: find.text('游戏库'),
    ));
    final sortRect = tester.getRect(find.byType(SortPopupButton));

    // 同一水平带：控件中心与标题中心的高度差不超过 8px
    expect((sortRect.center.dy - titleRect.center.dy).abs(), lessThan(8));
    // 控件在标题右侧，而不是掉到下一行
    expect(sortRect.left, greaterThan(titleRect.right));
    expect(tester.takeException(), isNull);

    addTearDown(tester.view.reset);
  });

  testWidgets('no layout overflow at narrow / medium / wide widths',
      (tester) async {
    final games = List.generate(
      8,
      (i) => Game(
        id: 'steam:$i',
        name: 'Game $i',
        source: 'steam',
        installSize: 1073741824 * (i + 1),
        lastLaunchedAt: i == 0 ? '2026-12-01T10:00:00' : '',
      ),
    );

    for (final size in const [
      Size(640, 720),
      Size(900, 720),
      Size(1280, 800),
      Size(1680, 1000),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      final state = AppState()
        ..games = games
        ..softwares = games.take(2).toList()
        ..everScanned = true
        ..selected = games.first;

      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Segoe UI'),
        home: HomeShell(state: state),
      ));
      await tester.pump(const Duration(milliseconds: 260));

      expect(tester.takeException(), isNull, reason: 'overflow at $size');
      expect(find.text('游戏库'), findsWidgets);

      // 列表视图同样不能溢出
      state.setViewMode('list');
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull, reason: 'list overflow at $size');

      // 设置页（外观三段选择在窄窗下最容易被挤爆）
      state.setNav('settings');
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull,
          reason: 'settings overflow at $size');
    }
    addTearDown(tester.view.reset);
  });

  testWidgets('窗口变矮时卡片自动缩小，第二行不再被裁一半', (tester) async {
    final games = List.generate(
      14,
      (i) => Game(id: 'steam:$i', name: 'Game $i', source: 'steam'),
    );

    // 这几个高度以前都会在底边露出半张卡
    for (final size in const [
      Size(1280, 720),
      Size(1280, 640),
      Size(1280, 560),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      final state = AppState()
        ..games = games
        ..everScanned = true;

      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Segoe UI'),
        home: HomeShell(state: state),
      ));
      await tester.pump(const Duration(milliseconds: 260));

      final grid = tester.getRect(find.byType(GridView).first);
      final cards = find.byType(GameCard);
      final rects = <Rect>[
        for (var i = 0; i < cards.evaluate().length; i++)
          tester.getRect(cards.at(i)),
      ];
      expect(rects.length, greaterThanOrEqualTo(4), reason: '至少两行卡 $size');

      final firstTop = rects.map((r) => r.top).reduce(math.min);
      final tops = rects.map((r) => r.top).toList()..sort();
      final secondTop = tops.firstWhere((t) => t > firstTop + 1,
          orElse: () => double.infinity);
      expect(secondTop.isFinite, isTrue, reason: '$size 应能看到第二行');
      // 只取第二行这一排（不含更靠下的第三、第四行）
      final secondRow =
          rects.where((r) => (r.top - secondTop).abs() < 1).toList();

      // 第二行整行落在可视区内：底边不越过网格底沿
      final secondBottom = secondRow.map((r) => r.bottom).reduce(math.max);
      expect(secondBottom, lessThanOrEqualTo(grid.bottom + 0.5),
          reason: '$size 第二行被裁切');

      // 压扁有下限，不能薄成一条
      expect(secondRow.first.height, greaterThan(120),
          reason: '$size 卡片压得过扁');
    }
    addTearDown(tester.view.reset);
  });

  testWidgets('检查器头图贴顶满宽，关闭键浮在图上', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final g = Game(id: 'steam:hero', name: 'Hero', source: 'steam');
    final state = AppState()
      ..games = [g]
      ..everScanned = true
      ..select(g);

    await tester.pumpWidget(MaterialApp(home: HomeShell(state: state)));
    await tester.pump(const Duration(milliseconds: 400));

    final panel = tester.getRect(find.byType(DetailPanel));
    final hero = tester.getRect(find
        .descendant(
            of: find.byType(DetailPanel), matching: find.byType(AspectRatio))
        .first);

    // 头图不再留出标题条那 36px，且左右占满面板宽度
    expect(hero.top, closeTo(panel.top, 1.0), reason: '头图应贴住面板顶端');
    expect(hero.width, closeTo(panel.width, 1.0), reason: '头图应满宽');

    // 关闭键仍在右上角，且落在头图范围内（视觉上压在图上）
    final closeIcon = find.descendant(
        of: find.byType(DetailPanel), matching: find.byIcon(AppIcon.close));
    expect(closeIcon, findsOneWidget);
    final chip = tester.getRect(closeIcon);
    expect(chip.top, lessThan(hero.bottom), reason: '关闭键应压在头图上');
    expect(chip.right, greaterThan(panel.right - 24), reason: '关闭键仍在右上角');
  });

  testWidgets('检查器信息区：无分组角标、更多改名、位置行可点、MOD 位置随开关出现',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final g = Game(
      id: 'steam:mod',
      name: 'Mod Game',
      source: 'steam',
      installDir: r'E:\SteamLibrary\Mod Game',
      modDir: r'E:\SteamLibrary\Mod Game\mods',
    );
    final state = AppState()
      ..games = [g]
      ..everScanned = true
      ..select(g);

    await tester.pumpWidget(MaterialApp(home: HomeShell(state: state)));
    await tester.pump(const Duration(milliseconds: 400));

    // 分组角标（信息 / 更多）已去掉，展开行改名为「更多」
    expect(find.text('信息'), findsNothing);
    expect(find.text('更多信息'), findsNothing);
    expect(find.text('更多'), findsOneWidget);

    // ID 与「打开安装目录」不再出现（功能并入上方「位置」行）
    expect(find.text('ID'), findsNothing);
    expect(find.text('打开安装目录'), findsNothing);

    // 「位置」行整行可点，点击即跳转安装目录
    final rows = tester
        .widgetList<InfoRow>(find.byType(InfoRow))
        .where((r) => r.label == '位置')
        .toList();
    expect(rows, hasLength(1));
    expect(rows.first.onTap, isNotNull, reason: '位置行应可点跳转');

    // 收起状态看不到 MOD 位置
    expect(find.text('MOD 位置'), findsNothing);
    expect(find.text('目录'), findsNothing);

    // 展开「更多」：MOD 开关打开（modDir 非空）时下方显示 MOD 位置
    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    expect(find.text('MOD 位置'), findsOneWidget);
    expect(find.text(r'E:\SteamLibrary\Mod Game\mods'), findsWidgets);
    expect(find.text('更换 MOD 位置'), findsOneWidget);
  });

  testWidgets('更新历史：设置页有入口，进入后列出全部版本', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState()..everScanned = true;
    await tester.pumpWidget(MaterialApp(home: HomeShell(state: state)));
    await tester.pump(const Duration(milliseconds: 400));

    // 侧栏进入设置
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(state.nav, 'settings');

    // 设置页有「更新历史」入口（点该行右侧的「查看」按钮）
    expect(find.text('更新历史'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('changelog-entry')));
    await tester.pumpAndSettle();

    expect(state.nav, 'changelog');
    // 页面标题 + 版本号 + 「当前版本」标记
    expect(find.text('更新历史'), findsOneWidget);
    expect(find.text('v0.1.1'), findsWidgets);
    expect(find.text('当前版本'), findsOneWidget);

    // 历史版本也在同一页列出（0.1.0 可见；0.0.1 需要滚动才构建）
    expect(find.text('v0.1.0'), findsWidgets);
    await tester.scrollUntilVisible(find.text('v0.0.1'), 120,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('v0.0.1'), findsWidgets);

    // 返回按钮回到设置页（先滚回顶部，按钮在标题栏）
    await tester.scrollUntilVisible(find.text('更新历史'), -120,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byIcon(AppIcon.back));
    await tester.pumpAndSettle();
    expect(state.nav, 'settings');
  });

  testWidgets('设置页外观分为白天 / 夜间两大类，各带标准与玻璃', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState()..everScanned = true;
    await tester.pumpWidget(MaterialApp(home: HomeShell(state: state)));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    // 两个基调分组都在
    expect(find.text('白天模式'), findsOneWidget);
    expect(find.text('夜间模式'), findsOneWidget);
    // 每个基调下有标准与玻璃两档
    expect(find.text('标准'), findsNWidgets(2));
    expect(find.text('玻璃'), findsNWidgets(2));

    // 切到夜间玻璃：C.dark 与 C.glass 同时为真
    await state.setTheme(AppTheme.darkGlass);
    await tester.pumpAndSettle();
    expect(C.dark, isTrue);
    expect(C.glass, isTrue);
    expect(state.themeLabel, '夜间玻璃');

    // 玻璃属于哪个基调：白天玻璃仍是浅色基底
    await state.setTheme(AppTheme.glass);
    await tester.pumpAndSettle();
    expect(C.light, isTrue);
    expect(C.glass, isTrue);
    expect(state.themeLabel, '白天玻璃');
  });

  testWidgets('设置页搜索框按关键词过滤设置项', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState()..everScanned = true;
    await tester.pumpWidget(MaterialApp(home: HomeShell(state: state)));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    // 搜索框存在
    expect(find.text('搜索设置项…'), findsOneWidget);

    // 搜「扫描」：只留下重新扫描
    await tester.enterText(find.byType(TextField).first, '扫描');
    await tester.pumpAndSettle();
    expect(find.text('重新扫描'), findsOneWidget);
    expect(find.text('添加游戏'), findsNothing);
    expect(find.text('白天模式'), findsNothing);

    // 搜「外观」：命中两个基调行
    await tester.enterText(find.byType(TextField).first, '外观');
    await tester.pumpAndSettle();
    expect(find.text('白天模式'), findsOneWidget);
    expect(find.text('夜间模式'), findsOneWidget);
    expect(find.text('重新扫描'), findsNothing);

    // 搜不到时给出空态
    await tester.enterText(find.byType(TextField).first, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的设置项'), findsOneWidget);
  });
}
