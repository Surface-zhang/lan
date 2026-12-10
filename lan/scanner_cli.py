"""JSON sidecar：给 Flutter 版启动器当 Windows 集成后端。

协议（全部以 UTF-8 JSON 输出；进度/日志走 stderr 的 NDJSON，stdout 只有一条结果）：

    python scanner_cli.py scan
        扫描 + 图标提取 + 入库，输出 {"games": [...], "errors": [...]}
        stderr 逐行输出 {"event":"progress", "provider":..., "status":..., "count":..., "detail":...}

    python scanner_cli.py favorite --id ID --value 1|0
    python scanner_cli.py launched --id ID
    python scanner_cli.py delete --id ID
    python scanner_cli.py save --game '<Game JSON>'
        写操作，输出操作后的完整库 {"games": [...]}

    python scanner_cli.py launch --id ID
        启动游戏（协议 URI / exe），输出 {"ok": true, "display": "..."}；
        失败输出 {"ok": false, "error": "..."}，退出码 1。

游戏库文件与旧版共用 %APPDATA%\\LanGameLauncher\\games.json，收藏/启动记录无缝迁移。
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import threading

# 管道下 Windows 默认按 locale(cp936) 编码输出，中文字段会变成非法 UTF-8，
# 让 Flutter 端整段 JSON 解析失败。这里统一钉死 UTF-8。
for _stream in (sys.stdout, sys.stderr):
    try:
        _stream.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass

sys.path.insert(0, __file__.rsplit("\\", 1)[0] if "\\" in __file__ else ".")

from launcher.launcher import launch, LaunchError  # noqa: E402
from launcher.models import Game, ScanResult  # noqa: E402
from launcher.store import GameStore  # noqa: E402
from launcher.game_detect import classify  # noqa: E402

from main import build_coordinator, extract_icons_for  # noqa: E402


def _emit(obj: dict) -> None:
    """stderr NDJSON：进度事件，Flutter 端按行读。"""
    print(json.dumps(obj, ensure_ascii=False), file=sys.stderr, flush=True)


def _library(store: GameStore) -> dict:
    return {"games": [g.to_dict() for g in store.all()]}


def _split_scanned(games: list[Game]) -> tuple[list[Game], list[Game]]:
    """把扫描候选分成（游戏，软件）两个池。

    自动入库只有游戏；软件进候选池（softwares.json），等用户在
    「添加游戏」里手动挑入库。判定规则见 launcher/game_detect.py。
    """
    games_pool: list[Game] = []
    soft_pool: list[Game] = []
    for g in games:
        publisher = (g.extra or {}).get("publisher", "") if isinstance(g.extra, dict) else ""
        if classify(g.name, publisher, g.install_dir, g.source) == "game":
            games_pool.append(g)
        else:
            soft_pool.append(g)
    return games_pool, soft_pool


def _save_softwares(store: GameStore, softwares: list[Game]) -> None:
    """全量重写软件候选池。手动添加过的（user_edited / 已在库中）不再展示。"""
    known_ids = {g.id for g in store.all()}
    payload = {
        "version": 1,
        "softwares": [g.to_dict() for g in softwares
                      if g.id not in known_ids and not g.user_edited],
    }
    path = os.path.join(store.dir, "softwares.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, indent=2)


def _load_softwares(store: GameStore) -> list[dict]:
    path = os.path.join(store.dir, "softwares.json")
    if not os.path.isfile(path):
        return []
    try:
        with open(path, "r", encoding="utf-8") as f:
            data = json.load(f)
        return data.get("softwares", [])
    except (OSError, json.JSONDecodeError):
        return []


def _fetch_steam_covers(store: GameStore) -> None:
    """给 Steam 游戏抓官方封面大图，缓存到 covers/，失败静默跳过（离线可用）。

    优先竖版 library_600x900（卡片打底最佳），没有则退 header.jpg（460x215）。
    """
    import urllib.request

    covers_dir = os.path.join(store.dir, "covers")
    os.makedirs(covers_dir, exist_ok=True)

    def fetch(game: Game) -> None:
        appid = (game.external_id or "").strip()
        if not appid or game.source.lower() != "steam":
            return
        cache = os.path.join(covers_dir, f"cover_{appid}.jpg")
        if os.path.isfile(cache) and os.path.getsize(cache) > 10_000:
            store.set_cover_path(game.id, cache)
            return
        for url in (f"https://cdn.cloudflare.steamstatic.com/steam/apps/"
                    f"{appid}/library_600x900.jpg",
                    f"https://cdn.cloudflare.steamstatic.com/steam/apps/"
                    f"{appid}/header.jpg"):
            try:
                req = urllib.request.Request(url, headers={"User-Agent": "LanGameLauncher/1.0"})
                with urllib.request.urlopen(req, timeout=8) as resp:
                    data = resp.read()
                if len(data) > 10_000:  # 过滤错误页/空图
                    with open(cache, "wb") as f:
                        f.write(data)
                    store.set_cover_path(game.id, cache)
                    return
            except Exception:
                continue

    games = [g for g in store.all() if not g.cover_path or not os.path.isfile(g.cover_path)]
    if not games:
        return
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(max_workers=6) as pool:
        list(pool.map(fetch, games))


def cmd_scan(_: argparse.Namespace) -> int:
    store = GameStore()
    coordinator = build_coordinator(store)
    done = threading.Event()
    result: dict = {}

    def on_done(games, errors):
        result["games"] = games
        result["errors"] = errors
        done.set()

    def on_progress(name, status, count, detail):
        _emit({"event": "progress", "provider": name, "status": status,
               "count": count, "detail": detail})

    coordinator.scan(progress=on_progress, done=on_done)
    done.wait(timeout=30)

    games = result.get("games", [])
    errors = result.get("errors", [])
    game_pool, soft_pool = _split_scanned(games)
    store.upsert_scanned(game_pool)
    extract_icons_for(game_pool, store)
    _save_softwares(store, soft_pool)
    try:
        _fetch_steam_covers(store)
    except Exception:
        pass  # 封面抓取失败不影响扫描结果

    print(json.dumps({
        "games": [g.to_dict() for g in store.all()],
        "softwares": _load_softwares(store),
        "errors": [e.to_dict() for e in errors],
    }, ensure_ascii=False))
    return 0


def cmd_favorite(ns: argparse.Namespace) -> int:
    store = GameStore()
    store.set_favorite(ns.id, bool(ns.value))
    print(json.dumps(_library(store), ensure_ascii=False))
    return 0


def cmd_launched(ns: argparse.Namespace) -> int:
    store = GameStore()
    store.mark_launched(ns.id, ScanResult.now_iso())
    print(json.dumps(_library(store), ensure_ascii=False))
    return 0


def cmd_reorder(ns: argparse.Namespace) -> int:
    """按前端给出的顺序重排游戏库（只改元数据，不动游戏文件）。"""
    store = GameStore()
    store.reorder(list(ns.ids))
    print(json.dumps(_library(store), ensure_ascii=False))
    return 0


def cmd_set_source(ns: argparse.Namespace) -> int:
    """把条目归到指定库分组；source 为空串表示恢复真实来源。"""
    store = GameStore()
    g = store.set_manual_source(ns.id, ns.source)
    if g is None:
        print(json.dumps({"ok": False, "error": f"找不到条目：{ns.id}"},
                         ensure_ascii=False))
        return 1
    print(json.dumps(_library(store), ensure_ascii=False))
    return 0


def cmd_delete(ns: argparse.Namespace) -> int:
    store = GameStore()
    store.delete(ns.id)
    print(json.dumps(_library(store), ensure_ascii=False))
    return 0


def cmd_set_mod_dir(ns: argparse.Namespace) -> int:
    store = GameStore()
    try:
        store.set_mod_dir(ns.id, ns.dir)
    except KeyError as e:
        # 找不到游戏：输出错误让 Flutter 端提示，而不是静默返回旧库
        print(json.dumps({"ok": False, "error": str(e)}, ensure_ascii=False))
        return 1
    print(json.dumps(_library(store), ensure_ascii=False))
    return 0


def cmd_save(ns: argparse.Namespace) -> int:
    store = GameStore()
    game = Game.from_dict(json.loads(ns.game))
    existing = store.get(game.id)
    if existing and not game.user_edited:
        # 同 ID 已存在且不是编辑态，视作重复添加
        game.user_edited = True
    if existing:
        store.update(game.id, **{k: v for k, v in game.to_dict().items()
                                 if k not in ("id",)})
    else:
        store.add_manual(game)
    print(json.dumps(_library(store), ensure_ascii=False))
    return 0


def cmd_launch(ns: argparse.Namespace) -> int:
    store = GameStore()
    game = store.get(ns.id)
    if game is None:
        print(json.dumps({"ok": False, "error": "游戏不存在或已被删除"}))
        return 1
    try:
        ok, display, _elapsed = launch(game)
    except LaunchError as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False))
        return 1
    store.mark_launched(ns.id, ScanResult.now_iso())
    print(json.dumps({"ok": bool(ok), "display": display}, ensure_ascii=False))
    return 0


def cmd_find_main_exe(ns: argparse.Namespace) -> int:
    """给「添加游戏」用：选一个目录，自动识别主程序。"""
    from launcher.providers.directory import DirectoryProvider

    path = ns.dir
    if not os.path.isdir(path):
        print(json.dumps({"ok": False, "error": "目录不存在"}))
        return 1
    exe = DirectoryProvider()._find_main_exe(path)
    print(json.dumps({"ok": bool(exe), "exe": exe or ""}, ensure_ascii=False))
    return 0


def cmd_pick(ns: argparse.Namespace) -> int:
    """弹原生对话框选目录/文件，给 Flutter 端用（避免 Windows 插件的 symlink 依赖）。"""
    import ctypes

    from launcher.dialogs import pick_directory, pick_file

    if ns.kind == "dir":
        path = pick_directory("选择游戏文件夹")
    elif ns.kind == "exe":
        path = pick_file("选择可执行文件", "EXE\0*.exe\0所有文件\0*.*\0\0")
    else:  # cover
        path = pick_file("选择封面或图标",
                         "图片\0*.ico;*.png;*.jpg;*.jpeg;*.bmp\0所有文件\0*.*\0\0")
    out = {"ok": bool(path), "path": path or ""}
    if not path:
        # 对话框层报错码：0=用户取消；非 0=CommDlgExtendedError（诊断用）
        try:
            out["dlg_error"] = int(ctypes.windll.comdlg32.CommDlgExtendedError())
        except Exception:
            out["dlg_error"] = -1
    print(json.dumps(out, ensure_ascii=False))
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Lan Game Launcher sidecar")
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("scan", help="扫描并输出游戏库 JSON")
    p = sub.add_parser("favorite")
    p.add_argument("--id", required=True)
    p.add_argument("--value", type=int, required=True)
    p = sub.add_parser("launched")
    p.add_argument("--id", required=True)
    p = sub.add_parser("delete")
    p.add_argument("--id", required=True)
    p = sub.add_parser("reorder")
    p.add_argument("--ids", nargs="+", required=True)
    p = sub.add_parser("set-source")
    p.add_argument("--id", required=True)
    p.add_argument("--source", default="")
    p = sub.add_parser("set-mod-dir")
    p.add_argument("--id", required=True)
    p.add_argument("--dir", required=True)
    p = sub.add_parser("save")
    p.add_argument("--game", required=True)
    p = sub.add_parser("launch")
    p.add_argument("--id", required=True)
    p = sub.add_parser("find-main-exe")
    p.add_argument("--dir", required=True)
    p = sub.add_parser("pick")
    p.add_argument("--kind", choices=["dir", "exe", "cover"], required=True)

    ns = parser.parse_args()
    return {
        "scan": cmd_scan,
        "favorite": cmd_favorite,
        "launched": cmd_launched,
        "delete": cmd_delete,
        "reorder": cmd_reorder,
        "set-source": cmd_set_source,
        "set-mod-dir": cmd_set_mod_dir,
        "save": cmd_save,
        "launch": cmd_launch,
        "find-main-exe": cmd_find_main_exe,
        "pick": cmd_pick,
    }[ns.command](ns)


if __name__ == "__main__":
    raise SystemExit(main())
