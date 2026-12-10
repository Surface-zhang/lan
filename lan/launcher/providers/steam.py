"""Steam 扫描 Provider（FR-01 / FR-02）。

FR-01 注册表定位：先 HKCU\\Software\\Valve\\Steam 的 SteamPath，
再 HKLM\\SOFTWARE\\Wow6432Node\\Valve\\Steam 的 InstallPath。
FR-02 枚举 libraryfolders.vdf 各库下的 appmanifest_*.acf。
"""

from __future__ import annotations

import glob
import ntpath
import os
import winreg

from ..models import Game, ScanError, ScanResult
from ..util import normalize_path
from ..vdf import library_paths, parse_acf
from .base import ScanProvider

# 明确排除的非游戏条目（规格 FR-02）
EXCLUDED_APPIDS = {"228980", "250820"}  # Steamworks Common Redistributables / SteamVR


class SteamProvider(ScanProvider):
    name = "steam"
    timeout_ms = 5000

    def detect(self) -> bool:
        return bool(self._locate_root()[0])

    def _locate_root(self) -> tuple[str, str]:
        """返回 (steam_root, 来源描述)。两处都失败返回 ('', '')。"""
        # HKCU 用户级
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam") as key:
                val, _ = winreg.QueryValueEx(key, "SteamPath")
                if val and os.path.isdir(val):
                    return os.path.normpath(val), "HKCU SteamPath"
        except OSError:
            pass

        # HKLM 机器级（Wow6432Node 分支）
        try:
            with winreg.OpenKey(
                winreg.HKEY_LOCAL_MACHINE,
                r"SOFTWARE\Wow6432Node\Valve\Steam",
            ) as key:
                val, _ = winreg.QueryValueEx(key, "InstallPath")
                if val and os.path.isdir(val):
                    return os.path.normpath(val), "HKLM InstallPath"
        except OSError:
            pass

        return "", ""

    def scan(self) -> ScanResult:
        result = ScanResult(started_at=ScanResult.now_iso())
        root, source = self._locate_root()
        if not root:
            result.errors.append(ScanError(
                provider=self.name, stage="locate",
                message="未找到 Steam 安装目录，已跳过 Steam 来源",
                detail="HKCU SteamPath 与 HKLM InstallPath 均不可用",
                retryable=False, level="info",
            ))
            result.finished_at = ScanResult.now_iso()
            return result

        # libraryfolders.vdf 两处探测
        vdf_path = ""
        for rel in (r"steamapps\libraryfolders.vdf", r"config\libraryfolders.vdf"):
            candidate = os.path.join(root, rel)
            if os.path.isfile(candidate):
                vdf_path = candidate
                break

        libraries: list[str] = []
        if vdf_path:
            libraries = library_paths(vdf_path)
        if not libraries:
            libraries = [root]

        seen_appids: set[str] = set()
        for lib in libraries:
            steamapps = os.path.join(lib, "steamapps")
            pattern = os.path.join(steamapps, "appmanifest_*.acf")
            for acf_path in glob.glob(pattern):
                info = parse_acf(acf_path)
                if info is None:
                    result.errors.append(ScanError(
                        provider=self.name, stage="parse",
                        message=f"跳过无法解析的清单文件：{ntpath.basename(acf_path)}",
                        detail=acf_path, retryable=True, level="warning",
                    ))
                    continue

                appid = info["appid"]
                if appid in EXCLUDED_APPIDS or appid in seen_appids:
                    continue
                seen_appids.add(appid)

                install_dir = os.path.join(steamapps, "common", info["installdir"])
                if not os.path.isdir(install_dir):
                    result.errors.append(ScanError(
                        provider=self.name, stage="enum",
                        message=f"{info['name']} 的安装目录不存在，已跳过",
                        detail=install_dir, retryable=True, level="warning",
                    ))
                    continue

                result.games.append(Game(
                    id=f"steam:{appid}",
                    name=info["name"],
                    source="steam",
                    install_dir=install_dir,
                    launch_method="protocol",
                    launch_target=f"steam://rungameid/{appid}",
                    external_id=appid,
                    extra={"detected_via": source},
                ))

        if not result.games:
            result.errors.append(ScanError(
                provider=self.name, stage="enum",
                message=f"Steam 已定位（{source}）但未发现游戏",
                detail=root, retryable=False, level="info",
            ))

        result.finished_at = ScanResult.now_iso()
        return result
