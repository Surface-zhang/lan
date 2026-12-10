"""自动扫描的分类规则（供注册表 / 快捷方式来源使用）。

划分原则（用户约定）：Steam / Epic / WeGame 等平台端条目是游戏，自动入库；
本地识别的条目（快捷方式 / 注册表）一律进候选池，由用户在
「添加游戏」里手动挑入库 —— 本地目录里既有游戏也有软件，自动判定
永远不可靠，交给用户最稳。

provider 层只拦系统垃圾（RUNTIME_HINTS：运行库 / 驱动 / 卸载器 /
平台本体），这些连候选池都不该进。手动添加路径不做任何判定。
"""

from __future__ import annotations

# 系统垃圾：运行库、驱动、平台客户端本体、开发工具 —— 彻底排除。
RUNTIME_HINTS = (
    "microsoft", "visual studio", "visual c++", "python", "node.js", "jdk",
    "sdk", "runtime", "redistributable", "directx", "vcredist", ".net",
    "driver", "nvidia", "amd chipset", "toolbar", "copilot",
    "steam", "steam client", "epic games", "epic games launcher", "gog galaxy",
    "uplay", "ubisoft connect", "ea app", "origin", "xbox", "battle.net",
    "riot client", "wegame", "windows kits", "app cert", "application verifier",
    "debuggable package manager", "documentation", "git", "powerShell",
    "cmd", "terminal", "oneDrive", "onedrive", "wetype", "微信输入法",
    "输入法", "development kit", "sample", "samples", "shortcut", "快捷方式",
)


def _hit(hints: tuple[str, ...], *texts: str) -> bool:
    blob = " ".join(t.lower() for t in texts if t)
    return any(h.lower() in blob for h in hints)


def classify(name: str, publisher: str, install_dir: str, source: str = "") -> str:
    """返回 'game' 或 'software'（候选池）。

    平台端（Steam / Epic / WeGame）→ game；本地来源 → software 候选池。
    """
    if source.lower() in ("steam", "epic", "wegame"):
        return "game"
    return "software"
