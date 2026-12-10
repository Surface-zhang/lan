"""深色游戏工具风格主题与 GDI 绘制原语。

设计语言：深炭底 + 绿色强调 + 封面式卡片（参考 Mod 管理器类工具）
- 深灰蓝渐变画布（#181B20 → #111317），深色圆角卡片
- 侧栏 / 顶栏 / 详情用略亮的实色层近似玻璃
- 单一绿色强调色，低饱和但足够醒目
- 全部基于 Win32 GDI，无第三方依赖
"""

from __future__ import annotations

import ctypes
from ctypes import wintypes

import win32api
import win32con
import win32gui

# ---------- 配色（深色游戏工具风） ----------
CANVAS_TOP = win32api.RGB(24, 27, 32)         # #181B20
CANVAS_BOTTOM = win32api.RGB(17, 19, 23)      # #111317
CARD = win32api.RGB(35, 39, 46)               # #23272E 卡片
CARD_BORDER = win32api.RGB(54, 60, 70)        # #363C46
SHADOW = win32api.RGB(8, 10, 13)              # 近黑投影
GLASS = CARD                                  # 玻璃层底色（略亮于画布）
GLASS_BORDER = CARD_BORDER
TEXT = win32api.RGB(232, 235, 239)            # 近白
MUTED = win32api.RGB(139, 146, 156)           # #8B929C
ACCENT = win32api.RGB(52, 199, 89)            # #34C759 绿
ACCENT_SOFT = win32api.RGB(26, 54, 38)        # 强调色暗底（标签用）
DANGER = win32api.RGB(240, 108, 100)
SECONDARY = win32api.RGB(43, 48, 56)          # #2B3038 填充控件底
ACCENT_SOFT_2 = win32api.RGB(96, 220, 150)    # 悬停描边（亮绿）
SUCCESS = ACCENT
HAIRLINE = win32api.RGB(44, 49, 57)
LETTER_TILE = win32api.RGB(238, 240, 244)     # 无图标时的亮色字母块

# 玻璃不透明度（0-255）：克制，侧栏略实、顶栏更透
GLASS_ALPHA_SIDEBAR = 220
GLASS_ALPHA_TOP = 205
GLASS_ALPHA_DETAIL = 225

RADIUS_CARD = 14       # 卡片圆角直径
RADIUS_SMALL = 8       # 小控件圆角
RADIUS_COVER = 10      # 封面圆角

# ---------- GDI 原生函数 ----------
_gdi = ctypes.WinDLL("gdi32", use_last_error=True)
_msimg = ctypes.WinDLL("msimg32", use_last_error=True)


class _BLENDFUNCTION(ctypes.Structure):
    _fields_ = [
        ("BlendOp", ctypes.c_byte),
        ("BlendFlags", ctypes.c_byte),
        ("SourceConstantAlpha", ctypes.c_byte),
        ("AlphaFormat", ctypes.c_byte),
    ]


class _TRIVERTEX(ctypes.Structure):
    _fields_ = [
        ("x", wintypes.LONG), ("y", wintypes.LONG),
        ("Red", wintypes.USHORT), ("Green", wintypes.USHORT),
        ("Blue", wintypes.USHORT), ("Alpha", wintypes.USHORT),
    ]


class _GRADIENT_RECT(ctypes.Structure):
    _fields_ = [("UpperLeft", wintypes.ULONG), ("LowerRight", wintypes.ULONG)]


_gdi.RoundRect.restype = wintypes.BOOL
_gdi.RoundRect.argtypes = [wintypes.HDC, ctypes.c_int, ctypes.c_int,
                           ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int]
_msimg.AlphaBlend.restype = wintypes.BOOL
_msimg.AlphaBlend.argtypes = [
    wintypes.HDC, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
    wintypes.HDC, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
    _BLENDFUNCTION,
]
_msimg.GradientFill.restype = wintypes.BOOL
_msimg.GradientFill.argtypes = [
    wintypes.HDC, ctypes.POINTER(_TRIVERTEX), wintypes.ULONG,
    ctypes.c_void_p, wintypes.ULONG, wintypes.ULONG,
]


def _rgb_to_vertex(color: int) -> tuple[int, int, int]:
    return (color & 0xFF, (color >> 8) & 0xFF, (color >> 16) & 0xFF)


def fill_round(hdc, rect, color: int, radius: int = RADIUS_CARD) -> None:
    """圆角实心填充（不描边）。

    RoundRect 会顺着当前画笔描一圈边，默认画笔是黑色 ——
    不显式选 NULL_PEN 的话，每一块纯色圆角都会带一道黑边。
    """
    x0, y0, x1, y1 = [int(v) for v in rect]
    brush = win32gui.CreateSolidBrush(color)
    old_brush = win32gui.SelectObject(hdc, brush)
    null_pen = win32gui.GetStockObject(win32con.NULL_PEN)
    old_pen = win32gui.SelectObject(hdc, null_pen)
    try:
        _gdi.RoundRect(hdc, x0, y0, x1, y1, radius, radius)
    finally:
        win32gui.SelectObject(hdc, old_pen)
        win32gui.SelectObject(hdc, old_brush)
        win32gui.DeleteObject(brush)


def outline_round(hdc, rect, color: int, radius: int = RADIUS_CARD, width: int = 1) -> None:
    """圆角描边：NULL_BRUSH 填充 + 彩色画笔描边。"""
    x0, y0, x1, y1 = [int(v) for v in rect]
    pen = win32gui.CreatePen(win32con.PS_SOLID, max(1, width), color)
    null_brush = win32gui.GetStockObject(win32con.NULL_BRUSH)
    old_pen = win32gui.SelectObject(hdc, pen)
    old_brush = win32gui.SelectObject(hdc, null_brush)
    try:
        _gdi.RoundRect(hdc, x0, y0, x1, y1, radius, radius)
    finally:
        win32gui.SelectObject(hdc, old_pen)
        win32gui.SelectObject(hdc, old_brush)
        win32gui.DeleteObject(pen)


def gradient(hdc, rect, top_color: int, bottom_color: int) -> None:
    """垂直渐变填充（画布背景）。"""
    x0, y0, x1, y1 = [int(v) for v in rect]
    r0, g0, b0 = _rgb_to_vertex(top_color)
    r1, g1, b1 = _rgb_to_vertex(bottom_color)
    verts = (_TRIVERTEX * 2)(
        _TRIVERTEX(x0, y0, r0 << 8, g0 << 8, b0 << 8, 0),
        _TRIVERTEX(x1, y1, r1 << 8, g1 << 8, b1 << 8, 0),
    )
    grect = (_GRADIENT_RECT * 1)(_GRADIENT_RECT(0, 1))
    _msimg.GradientFill(hdc, verts, 2, ctypes.byref(grect), 1, 0x00000001)


def glass(hdc, rect, alpha: int = GLASS_ALPHA_SIDEBAR,
          color: int = GLASS, radius: int = 0) -> None:
    """玻璃质感层。

    说明：真正的 AlphaBlend 叠加层在 GDI 窗口 DC 上会出现透明穿透
    （桌面背景透出、卡片阴影变黑块）。因此这里用「不透明实色近似」：
    在深色渐变背景上，半透明亮层的视觉结果接近画布色与卡片色的中间值，
    配合边框即可获得分层观感，且无任何穿透问题。
    """
    x0, y0, x1, y1 = [int(v) for v in rect]
    # alpha 越高越接近卡片色；用 alpha 在画布色与卡片色之间线性插值
    base = CANVAS_BOTTOM
    ratio = min(1.0, max(0.0, alpha / 255.0)) * 0.9
    out = []
    for shift in (0, 8, 16):
        a = (base >> shift) & 0xFF
        b = (CARD >> shift) & 0xFF
        out.append(int(a + (b - a) * ratio))
    blend = win32api.RGB(out[0], out[1], out[2])
    if radius:
        fill_round(hdc, rect, blend, radius)
    else:
        brush = win32gui.CreateSolidBrush(blend)
        win32gui.FillRect(hdc, (x0, y0, x1, y1), brush)
        win32gui.DeleteObject(brush)


def soft_shadow(hdc, rect, radius: int = RADIUS_CARD) -> None:
    """卡片底部极轻的接触阴影：一条淡色圆角底边，不画完整轮廓，
    避免多个卡片的阴影底边连成横线。"""
    x0, y0, x1, y1 = [int(v) for v in rect]
    brush = win32gui.CreateSolidBrush(SHADOW)
    # 只覆盖卡片底部往外 2px 的一条窄带
    win32gui.FillRect(hdc, (x0 + 6, y1 - 1, x1 - 6, y1 + 2), brush)
    win32gui.DeleteObject(brush)


def card(hdc, rect, selected: bool = False, hover: bool = False) -> None:
    """一张完整的圆角卡片：投影 + 白底 + 边框（选中态橙色描边，悬停淡橙）。"""
    soft_shadow(hdc, rect)
    fill_round(hdc, rect, CARD, RADIUS_CARD)
    if selected:
        outline_round(hdc, rect, ACCENT, RADIUS_CARD, width=2)
    elif hover:
        outline_round(hdc, rect, ACCENT_SOFT_2, RADIUS_CARD, width=1)
    else:
        outline_round(hdc, rect, CARD_BORDER, RADIUS_CARD, width=1)



def pill(hdc, rect, filled: bool = False, accent: bool = False) -> None:
    """胶囊按钮：填充态或描边态。"""
    radius = (rect[3] - rect[1]) // 2
    if filled:
        fill_round(hdc, rect, ACCENT if accent else SECONDARY, radius)
    else:
        fill_round(hdc, rect, CARD, radius)
        outline_round(hdc, rect, CARD_BORDER, radius)


# ---------- 形状原语（图标用） ----------

class _POINT(ctypes.Structure):
    _fields_ = [("x", wintypes.LONG), ("y", wintypes.LONG)]


_gdi.Ellipse.restype = wintypes.BOOL
_gdi.Ellipse.argtypes = [wintypes.HDC, ctypes.c_int, ctypes.c_int,
                         ctypes.c_int, ctypes.c_int]
_gdi.Polygon.restype = wintypes.BOOL
_gdi.Polygon.argtypes = [wintypes.HDC, ctypes.POINTER(_POINT), ctypes.c_int]
_gdi.Polyline.restype = wintypes.BOOL
_gdi.Polyline.argtypes = [wintypes.HDC, ctypes.POINTER(_POINT), ctypes.c_int]
_gdi.MoveToEx.restype = wintypes.BOOL
_gdi.MoveToEx.argtypes = [wintypes.HDC, ctypes.c_int, ctypes.c_int, ctypes.c_void_p]
_gdi.LineTo.restype = wintypes.BOOL
_gdi.LineTo.argtypes = [wintypes.HDC, ctypes.c_int, ctypes.c_int]
_gdi.Arc.restype = wintypes.BOOL
_gdi.Arc.argtypes = [wintypes.HDC] + [ctypes.c_int] * 8
_gdi.CreateRoundRectRgn.restype = wintypes.HANDLE
_gdi.CreateRoundRectRgn.argtypes = [ctypes.c_int] * 6
_gdi.SelectClipRgn.restype = ctypes.c_int
_gdi.SelectClipRgn.argtypes = [wintypes.HDC, wintypes.HANDLE]
_gdi.SaveDC.restype = ctypes.c_int
_gdi.SaveDC.argtypes = [wintypes.HDC]
_gdi.RestoreDC.restype = wintypes.BOOL
_gdi.RestoreDC.argtypes = [wintypes.HDC, ctypes.c_int]
_gdi.DeleteObject.argtypes = [wintypes.HANDLE]


def clip_round(hdc, rect, radius: int = RADIUS_CARD) -> int:
    """把绘制区域裁剪成圆角矩形，返回 SaveDC 句柄供 unclip 恢复。"""
    x0, y0, x1, y1 = _ints(rect)
    saved = _gdi.SaveDC(hdc)
    rgn = _gdi.CreateRoundRectRgn(x0, y0, x1 + 1, y1 + 1, radius, radius)
    _gdi.SelectClipRgn(hdc, rgn)
    _gdi.DeleteObject(rgn)
    return saved


def unclip(hdc, saved: int) -> None:
    _gdi.RestoreDC(hdc, saved)


_gdi.CreateRectRgn.restype = wintypes.HANDLE
_gdi.CreateRectRgn.argtypes = [ctypes.c_int] * 4


def clip_rect(hdc, rect) -> int:
    """矩形裁剪（网格滚动区域用），返回值交给 unclip 恢复。"""
    x0, y0, x1, y1 = _ints(rect)
    saved = _gdi.SaveDC(hdc)
    rgn = _gdi.CreateRectRgn(x0, y0, x1, y1)
    _gdi.SelectClipRgn(hdc, rgn)
    _gdi.DeleteObject(rgn)
    return saved



def _ints(rect):
    return [int(v) for v in rect]


def ellipse(hdc, rect, color: int | None = None, fill: bool = True,
            width: int = 1) -> None:
    """椭圆：fill=True 实心，False 只描边。"""
    x0, y0, x1, y1 = _ints(rect)
    brush = win32gui.CreateSolidBrush(color) if fill else None
    pen = None if fill else win32gui.CreatePen(win32con.PS_SOLID, max(1, width), color)
    old_brush = win32gui.SelectObject(
        hdc, brush if brush else win32gui.GetStockObject(win32con.NULL_BRUSH))
    old_pen = win32gui.SelectObject(
        hdc, pen if pen else win32gui.GetStockObject(win32con.NULL_PEN))
    try:
        _gdi.Ellipse(hdc, x0, y0, x1, y1)
    finally:
        win32gui.SelectObject(hdc, old_pen)
        win32gui.SelectObject(hdc, old_brush)
        if brush:
            win32gui.DeleteObject(brush)
        if pen:
            win32gui.DeleteObject(pen)


def polygon(hdc, points, color: int, outline: int | None = None,
            width: int = 1) -> None:
    """实心多边形，outline 非空时同时描边。"""
    if not points:
        return
    arr = (_POINT * len(points))(*[_POINT(int(p[0]), int(p[1])) for p in points])
    brush = win32gui.CreateSolidBrush(color)
    pen = (win32gui.CreatePen(win32con.PS_SOLID, max(1, width), outline)
           if outline else win32gui.GetStockObject(win32con.NULL_PEN))
    old_brush = win32gui.SelectObject(hdc, brush)
    old_pen = win32gui.SelectObject(hdc, pen)
    try:
        _gdi.Polygon(hdc, arr, len(points))
    finally:
        win32gui.SelectObject(hdc, old_pen)
        win32gui.SelectObject(hdc, old_brush)
        win32gui.DeleteObject(brush)
        if outline:
            win32gui.DeleteObject(pen)


def line(hdc, p1, p2, color: int, width: int = 1) -> None:
    pen = win32gui.CreatePen(win32con.PS_SOLID, max(1, width), color)
    old = win32gui.SelectObject(hdc, pen)
    try:
        _gdi.MoveToEx(hdc, int(p1[0]), int(p1[1]), None)
        _gdi.LineTo(hdc, int(p2[0]), int(p2[1]))
    finally:
        win32gui.SelectObject(hdc, old)
        win32gui.DeleteObject(pen)


def polyline(hdc, points, color: int, width: int = 1) -> None:
    if len(points) < 2:
        return
    arr = (_POINT * len(points))(*[_POINT(int(p[0]), int(p[1])) for p in points])
    pen = win32gui.CreatePen(win32con.PS_SOLID, max(1, width), color)
    old = win32gui.SelectObject(hdc, pen)
    try:
        _gdi.Polyline(hdc, arr, len(points))
    finally:
        win32gui.SelectObject(hdc, old)
        win32gui.DeleteObject(pen)


# ---------- 图标：全部用几何图形画，不依赖字体与图标库 ----------

def icon(hdc, name: str, rect, color: int, width: int = 2) -> None:
    """在 rect 内画一个线性图标（原点左上，尺寸自适应）。"""
    x0, y0, x1, y1 = _ints(rect)
    w, h = x1 - x0, y1 - y0
    cx, cy = x0 + w // 2, y0 + h // 2
    s = min(w, h)

    if name == "library":
        # 2×2 圆角方块：游戏库
        gap = max(3, s // 6)
        cell = (s - gap) // 2
        for dx, dy in ((0, 0), (cell + gap, 0), (0, cell + gap), (cell + gap, cell + gap)):
            fill_round(hdc, (x0 + dx, y0 + dy, x0 + dx + cell, y0 + dy + cell),
                       color, max(2, cell // 3))

    elif name == "clock":
        ellipse(hdc, (x0 + 1, y0 + 1, x1 - 1, y1 - 1), color, fill=False, width=width)
        line(hdc, (cx, y0 + max(3, s // 5)), (cx, cy), color, width)
        line(hdc, (cx, cy), (cx + s // 5, cy + s // 7), color, width)

    elif name == "star":
        import math
        r = s / 2.0
        pts = []
        for i in range(10):
            ang = -math.pi / 2 + i * math.pi / 5
            rr = r if i % 2 == 0 else r * 0.44
            pts.append((cx + rr * math.cos(ang), cy + rr * math.sin(ang)))
        polygon(hdc, pts, color)

    elif name == "gear":
        # 圆环 + 向外伸出的四根齿，读起来更接近「设置」而不是太阳
        r = s * 0.28
        ellipse(hdc, (cx - r, cy - r, cx + r, cy + r), color, fill=False, width=width)
        outer = s / 2 - 1
        for dx, dy in ((0, -1), (0, 1), (-1, 0), (1, 0)):
            line(hdc, (cx + dx * r, cy + dy * r),
                 (cx + dx * outer, cy + dy * outer), color, width)

    elif name == "search":
        d = int(s * 0.62)
        ellipse(hdc, (x0 + 1, y0 + 1, x0 + 1 + d, y0 + 1 + d), color,
                fill=False, width=width)
        line(hdc, (x0 + 2 + d, y0 + 2 + d), (x1 - 2, y1 - 2), color, width + 1)

    elif name == "play":
        pts = [(x0 + w * 0.28, y0 + h * 0.16),
               (x1 - w * 0.14, cy),
               (x0 + w * 0.28, y1 - h * 0.16)]
        polygon(hdc, pts, color)

    elif name == "refresh":
        ellipse(hdc, (x0 + 1, y0 + 1, x1 - 1, y1 - 1), color, fill=False, width=width)
        # 右上角一个三角箭头缺口，读作「刷新」
        fill_round(hdc, (x1 - 5, y0 - 1, x1 + 2, y0 + 6), CANVAS_BOTTOM, 0)
        polygon(hdc, [(x1 - 6, y0 - 1), (x1 + 3, y0 - 1), (x1 - 2, y0 + 7)], color)

    elif name == "chevron":
        down = width > 0
        dy = 2 if down else -2
        polyline(hdc, [(x0 + 3, cy - dy), (cx, cy + dy), (x1 - 3, cy - dy)],
                 color, 2)

    elif name == "plus":
        line(hdc, (cx, y0 + 3), (cx, y1 - 3), color, width)
        line(hdc, (x0 + 3, cy), (x1 - 3, cy), color, width)


def soft_pair(seed: str) -> tuple[int, int]:
    """由名称派生一组低饱和的深色同色系渐变（封面底色）。"""
    import colorsys
    import zlib

    h = (zlib.crc32(str(seed).encode("utf-8")) % 360)
    top = colorsys.hsv_to_rgb(h / 360.0, 0.32, 0.34)
    bottom = colorsys.hsv_to_rgb(h / 360.0, 0.45, 0.17)
    to_rgb = lambda c: win32api.RGB(int(c[0] * 255), int(c[1] * 255), int(c[2] * 255))
    return to_rgb(top), to_rgb(bottom)


def lerp_color(c1: int, c2: int, t: float) -> int:
    """RGB 线性插值，用于把画布渐变拆成局部渐变（补画遮挡带用）。"""
    t = max(0.0, min(1.0, t))
    out = []
    for shift in (0, 8, 16):
        a = (c1 >> shift) & 0xFF
        b = (c2 >> shift) & 0xFF
        out.append(int(a + (b - a) * t))
    return win32api.RGB(out[0], out[1], out[2])


def gradient_round(hdc, rect, top_color: int, bottom_color: int,
                   radius: int = RADIUS_CARD) -> None:
    """圆角渐变块：先用圆角区域裁剪，再铺满渐变。"""
    saved = clip_round(hdc, rect, radius)
    try:
        gradient(hdc, rect, top_color, bottom_color)
    finally:
        unclip(hdc, saved)

