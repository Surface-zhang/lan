"""WeGame（腾讯）扫描 Provider。

WeGame 属于平台端来源：库里的条目就是游戏，自动入库（与 Steam / Epic 同级）。

定位顺序（全部只读，不写任何 WeGame 文件）：
1. 注册表 HKLM / HKCU 下的 Tencent\\WeGame，取 InstallPath / Install / Path
2. 常见安装目录（Program Files / Program Files (x86) / 各盘根目录）
3. 各盘根下的 WeGameApps —— WeGame 默认把游戏装在这里

游戏枚举：把每个候选游戏根目录下的一级子目录当作一款游戏，
主程序识别复用 DirectoryProvider（引擎指纹 + 体积启发式）；
识别不出主程序的目录直接跳过 —— 宁可少报，不乱报。

WeGame 未安装或没有游戏时返回空结果（info 级提示），
Flutter 端据此不在侧栏显示 WeGame 来源。
"""

from __future__ import annotations

import ntpath
import os
import string
import winreg

from ..models import Game, ScanError, ScanResult
from ..util import normalize_path
from .base import ScanProvider
from .directory import DirectoryProvider

# 注册表候选位置（顺序即优先级）
REG_LOCATIONS = (
    (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\WOW6432Node\Tencent\WeGame"),
    (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Tencent\WeGame"),
    (winreg.HKEY_CURRENT_USER, r"Software\Tencent\WeGame"),
)
INSTALL_VALUE_NAMES = ("InstallPath", "Install", "InstallDir", "Path", "Root")

# 游戏根目录下这些子目录不是游戏（WeGame 自身组件、缓存与公共资源）
NON_GAME_DIRS = (
    "tgp", "wegame", "tenio", "rail", "cache", "caches", "download", "downloads",
    "temp", "tmp", "logs", "log", "update", "updater", "plugin", "plugins",
    "web", "common", "shared", "redist", "vcredist", "directx", "_commonredist",
    "uninstall", "backup", "crash", "report", "sdk", "tool", "tools",
)


class WeGameProvider(ScanProvider):
    name = "wegame"
    timeout_ms = 20000

    # ── 定位 ────────────────────────────────────────────────────────────
    @staticmethod
    def _read_registry() -> str:
        for hive, path in REG_LOCATIONS:
            try:
                with winreg.OpenKey(hive, path) as key:
                    for value_name in INSTALL_VALUE_NAMES:
                        try:
                            val, _ = winreg.QueryValueEx(key, value_name)
                        except OSError:
                            continue
                        if isinstance(val, str) and val and os.path.isdir(val):
                            return ntpath.normpath(val)
            except OSError:
                continue
        return ""

    @staticmethod
    def _drives() -> list[str]:
        roots: list[str] = []
        for letter in string.ascii_uppercase:
            root = f"{letter}:\\"
            if os.path.isdir(root):
                roots.append(root)
        return roots

    def _install_dirs(self) -> list[str]:
        found: list[str] = []
        candidates = [
            self._read_registry(),
            r"C:\Program Files (x86)\WeGame",
            r"C:\Program Files\WeGame",
            r"D:\Program Files\WeGame",
            r"D:\Program Files (x86)\WeGame",
        ]
        for d in candidates:
            if d and os.path.isdir(d) and ntpath.normpath(d) not in found:
                found.append(ntpath.normpath(d))

        # 各盘根下的 WeGameApps 也算「WeGame 已存在」的证据
        for root in self._drives():
            apps = ntpath.join(root, "WeGameApps")
            if os.path.isdir(apps) and apps not in found:
                found.append(apps)
        return found

    def _game_roots(self, install_dirs: list[str]) -> list[str]:
        roots: list[str] = []

        def add(p: str) -> None:
            p = ntpath.normpath(p)
            if os.path.isdir(p) and p.lower() not in [r.lower() for r in roots]:
                roots.append(p)

        for d in install_dirs:
            base = ntpath.basename(d).lower()
            if base == "wegameapps":
                add(d)
                continue
            for rel in ("apps", "apps\\tencent", "games", r"..\WeGameApps"):
                add(ntpath.join(d, rel))

        # WeGame 默认游戏安装位置：每个盘根下的 WeGameApps
        for root in self._drives():
            add(ntpath.join(root, "WeGameApps"))
        return roots

    def detect(self) -> bool:
        return bool(self._install_dirs())

    # ── 扫描 ────────────────────────────────────────────────────────────
    def scan(self) -> ScanResult:
        result = ScanResult(started_at=ScanResult.now_iso())
        install_dirs = self._install_dirs()
        if not install_dirs:
            result.errors.append(ScanError(
                provider=self.name, stage="locate",
                message="未检测到 WeGame，已跳过 WeGame 来源",
                detail="注册表与常见安装目录均不存在",
                retryable=False, level="info",
            ))
            result.finished_at = ScanResult.now_iso()
            return result

        roots = self._game_roots(install_dirs)
        if not roots:
            result.errors.append(ScanError(
                provider=self.name, stage="locate",
                message=f"WeGame 已定位（{install_dirs[0]}）但未找到游戏目录",
                detail="未发现 WeGameApps / apps 目录",
                retryable=True, level="info",
            ))
            result.finished_at = ScanResult.now_iso()
            return result

        builder = DirectoryProvider()
        seen: set[str] = set()
        for root in roots:
            try:
                children = sorted(os.listdir(root))
            except OSError:
                continue
            for child in children:
                full = ntpath.normpath(ntpath.join(root, child))
                if not os.path.isdir(full) or child.lower() in NON_GAME_DIRS:
                    continue

                # 复用目录识别：挑不出主程序就当它不是游戏
                try:
                    built = builder.build_game(full)
                except Exception:
                    built = None
                if built is None:
                    continue

                key = normalize_path(built.launch_target)
                if key in seen:
                    continue
                seen.add(key)

                # 显示名优先用 WeGame 的目录名（商店里的正式名，多为中文），
                # PE 文件说明常常是引擎/启动器通用名，只作兜底。
                name = child.strip() or built.name

                result.games.append(Game(
                    id=f"wegame:{normalize_path(full)}",
                    name=name,
                    source="wegame",
                    install_dir=built.install_dir,
                    launch_method="executable",
                    launch_target=built.launch_target,
                    work_dir=built.work_dir,
                    external_id=child,
                    extra={"detected_via": "wegame-apps", "root": root},
                ))

        if not result.games:
            result.errors.append(ScanError(
                provider=self.name, stage="enum",
                message="WeGame 已检测到但未发现游戏",
                detail=roots[0], retryable=False, level="info",
            ))

        result.finished_at = ScanResult.now_iso()
        return result
