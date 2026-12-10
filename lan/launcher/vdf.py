"""Steam VDF / ACF 轻量解析器。

VDF 是嵌套键值文本，形如：
    "libraryfolders"
    {
        "0" { "path" "D:\\SteamLibrary" }
    }
不需要完整语法，只需支持本应用用到的字符串键与嵌套对象。
"""

from __future__ import annotations

import re
from typing import Any

_TOKEN = re.compile(r'"((?:[^"\\]|\\.)*)"|({)|(})')


def loads(text: str) -> dict[str, Any]:
    tokens: list[tuple[str, str]] = []
    for m in _TOKEN.finditer(text):
        if m.group(1) is not None:
            tokens.append(("str", m.group(1)))
        elif m.group(2):
            tokens.append(("{", "{"))
        elif m.group(3):
            tokens.append(("}", "}"))

    pos = 0

    def parse_value() -> Any:
        nonlocal pos
        if pos >= len(tokens):
            return None
        kind, val = tokens[pos]
        if kind == "str":
            pos += 1
            if pos < len(tokens) and tokens[pos][0] == "{":
                return parse_object()
            return _unescape(val)
        if kind == "{":
            return parse_object()
        return None

    def parse_object() -> dict[str, Any]:
        nonlocal pos
        if pos < len(tokens) and tokens[pos][0] == "{":
            pos += 1
        obj: dict[str, Any] = {}
        while pos < len(tokens):
            kind, val = tokens[pos]
            if kind == "}":
                pos += 1
                break
            if kind == "str":
                key = _unescape(val)
                pos += 1
                obj[key] = parse_value()
            else:
                pos += 1
        return obj

    return parse_object()


def _unescape(s: str) -> str:
    # Steam 路径中的反引号转义
    return s.replace("\\\\", "\\").replace('\\"', '"')


def library_paths(vdf_path: str) -> list[str]:
    """解析 libraryfolders.vdf，兼容 path 字段位于 steamapps/ 或 config/ 两处。"""
    try:
        with open(vdf_path, "r", encoding="utf-8", errors="replace") as f:
            data = loads(f.read())
    except OSError:
        return []

    root = data.get("libraryfolders", data)
    # 两处探测：直接 "path"，或 "steamapps"/"config" 下
    buckets: list[dict[str, Any]] = [root]
    for key in ("steamapps", "config"):
        sub = root.get(key)
        if isinstance(sub, dict):
            buckets.append(sub)

    paths: list[str] = []
    for bucket in buckets:
        for value in bucket.values():
            if isinstance(value, dict) and isinstance(value.get("path"), str):
                paths.append(value["path"])
    # 去重保序
    seen = set()
    result = []
    for p in paths:
        key = p.lower()
        if key not in seen:
            seen.add(key)
            result.append(p)
    return result


def parse_acf(acf_path: str) -> dict[str, str] | None:
    """解析单个 appmanifest_*.acf，返回 appid/name/installdir。"""
    try:
        with open(acf_path, "r", encoding="utf-8", errors="replace") as f:
            data = loads(f.read())
    except OSError:
        return None

    try:
        appid = str(data.get("AppState", {}).get("appid", ""))
        name = str(data.get("AppState", {}).get("name", ""))
        installdir = str(data.get("AppState", {}).get("installdir", ""))
        if not appid or not installdir:
            return None
        return {"appid": appid, "name": name or installdir, "installdir": installdir}
    except (AttributeError, TypeError):
        return None
