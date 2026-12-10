"""FR-06 图标提取与缓存。

此 pywin32 构建缺失 SHIL_* / IImageList / SHGetFileInfo 导出，改用 ctypes 直调：

- `EnumResourceNamesW` + `FindResourceW` 读 RT_GROUP_ICON，得到这个 exe
  **真实提供**的图标尺寸清单（16/32/48/256…）。
- `PrivateExtractIconsW` 按指定尺寸提取，可以把 256×256 的大图标取出来
  （`ExtractIconExW` 只能给系统默认的 32/16，卡片上的图标必然发虚）。

AC-06.2「不出现 32×32 被放大冒充 256×256」的落实方式：
先看资源清单里有哪些尺寸，只请求清单里真实存在的最大一档；
清单里的尺寸全都小于 min_size 时直接放弃，宁可回退首字母占位。
"""

from __future__ import annotations

import ctypes
from ctypes import wintypes
import os
import struct

shell32 = ctypes.WinDLL("shell32", use_last_error=True)
user32 = ctypes.WinDLL("user32", use_last_error=True)
gdi32 = ctypes.WinDLL("gdi32", use_last_error=True)
kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)

# 显式声明签名，避免大句柄值被 Python int 截断
gdi32.DeleteObject.argtypes = [wintypes.HGDIOBJ]
gdi32.GetObjectW.argtypes = [wintypes.HGDIOBJ, ctypes.c_int, ctypes.c_void_p]
gdi32.GetDIBits.argtypes = [wintypes.HDC, wintypes.HBITMAP, wintypes.UINT, wintypes.UINT,
                             ctypes.c_void_p, ctypes.c_void_p, wintypes.UINT]
user32.DestroyIcon.argtypes = [wintypes.HICON]
user32.GetDC.argtypes = [wintypes.HWND]
user32.GetDC.restype = wintypes.HDC
gdi32.CreateCompatibleDC.argtypes = [wintypes.HDC]
gdi32.CreateCompatibleDC.restype = wintypes.HDC
# 不声明 ReleaseDC/DeleteDC 的 argtypes 时，HDC 是 64 位指针，
# 值一旦超过 32 位有符号范围，ctypes 会抛 OverflowError ——
# 被 _save_hicon 的 except 吞掉后表现为「文件写成功但返回 False」，非常难查。
gdi32.DeleteDC.argtypes = [wintypes.HDC]
user32.ReleaseDC.argtypes = [wintypes.HWND, wintypes.HDC]

user32.PrivateExtractIconsW.restype = wintypes.UINT
user32.PrivateExtractIconsW.argtypes = [
    wintypes.LPCWSTR, ctypes.c_int, ctypes.c_int, ctypes.c_int,
    ctypes.POINTER(wintypes.HICON), ctypes.POINTER(wintypes.UINT),
    wintypes.UINT, wintypes.UINT,
]

kernel32.LoadLibraryExW.restype = ctypes.c_void_p
kernel32.LoadLibraryExW.argtypes = [ctypes.c_wchar_p, ctypes.c_void_p, ctypes.c_ulong]
kernel32.FreeLibrary.argtypes = [ctypes.c_void_p]
kernel32.FindResourceW.restype = ctypes.c_void_p
kernel32.FindResourceW.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
kernel32.LoadResource.restype = ctypes.c_void_p
kernel32.LoadResource.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
kernel32.LockResource.restype = ctypes.c_void_p
kernel32.LockResource.argtypes = [ctypes.c_void_p]
_RES_PROC = ctypes.WINFUNCTYPE(wintypes.BOOL, ctypes.c_void_p,
                               ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p)
kernel32.EnumResourceNamesW.restype = wintypes.BOOL
kernel32.EnumResourceNamesW.argtypes = [ctypes.c_void_p, ctypes.c_void_p,
                                        _RES_PROC, ctypes.c_void_p]

RT_GROUP_ICON = 14
LOAD_LIBRARY_AS_IMAGE_RESOURCE = 0x00000020
MAX_ICON = 256
# 缓存格式版本：改动 BMP 结构或尺寸策略时递增，旧文件自然失效，不会被当成有效缓存复用
CACHE_VERSION = 2


class ICONINFO(ctypes.Structure):
    _fields_ = [
        ("fIcon", wintypes.BOOL),
        ("xHotspot", wintypes.DWORD),
        ("yHotspot", wintypes.DWORD),
        ("hbmMask", wintypes.HBITMAP),
        ("hbmColor", wintypes.HBITMAP),
    ]


class BITMAP(ctypes.Structure):
    _fields_ = [
        ("bmType", ctypes.c_long),
        ("bmWidth", ctypes.c_long),
        ("bmHeight", ctypes.c_long),
        ("bmWidthBytes", ctypes.c_long),
        ("bmPlanes", wintypes.WORD),
        ("bmBitsPixel", wintypes.WORD),
        ("bmBits", ctypes.c_void_p),
    ]


user32.GetIconInfo.argtypes = [wintypes.HICON, ctypes.POINTER(ICONINFO)]


def _icon_size(hicon) -> tuple[int, int]:
    info = ICONINFO()
    if not user32.GetIconInfo(hicon, ctypes.byref(info)):
        return (0, 0)
    bmp = BITMAP()
    ok = gdi32.GetObjectW(info.hbmColor, ctypes.sizeof(BITMAP), ctypes.byref(bmp))
    w, h = (int(bmp.bmWidth), int(bmp.bmHeight)) if ok else (0, 0)
    gdi32.DeleteObject(info.hbmMask)
    gdi32.DeleteObject(info.hbmColor)
    return (w, h)


def icon_resource_sizes(exe: str) -> list[int]:
    """读 RT_GROUP_ICON，返回该 exe 真实提供的图标边长（去重升序）。

    读不到（损坏、被占用、无资源）时返回空列表，由调用方决定降级策略。
    """
    sizes: set[int] = set()
    mod = kernel32.LoadLibraryExW(exe, None, LOAD_LIBRARY_AS_IMAGE_RESOURCE)
    if not mod:
        return []

    names: list[int] = []

    def collect(hmod, res_type, res_name, param):
        # 图标组 ID 通常是 101/102… 或 32512，必须逐个枚举，不能只试 1..N
        if res_name:
            names.append(res_name)
        return True

    callback = _RES_PROC(collect)
    try:
        kernel32.EnumResourceNamesW(mod, RT_GROUP_ICON, callback, None)
        for name in names:
            res = kernel32.FindResourceW(mod, name, RT_GROUP_ICON)
            if not res:
                continue
            ptr = kernel32.LockResource(kernel32.LoadResource(mod, res))
            if not ptr:
                continue
            head = ctypes.string_at(ptr, 6)
            count = int.from_bytes(head[4:6], "little")
            if count <= 0 or count > 64:
                continue
            for i in range(count):
                entry = ctypes.string_at(ptr + 6 + i * 14, 14)
                # bWidth/bHeight 为 0 表示 256
                sizes.add(entry[0] or MAX_ICON)
    except Exception:
        return sorted(sizes)
    finally:
        kernel32.FreeLibrary(mod)
    return sorted(sizes)


def _apply_mask_alpha(bits, hbm_mask, w: int, h: int, mem_dc) -> None:
    """图标位图常常没有 alpha 通道，透明信息只存在 AND 掩码里。

    把 1bpp 掩码合并进 alpha 通道（掩码位为 1 表示该像素透明），
    否则绘制出来会是一个带黑底的方块。
    """
    try:
        out = bytearray(bits.raw)
        if any(out[3::4]):
            return  # 图标自带 alpha，不覆盖
        stride = ((w + 31) // 32) * 4  # 1bpp 每行按 4 字节对齐
        mask_header = struct.pack("<IiiHHIIiiII", 40, w, h, 1, 1, 0, stride * h, 0, 0, 0, 0)
        mask_buf = ctypes.create_string_buffer(stride * h)
        if not gdi32.GetDIBits(mem_dc, hbm_mask, 0, h, mask_buf, mask_header, 0):
            for i in range(3, len(out), 4):
                out[i] = 255  # 拿不到掩码就当全不透明，至少不会整块消失
        else:
            mask = mask_buf.raw
            for y in range(h):
                row = mask[y * stride:(y + 1) * stride]
                base = y * w * 4
                for x in range(w):
                    transparent = (row[x >> 3] >> (7 - (x & 7))) & 1
                    out[base + x * 4 + 3] = 0 if transparent else 255
        bits.raw = bytes(out)
    except Exception:
        pass


def _save_hicon(hicon, path: str) -> bool:
    """把 HICON 保存为 32bpp BMP。

    清理阶段的异常不能把「已经写成功」的结论翻掉，所以写入结果单独记在
    ok_write 里，句柄释放统一放 finally。
    """
    hdc = None
    mem_dc = None
    info = ICONINFO()
    ok_write = False
    try:
        hdc = user32.GetDC(0)
        mem_dc = gdi32.CreateCompatibleDC(hdc)
        if not user32.GetIconInfo(hicon, ctypes.byref(info)):
            return False

        bmp = BITMAP()
        gdi32.GetObjectW(info.hbmColor, ctypes.sizeof(BITMAP), ctypes.byref(bmp))
        w, h = int(bmp.bmWidth), int(bmp.bmHeight)
        if w <= 0 or h <= 0:
            return False

        # BITMAPINFOHEADER：biHeight 用真实高度 h。写成 h*2 是旧式「彩色 DIB + AND 掩码」
        # 的语义，会让后续 LoadImage / GetDIBits 按双倍高度解析，图像被撑坏。
        header = struct.pack("<IiiHHIIiiII", 40, w, h, 1, 32, 0, w * h * 4, 0, 0, 0, 0)
        bits = ctypes.create_string_buffer(w * h * 4)
        gdi32.GetDIBits(mem_dc, info.hbmColor, 0, h, bits, header, 0)
        _apply_mask_alpha(bits, info.hbmMask, w, h, mem_dc)
        file_header = struct.pack("<2sIHHI", b"BM", 14 + 40 + len(bits), 0, 0, 14 + 40)
        with open(path, "wb") as f:
            f.write(file_header); f.write(header); f.write(bits.raw)
        ok_write = True
    except Exception:
        pass
    finally:
        for handle in (info.hbmMask, info.hbmColor):
            if handle:
                try:
                    gdi32.DeleteObject(handle)
                except Exception:
                    pass
        if mem_dc:
            try:
                gdi32.DeleteDC(mem_dc)
            except Exception:
                pass
        if hdc:
            try:
                user32.ReleaseDC(0, hdc)
            except Exception:
                pass
    return ok_write


def _extract_at(exe: str, size: int):
    """按指定边长提取一个 HICON，失败返回 0。调用方负责 DestroyIcon。"""
    hicon = wintypes.HICON()
    pid = wintypes.UINT()
    got = user32.PrivateExtractIconsW(exe, 0, size, size,
                                      ctypes.byref(hicon), ctypes.byref(pid), 1, 0)
    if not got or not hicon.value:
        return 0
    return hicon.value


def _extract_legacy(exe: str):
    """降级路径：资源清单读不到时用 ExtractIconExW（只给 32/16）。"""
    shell32.ExtractIconExW.restype = wintypes.UINT
    shell32.ExtractIconExW.argtypes = [
        wintypes.LPCWSTR, ctypes.c_int,
        ctypes.POINTER(wintypes.HICON), ctypes.POINTER(wintypes.HICON),
        wintypes.UINT,
    ]
    large = wintypes.HICON()
    small = wintypes.HICON()
    count = shell32.ExtractIconExW(exe, 0, ctypes.byref(large), ctypes.byref(small), 1)
    if count == 0:
        return []
    return [h for h in (large.value, small.value) if h]


def _cache_valid(cached: str, source: str) -> bool:
    """缓存是否仍然可用：文件存在、非空、且不比源文件旧。

    源 exe 被替换（重装/更新）后 mtime 会变新，这时必须重新提取，
    否则卡片上会一直显示旧图标。
    """
    try:
        if not os.path.isfile(cached) or os.path.getsize(cached) <= 54:
            return False
        return os.path.getmtime(cached) >= os.path.getmtime(source)
    except OSError:
        return False


def extract_icon(path: str, cache_dir: str, icon_id: str,
                 min_size: int = 48, use_cache: bool = True) -> str:
    """提取 exe 图标并缓存为 .bmp，返回缓存路径；失败返回 ''。

    min_size 默认 48：规格 AC-06.2 要求不小于 48×48。
    只请求资源清单里真实存在的最大一档，绝不请求大于清单的尺寸，
    这样不会出现「32×32 被放大冒充 256×256」。
    清单里最大只有 16/32 时按错误矩阵降级使用该尺寸，仍好过首字母占位。
    """
    if not path or not os.path.isfile(path):
        return ""

    out = os.path.join(cache_dir, f"icon_v{CACHE_VERSION}_{icon_id}.bmp")
    if use_cache and _cache_valid(out, path):
        return out

    saved = False
    sizes = icon_resource_sizes(path)
    if sizes:
        preferred = [s for s in sizes if s >= min_size]
        if preferred:
            target = min(max(preferred), MAX_ICON)
            hicon = _extract_at(path, target)
            if hicon:
                try:
                    w, h = _icon_size(hicon)
                    if w >= min_size and h >= min_size:
                        saved = _save_hicon(hicon, out)
                finally:
                    user32.DestroyIcon(hicon)  # 必须释放，防 GDI 泄漏（AC-06.3）
        elif max(sizes) >= 32:
            # 降级：这个 exe 只有小图标，按真实尺寸保存，不做放大
            hicon = _extract_at(path, max(sizes))
            if hicon:
                try:
                    saved = _save_hicon(hicon, out)
                finally:
                    user32.DestroyIcon(hicon)
    else:
        # 资源清单读不到：退回传统接口，仍然按真实尺寸把关
        pending = _extract_legacy(path)
        while pending:
            hicon = pending.pop(0)
            try:
                w, h = _icon_size(hicon)
                if w < min_size or h < min_size:
                    continue
                if _save_hicon(hicon, out):
                    saved = True
                    break
            finally:
                user32.DestroyIcon(hicon)
        for hicon in pending:
            try:
                user32.DestroyIcon(hicon)
            except Exception:
                pass

    return out if saved else ""


def prune_cache(cache_dir: str, keep: set[str]) -> int:
    """删掉不再被任何卡片引用的图标缓存（含旧版本命名的文件）。

    图标缓存是纯派生数据，重扫后条目消失就该回收，否则目录只增不减。
    """
    if not os.path.isdir(cache_dir):
        return 0
    kept = {os.path.normcase(os.path.abspath(p)) for p in keep if p}
    removed = 0
    try:
        for name in os.listdir(cache_dir):
            if not name.lower().startswith("icon") or not name.lower().endswith(".bmp"):
                continue
            full = os.path.abspath(os.path.join(cache_dir, name))
            if os.path.normcase(full) in kept:
                continue
            try:
                os.unlink(full)
                removed += 1
            except OSError:
                pass
    except OSError:
        return removed
    return removed
