// 搜索栏可用性回归测试：点击 → 输入 → 过滤。
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lan_game_launcher/main.dart';
import 'package:lan_game_launcher/models/game.dart';
import 'package:lan_game_launcher/state/app_state.dart';

void main() {
  testWidgets('search field accepts clicks and filters the library',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState()
      ..games = [
        Game(id: 'steam:1', name: 'Warframe', source: 'steam'),
        Game(id: 'steam:2', name: 'Phantom Blade Zero', source: 'steam'),
      ]
      ..everScanned = true;

    await tester.pumpWidget(MaterialApp(home: HomeShell(state: state)));
    await tester.pump();

    expect(find.text('Warframe'), findsOneWidget);

    // 点击搜索框（点 hint 文本所在位置）
    await tester.tap(find.text('搜索游戏…'));
    await tester.pump();

    // 输入后应立即过滤
    await tester.enterText(find.byType(TextField).first, 'Warframe');
    await tester.pump();

    expect(state.query, 'Warframe');
    expect(state.visible.length, 1);
    expect(find.text('Phantom Blade Zero'), findsNothing);
    expect(find.text('1 个结果'), findsOneWidget);
  });
}
