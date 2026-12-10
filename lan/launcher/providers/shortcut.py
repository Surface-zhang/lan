"""FR-04b 快捷方式扫描 Provider。

解析桌面与开始菜单标准位置下的 .lnk。
COM 流程严格按规格顺序：
CoInitializeEx → CoCreateInstance(CLSID_ShellLink)
→ QueryInterface(IPersistFile) → Load(STGM_READ)
→ Resolve(SLR_ANY_MATCH | SLR_UPDATE) → GetPath / GetArguments / GetWorkingDirectory
→ 释放 COM 对象。

产品价值：老游戏的启动参数与工作目录只存在于快捷方式里，必须完整继承到 Game。
"""

from __future__ import annotations

import glob
import ntpath
import os
import pythoncom
from win32com.shell import shell, shellcon

from ..models import Game, ScanError, ScanResult
from ..util import normalize_path
from ..game_detect import RUNTIME_HINTS, _hit
from .base import ScanProvider

# Win32 SDK 标准常量（此 pywin32 构建未导出 SLR_*/STGM_*）
# SLR_ANY_MATCH = 0x1, SLR_UPDATE = 0x4 —— 允许目标移动/重命名后重新定位
SLR_FLAGS = 0x1 | 0x4
STGM_READ = 0

# 彻底的垃圾目标：卸载器 / 安装器 / 更新器，连软件候选池都不进。
# 普通软件不再在 provider 层拦截，由 sidecar 的 game_detect 分类。
JUNK_TARGET_HINTS = (
    "uninstall", "unins", "update", "updater", "setup", "installer",
    "git-bash", "git-cmd",
)


class ShortcutProvider(ScanProvider):
    name = "local-shortcut"
    timeout_ms = 8000

    @staticmethod
    def _shortcut_dirs() -> list[str]:
        dirs: list[str] = []
        user_profile = os.path.expanduser("~")
        program_data = os.environ.get("PROGRAMDATA", r"C:\ProgramData")

        candidates = [
            os.path.join(user_profile, "Desktop"),
            os.path.join(user_profile, "AppData", "Roaming", "Microsoft",
                         "Windows", "Start Menu", "Programs"),
            os.path.join(program_data, "Microsoft", "Windows", "Start Menu", "Programs"),
        ]
        # 公共桌面（中文系统下多为「公用桌面」）
        public_desktop = os.path.join(program_data, "Microsoft", "Windows", "Public", "Desktop")
        candidates.append(public_desktop)

        for d in candidates:
            if os.path.isdir(d) and d not in dirs:
                dirs.append(d)
        return dirs

    def detect(self) -> bool:
        return bool(self._shortcut_dirs())

    def scan(self) -> ScanResult:
        result = ScanResult(started_at=ScanResult.now_iso())
        if not self.detect():
            result.finished_at = ScanResult.now_iso()
            return result

        # COM 必须在同一线程初始化为 STA
        pythoncom.CoInitializeEx(pythoncom.COINIT_APARTMENTTHREADED)
        seen_targets: set[str] = set()
        try:
            for directory in self._shortcut_dirs():
                for pattern in ("*.lnk", "*.LNK"):
                    for lnk_path in glob.glob(os.path.join(directory, "**", pattern), recursive=True):
                        game = self._parse_link(lnk_path, result)
                        if game is None:
                            continue
                        key = normalize_path(game.launch_target)
                        if key in seen_targets:
                            continue
                        seen_targets.add(key)
                        result.games.append(game)
        finally:
            pythoncom.CoUninitialize()

        result.finished_at = ScanResult.now_iso()
        return result

    def _parse_link(self, lnk_path: str, result: ScanResult) -> Game | None:
        """解析单个 .lnk，失败返回 None 并记录。"""
        link = None
        pers = None
        try:
            link = pythoncom.CoCreateInstance(
                shell.CLSID_ShellLink, None,
                pythoncom.CLSCTX_INPROC_SERVER,
                shell.IID_IShellLink,
            )
            pers = link.QueryInterface(pythoncom.IID_IPersistFile)
            pers.Load(lnk_path, STGM_READ)

            # Resolve 处理目标被移动/重命名的情况
            try:
                link.Resolve(0, SLR_FLAGS)
            except Exception:
                # Resolve 失败不致命，GetPath 可能仍能拿到目标
                pass

            target = link.GetPath(MAX_PATH)[0]
            # 失效快捷方式在开始菜单里是常态，静默跳过，不记入日志（NFR-07）
            if not target or not os.path.exists(target):
                return None

            arguments = ""
            work_dir = ""
            icon_location = ""
            show_cmd = 0
            try:
                arguments = link.GetArguments(MAX_PATH)
            except Exception:
                pass
            try:
                work_dir = link.GetWorkingDirectory(MAX_PATH)
            except Exception:
                pass
            try:
                icon_location = link.GetIconLocation(MAX_PATH)[0]
            except Exception:
                pass
            try:
                show_cmd = int(link.GetShowCmd())
            except Exception:
                show_cmd = 0

            name = ntpath.splitext(ntpath.basename(lnk_path))[0]
            if _hit(RUNTIME_HINTS, name) or \
               any(h in target.lower() for h in JUNK_TARGET_HINTS):
                return None

            return Game(
                id=f"local:{normalize_path(target)}",
                name=name,
                source="local",
                install_dir=os.path.dirname(target),
                launch_method="executable",
                launch_target=target,
                launch_args=arguments,
                work_dir=work_dir or os.path.dirname(target),
                icon_path=icon_location,
                extra={
                    "detected_via": "shortcut",
                    "lnk_path": lnk_path,
                    "show_cmd": show_cmd,
                },
            )
        except Exception as exc:
            result.errors.append(ScanError(
                provider=self.name, stage="parse",
                message=f"无法解析快捷方式：{ntpath.basename(lnk_path)}",
                detail=f"{type(exc).__name__}: {exc}", retryable=True,
                level="warning",
            ))
            return None
        finally:
            # 显式释放 COM 对象，避免泄漏
            if pers is not None:
                try:
                    pers = None
                except Exception:
                    pass
            if link is not None:
                try:
                    link = None
                except Exception:
                    pass


MAX_PATH = 260
