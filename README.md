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
    --exclude-module tkinter --exclude-module PIL scanner_cli.py
```

把 `dist\scanner_cli\` 整个目录复制到 Flutter 产物目录下的 `sidecar\`，即得到
`lan.exe + sidecar\scanner_cli.exe` 的可分发结构。开发时也可用环境变量
`LAN_SIDECAR_DIR` 指向 `lan/` 目录，直接跑本机 Python。

## 数据

游戏库与界面偏好存放于 `%APPDATA%\LanGameLauncher\`：

- `games.json`：游戏库条目（原子写入）
- `ui_settings.json`：主题、侧栏收起状态等界面偏好

## 说明

- 只读取各平台的游戏清单与注册表，不修改任何游戏文件。
- 后端依赖 Windows（注册表、COM、Win32 图标提取），不支持其他平台。
