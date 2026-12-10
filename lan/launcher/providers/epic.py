"""Epic 扫描 Provider（FR-03）。严格只读，不写任何 Epic 文件。"""

from __future__ import annotations

import glob
import json
import ntpath
import os

from ..models import Game, ScanError, ScanResult
from .base import ScanProvider


class EpicProvider(ScanProvider):
    name = "epic"
    timeout_ms = 5000

    def _program_data(self) -> str:
        return os.environ.get("PROGRAMDATA", r"C:\ProgramData")

    def _manifest_dir(self) -> str:
        """主路径 + HKCU EOS ModSdkMetadataDir 兜底。"""
        primary = os.path.join(
            self._program_data(), "Epic", "EpicGamesLauncher", "Data", "Manifests"
        )
        if os.path.isdir(primary):
            return primary

        try:
            import winreg
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Epic Games\EOS") as key:
                val, _ = winreg.QueryValueEx(key, "ModSdkMetadataDir")
                if val and os.path.isdir(val):
                    return val
        except OSError:
            pass
        return primary

    def detect(self) -> bool:
        launch_installed = os.path.join(
            self._program_data(), "Epic", "UnrealEngineLauncher", "LauncherInstalled.dat"
        )
        return os.path.isfile(launch_installed) or os.path.isdir(self._manifest_dir())

    def _load_installed(self) -> dict[str, str]:
        """LauncherInstalled.dat 提供 AppName -> InstallLocation 映射。"""
        path = os.path.join(
            self._program_data(), "Epic", "UnrealEngineLauncher", "LauncherInstalled.dat"
        )
        mapping: dict[str, str] = {}
        if not os.path.isfile(path):
            return mapping
        try:
            with open(path, "r", encoding="utf-8-sig", errors="replace") as f:
                data = json.load(f)
            for item in data.get("InstallationList", []):
                app_name = item.get("AppName", "")
                loc = item.get("InstallLocation", "")
                if app_name and loc:
                    mapping[app_name] = loc
        except (OSError, json.JSONDecodeError, TypeError, AttributeError):
            pass
        return mapping

    def scan(self) -> ScanResult:
        result = ScanResult(started_at=ScanResult.now_iso())
        if not self.detect():
            result.errors.append(ScanError(
                provider=self.name, stage="detect",
                message="未检测到 Epic 启动器，已跳过",
                detail="", retryable=False, level="info",
            ))
            result.finished_at = ScanResult.now_iso()
            return result

        installed = self._load_installed()
        manifest_dir = self._manifest_dir()
        seen: set[str] = set()

        for item_path in glob.glob(os.path.join(manifest_dir, "*.item")):
            try:
                with open(item_path, "r", encoding="utf-8-sig", errors="replace") as f:
                    item = json.load(f)
            except (OSError, json.JSONDecodeError):
                result.errors.append(ScanError(
                    provider=self.name, stage="parse",
                    message=f"跳过无法解析的清单：{ntpath.basename(item_path)}",
                    detail=item_path, retryable=True, level="warning",
                ))
                continue

            if item.get("bIsIncompleteInstall") is True:
                continue

            app_name = str(item.get("AppName", ""))
            if not app_name or app_name in seen:
                continue
            seen.add(app_name)

            install_location = str(item.get("InstallLocation") or installed.get(app_name, ""))
            result.games.append(self._make_game(
                app_name=app_name,
                install_location=install_location,
                display_name=str(item.get("DisplayName") or ""),
                launch_exe=str(item.get("LaunchExecutable") or ""),
                via="manifests",
            ))

        # FR-03 容错：*.item 缺失或未覆盖时，用主清单 LauncherInstalled.dat 兜底，
        # 否则「只剩主清单」的机器会一款游戏都列不出来。
        for app_name, install_location in installed.items():
            if not app_name or app_name in seen:
                continue
            seen.add(app_name)
            result.games.append(self._make_game(
                app_name=app_name,
                install_location=install_location,
                display_name="",
                launch_exe="",
                via="launcher-installed",
            ))

        if not result.games:
            result.errors.append(ScanError(
                provider=self.name, stage="enum",
                message="Epic 已检测到但未发现游戏",
                detail=manifest_dir, retryable=False, level="info",
            ))

        result.finished_at = ScanResult.now_iso()
        return result

    def _make_game(self, app_name: str, install_location: str,
                   display_name: str, launch_exe: str, via: str) -> Game:
        """显示名优先级：DisplayName → 安装目录最后一级 → AppName（规格 FR-03）。"""
        name = display_name
        if not name and install_location:
            # 不能走 normalize_path —— 它会把路径转小写，显示名要保留原始大小写
            name = ntpath.basename(str(install_location).rstrip("\\/")) or ""
        if not name:
            name = app_name

        return Game(
            id=f"epic:{app_name}",
            name=name,
            source="epic",
            install_dir=install_location,
            launch_method="protocol",
            launch_target=f"com.epicgames.launcher://apps/{app_name}?action=launch&silent=true",
            external_id=app_name,
            extra={
                "launch_executable": launch_exe,
                "detected_via": via,
            },
        )
