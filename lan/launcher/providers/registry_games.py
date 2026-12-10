"""FR-04a 注册表卸载项扫描。

读三处：HKLM Uninstall / HKLM WOW6432Node Uninstall / HKCU Uninstall。
注意：这是候选池，不是权威清单 —— MSI 的 InstallLocation 是可选属性，
NSIS/Inno Setup 默认不写，绿色版完全没有条目。必须与 04b/04c 合并使用。
"""

from __future__ import annotations

import ntpath
import os
import re
import winreg

from ..models import Game, ScanError, ScanResult
from ..util import normalize_path
from ..game_detect import RUNTIME_HINTS, _hit
from .base import ScanProvider

UNINSTALL_KEYS = [
    (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall"),
    (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"),
    (winreg.HKEY_CURRENT_USER, r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall"),
]


class RegistryGamesProvider(ScanProvider):
    name = "local-registry"
    timeout_ms = 5000

    def detect(self) -> bool:
        return True  # 注册表键总是存在

    def _read_value(self, key, name: str) -> str:
        try:
            v, _ = winreg.QueryValueEx(key, name)
            return str(v).strip('"')
        except OSError:
            return ""

    def _find_launch_exe(self, install_dir: str, icon_path: str) -> str:
        """挑主 exe：DisplayIcon 已是真实可执行程序就直接用，否则走目录指纹打分。

        不能用「目录里第一个非卸载器 exe」这种粗糙逻辑 —— 实测那样 MuMu 会选中
        随附的 7za.exe、Wallpaper Engine 会选中 installer.exe。
        """
        from .directory import DirectoryProvider

        probe = DirectoryProvider()
        if icon_path and icon_path.lower().endswith(".exe") and os.path.isfile(icon_path):
            if not probe._is_excluded(ntpath.basename(icon_path)):
                candidate = icon_path
            else:
                candidate = probe._find_main_exe(install_dir)
        else:
            candidate = probe._find_main_exe(install_dir)

        # 装成「安装包」形态的 exe（Git-2.56.0.2-64-bit.exe）不是可启动本体
        if candidate and self._looks_like_package(candidate):
            return ""
        return candidate

    @staticmethod
    def _looks_like_package(path: str) -> bool:
        base = ntpath.basename(path).lower()
        if any(h in base for h in ("install", "unins", "setup", "repair")):
            return True
        return bool(re.search(r"\d+\.\d+", base))
    def _is_system_entry(self, key) -> bool:
        """识别补丁/更新/系统组件条目。

        Windows 的 Uninstall 键里混着大量非游戏：SystemComponent=1 的是系统组件，
        带 ParentKeyName 的是某个产品的子补丁，ReleaseType 标 Update/Hotfix 的更不是本体。
        """
        try:
            if str(self._read_value(key, "SystemComponent")).strip() == "1":
                return True
            if self._read_value(key, "ParentKeyName"):
                return True
            release = self._read_value(key, "ReleaseType").lower()
            if release in ("update", "hotfix", "security update", "servicepack"):
                return True
        except Exception:
            pass
        return False

    def _resolve_install_dir(self, key) -> str:
        """InstallLocation 缺失时依次回退 DisplayIcon / UninstallString。"""
        loc = self._read_value(key, "InstallLocation")
        if loc and os.path.isdir(loc):
            return loc

        icon = self._read_value(key, "DisplayIcon")
        if icon:
            # DisplayIcon 通常含主 exe 路径，形如 "C:\Game\game.exe,0"
            exe = icon.split(",")[0].strip('"')
            if exe and os.path.isfile(exe):
                return os.path.dirname(exe)
            if os.path.isdir(exe):
                return exe

        for name in ("QuietUninstallString", "UninstallString"):
            s = self._read_value(key, name)
            if not s:
                continue
            # NSIS/Inno Setup 格式："C:\Game\unins000.exe" /S
            parts = s.replace('"', ' ').split()
            if parts and os.path.isfile(parts[0]):
                candidate = os.path.dirname(parts[0])
                if os.path.isdir(candidate):
                    return candidate
        return ""

    def scan(self) -> ScanResult:
        result = ScanResult(started_at=ScanResult.now_iso())
        seen: set[str] = set()

        for hive, path in UNINSTALL_KEYS:
            try:
                key = winreg.OpenKey(hive, path)
            except OSError:
                continue
            i = 0
            while True:
                try:
                    sub_name = winreg.EnumKey(key, i)
                    i += 1
                except OSError:
                    break
                try:
                    sub = winreg.OpenKey(key, sub_name)
                except OSError:
                    continue

                try:
                    name = self._read_value(sub, "DisplayName")
                    if not name:
                        continue
                    # 只过滤系统垃圾（运行库/驱动/平台本体）；普通软件保留，
                    # 由 sidecar 的 game_detect 分类进软件候选池
                    if _hit(RUNTIME_HINTS, name):
                        continue
                    # 过滤补丁 / 更新 / 系统组件：这些不是可启动的游戏本体
                    if self._is_system_entry(sub):
                        continue

                    install_dir = self._resolve_install_dir(sub)
                    if not install_dir:
                        continue

                    key_norm = normalize_path(install_dir)
                    if key_norm in seen:
                        continue

                    icon = self._read_value(sub, "DisplayIcon").split(",")[0].strip('"')
                    if not os.path.isfile(icon):
                        icon = ""
                    launch_target = self._find_launch_exe(install_dir, icon)
                    if not launch_target:
                        # 找不到主程序就不建卡片：否则用户点开只会启动失败
                        continue
                    seen.add(key_norm)

                    result.games.append(Game(
                        id=f"local-reg:{key_norm}",
                        name=name,
                        source="local",
                        install_dir=install_dir,
                        launch_method="executable",
                        launch_target=launch_target,
                        work_dir=install_dir,
                        icon_path=icon,
                        extra={
                            "detected_via": "uninstall-registry",
                            "publisher": self._read_value(sub, "Publisher"),
                        },
                    ))
                finally:
                    winreg.CloseKey(sub)
            winreg.CloseKey(key)

        if not result.games:
            result.errors.append(ScanError(
                provider=self.name, stage="enum",
                message="注册表卸载项中没有可用的游戏条目",
                detail="该来源只覆盖正规安装器写入的条目，绿色版/便携版需靠快捷方式或目录扫描补充",
                retryable=False, level="info",
            ))

        result.finished_at = ScanResult.now_iso()
        return result
