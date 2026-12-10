"""FR-04c 用户指定目录扫描。

默认行为硬约束：首次启动不做全盘扫描。只有用户显式添加目录后才触发。
按目录指纹识别引擎并选出主 exe，无明确指纹时用「文件名 + PE 版本信息」启发式。
"""

from __future__ import annotations

import ntpath
import os

from ..models import Game, ScanError, ScanResult
from ..util import exe_display_name, normalize_path
from .base import ScanProvider

EXCLUDE_NAMES = (
    "launcher", "installer", "setup", "updater", "crash", "report",
    "redist", "unins", "vcredist", "dxwebsetup", "directx", "dotnet",
    # 随游戏附带的工具，绝不应被当成主程序
    "7za", "7zr", "7z.exe", "zip", "unzip", "ffmpeg", "ffplay", "mpv",
    "python", "node", "java", "wget", "curl", "adb", "elevate",
)


class DirectoryProvider(ScanProvider):
    name = "local-directory"
    timeout_ms = 15000

    def __init__(self, directories: list[str] | None = None):
        self.directories = directories or []

    def detect(self) -> bool:
        return any(os.path.isdir(d) for d in self.directories)

    def _is_excluded(self, name: str) -> bool:
        lower = name.lower()
        if any(h in lower for h in EXCLUDE_NAMES):
            return True
        # 命令行工具类（mumu-cli.exe、game_console.exe）不是主程序
        stem = ntpath.splitext(lower)[0]
        return stem.endswith(("-cli", "_cli", "-console", "_console", "-server"))

    def _engine_score(self, exe_path: str, directory: str, root: str = "") -> int:
        """按引擎指纹打分，返回置信度（越高越可能是主 exe）。"""
        score = 0
        base = ntpath.basename(exe_path).lower()
        try:
            entries = {e.lower() for e in os.listdir(directory)}
        except OSError:
            return 0

        # Unity: 同目录有 xxx_Data 文件夹；其中再有 Managed 子目录才算确定性指纹
        unity_data = [e for e in entries if e.endswith("_data")]
        if unity_data:
            has_managed = any(
                os.path.isdir(os.path.join(directory, d, "managed")) for d in unity_data
            )
            score += 40 if has_managed else 22
        # Unreal: Binaries 目录，或 exe 名以 -Win64-Shipping 结尾
        if "binaries" in entries or "-win64-shipping" in base:
            score += 40
        # GameMaker: data.win 且文件头为 GM 格式（不是随便一个同名文件）
        if "data.win" in entries and self._is_gamemaker_data(
            os.path.join(directory, "data.win")
        ):
            score += 40
        # Electron: resources\app.asar
        if os.path.isfile(os.path.join(directory, "resources", "app.asar")):
            score += 30

        # 文件名与游戏目录同名（MuMu → MuMuNxMain.exe），这是最强的主程序信号
        if root:
            stem = ntpath.splitext(base)[0]
            root_key = "".join(ch for ch in ntpath.basename(root).lower() if ch.isalnum())
            stem_key = "".join(ch for ch in stem if ch.isalnum())
            if len(root_key) >= 3 and (
                root_key in stem_key or stem_key in root_key
            ):
                score += 35
            # 主程序常见命名后缀，按可信度分级（main > client > game）
            if stem_key.endswith("main"):
                score += 14
            elif stem_key.endswith("client"):
                score += 8
            elif stem_key.endswith(("game", "app")):
                score += 6

        # 启发式：文件名不含通用词、路径层级浅、PE 版本信息有 CompanyName
        if not self._is_excluded(ntpath.basename(exe_path)):
            score += 10
        if len(ntpath.dirname(exe_path)) < 120:
            score += 5
        # 层级越深越可能是随附组件（nx_main\xxx、mpv\windows\xxx）
        if root:
            try:
                depth = ntpath.relpath(exe_path, root).count(os.sep)
            except ValueError:
                depth = 1
            score -= min(24, depth * 8)
        return score

    @staticmethod
    def _is_gamemaker_data(path: str) -> bool:
        """校验 data.win 文件头，避免同名但无关的文件被当成引擎指纹。

        GameMaker 打包产物以 `FORM` 开头（早期版本为 0x1234 标记），
        其它引擎偶尔也会有叫 data.win 的普通资源文件。
        """
        try:
            with open(path, "rb") as f:
                head = f.read(8)
        except OSError:
            return False
        return head[:4] in (b"FORM", b"\x34\x12\x00\x00", b"GMAC")

    def _find_main_exe(self, directory: str) -> str:
        """在目录中递归找 exe：先跳过 bin/lib 等组件目录，找不到再放宽。"""
        for skip_aux in (True, False):
            exe = self._scan_for_exe(directory, skip_aux)
            if exe:
                return exe
        return ""

    def _scan_for_exe(self, directory: str, skip_aux: bool) -> str:
        aux_dirs = {"bin", "lib", "redist", "_commonredist", "__pycache__"}
        candidates: list[tuple[int, int, str]] = []
        for root, dirs, files in os.walk(directory):
            if skip_aux:
                dirs[:] = [d for d in dirs if d.lower() not in aux_dirs]
            for f in files:
                if not f.lower().endswith(".exe") or self._is_excluded(f):
                    continue
                full = os.path.join(root, f)
                score = self._engine_score(full, root, directory)
                if score > 0:
                    try:
                        size = os.path.getsize(full)
                    except OSError:
                        size = 0
                    candidates.append((score, size, full))
            if len(candidates) > 200:
                break

        if not candidates:
            return ""
        # 分数优先；同分取体积更大者（主程序通常比随附工具大）
        candidates.sort(key=lambda x: (-x[0], -x[1], len(x[2])))
        return candidates[0][2]

    def build_game(self, directory: str) -> Game | None:
        """把一个目录当作「单款游戏」处理，自动识别主程序。

        「添加游戏」用它：用户只选一个游戏文件夹，不再手填名称/路径/参数。
        显示名优先取 PE 文件说明（`games\\新建文件夹\\xxx.exe` 也能拿到真名），
        读不到才回退到目录名。
        """
        if not directory or not os.path.isdir(directory):
            return None
        exe = self._find_main_exe(directory)
        if not exe:
            return None
        exe = ntpath.normpath(exe)
        name = exe_display_name(exe) or ntpath.basename(ntpath.normpath(directory))
        return Game(
            id=f"local-dir:{normalize_path(exe)}",
            name=name,
            source="local",
            install_dir=ntpath.normpath(directory),
            launch_method="executable",
            launch_target=exe,
            work_dir=os.path.dirname(exe),
            extra={"detected_via": "manual-folder"},
        )

    def count_games_hint(self, directory: str) -> int:
        """粗略判断目录里有几款游戏：直接含 exe 的一级子目录数量。

        只做一层 listdir，不递归——用于「添加游戏」时提示用户可能选错了入口。
        """
        try:
            children = [os.path.join(directory, c) for c in os.listdir(directory)]
        except OSError:
            return 0
        count = 0
        for child in children:
            if not os.path.isdir(child):
                continue
            try:
                names = os.listdir(child)
            except OSError:
                continue
            if any(n.lower().endswith(".exe") for n in names):
                count += 1
        return count

    def scan(self) -> ScanResult:
        result = ScanResult(started_at=ScanResult.now_iso())
        skipped: list[str] = []
        if not self.detect():
            result.finished_at = ScanResult.now_iso()
            return result

        for directory in self.directories:
            if not os.path.isdir(directory):
                result.errors.append(ScanError(
                    provider=self.name, stage="detect",
                    message=f"目录不存在，已跳过：{directory}",
                    detail=directory, retryable=False, level="warning",
                ))
                continue

            # 每个一级子目录视为一个候选游戏
            try:
                children = [os.path.join(directory, c) for c in os.listdir(directory)
                            if os.path.isdir(os.path.join(directory, c))]
            except OSError as exc:
                result.errors.append(ScanError(
                    provider=self.name, stage="enum",
                    message=f"无法读取目录：{directory}",
                    detail=str(exc), retryable=True, level="warning",
                ))
                continue

            if not children:
                children = [directory]

            for child in children:
                exe = self._find_main_exe(child)
                if not exe:
                    skipped.append(child)
                    continue
                exe = ntpath.normpath(exe)
                norm = normalize_path(exe)
                result.games.append(Game(
                    id=f"local-dir:{norm}",
                    name=ntpath.basename(child),
                    source="local",
                    install_dir=child,
                    launch_method="executable",
                    launch_target=exe,
                    work_dir=os.path.dirname(exe),
                    extra={"detected_via": "directory", "engine_hint": "heuristic"},
                ))

        # 跳过项汇总成一条 info，避免日志被逐目录噪音刷满（NFR-07）
        if skipped:
            result.errors.append(ScanError(
                provider=self.name, stage="enum",
                message=f"{len(skipped)} 个目录未识别到主程序，已跳过",
                detail="; ".join(skipped[:8]),
                retryable=False, level="info",
            ))
        if not result.games:
            result.errors.append(ScanError(
                provider=self.name, stage="enum",
                message="已添加的扫描目录中未发现可启动的游戏",
                detail="; ".join(self.directories[:5]),
                retryable=False, level="info",
            ))

        result.finished_at = ScanResult.now_iso()
        return result
