// 设置页（macOS 设置窗格风格）：inset grouped 分组 + 行内开关 + 右侧计数。

import 'package:material_ui/material_ui.dart';

import '../app_meta.dart';
import '../services/ui_settings.dart';
import '../services/update_service.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/detail_panel.dart';
import '../widgets/release_dialogs.dart';

class SettingsPage extends StatefulWidget {
  final AppState state;
  const SettingsPage({super.key, required this.state});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final TextEditingController _nexusKey = TextEditingController();

  @override
  void initState() {
    super.initState();
    loadNexusApiKey().then((v) {
      if (mounted) setState(() => _nexusKey.text = v);
    });
  }

  @override
  void dispose() {
    _nexusKey.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        Text('设置', style: C.largeTitle),
        const SizedBox(height: 2),
        Text('游戏库与外观', style: C.footnote),
        const SizedBox(height: 18),

        _GroupTitle('游戏库'),
        GroupPanel(
          child: Column(
            children: [
              _Row(
                icon: AppIcon.plus,
                title: '添加游戏',
                subtitle: '从文件管理器选取应用，或点选自动识别的本机程序',
                trailing: AppleButton(
                  label: '添加',
                  kind: AppleButtonKind.primary,
                  height: 32,
                  fontSize: 13,
                  onTap: () => showAddGame(context, state),
                ),
              ),
              _Row(
                icon: AppIcon.refresh,
                title: '重新扫描',
                subtitle: state.scanning
                    ? '正在扫描 Steam / Epic / 本地快捷方式…'
                    : '自动识别已安装的游戏与软件',
                trailing: AppleButton(
                  label: state.scanning ? '扫描中…' : '扫描',
                  height: 32,
                  fontSize: 13,
                  onTap: state.scanning ? null : state.scan,
                ),
                last: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        _GroupTitle('外观'),
        GroupPanel(
          child: Column(
            children: [
              _Row(
                icon: switch (state.theme) {
                  AppTheme.light => AppIcon.sun,
                  AppTheme.dark => AppIcon.moon,
                  AppTheme.glass => AppIcon.glass,
                },
                title: '外观风格',
                subtitle: switch (state.theme) {
                  AppTheme.light => '浅色（Apple Light）',
                  AppTheme.dark => '深色（Apple Dark）',
                  AppTheme.glass => '玻璃（半透明毛玻璃 + 彩色底）',
                },
                trailing: AppleSegmented<AppTheme>(
                  value: state.theme,
                  height: 30,
                  onChanged: state.setTheme,
                  segments: const [
                    AppleSegment(AppTheme.light, label: '浅色'),
                    AppleSegment(AppTheme.dark, label: '深色'),
                    AppleSegment(AppTheme.glass, label: '玻璃'),
                  ],
                ),
                last: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        _GroupTitle('MOD 数据'),
        GroupPanel(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(AppIcon.extension,
                            size: 16, color: C.secondary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'N 网 API Key',
                            style: C.style(13, color: C.label),
                          ),
                        ),
                        GestureDetector(
                          onTap: () => UpdateService.openUrl(
                              'https://www.nexusmods.com/users/myaccount?tab=api+access'),
                          child: Text(
                            '免费申请',
                            style: C.style(11, color: C.accent),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '填入后，MOD 站分页可直接读取 N 网的 MOD 列表；'
                      '密钥只保存在本机。',
                      style: C.style(11, color: C.secondary),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 32,
                      child: TextField(
                        controller: _nexusKey,
                        obscureText: true,
                        onChanged: (v) => saveNexusApiKey(v.trim()),
                        style: C.style(12, color: C.label),
                        decoration: InputDecoration(
                          hintText: '粘贴 API Key',
                          hintStyle: C.style(12, color: C.tertiary),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(C.r6),
                            borderSide: BorderSide(color: C.controlBorder),
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        _GroupTitle('关于'),
        GroupPanel(
          child: Column(
            children: [
              _Row(
                icon: AppIcon.refresh,
                title: '检查更新',
                subtitle: '当前版本 v$kAppVersion，检查 GitHub 上的新版本',
                trailing: AppleButton(
                  label: '检查',
                  height: 32,
                  fontSize: 13,
                  onTap: () => showUpdateCheck(context),
                ),
              ),
              _Row(
                icon: AppIcon.library,
                title: '关于我们',
                subtitle: '版本信息、项目主页与历次更新内容',
                trailing: AppleButton(
                  label: '查看',
                  height: 32,
                  fontSize: 13,
                  onTap: () => showAbout(context),
                ),
                last: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GroupTitle extends StatelessWidget {
  final String text;
  const _GroupTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 6),
      child: Text(
        text,
        style: C.style(11, weight: FontWeight.w600, color: C.tertiary),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final bool last;

  const _Row({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.last = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(bottom: BorderSide(color: C.separator, width: 0.8)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: C.secondary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: C.style(13, color: C.label)),
                const SizedBox(height: 1),
                Text(subtitle, style: C.style(11, color: C.secondary)),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    );
  }
}
