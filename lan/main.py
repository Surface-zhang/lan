"""本地游戏聚合启动器 M1 入口。

用法：
    python main.py          # 启动 GUI
    python main.py --scan   # 仅命令行扫描并打印结果（用于验证）
"""

from __future__ import annotations

import os
import sys
import threading

from launcher.providers import (
    SteamProvider, EpicProvider, ShortcutProvider, WeGameProvider,
)
from launcher.providers.registry_games import RegistryGamesProvider
from launcher.scanner import ScanCoordinator
from launcher.store import GameStore
from launcher.launcher import launch, LaunchError
from launcher.models import Game, ScanResult


def extract_icons_for(games: list[Game], store: GameStore) -> None:
    """为本地/Epic/Steam 游戏提取图标并缓存（FR-06）。已有缓存且源文件未变时复用。

    Steam 条目的启动目标是协议 URI，没有直接可读的 exe，但库里有 install_dir ——
    用目录指纹挑出主程序再提图标，卡片才有真实图标可看（挑错也只是图标不准，
    不影响启动，启动仍走 steam:// 协议）。
    """
    from launcher.icons import extract_icon, prune_cache
    from launcher.providers.directory import DirectoryProvider
    from launcher.util import safe_filename

    cache_dir = os.path.join(store.dir, "icons")
    os.makedirs(cache_dir, exist_ok=True)
    provider = DirectoryProvider()
    for g in games:
        if g.launch_method == "executable":
            exe = g.launch_target
        elif g.source == "steam" and g.install_dir and os.path.isdir(g.install_dir):
            try:
                exe = provider._find_main_exe(g.install_dir)
            except Exception:
                exe = ""
        else:
            continue
        if not exe or not os.path.isfile(exe):
            continue
        icon_id = safe_filename(g.id.replace(":", "_"), 40)
        cached = extract_icon(exe, cache_dir, icon_id)
        if cached:
            # 先写库再改对象：set_icon_path 内部按「值是否变化」决定是否落盘，
            # 而 g 往往就是库里那个实例 —— 先改 g 会让判等命中，磁盘上仍是旧路径。
            store.set_icon_path(g.id, cached)
            g.icon_path = cached

    # 条目被删掉/来源消失后，对应的图标缓存一起回收
    keep = {g.icon_path for g in store.all() if g.icon_path}
    prune_cache(cache_dir, keep)


def build_coordinator(store: GameStore | None = None) -> ScanCoordinator:
    # 只保留自动识别的来源（Steam / Epic / 快捷方式 / 注册表），
    # 不再支持手动添加扫描目录 —— 少一层配置，行为也更可预期。
    providers = [
        SteamProvider(),
        EpicProvider(),
        WeGameProvider(),
        # 快捷方式在注册表之前：其启动目标由用户/安装器设定，比注册表启发式更准确
        ShortcutProvider(),
        RegistryGamesProvider(),
    ]
    return ScanCoordinator(providers)


def cli_scan() -> int:
    store = GameStore()
    coordinator = build_coordinator(store)
    done = threading.Event()
    result: dict = {}

    def on_done(games, errors):
        result["games"] = games
        result["errors"] = errors
        done.set()

    coordinator.scan(done=on_done)
    done.wait(timeout=20)

    games = result.get("games", [])
    errors = result.get("errors", [])
    store.upsert_scanned(games)
    extract_icons_for(games, store)

    print(f"扫描完成：{len(games)} 款游戏")
    for g in games:
        print(f"  [{g.source}] {g.name}  ->  {g.launch_target}")
    if errors:
        print(f"\n{len(errors)} 条提示：")
        for e in errors:
            print(f"  ({e.provider}/{e.stage}/{e.level}) {e.message}")
    print(f"\n游戏库：{store.path}")
    return 0


def gui_main() -> int:
    from launcher.ui import MainWindow

    store = GameStore()
    # 首次启动（库为空）由窗口自己的刷新流程触发首扫，
    # 这样进度面板、骨架屏与错误提示都走同一条路径。

    def on_scan():
        def worker():
            def done(games, errors):
                extract_icons_for(games, store)
                window.set_results(games, errors)
            # 每次刷新时重建，以纳入设置页新添加的目录
            build_coordinator(store).scan(
                progress=lambda n, s, c, d: window.set_scan_progress(n, s, c, d),
                done=done,
            )
        threading.Thread(target=worker, daemon=True).start()

    def on_launch(game):
        def worker():
            try:
                ok, display, elapsed = launch(game)
                store.mark_launched(game.id, ScanResult.now_iso())
                window.set_launch_state(
                    "success" if elapsed < 8 else "error",
                    f"已启动：{display[:36]}" if elapsed < 8 else "启动耗时超过 8 秒，请检查平台客户端",
                )
            except LaunchError as exc:
                window.set_launch_state("error", str(exc))
        threading.Thread(target=worker, daemon=True).start()

    window = MainWindow(store, on_scan, on_launch)
    window.games = store.all()
    if not window.games:
        # 冷启动空库：立刻开始首扫，界面显示骨架屏 + 分 provider 进度
        window.start_scan()
    window.run()
    return 0


def main() -> int:
    if "--scan" in sys.argv:
        return cli_scan()
    return gui_main()


if __name__ == "__main__":
    raise SystemExit(main())
