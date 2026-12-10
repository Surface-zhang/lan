"""核心数据模型。规格 v1.0 §3.1 中 Game 表格字段名列在原文档中缺失，
此处按说明列与上下文补齐，字段名作为本实现的权威约定。
"""

from __future__ import annotations

from dataclasses import dataclass, field, asdict
from datetime import datetime, timezone
from typing import Any


@dataclass
class Game:
    id: str                      # 唯一键，规则 {source}:{externalId}，如 steam:228980 / epic:HoneySelect / local:<hash>
    name: str                    # 显示名
    source: str                  # steam / epic / local
    install_dir: str = ""        # 安装目录绝对路径
    launch_method: str = "protocol"  # protocol / executable
    launch_target: str = ""      # protocol 存完整 URI；executable 存 exe 绝对路径
    launch_args: str = ""        # 启动参数
    work_dir: str = ""           # 工作目录，executable 方式必填
    icon_path: str = ""          # 本地缓存图标路径
    cover_path: str = ""         # 本地缓存封面路径
    external_id: str = ""        # Steam AppID / Epic AppName
    is_favorite: bool = False
    last_launched_at: str = ""   # ISO 8601 timestamp
    user_edited: bool = False    # 用户手工改过则置 true，重扫时不得覆盖
    install_size: int = 0        # 安装体积（字节），0 表示未知
    sort_index: int = 0          # 手动拖拽排序位次（1 起；0 = 未参与手动排序）
    manual_source: str = ""      # 用户把卡片拖到别的库分组（steam/epic/wegame/local），空 = 按真实来源
    mod_dir: str = ""            # MOD 目录（用户自选），空表示未启用
    extra: dict[str, Any] = field(default_factory=dict)

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)

    @staticmethod
    def from_dict(d: dict[str, Any]) -> "Game":
        known = {f for f in Game.__dataclass_fields__}
        data = {k: v for k, v in d.items() if k in known}
        return Game(**data)


@dataclass
class ScanError:
    provider: str        # steam / epic / local-registry / local-shortcut / local-directory
    stage: str           # detect / locate / parse / enum / dedup
    message: str         # 用户可读
    detail: str = ""     # 原始异常摘要
    retryable: bool = False
    level: str = "error"  # info / warning / error

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


@dataclass
class ScanResult:
    games: list[Game] = field(default_factory=list)
    errors: list[ScanError] = field(default_factory=list)
    started_at: str = ""
    finished_at: str = ""

    @staticmethod
    def now_iso() -> str:
        return datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds")
