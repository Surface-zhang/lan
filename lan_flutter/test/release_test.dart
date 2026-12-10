// 更新日志 / 版本号 / 发布设置相关回归测试。
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lan_game_launcher/app_meta.dart';
import 'package:lan_game_launcher/pages/settings_page.dart';
import 'package:lan_game_launcher/services/changelog.dart';
import 'package:lan_game_launcher/services/version_utils.dart';
import 'package:lan_game_launcher/state/app_state.dart';
import 'package:lan_game_launcher/widgets/release_dialogs.dart';

const _sample = '''
{
  "latest": "0.1.1",
  "releases": [
    {"version": "0.1.1", "date": "2026-12-11", "summary": "新版",
     "sections": [
       {"type": "new", "items": ["全新功能"]},
       {"type": "fix", "items": ["修掉问题"]},
       {"type": "remove", "items": ["去掉入口"]}
     ]},
    {"version": "0.1.0", "date": "2026-12-10", "summary": "旧版",
     "sections": [{"type": "new", "items": ["历史功能"]}]}
  ]
}
''';

void main() {
  test('版本号比较：补丁 / 小版本 / 带后缀', () {
    expect(compareVersions('0.1.0', '0.1.0'), 0);
    expect(isNewerVersion('0.1.1', '0.1.0'), isTrue);
    expect(isNewerVersion('0.2.0', '0.1.9'), isTrue);
    expect(isNewerVersion('1.0.0', '0.9.9'), isTrue);
    expect(isNewerVersion('0.1.0+1', '0.1.0'), isFalse);
    expect(isNewerVersion('0.1.0-beta.1', '0.1.0'), isFalse);
    expect(compareVersions('0.9', '0.10'), lessThan(0));
  });

  test('changelog 解析：类型、条目与排序', () {
    final log = Changelog.parse(_sample);
    expect(log.latest, '0.1.1');
    expect(log.releases.map((e) => e.version).toList(), ['0.1.1', '0.1.0']);
    final current = log.entryFor('0.1.1')!;
    expect(current.nonEmpty.map((s) => s.label).toList(),
        ['新增', '修复', '移除']);
    expect(current.sections.first.items, ['全新功能']);
    expect(log.entryFor('不存在'), isNull);
  });

  test('仓库 changelog.json 与打包 assets 副本一致，版本号与 pubspec 同步', () {
    final root = File('../changelog.json');
    final bundled = File('assets/changelog.json');
    expect(root.existsSync(), isTrue, reason: '仓库根应有 changelog.json');
    expect(bundled.existsSync(), isTrue, reason: '应用应打包一份离线更新日志');
    expect(root.readAsStringSync(), bundled.readAsStringSync(),
        reason: '发布脚本必须同步两份文件');

    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(r'^version: (\S+)$', multiLine: true)
        .firstMatch(pubspec)!
        .group(1)!;
    expect(kAppVersion, version, reason: 'app_meta 版本号必须与 pubspec 一致');
  });

  test('打包的 changelog.json 能被 rootBundle 读出来', () async {
    final log = await Changelog.load();
    expect(log.releases.isNotEmpty, isTrue);
    expect(log.entryFor(kAppVersion), isNotNull);
  });

  testWidgets('更新内容弹窗：当前版本展开，历史版本默认折叠', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final log = Changelog.parse(_sample);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => showWhatsNew(
              tester.element(find.byType(ElevatedButton)),
              log: log,
              version: '0.1.1',
            ),
            child: const Text('打开'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('更新内容'), findsOneWidget);
    expect(find.text('全新功能'), findsOneWidget);
    expect(find.text('修掉问题'), findsOneWidget);
    expect(find.text('历史版本'), findsOneWidget);
    expect(find.text('v0.1.0'), findsOneWidget);

    // 历史条目被折叠：里面的内容不可见
    expect(find.text('历史功能'), findsNothing);
    await tester.tap(find.text('v0.1.0'));
    await tester.pumpAndSettle();
    expect(find.text('历史功能'), findsOneWidget);

    // 再点一次收回去
    await tester.tap(find.text('v0.1.0'));
    await tester.pumpAndSettle();
    expect(find.text('历史功能'), findsNothing);
  });

  testWidgets('设置页含「检查更新」与「关于我们」', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SettingsPage(state: AppState())),
    ));
    await tester.pump();

    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('关于我们'), findsOneWidget);
    expect(find.text('当前版本 v$kAppVersion，检查 GitHub 上的新版本'),
        findsOneWidget);
  });
}
