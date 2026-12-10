"""路径与通用工具。"""

from __future__ import annotations

import os
import re
import ntpath
from typing import Iterable


def normalize_path(path: str) -> str:
    """路径归一化：分隔符统一、去引号、展开环境变量、大小写折叠、去尾斜杠。
    用于跨来源判重与前缀比对（规格 FR-05）。
    """
    if not path:
        return ""
    p = path.strip().strip('"').strip("'")
    p = os.path.expandvars(p)
    p = ntpath.normpath(p)
    p = p.replace("/", "\\")
    return p.rstrip("\\").lower()


def is_path_prefix(parent: str, child: str) -> bool:
    """带路径边界的前缀判断，避免 C:\\Games\\A 误吞 C:\\Games\\A2。"""
    parent = normalize_path(parent)
    child = normalize_path(child)
    if not parent or not child:
        return False
    return child == parent or child.startswith(parent + "\\")


def safe_filename(s: str, maxlen: int = 80) -> str:
    s = re.sub(r'[<>:"/\\|?*\x00-\x1F]', "_", s)
    return s[:maxlen].rstrip() or "unnamed"


def first_existing(*paths: str) -> str:
    for p in paths:
        if p and os.path.exists(p):
            return p
    return ""


def dir_size(path: str) -> int:
    """递归计算目录字节数。用 scandir 减少 stat 次数；权限/断链错误跳过。

    注意：体积按需计算（选中或排序时才算），不放进扫描热路径，
    否则大游戏库会因遍历目录树显著拖慢扫描。
    """
    if not path or not os.path.isdir(path):
        return 0
    total = 0
    stack = [path]
    while stack:
        current = stack.pop()
        try:
            with os.scandir(current) as it:
                for entry in it:
                    try:
                        if entry.is_dir(follow_symlinks=False):
                            stack.append(entry.path)
                        elif entry.is_file(follow_symlinks=False):
                            total += entry.stat(follow_symlinks=False).st_size
                    except OSError:
                        # 权限不足、文件被占用或符号链接断裂：跳过该条目
                        continue
        except OSError:
            continue
    return total


def format_size(num_bytes: int) -> str:
    """人类可读体积。0 表示未知。"""
    if not num_bytes or num_bytes < 0:
        return "—"
    units = ("B", "KB", "MB", "GB", "TB")
    value = float(num_bytes)
    for unit in units:
        if value < 1024 or unit == units[-1]:
            return f"{value:.0f} {unit}" if unit == "B" else f"{value:.1f} {unit}"
        value /= 1024
    return ""


def exe_display_name(exe_path: str) -> str:
    """从 PE 版本信息读「文件说明」，作为游戏显示名。

    比文件夹名可靠：用户把游戏放在 `games\\新建文件夹` 时，只有这里还留着真名。
    读不到就返回空串，由调用方回退到目录名。
    """
    if not exe_path or not os.path.isfile(exe_path):
        return ""
    try:
        import win32api

        try:
            translations = win32api.GetFileVersionInfo(exe_path, "\\VarFileInfo\\Translation")
        except Exception:
            translations = ()
        for lang, codepage in list(translations) or [(0x0409, 1200)]:
            block = "\\StringFileInfo\\%04x%04x\\" % (lang, codepage)
            for key in ("FileDescription", "ProductName"):
                try:
                    value = win32api.GetFileVersionInfo(exe_path, block + key)
                except Exception:
                    continue
                if isinstance(value, str) and value.strip():
                    return value.strip()
    except Exception:
        return ""
    return ""


def unique_by(items: Iterable, key_func) -> list:
    seen = set()
    out = []
    for item in items:
        k = key_func(item)
        if k in seen:
            continue
        seen.add(k)
        out.append(item)
    return out


# ---------- 本地化排序（FR-08） ----------

_compare_string_ex = None


def _compare(a: str, b: str) -> int:
    """用 Windows 自身的区域排序规则比较两个字符串。

    Python 默认按码位排序，中文会排成「按 Unicode 编码」的顺序（基本等于乱序）。
    交给系统后 zh-CN 环境是按拼音排的，跟用户在资源管理器里看到的顺序一致。
    """
    global _compare_string_ex
    try:
        if _compare_string_ex is None:
            import ctypes
            from ctypes import wintypes

            kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
            fn = kernel32.CompareStringEx
            fn.restype = ctypes.c_int
            fn.argtypes = [wintypes.LPCWSTR, wintypes.DWORD,
                           wintypes.LPCWSTR, ctypes.c_int,
                           wintypes.LPCWSTR, ctypes.c_int,
                           ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
            _compare_string_ex = fn
        # 返回 1=小于 2=等于 3=大于；0 表示调用失败
        result = _compare_string_ex(None, 0, a, -1, b, -1, None, None, 0)
        return (result - 2) if result else 0
    except Exception:
        return (a > b) - (a < b)


def sort_by_locale(items, key_func=lambda x: x) -> list:
    """按系统区域规则排序（中文按拼音），返回新列表。

    用法：sort_by_locale(games, key_func=lambda g: g.name)
    """
    import functools

    def cmp(a, b) -> int:
        return _compare(str(key_func(a)), str(key_func(b)))

    return sorted(items, key=functools.cmp_to_key(cmp))
