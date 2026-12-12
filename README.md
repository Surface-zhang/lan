# lan

Windows 本地游戏聚合启动器。扫描本机已安装的各平台游戏（Steam / Epic / WeGame / 本地可执行文件），
统一成一个库来浏览与启动，界面按 Apple / macOS 风格实现。

## 仓库结构

| 目录 | 内容 |
|---|---|
| `lan/` | Python 后端：扫描器、游戏库存储、启动逻辑；`scanner_cli.py` 是给界面调用的命令行入口，`main.py` 是早期的 Tkinter 独立界面 |
| `lan_flutter/` | Flutter 桌面前端（Windows），负责全部界面与交互 |

两端通过 NDJSON 方式的子进程调用连接：界面启动时调用 `scanner_cli.exe`（或 `python scanner_cli.py`）
完成扫描、启动、收藏、排序等操作，结果以 JSON 返回。

## 外观

按**基调**分两大类，每类下再选**材质**，共四套：

| 基调 | 标准 | 玻璃 |
|---|---|---|
| 白天 | 浅灰底 + 系统蓝强调 | 粉紫暖调极光背景 + 莓粉强调，半透明毛玻璃 |
| 夜间 | 深灰底 + 亮蓝强调 | 深蓝紫冷调极光背景 + 莓粉强调，半透明毛玻璃 |

在「设置 → 外观」里按基调分行选择，材质按钮只在所属基调内高亮——
当前是夜间主题时，白天那一行整体呈未激活态，不会误读成「白天也选了标准」。
侧栏底部的主题按钮按 `白天 → 白天玻璃 → 夜间 → 夜间玻璃` 循环切换。

## 平台支持

| 平台 | 架构 | 状态 | 安装包 | 便携包 |
|---|---|---|---|---|
| Windows 10 / 11 | x64 | ✅ 0.1.0 已发布 | `lan-0.1.0-windows-x64-setup.exe` | `lan-0.1.0-windows-x64-portable.zip` |
| macOS | Apple Silicon / Intel | 🚧 规划中 | — | — |
| Linux | x64 | ❌ 暂不支持 | — | — |

产物命名统一为 **`lan-<版本>-<平台>-<架构>-<形式>.<扩展名>`**，本地输出按平台分目录
（当前为 `dist/windows-x64/`），将来 macOS 直接落到 `dist/macos-arm64/`，两份互不覆盖。

## 下载与安装

在 [Releases](https://github.com/Surface-zhang/lan/releases) 下载对应平台的文件：

- **安装版（推荐）**：`lan-0.1.0-windows-x64-setup.exe`
  双击安装，默认装到 `%LOCALAPPDATA%\Programs\lan`，**不需要管理员权限、不触发 UAC**；
  自动创建开始菜单快捷方式，可选桌面快捷方式，可在「设置 → 应用」中正常卸载。
  卸载时默认**保留**游戏库数据（`%APPDATA%\LanGameLauncher`），会单独询问是否删除。
- **便携版**：`lan-0.1.0-windows-x64-portable.zip`
  解压后双击 `lan.exe` 即可，不写注册表，可放 U 盘。数据仍存于 `%APPDATA%\LanGameLauncher`，
  与安装版共用同一份游戏库。

## 构建

前端：

```bat
cd lan_flutter
flutter pub get
flutter build windows --release
```

后端（打成随包分发的 sidecar）：

```bat
cd lan
pip install pyinstaller pywin32
python -m PyInstaller --noconfirm --clean --onedir --console ^
    --name scanner_cli --hidden-import win32com.shell ^
    --hidden-import win32com.shell.shell ^
    --exclude-module tkinter --exclude-module PIL ^
    --distpath build\sidecar_dist --workpath build\sidecar_work ^
    --specpath build\sidecar_work scanner_cli.py
```

把 `dist\scanner_cli\` 整个目录复制到 Flutter 产物目录下的 `sidecar\`，即得到
`lan.exe + sidecar\scanner_cli.exe` 的可分发结构。开发时也可用环境变量
`LAN_SIDECAR_DIR` 指向 `lan/` 目录，直接跑本机 Python。

> 注意：删除 `build/windows` 会连带删掉手工复制进去的 `sidecar\`，重新构建后需要再复制一次。

### 应用图标

图标源文件是 `lan_flutter/assets/logo.png`（正方形 PNG），一处改动会同时更新两处：

```bat
python scripts/make_icon.py
```

- `lan_flutter/assets/logo.png` —— 随应用打包，界面上侧栏品牌位用它（资源缺失时自动回退到手绘样式）；
- `lan_flutter/windows/runner/resources/app_icon.ico` —— Windows 窗口与任务栏图标，
  脚本会生成 16 / 24 / 32 / 48 / 64 / 128 / 256 多尺寸。

## 打包发布

版本号唯一来源是 `lan_flutter/pubspec.yaml` 的 `version:`（`0.1.0`），Flutter 会把它写进
`lan.exe` 的文件属性（FileVersion / ProductVersion）。

```bat
:: 1. 构建前端 + 后端，并把 sidecar 放进产物目录
cd lan_flutter && flutter build windows --release
xcopy /E /I /Y ..\lan\build\sidecar_dist\scanner_cli build\windows\x64\runner\Release\sidecar

:: 2. 便携版：整目录压缩（外层文件夹名即解压后的目录名）
::    dist\windows-x64\lan-0.1.0-windows-x64-portable.zip

:: 3. 安装版（需要 NSIS 3.x）
makensis /INPUTCHARSET UTF8 /DAPP_VERSION=0.1.0 windows\installer\lan.nsi
::    产物 dist\windows-x64\lan-0.1.0-windows-x64-setup.exe
```

安装脚本位于 `lan_flutter/windows/installer/lan.nsi`，要点：

- `RequestExecutionLevel user`：按用户安装到 `%LOCALAPPDATA%\Programs\lan`，不弹 UAC；
- 卸载信息写入 `HKCU\...\Uninstall\lan`，显示名带平台标注（`lan 游戏启动器 0.1.0 (Windows x64)`）；
- 卸载时单独询问是否删除 `%APPDATA%\LanGameLauncher`，默认保留游戏库。

### 一键发版（含更新日志）

`scripts/release.py` 把「写更新日志 → 升版本号 → 构建 → 出两个包 → 建 Release」串成一条命令：

```bat
python scripts/release.py --version 0.1.1 ^
  --new "设置里新增关于与检查更新" --improve "更新弹窗支持折叠历史版本" ^
  --fix "位置行点击无反应" --remove "旧入口"
```

- 更新日志的唯一来源是仓库根的 `changelog.json`，脚本会同步一份到
  `lan_flutter/assets/changelog.json` 随应用打包（离线也能看）；
  `pubspec.yaml` 与 `lib/app_meta.dart` 的版本号同步升级。
- 加 `--dry-run` 只看将写入的内容；加 `--publish` 才会 `git commit/push` 并
  `gh release create` 上传两个资产。日常构建不加 `--publish` 不会推任何东西。
- 应用内「设置 → 更新历史」是**更新历史的唯一页面**：完整列出各版本的
  **新增 / 优化 / 修复 / 移除**，当前版本带标记；版本第一次启动时自动弹一次。
  「设置 → 关于我们 → 更新历史」按钮也通向同一页。
- 「设置 → 检查更新」读取 GitHub Releases，可下载安装包并直接启动安装。
  仓库已转为 **public**，匿名请求即可拿到 release；若将来改回私有，
  需要在本机放一个只读 token（环境变量 `LAN_GITHUB_TOKEN`，或
  `%APPDATA%\LanGameLauncher\github_token.txt`），设置页会给出对应提示，
  「发布页」按钮始终可用。
- GitHub Release 页面只放**下载信息**，不重复更新历史——历史看应用内那一页。
- 设置页顶部的**搜索框**按关键词过滤设置项（标题 / 说明 / 关键词都能命中），
  设置项继续增多时仍能快速定位。

## 数据

游戏库与界面偏好存放于 `%APPDATA%\LanGameLauncher\`：

- `games.json`：游戏库条目（原子写入）
- `ui_settings.json`：主题、侧栏收起状态等界面偏好

## 说明

- 只读取各平台的游戏清单与注册表，不修改任何游戏文件。
- Python 后端依赖 Windows（注册表、COM、Win32 图标提取），因此当前只有 Windows 版。
  移植 macOS 需要替换 `lan/launcher/providers/` 下的扫描实现（`NSWorkspace` / `mdfind` / `.app` 包解析），
  Flutter 前端与 `scanner_cli` 的 NDJSON 协议可原样复用；打包目录约定为 `dist/macos-arm64/`。
