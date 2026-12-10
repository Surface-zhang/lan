"""持久化层（FR-13）：%APPDATA%\\{AppName}\\ 下单个 JSON 库，原子写入。"""

from __future__ import annotations

import json
import os
import tempfile
import threading
from typing import Any

from .models import Game

APP_NAME = "LanGameLauncher"


def data_dir() -> str:
    base = os.environ.get("APPDATA") or os.path.expanduser("~")
    return os.path.join(base, APP_NAME)


class GameStore:
    """线程安全的 JSON 游戏库。userEdited 的条目在重扫时受保护。"""

    def __init__(self, directory: str | None = None):
        self.dir = directory or data_dir()
        self.path = os.path.join(self.dir, "games.json")
        self._lock = threading.RLock()
        os.makedirs(self.dir, exist_ok=True)
        self.games: dict[str, Game] = {}
        # 旧版保存过「自定义扫描目录」；UI 已移除该功能，字段只为向下兼容而保留，
        # 不参与扫描（读到也只会原样写回，不影响任何行为）。
        self.directories: list[str] = []
        self._load()

    def _load(self) -> None:
        if not os.path.exists(self.path):
            return
        try:
            with open(self.path, "r", encoding="utf-8") as f:
                data = json.load(f)
            for item in data.get("games", []):
                g = Game.from_dict(item)
                self.games[g.id] = g
            self.directories = list(data.get("directories", []))
        except (OSError, json.JSONDecodeError, TypeError, ValueError):
            # 库损坏时保留备份，不让应用崩溃
            try:
                os.replace(self.path, self.path + ".corrupt")
            except OSError:
                pass

    def save(self) -> None:
        """先写临时文件再原子替换，避免崩溃损坏库。"""
        with self._lock:
            data = {
                "version": 2,
                "games": [g.to_dict() for g in self.games.values()],
                "directories": self.directories,
            }
            fd, tmp = tempfile.mkstemp(prefix="games-", suffix=".json", dir=self.dir)
            try:
                with os.fdopen(fd, "w", encoding="utf-8") as f:
                    json.dump(data, f, ensure_ascii=False, indent=2)
                    f.flush()
                    os.fsync(f.fileno())
                os.replace(tmp, self.path)
            finally:
                if os.path.exists(tmp):
                    os.unlink(tmp)

    def get(self, game_id: str) -> Game | None:
        with self._lock:
            return self.games.get(game_id)

    def all(self) -> list[Game]:
        with self._lock:
            return list(self.games.values())

    def upsert_scanned(self, scanned: list[Game]) -> list[Game]:
        """重扫合并：userEdited 条目保留用户字段，只更新外部元数据。"""
        with self._lock:
            result: list[Game] = []
            # 手动排序位次从现有最大值往后接，保证新入库的条目排在末尾
            next_index = max((g.sort_index for g in self.games.values()), default=0)
            for incoming in scanned:
                old = self.games.get(incoming.id)
                if old and old.user_edited:
                    # 用户改过的字段不得被覆盖（规格 FR-12）
                    for field in ("name", "launch_target", "launch_args",
                                  "work_dir", "icon_path", "cover_path"):
                        setattr(incoming, field, getattr(old, field))
                    incoming.user_edited = True
                    incoming.is_favorite = old.is_favorite
                    incoming.last_launched_at = old.last_launched_at
                elif old:
                    incoming.is_favorite = old.is_favorite
                    incoming.last_launched_at = old.last_launched_at
                # 手动拖拽的排序位次与库分组属于用户意图，重扫一律保留；
                # 旧版库里 sort_index 全是 0，这里顺手补上，顺序与原有库顺序一致。
                if old is not None and old.sort_index:
                    incoming.sort_index = old.sort_index
                else:
                    next_index += 1
                    incoming.sort_index = next_index
                if old is not None:
                    incoming.manual_source = old.manual_source
                if old and not incoming.install_size:
                    # 体积是按需计算的缓存，重扫不该清零
                    incoming.install_size = old.install_size
                self.games[incoming.id] = incoming
                result.append(incoming)
            # 移除本次扫描未再出现的非用户条目
            scanned_ids = {g.id for g in scanned}
            stale = [gid for gid, g in self.games.items()
                     if gid not in scanned_ids and not g.user_edited]
            for gid in stale:
                del self.games[gid]
            self.save()
            return result

    def reorder(self, ids: list[str]) -> list[Game]:
        """按给定顺序重排游戏库（只改库内顺序，不动任何游戏文件）。"""
        with self._lock:
            for i, gid in enumerate(ids, start=1):
                g = self.games.get(gid)
                if g is not None:
                    g.sort_index = i
            self.save()
            return self.all()

    def set_manual_source(self, game_id: str, source: str) -> Game | None:
        """把条目归到指定库分组（空串 = 取消手动归组，回到真实来源）。"""
        with self._lock:
            g = self.games.get(game_id)
            if g is None:
                return None
            g.manual_source = source
            self.save()
            return g

    def update(self, game_id: str, **fields: Any) -> Game | None:
        with self._lock:
            g = self.games.get(game_id)
            if g is None:
                return None
            for k, v in fields.items():
                if hasattr(g, k):
                    setattr(g, k, v)
            g.user_edited = True
            self.save()
            return g

    def set_cover_path(self, game_id: str, path: str) -> None:
        """记录封面缓存路径。与 set_icon_path 同理，属于派生数据，不置 user_edited。"""
        with self._lock:
            g = self.games.get(game_id)
            if g and g.cover_path != path:
                g.cover_path = path
                self.save()

    def set_mod_dir(self, game_id: str, path: str) -> None:
        """记录 MOD 目录（用户自选）。不置 user_edited——
        mod 目录是独立附加数据，不应阻止重扫刷新其他字段。
        目录规范化为反斜杠标准形式（对话框/手动输入可能带正斜杠）。"""
        norm = os.path.normpath(path) if path else ""
        with self._lock:
            g = self.games.get(game_id)
            if g is None:
                raise KeyError(f"游戏不存在：{game_id}")
            if g.mod_dir != norm:
                g.mod_dir = norm
                self.save()

    def set_icon_path(self, game_id: str, path: str) -> None:
        """记录图标缓存路径。属于派生数据，不能置 user_edited ——
        否则每次提取图标都会把条目变成「用户改过」，重扫时就再也清不掉了。
        """
        with self._lock:
            g = self.games.get(game_id)
            if g and g.icon_path != path:
                g.icon_path = path
                self.save()

    def mark_launched(self, game_id: str, ts: str) -> None:
        with self._lock:
            g = self.games.get(game_id)
            if g:
                g.last_launched_at = ts
                self.save()

    def ensure_sizes(self, progress=None) -> int:
        """为未知体积的游戏按需计算并缓存，返回本次计算数量。

        只在显式调用时执行（选中详情或排序维度需要），绝不进入扫描热路径。
        """
        from .util import dir_size

        pending = [g for g in self.games.values()
                   if not g.install_size and g.install_dir and os.path.isdir(g.install_dir)]
        for i, g in enumerate(pending):
            try:
                size = dir_size(g.install_dir)
            except Exception:
                size = 0
            with self._lock:
                current = self.games.get(g.id)
                if current is not None:
                    current.install_size = size
            if progress:
                progress(i + 1, len(pending), g)
        if pending:
            self.save()
        return len(pending)

    def set_favorite(self, game_id: str, value: bool) -> None:
        """切换收藏（用户偏好）。不设置 user_edited —— 收藏不阻断重扫更新元数据。"""
        with self._lock:
            g = self.games.get(game_id)
            if g:
                g.is_favorite = bool(value)
                self.save()

    def delete(self, game_id: str) -> bool:
        """仅从列表移除，不删除任何文件（FR-11）。"""
        with self._lock:
            if game_id in self.games:
                del self.games[game_id]
                self.save()
                return True
            return False

    def add_manual(self, game: Game) -> Game:
        with self._lock:
            game.user_edited = True
            self.games[game.id] = game
            self.save()
            return game
