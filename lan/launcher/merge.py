"""合并与去重（FR-05）。

修正规格 v1.0 的两处冲突：
1. 不做「优先 Steam 官方库列表」的联网查询 —— 符合 NFR-03 零额外网络请求。
2. installDir 前缀判重带路径边界，避免 C:\\Games\\A 误吞 C:\\Games\\A2。
"""

from __future__ import annotations

from .models import Game
from .util import is_path_prefix, normalize_path

SOURCE_PRIORITY = {"steam": 4, "epic": 3, "wegame": 2, "local": 1}


def merge_games(*groups: list[Game]) -> list[Game]:
    """跨来源合并。来源优先级 steam > epic > wegame > local。
    被合并掉的 local 条目保留其 launch_args / work_dir（快捷方式独有信息）。
    """
    pool: list[Game] = []
    for group in groups:
        pool.extend(group)

    # 先按 id 精确去重，保留最高优先级来源
    by_id: dict[str, Game] = {}
    for g in pool:
        cur = by_id.get(g.id)
        if cur is None or SOURCE_PRIORITY.get(g.source, 0) > SOURCE_PRIORITY.get(cur.source, 0):
            by_id[g.id] = g

    result = list(by_id.values())

    # 再按规范化 installDir 互为前缀跨来源判重
    kept: list[Game] = []
    for g in result:
        merged_into: Game | None = None
        for existing in kept:
            if is_path_prefix(existing.install_dir, g.install_dir) or \
               is_path_prefix(g.install_dir, existing.install_dir):
                merged_into = existing
                break
        if merged_into is None:
            kept.append(g)
            continue

        # 保留更高优先级来源作为主条目
        if SOURCE_PRIORITY.get(g.source, 0) > SOURCE_PRIORITY.get(merged_into.source, 0):
            # 低优先级条目的独有启动信息转移给高优先级条目
            if merged_into.source == "local":
                g.launch_args = g.launch_args or merged_into.launch_args
                g.work_dir = g.work_dir or merged_into.work_dir
            kept.remove(merged_into)
            kept.append(g)
        else:
            if g.source == "local":
                merged_into.launch_args = merged_into.launch_args or g.launch_args
                merged_into.work_dir = merged_into.work_dir or g.work_dir
    return kept
