"""Win32 原生主界面（FR-07 / FR-08 / FR-10）。

零第三方 GUI 依赖，直接用 win32gui + GDI 自绘。

版式（miuix 风格）：
    左侧导航（图标 + 文字，选中为白卡 + 橙条）/ 顶部工具条（搜索胶囊、来源筛选片、
    排序片、圆形刷新钮）/ 中央自适应网格卡片 / 右侧详情面板 / 底部状态栏。

设计约定：
- 除搜索框这个必须接收键盘输入的 Edit 控件外，**不放置任何原生控件**，
  筛选、排序、刷新、按钮全部自绘 —— 系统 ComboBox / Button 的灰色外观
  和整体设计语言冲突，是之前界面显得简陋的主因。
- 所有可点区域登记到 self._hit，命中测试、悬停高亮、手型光标共用一份数据。
"""

from __future__ import annotations

import ctypes
import os
import threading
from ctypes import wintypes

import win32api
import win32con
import win32gui

from . import theme
from .models import Game, ScanError
from .store import GameStore
from .util import format_size, is_path_prefix, normalize_path, sort_by_locale

NAV_ITEMS = [("游戏库", "library"), ("最近", "clock"), ("收藏", "star"), ("设置", "gear")]
# 来源显示文案：按平台名书写，本地用中文
SOURCE_LABELS = {"steam": "Steam", "epic": "Epic", "wegame": "WeGame", "local": "本地"}
# 来源筛选片
FILTERS = [("all", "全部"), ("steam", "Steam"), ("epic", "Epic"), ("local", "本地")]
# 排序维度（点击排序片循环切换）
SORTS = [("recent", "最近启动"), ("name", "名称"), ("source", "来源"), ("size", "体积")]
# provider 显示名（FR-12 刷新面板逐条列出）
PROVIDER_LABELS = {
    "steam": "Steam 库",
    "epic": "Epic 库",
    "local-shortcut": "桌面 / 开始菜单快捷方式",
    "local-registry": "注册表卸载项",
}
# 面板里的固定显示顺序（进度事件到达顺序取决于线程调度，不可依赖）
PROVIDER_ORDER = ["steam", "epic", "local-shortcut", "local-registry"]

NAV_W = 136
TOP_H = 64
STATUS_H = 40
DETAIL_W = 320
CARD_H = 172
CARD_MIN_W = 196
CARD_GAP = 16
PAD = 20

COLOR_BG = theme.CANVAS_BOTTOM
COLOR_CARD = theme.CARD
COLOR_BORDER = theme.CARD_BORDER
COLOR_TEXT = theme.TEXT
COLOR_MUTED = theme.MUTED
COLOR_ACCENT = theme.ACCENT
COLOR_NAV = theme.SECONDARY
COLOR_WHITE = win32api.RGB(255, 255, 255)
COLOR_WARN = theme.DANGER

# ---------- DPI ----------
# 高 DPI 屏上如果不声明感知，Windows 会把整个窗口按位图放大：
# 文字和图标全部发虚，观感直接掉一个档次。
# 这里声明「每显示器感知」，再用 GDI 各向异性映射让所有绘制自动按 DPI 缩放，
# 布局代码继续用 96 DPI 的逻辑坐标，不必到处乘系数。
_gdi_ext = ctypes.WinDLL("gdi32", use_last_error=True)
_gdi_ext.SetMapMode.argtypes = [wintypes.HDC, ctypes.c_int]
_gdi_ext.SetWindowExtEx.argtypes = [wintypes.HDC, ctypes.c_int, ctypes.c_int,
                                    ctypes.c_void_p]
_gdi_ext.SetViewportExtEx.argtypes = [wintypes.HDC, ctypes.c_int, ctypes.c_int,
                                      ctypes.c_void_p]
MM_ANISOTROPIC = 8


def _enable_dpi_awareness() -> None:
    try:
        ctypes.WinDLL("shcore").SetProcessDpiAwareness(2)  # PER_MONITOR_DPI_AWARE
        return
    except Exception:
        pass
    try:
        ctypes.WinDLL("user32").SetProcessDPIAware()
    except Exception:
        pass


def _screen_dpi() -> int:
    """系统 DPI。pywin32 没导出 GetDeviceCaps，直接用 ctypes 调。"""
    try:
        u = ctypes.WinDLL("user32")
        u.GetDpiForSystem.restype = ctypes.c_uint
        u.GetDpiForSystem.argtypes = []
        dpi = int(u.GetDpiForSystem())
        if dpi:
            return dpi
    except Exception:
        pass
    try:
        u = ctypes.WinDLL("user32")
        g = ctypes.WinDLL("gdi32")
        u.GetDC.restype = wintypes.HDC
        u.GetDC.argtypes = [wintypes.HWND]
        u.ReleaseDC.argtypes = [wintypes.HWND, wintypes.HDC]
        g.GetDeviceCaps.restype = ctypes.c_int
        g.GetDeviceCaps.argtypes = [wintypes.HDC, ctypes.c_int]
        hdc = u.GetDC(None)
        try:
            return int(g.GetDeviceCaps(hdc, 88)) or 96   # LOGPIXELSX
        finally:
            u.ReleaseDC(None, hdc)
    except Exception:
        return 96


# DPI 现状（重要，别再踩）：
# 尝试过「声明 per-monitor 感知 + GDI 各向异性映射自动缩放」，在这台 200% 缩放的
# 机器上出现窗口被系统二次缩放、视口映射又叠加一次的问题（内容被压到一角、列数错乱），
# 排查成本高于收益，因此回退为 1:1 渲染：交给系统整体缩放，观感略软但布局绝对可靠。
# 以后若重做，必须同时处理三处：CreateWindowEx 尺寸、MM_ANISOTROPIC 映射、鼠标坐标换算。
# 探测与映射代码保留在 _screen_dpi() / _on_paint 里，打开这个开关即可启用。
ENABLE_DPI_SCALING = False
if ENABLE_DPI_SCALING:
    _enable_dpi_awareness()


class _TRACKMOUSEEVENT(ctypes.Structure):
    _fields_ = [("cbSize", ctypes.c_uint32), ("dwFlags", ctypes.c_uint32),
                ("hwndTrack", ctypes.c_void_p), ("dwHoverTime", ctypes.c_uint32)]


# pywin32 精简版导出了 SetTimer 却没导出可用签名，直接走 user32
_u32 = ctypes.WinDLL("user32", use_last_error=True)
_u32.SetTimer.restype = ctypes.c_size_t
_u32.SetTimer.argtypes = [wintypes.HWND, ctypes.c_size_t, ctypes.c_uint, ctypes.c_void_p]
_u32.KillTimer.restype = wintypes.BOOL
_u32.KillTimer.argtypes = [wintypes.HWND, ctypes.c_size_t]


class MainWindow:
    def __init__(self, store: GameStore, on_scan, on_launch):
        self.store = store
        self.on_scan = on_scan
        self.on_launch = on_launch

        self.games: list[Game] = []
        self.errors: list[ScanError] = []
        self.query = ""
        self.source_filter = "all"
        self.nav = "游戏库"
        self.sort_key = "recent"
        self.selected: Game | None = None
        self.show_more = False
        self.launch_state = "idle"
        self.launch_msg = ""
        self.status_msg = "就绪"
        self.scanning = False
        self.scan_order: list[str] = []
        self.scan_detail: dict[str, dict] = {}
        self.scan_panel_visible = False

        # 所有可点区域：token -> rect。token 形如 ("card", id) / ("chip", "steam")
        self._hit: dict[tuple, tuple[int, int, int, int]] = {}
        self._hover: tuple | None = None
        self._tracking = False

        self.hwnd = None
        self._pending: list = []
        # 96 DPI 逻辑坐标 → 物理像素的比例（所有布局仍按逻辑坐标写）
        self.scale = (max(1.0, _screen_dpi() / 96.0)
                      if ENABLE_DPI_SCALING else 1.0)
        # 搜索框完全自绘：不放置 Edit 子控件，输入、光标、清除键都自己处理，
        # 这样整个界面没有任何原生控件，滚轮/焦点也不会被某个子窗口截走。
        self.search_focus = False
        self.caret_on = True
        self.scroll = 0

        self._register()
        self._create()

    # ---------- 窗口 ----------

    def _register(self):
        wnd_class = win32gui.WNDCLASS()
        wnd_class.style = win32con.CS_HREDRAW | win32con.CS_VREDRAW
        wnd_class.lpfnWndProc = self._wndproc
        wnd_class.hInstance = win32gui.GetModuleHandle(None)
        wnd_class.hIcon = 0
        wnd_class.hCursor = win32gui.LoadCursor(0, win32con.IDC_ARROW)
        wnd_class.hbrBackground = win32gui.CreateSolidBrush(COLOR_BG)
        wnd_class.lpszMenuName = ""
        wnd_class.lpszClassName = "LanLauncherMain"
        try:
            win32gui.RegisterClass(wnd_class)
        except win32gui.error:
            pass

    def _create(self):
        s = self.scale
        self.hwnd = win32gui.CreateWindowEx(
            0, "LanLauncherMain", "Lan Launcher",
            win32con.WS_OVERLAPPEDWINDOW | win32con.WS_VISIBLE,
            int(90 * s), int(60 * s), int(1180 * s), int(780 * s),
            0, 0, win32gui.GetModuleHandle(None), None,
        )

    @staticmethod
    def _search_rect(w: int):
        return (NAV_W + PAD, 14, NAV_W + PAD + 316, 52)

    def _child(self, cls, text, style, x, y, w, h):
        return win32gui.CreateWindowEx(
            0, cls, text, style, x, y, w, h,
            self.hwnd, None, win32gui.GetModuleHandle(None), None,
        )

    # ---------- 消息处理 ----------

    def _wndproc(self, hwnd, msg, wparam, lparam):
        if msg == win32con.WM_APP + 1:
            while self._pending:
                try:
                    self._pending.pop(0)()
                except Exception:
                    import traceback
                    traceback.print_exc()
            return 0
        if msg == win32con.WM_SIZE:
            win32gui.InvalidateRect(hwnd, None, True)
            return 0
        if msg == win32con.WM_PAINT:
            self._on_paint()
            return 0
        if msg == win32con.WM_MOUSEMOVE:
            self._on_mouse_move(int(win32api.LOWORD(lparam) / self.scale),
                                int(win32api.HIWORD(lparam) / self.scale))
            return 0
        if msg == win32con.WM_MOUSELEAVE:
            self._tracking = False
            if self._hover is not None:
                self._hover = None
                win32gui.InvalidateRect(hwnd, None, True)
            return 0
        if msg == win32con.WM_MOUSEWHEEL:
            # 不要用 win32api.HIWORD：它在大数上会抛 OverflowError。
            # 这里自己取高字，并把 0xFF88 之类的补码还原成负数。
            raw = (int(wparam) >> 16) & 0xFFFF
            delta = raw - 0x10000 if raw >= 0x8000 else raw
            self._scroll_by(-delta // 120 * 78)
            return 0
        if msg == win32con.WM_SETCURSOR:
            if win32api.LOWORD(lparam) == win32con.HTCLIENT and self._hover:
                win32gui.SetCursor(win32gui.LoadCursor(0, win32con.IDC_HAND))
                return 1
            return win32gui.DefWindowProc(hwnd, msg, wparam, lparam)
        if msg == win32con.WM_LBUTTONDOWN:
            self._on_click(int(win32api.LOWORD(lparam) / self.scale),
                           int(win32api.HIWORD(lparam) / self.scale))
            return 0
        if msg == win32con.WM_CHAR:
            if self.search_focus:
                self._on_char(wparam)
                return 0
        if msg == win32con.WM_KEYDOWN:
            if self.search_focus and wparam == win32con.VK_RETURN:
                if self.selected:
                    self.start_launch()
                return 0
            if self.search_focus and wparam == 0x56 and win32api.GetKeyState(win32con.VK_CONTROL) < 0:
                self._paste()
                return 0
        if msg == win32con.WM_TIMER and wparam == 1:
            self.caret_on = not self.caret_on
            if self.search_focus:
                win32gui.InvalidateRect(hwnd, None, False)
            return 0
        if msg == win32con.WM_CLOSE:
            win32gui.DestroyWindow(hwnd)
            return 0
        if msg == win32con.WM_DESTROY:
            _u32.KillTimer(int(hwnd), 1)
            win32gui.PostQuitMessage(0)
            return 0
        return win32gui.DefWindowProc(hwnd, msg, wparam, lparam)

    # ---------- 搜索输入 ----------

    def _on_char(self, code: int):
        if code == 8:            # 退格
            self.query = self.query[:-1]
        elif code == 27:         # Esc 清空并失焦
            self.query = ""
            self._set_search_focus(False)
            return
        elif code == 13:
            return
        elif code >= 32:
            self.query += chr(code)
        else:
            return
        self.caret_on = True
        win32gui.InvalidateRect(self.hwnd, None, True)

    def _paste(self):
        try:
            import win32clipboard
            win32clipboard.OpenClipboard()
            try:
                text = win32clipboard.GetClipboardData()
            finally:
                win32clipboard.CloseClipboard()
            self.query += str(text).replace("\r", " ").replace("\n", " ")[:80]
            win32gui.InvalidateRect(self.hwnd, None, True)
        except Exception:
            pass

    def _set_search_focus(self, value: bool):
        if self.search_focus == value:
            return
        self.search_focus = value
        self.caret_on = True
        if value:
            _u32.SetTimer(int(self.hwnd), 1, 530, None)
        else:
            _u32.KillTimer(int(self.hwnd), 1)
        win32gui.InvalidateRect(self.hwnd, None, True)

    # ---------- 滚动 ----------

    def _scroll_by(self, delta: int):
        max_scroll = self._max_scroll(win32gui.GetClientRect(self.hwnd))
        new = max(0, min(max_scroll, self.scroll + delta))
        if new != self.scroll:
            self.scroll = new
            win32gui.InvalidateRect(self.hwnd, None, True)

    def _grid_metrics(self, client):
        w = int(client[2] / self.scale)
        h = int(client[3] / self.scale)
        gw = w - NAV_W - DETAIL_W - 2 * PAD
        gh = h - TOP_H - STATUS_H - 2 * PAD
        return gw, gh

    def _max_scroll(self, client) -> int:
        if self.nav == "设置":
            return 0
        gw, gh = self._grid_metrics(client)
        layout_w = gw - 10
        cols = max(1, int((layout_w + CARD_GAP) // (CARD_MIN_W + CARD_GAP)))
        rows = (len(self._visible_games()) + cols - 1) // cols
        content = rows * (CARD_H + CARD_GAP) - CARD_GAP
        return max(0, content - gh)


    def _on_mouse_move(self, x, y):
        if not self._tracking:
            tme = _TRACKMOUSEEVENT(ctypes.sizeof(_TRACKMOUSEEVENT), 0x02,
                                   int(self.hwnd or 0), 0)
            try:
                ctypes.WinDLL("user32").TrackMouseEvent(ctypes.byref(tme))
                self._tracking = True
            except Exception:
                pass
        token = self._hit_test(x, y)
        if token != self._hover:
            self._hover = token
            win32gui.InvalidateRect(self.hwnd, None, True)

    def _hit_test(self, x, y):
        # 后登记的在上层（星星盖在卡片上），所以倒序命中
        for token, rect in reversed(list(self._hit.items())):
            if rect[0] <= x <= rect[2] and rect[1] <= y <= rect[3]:
                return token
        return None

    def _on_click(self, x, y):
        token = self._hit_test(x, y)
        if token is None:
            self._set_search_focus(False)
            return
        kind, key = token
        if kind not in ("search", "search_clear"):
            self._set_search_focus(False)
        if kind == "search":
            self._set_search_focus(True)
        elif kind == "search_clear":
            self.query = ""
            self._set_search_focus(True)
        elif kind == "nav":
            self.nav = key
            self.selected = None
            self.scroll = 0
            self._set_search_focus(False)
            win32gui.InvalidateRect(self.hwnd, None, True)
        elif kind == "card":
            g = self.store.get(key) or next((g for g in self.games if g.id == key), None)
            if g:
                self.selected = g
                self.show_more = False
                win32gui.InvalidateRect(self.hwnd, None, True)
        elif kind == "star":
            g = self.store.get(key)
            if g:
                self.selected = g
                self.store.set_favorite(key, not g.is_favorite)
                self.status_msg = "已取消收藏" if g.is_favorite else "已收藏"
                self._refresh_from_store()
        elif kind == "filter":
            self.source_filter = key
            self.scroll = 0
            win32gui.InvalidateRect(self.hwnd, None, True)
        elif kind == "sort":
            self._cycle_sort()
        elif kind == "refresh":
            self.start_scan()
        elif kind == "scan_panel":
            self.scan_panel_visible = False
            win32gui.InvalidateRect(self.hwnd, None, True)
        elif kind == "errors":
            from .dialogs import LogDialog
            LogDialog(self.errors).show()
        elif kind == "open_dir":
            if self.selected and self.selected.install_dir:
                try:
                    os.startfile(self.selected.install_dir)
                except OSError as exc:
                    self.status_msg = f"打开目录失败：{exc}"
                    win32gui.InvalidateRect(self.hwnd, None, True)
        elif kind == "more":
            self.show_more = not self.show_more
            win32gui.InvalidateRect(self.hwnd, None, True)
        elif kind == "launch":
            self.start_launch()
        elif kind == "favorite":
            self.toggle_favorite()
        elif kind == "edit":
            self.start_edit()
        elif kind == "delete":
            self.start_delete()
        elif kind == "add_game":
            self.start_add_game()

    def _cycle_sort(self):
        keys = [k for k, _ in SORTS]
        idx = (keys.index(self.sort_key) + 1) % len(keys) if self.sort_key in keys else 0
        self.sort_key = keys[idx]
        if self.sort_key == "size":
            self.start_compute_sizes()
        win32gui.InvalidateRect(self.hwnd, None, True)

    # ---------- GDI 辅助 ----------

    def _fill(self, hdc, rect, color):
        brush = win32gui.CreateSolidBrush(color)
        try:
            win32gui.FillRect(hdc, tuple(int(v) for v in rect), brush)
        finally:
            win32gui.DeleteObject(brush)

    def _line(self, hdc, rect, color):
        self._fill(hdc, rect, color)

    @staticmethod
    def _wrap_path(text: str, max_w: int, size: int = 11, per_char: float = 6.0) -> list[str]:
        """把长路径按可用宽度折成多行，优先在反斜杠/斜杠处断开。"""
        text = str(text)
        limit = max(8, int(max_w / per_char))
        if len(text) <= limit:
            return [text]
        lines: list[str] = []
        rest = text
        while len(rest) > limit:
            cut = max(rest.rfind("\\", 0, limit + 1), rest.rfind("/", 0, limit + 1))
            if cut < limit // 2:
                cut = limit
            else:
                cut += 1
            lines.append(rest[:cut])
            rest = rest[cut:]
        if rest:
            lines.append(rest)
        return lines

    @staticmethod
    def _make_font(size=12, bold=False):
        lf = win32gui.LOGFONT()
        lf.lfHeight = int(size * 1.35)
        lf.lfWeight = 600 if bold else 400
        lf.lfCharSet = win32con.DEFAULT_CHARSET
        lf.lfOutPrecision = win32con.OUT_DEFAULT_PRECIS
        lf.lfClipPrecision = win32con.CLIP_DEFAULT_PRECIS
        lf.lfQuality = win32con.CLEARTYPE_QUALITY
        lf.lfPitchAndFamily = win32con.DEFAULT_PITCH | win32con.FF_DONTCARE
        lf.lfFaceName = "Microsoft YaHei UI"
        return win32gui.CreateFontIndirect(lf)

    def _measure(self, hdc, text, size=12, bold=False) -> int:
        font = self._make_font(size, bold)
        old = win32gui.SelectObject(hdc, font)
        try:
            return win32gui.GetTextExtentPoint32(hdc, str(text))[0]
        finally:
            win32gui.SelectObject(hdc, old)
            win32gui.DeleteObject(font)

    def _text(self, hdc, text, x, y, color, size=12, bold=False, max_w=600,
              wrap=False, lines=1, align="left"):
        font = self._make_font(size, bold)
        old = win32gui.SelectObject(hdc, font)
        old_color = win32gui.SetTextColor(hdc, color)
        old_bk = win32gui.SetBkMode(hdc, win32con.TRANSPARENT)
        try:
            rect = (int(x), int(y), int(x) + int(max_w), int(y) + int(size * 2))
            flags = win32con.DT_SINGLELINE | win32con.DT_END_ELLIPSIS | win32con.DT_NOPREFIX
            flags |= {"left": win32con.DT_LEFT, "center": win32con.DT_CENTER,
                      "right": win32con.DT_RIGHT}.get(align, win32con.DT_LEFT)
            if wrap:
                rect = (int(x), int(y), int(x) + int(max_w),
                        int(y) + int(size * 1.9 * max(1, lines)))
                flags = win32con.DT_LEFT | win32con.DT_WORDBREAK | win32con.DT_NOPREFIX
            win32gui.DrawText(hdc, str(text), -1, rect, flags)
        finally:
            win32gui.SetBkMode(hdc, old_bk)
            win32gui.SetTextColor(hdc, old_color)
            win32gui.SelectObject(hdc, old)
            win32gui.DeleteObject(font)

    @staticmethod
    def _draw_bitmap(hdc, path: str, rect) -> bool:
        """把缓存的图标 BMP 缩放绘制到矩形区域，返回是否成功。

        三个坑，缺一个就画不出来：
        1. LoadImageW 必须带 LR_LOADFROMFILE，否则按资源名查找（错误 1814）。
        2. 所有 GDI 函数都要声明 argtypes —— 不声明时 64 位句柄会被截断成
           32 位，SelectObject 直接失败。
        3. 源尺寸用 GetObject 读实际宽高，不能写死 32×32。
        """
        try:
            from ctypes import wintypes as wt

            class BITMAP(ctypes.Structure):
                _fields_ = [
                    ("bmType", wt.LONG), ("bmWidth", wt.LONG),
                    ("bmHeight", wt.LONG), ("bmWidthBytes", wt.LONG),
                    ("bmPlanes", wt.WORD), ("bmBitsPixel", wt.WORD),
                    ("bmBits", wt.LPVOID),
                ]

            class BLENDFUNCTION(ctypes.Structure):
                _fields_ = [("BlendOp", ctypes.c_ubyte),
                            ("BlendFlags", ctypes.c_ubyte),
                            ("SourceConstantAlpha", ctypes.c_ubyte),
                            ("AlphaFormat", ctypes.c_ubyte)]

            u = ctypes.WinDLL("user32", use_last_error=True)
            g = ctypes.WinDLL("gdi32", use_last_error=True)

            u.LoadImageW.restype = wt.HANDLE
            u.LoadImageW.argtypes = [wt.HINSTANCE, wt.LPCWSTR, wt.UINT,
                                     ctypes.c_int, ctypes.c_int, wt.UINT]
            g.CreateCompatibleDC.restype = wt.HDC
            g.CreateCompatibleDC.argtypes = [wt.HDC]
            g.SelectObject.restype = wt.HGDIOBJ
            g.SelectObject.argtypes = [wt.HDC, wt.HGDIOBJ]
            g.GetObjectW.restype = ctypes.c_int
            g.GetObjectW.argtypes = [wt.HGDIOBJ, ctypes.c_int, ctypes.c_void_p]
            g.DeleteObject.argtypes = [wt.HGDIOBJ]
            g.DeleteDC.argtypes = [wt.HDC]
            g.SetStretchBltMode.restype = ctypes.c_int
            g.SetStretchBltMode.argtypes = [wt.HDC, ctypes.c_int]
            g.SetBrushOrgEx.argtypes = [wt.HDC, ctypes.c_int, ctypes.c_int, ctypes.c_void_p]
            g.StretchBlt.restype = wt.BOOL
            g.StretchBlt.argtypes = [wt.HDC, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                                     ctypes.c_int, wt.HDC, ctypes.c_int, ctypes.c_int,
                                     ctypes.c_int, ctypes.c_int, wt.DWORD]

            LR_LOADFROMFILE = 0x00000010
            hbmp = u.LoadImageW(None, path, 0, 0, 0, LR_LOADFROMFILE)
            if not hbmp:
                return False

            info = BITMAP()
            g.GetObjectW(hbmp, ctypes.sizeof(BITMAP), ctypes.byref(info))
            src_w = info.bmWidth or 32
            src_h = info.bmHeight or 32

            mem = g.CreateCompatibleDC(hdc)
            old = g.SelectObject(mem, hbmp)
            x0, y0, x1, y1 = [int(v) for v in rect]
            old_mode = g.SetStretchBltMode(hdc, 4)  # HALFTONE
            g.SetBrushOrgEx(hdc, 0, 0, None)

            drawn = False
            try:
                msimg = ctypes.WinDLL("msimg32")
                msimg.AlphaBlend.restype = wt.BOOL
                msimg.AlphaBlend.argtypes = [
                    wt.HDC, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                    wt.HDC, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                    ctypes.POINTER(BLENDFUNCTION),
                ]
                blend = BLENDFUNCTION(0, 0, 255, 1)
                drawn = bool(msimg.AlphaBlend(hdc, x0, y0, x1 - x0, y1 - y0,
                                              mem, 0, 0, src_w, src_h,
                                              ctypes.byref(blend)))
            except Exception:
                drawn = False

            if not drawn:
                g.StretchBlt(hdc, x0, y0, x1 - x0, y1 - y0,
                             mem, 0, 0, src_w, src_h, 0x00CC0020)
            if old_mode:
                g.SetStretchBltMode(hdc, old_mode)
            g.SelectObject(mem, old)
            g.DeleteDC(mem)
            g.DeleteObject(hbmp)
            return True
        except Exception:
            return False

    # ---------- 绘制入口 ----------

    def _on_paint(self):
        hdc, paint_struct = win32gui.BeginPaint(self.hwnd)
        try:
            rc = win32gui.GetClientRect(self.hwnd)
            # 物理像素 → 逻辑坐标：下面的布局全部按 96 DPI 书写
            w = int(rc[2] / self.scale)
            h = int(rc[3] / self.scale)
            dpi = int(96 * self.scale)
            _gdi_ext.SetMapMode(hdc, MM_ANISOTROPIC)
            _gdi_ext.SetWindowExtEx(hdc, 96, 96, None)
            _gdi_ext.SetViewportExtEx(hdc, dpi, dpi, None)
            self._hit = {}

            theme.gradient(hdc, (0, 0, w, h), theme.CANVAS_TOP, theme.CANVAS_BOTTOM)

            # 内容先画、框架后画：滚动时卡片会越过内容区边界，
            # 靠「后画的侧栏/工具条/详情/状态栏」把它们盖住，
            # 比只依赖 SetClipRgn 更可靠（窗口 DC 上的裁剪区并不可靠）。
            visible = self._visible_games()
            detail_args = None
            if self.nav == "设置":
                self._draw_settings(hdc, NAV_W + PAD, TOP_H + PAD,
                                    w - NAV_W - 2 * PAD, h - TOP_H - STATUS_H - 2 * PAD)
            else:
                gx = NAV_W + PAD
                gy = TOP_H + PAD
                band_top = gy          # 补画带只到内容区顶部，不能盖住扫描面板
                gw = w - NAV_W - DETAIL_W - 2 * PAD
                gh = h - TOP_H - STATUS_H - 2 * PAD
                if self.scan_panel_visible and self.scan_order:
                    used = self._draw_scan_panel(hdc, gx, gy, gw)
                    gy += used + 14
                    gh -= used + 14
                self._draw_grid(hdc, gx, gy, gw, gh, visible)
                # 滚动时卡片会越出内容区上下边界，「后画的框架」不一定盖得住
                # 上下的留白带 —— 这里按画布渐变把这两条带子补画回去。
                self._repaint_band(hdc, (NAV_W, TOP_H, w, band_top), h)
                self._repaint_band(hdc, (NAV_W, gy + gh, w, h - STATUS_H), h)
                detail_args = (w - DETAIL_W, TOP_H, DETAIL_W,
                               h - STATUS_H - TOP_H, w, h)

            self._draw_sidebar(hdc, w, h)
            self._draw_topbar(hdc, w)
            if detail_args:
                dx, dy, dw, dh, _, _ = detail_args
                theme.glass(hdc, (dx, dy, w, h - STATUS_H), theme.GLASS_ALPHA_DETAIL)
                self._line(hdc, (dx, dy, dx + 1, h - STATUS_H), theme.GLASS_BORDER)
                self._draw_detail(hdc, dx, dy, dw, dh, w, h)
            self._draw_status(hdc, w, h, len(visible))
        finally:
            win32gui.EndPaint(self.hwnd, paint_struct)

    # ---------- 侧栏 ----------

    def _draw_sidebar(self, hdc, w, h):
        theme.glass(hdc, (0, 0, NAV_W, h), theme.GLASS_ALPHA_SIDEBAR)
        self._line(hdc, (NAV_W - 1, 0, NAV_W, h), theme.GLASS_BORDER)

        # 品牌区：橙色圆角方块 + 两行字
        logo = (18, 20, 54, 56)
        theme.fill_round(hdc, logo, theme.ACCENT, 12)
        self._text(hdc, "L", logo[0] + 11, logo[1] + 4, COLOR_WHITE, 19, bold=True)
        self._text(hdc, "Lan", 64, 24, COLOR_TEXT, 14, bold=True, max_w=NAV_W - 70)
        self._text(hdc, "Launcher", 64, 42, COLOR_MUTED, 10, max_w=NAV_W - 70)

        y = 92
        for label, icon_name in NAV_ITEMS:
            rect = (12, y, NAV_W - 12, y + 44)
            active = label == self.nav
            hovered = self._hover == ("nav", label)
            if active:
                theme.fill_round(hdc, rect, COLOR_CARD, 12)
                theme.outline_round(hdc, rect, theme.HAIRLINE, 12)
                theme.fill_round(hdc, (rect[0], rect[1] + 12,
                                       rect[0] + 3, rect[3] - 12), COLOR_ACCENT, 2)
            elif hovered:
                theme.fill_round(hdc, rect, theme.SECONDARY, 12)
            theme.icon(hdc, icon_name, (24, y + 13, 42, y + 31),
                       COLOR_ACCENT if active else COLOR_MUTED, 2)
            self._text(hdc, label, 52, y + 12,
                       COLOR_ACCENT if active else COLOR_TEXT, 13,
                       bold=active, max_w=NAV_W - 60)
            self._hit[("nav", label)] = rect
            y += 50

        # 底部说明：产品定位写清楚，比空白强
        self._text(hdc, "本地优先 · 离线可用", 18, h - 76, COLOR_MUTED, 10, max_w=NAV_W - 24)
        self._text(hdc, "无登录 · 无遥测", 18, h - 58, COLOR_MUTED, 10, max_w=NAV_W - 24)

    # ---------- 顶部工具条 ----------

    def _draw_topbar(self, hdc, w):
        theme.glass(hdc, (NAV_W, 0, w, TOP_H), theme.GLASS_ALPHA_TOP)
        self._line(hdc, (NAV_W, TOP_H - 1, w, TOP_H), theme.GLASS_BORDER)

        # 搜索胶囊（完全自绘，输入与光标均由窗口自己处理）
        s = self._search_rect(w)
        theme.fill_round(hdc, s, COLOR_CARD, 18)
        theme.outline_round(hdc, s, COLOR_ACCENT if self.search_focus else COLOR_BORDER, 18)
        theme.icon(hdc, "search", (s[0] + 14, 27, s[0] + 32, 45),
                   COLOR_ACCENT if self.search_focus else COLOR_MUTED, 2)
        self._hit[("search", "")] = s

        tx = s[0] + 40
        avail = s[2] - tx - (28 if self.query else 14)
        if self.query:
            self._text(hdc, self.query, tx, 28, COLOR_TEXT, 11.5, max_w=avail)
            tw = self._measure(hdc, self.query, 11.5)
            # 清除按钮
            clear = (s[2] - 32, 24, s[2] - 12, 44)
            if self._hover == ("search_clear", ""):
                theme.ellipse(hdc, (clear[0] + 1, clear[1] + 1, clear[2] - 1,
                                    clear[3] - 1), theme.SECONDARY)
            self._text(hdc, "×", clear[0] + 3, clear[1] - 1, COLOR_MUTED, 14)
            self._hit[("search_clear", "")] = clear
            if self.search_focus and self.caret_on:
                cx = min(tx + tw + 2, s[2] - 36)
                self._line(hdc, (cx, 28, cx + 1, 46), COLOR_ACCENT)
        else:
            self._text(hdc, "搜索游戏", tx, 28, COLOR_MUTED, 11.5, max_w=avail)
            if self.search_focus and self.caret_on:
                self._line(hdc, (tx, 28, tx + 1, 46), COLOR_ACCENT)

        # 来源筛选片（设置页不参与筛选，隐藏以免误点）
        x = s[2] + 14
        if self.nav != "设置":
            for key, label in FILTERS:
                active = self.source_filter == key
                tw = self._measure(hdc, label, 12, bold=active)
                rect = (x, 18, x + tw + 28, 50)
                if active:
                    theme.fill_round(hdc, rect, theme.ACCENT_SOFT, 16)
                elif self._hover == ("filter", key):
                    theme.fill_round(hdc, rect, theme.SECONDARY, 16)
                self._text(hdc, label, rect[0] + 14, 25,
                           COLOR_ACCENT if active else COLOR_TEXT, 12, bold=active,
                           max_w=tw + 4)
                self._hit[("filter", key)] = rect
                x += tw + 36

        # 右侧：刷新圆钮 + 排序片
        rr = (w - PAD - 38, 13, w - PAD, 51)
        if self._hover == ("refresh", ""):
            theme.fill_round(hdc, rr, theme.SECONDARY, 19)
        theme.icon(hdc, "refresh", (rr[0] + 10, rr[1] + 10, rr[0] + 28, rr[1] + 28),
                   COLOR_ACCENT if self.scanning else COLOR_TEXT, 2)
        self._hit[("refresh", "")] = rr

        sort_label = dict(SORTS).get(self.sort_key, "最近启动")
        text = f"排序 · {sort_label}"
        tw = self._measure(hdc, text, 12)
        if self.nav != "设置":
            sr = (rr[0] - 10 - (tw + 34), 18, rr[0] - 10, 50)
            hovered = self._hover == ("sort", "")
            theme.fill_round(hdc, sr, theme.SECONDARY if hovered else COLOR_CARD, 16)
            theme.outline_round(hdc, sr, COLOR_BORDER, 16)
            self._text(hdc, text, sr[0] + 13, 25, COLOR_TEXT, 12, max_w=tw + 4)
            self._hit[("sort", "")] = sr

    # ---------- 卡片网格 ----------

    def _draw_grid(self, hdc, gx, gy, gw, gh, visible):
        if self.scanning and not visible:
            self._draw_skeleton(hdc, gx, gy, gw, gh)
            return
        if not visible:
            self._draw_empty(hdc, gx, gy, gw, gh)
            return

        # 右侧留 10px 给滚动条，避免细条压住卡片右边缘
        layout_w = gw - 10
        cols = max(1, int((layout_w + CARD_GAP) // (CARD_MIN_W + CARD_GAP)))
        card_w = (layout_w - CARD_GAP * (cols - 1)) // cols
        rows = (len(visible) + cols - 1) // cols
        content_h = rows * (CARD_H + CARD_GAP) - CARD_GAP
        max_scroll = max(0, content_h - gh)
        self.scroll = max(0, min(self.scroll, max_scroll))

        saved = theme.clip_rect(hdc, (gx, gy, gx + gw, gy + gh))
        try:
            for i, game in enumerate(visible):
                col, row = i % cols, i // cols
                x = gx + col * (card_w + CARD_GAP)
                y = gy - self.scroll + row * (CARD_H + CARD_GAP)
                if y + CARD_H < gy - 2 or y > gy + gh:
                    continue
                self._draw_card(hdc, game, (x, y, x + card_w, y + CARD_H))
        finally:
            theme.unclip(hdc, saved)

        # 滚动条：细长胶囊，只在内容溢出时出现（不画轨道，避免像一道分割线）
        if max_scroll:
            ratio = gh / content_h
            thumb_h = max(48, int(gh * ratio))
            offset = int((gh - thumb_h) * (self.scroll / max_scroll))
            thumb = (gx + gw - 4, gy + offset, gx + gw, gy + offset + thumb_h)
            theme.fill_round(hdc, thumb, win32api.RGB(88, 95, 106), 2)

    @staticmethod
    def _repaint_band(hdc, rect, total_h):
        """把窗口渐变的一部分重画到 rect（用于遮盖内容溢出）。"""
        x0, y0, x1, y1 = [int(v) for v in rect]
        if y1 <= y0:
            return
        top = theme.lerp_color(theme.CANVAS_TOP, theme.CANVAS_BOTTOM,
                               y0 / max(1, total_h))
        bottom = theme.lerp_color(theme.CANVAS_TOP, theme.CANVAS_BOTTOM,
                                  y1 / max(1, total_h))
        theme.gradient(hdc, (x0, y0, x1, y1), top, bottom)

    def _draw_card(self, hdc, game: Game, rect):
        x0, y0, x1, y1 = rect
        selected = bool(self.selected and self.selected.id == game.id)
        hovered = self._hover == ("card", game.id)
        theme.card(hdc, rect, selected=selected, hover=hovered)

        # 封面区：名称派生的极淡同色渐变 + 居中图标
        cover = (x0 + 14, y0 + 14, x1 - 14, y0 + 14 + 92)
        top_c, bottom_c = theme.soft_pair(game.name)
        theme.gradient_round(hdc, cover, top_c, bottom_c, 12)

        size = 54
        cx = (cover[0] + cover[2]) // 2
        cy = (cover[1] + cover[3]) // 2
        icon_rect = (cx - size // 2, cy - size // 2, cx + size // 2, cy + size // 2)
        if not (game.icon_path and os.path.isfile(game.icon_path)
                and self._draw_bitmap(hdc, game.icon_path, icon_rect)):
            # 没有图标时不做「孤零零一个大字母」，改成亮色圆角应用块 + 首字母
            theme.fill_round(hdc, icon_rect, theme.LETTER_TILE, 16)
            letter = (game.name[:1] or "?").upper()
            lw = self._measure(hdc, letter, 24, bold=True)
            self._text(hdc, letter, cx - lw // 2, cy - 20, COLOR_ACCENT, 24, bold=True)

        # 收藏星：常驻收藏项，悬停时露出来
        star = (x1 - 14 - 18, y0 + 22, x1 - 14, y0 + 40)
        if game.is_favorite:
            theme.fill_round(hdc, (x1 - 40, y0 + 16, x1 - 10, y0 + 46), COLOR_CARD, 15)
            theme.icon(hdc, "star", star, COLOR_ACCENT, 2)
        elif hovered:
            theme.fill_round(hdc, (x1 - 40, y0 + 16, x1 - 10, y0 + 46),
                             theme.SECONDARY, 15)
            theme.icon(hdc, "star", star, COLOR_MUTED, 2)
        self._hit[("star", game.id)] = (x1 - 42, y0 + 14, x1 - 8, y0 + 48)

        # 名称
        self._text(hdc, game.name, x0 + 14, y0 + 116, COLOR_TEXT, 13, bold=True,
                   max_w=x1 - x0 - 28)

        # 底部：来源标签 + 体积
        src_label = SOURCE_LABELS.get(game.source.lower(), game.source)
        sw = self._measure(hdc, src_label, 10, bold=True)
        pill = (x0 + 14, y0 + 140, x0 + 14 + sw + 16, y0 + 158)
        theme.fill_round(hdc, pill, theme.ACCENT_SOFT, 9)
        self._text(hdc, src_label, pill[0] + 8, pill[1] + 2, COLOR_ACCENT, 10,
                   bold=True, max_w=sw + 4)

        meta = format_size(game.install_size) if game.install_size else ""
        if meta:
            mw = self._measure(hdc, meta, 10)
            self._text(hdc, meta, x1 - 14 - mw, y0 + 143, COLOR_MUTED, 10,
                       max_w=mw + 4)

        self._hit[("card", game.id)] = rect

    def _draw_skeleton(self, hdc, gx, gy, gw, gh):
        """FR-07：首扫未完成时的骨架屏，形状与真卡片一致。"""
        cols = max(1, int((gw + CARD_GAP) // (CARD_MIN_W + CARD_GAP)))
        card_w = (gw - CARD_GAP * (cols - 1)) // cols
        rows = max(1, gh // (CARD_H + CARD_GAP))
        ph = win32api.RGB(48, 53, 62)
        for i in range(min(cols * rows, 8)):
            col, row = i % cols, i // cols
            x = gx + col * (card_w + CARD_GAP)
            y = gy + row * (CARD_H + CARD_GAP)
            if y + CARD_H > gy + gh:
                break
            rect = (x, y, x + card_w, y + CARD_H)
            theme.fill_round(hdc, rect, COLOR_CARD, theme.RADIUS_CARD)
            theme.outline_round(hdc, rect, COLOR_BORDER, theme.RADIUS_CARD)
            theme.fill_round(hdc, (x + 14, y + 14, x + card_w - 14, y + 106), ph, 12)
            theme.fill_round(hdc, (x + 14, y + 118, x + card_w - 60, y + 132), ph, 6)
            theme.fill_round(hdc, (x + 14, y + 142, x + 66, y + 158), ph, 8)

    def _draw_empty(self, hdc, gx, gy, gw, gh):
        cx = gx + gw // 2
        cy = gy + gh // 2 - 40
        theme.ellipse(hdc, (cx - 30, cy - 30, cx + 30, cy + 30), theme.SECONDARY)
        theme.icon(hdc, "library", (cx - 13, cy - 13, cx + 13, cy + 13), COLOR_MUTED, 2)
        if self.query or self.source_filter != "all":
            title, sub = "没有匹配的游戏", "换个关键词，或把来源切回「全部」"
        else:
            title, sub = "还没有游戏", "点右上角刷新，自动扫描 Steam / Epic / 本地"
        tw = self._measure(hdc, title, 14, bold=True)
        self._text(hdc, title, cx - tw // 2, cy + 46, COLOR_TEXT, 14, bold=True)
        sw = self._measure(hdc, sub, 11)
        self._text(hdc, sub, cx - sw // 2, cy + 72, COLOR_MUTED, 11)

    # ---------- 扫描面板 ----------

    def _draw_scan_panel(self, hdc, x, y, w) -> int:
        """FR-12：每个 provider 一行，独立显示状态与结果条数。返回占用高度。"""
        rows = sorted(self.scan_order,
                      key=lambda n: PROVIDER_ORDER.index(n) if n in PROVIDER_ORDER else 99)
        height = 50 + len(rows) * 26
        rect = (x, y, x + w, y + height)
        theme.fill_round(hdc, rect, COLOR_CARD, theme.RADIUS_CARD)
        theme.outline_round(hdc, rect, COLOR_BORDER, theme.RADIUS_CARD)
        self._hit[("scan_panel", "")] = rect

        done_n = sum(1 for n in rows
                     if self.scan_detail.get(n, {}).get("status") != "scanning")
        title = "正在扫描" if self.scanning else "本次扫描结果"
        self._text(hdc, title, x + 18, y + 14, COLOR_TEXT, 12, bold=True)
        self._text(hdc, f"{done_n}/{len(rows)}", x + 18 + self._measure(hdc, title, 12, True) + 8,
                   y + 15, COLOR_MUTED, 11)
        self._text(hdc, "点击收起", x + w - 78, y + 15, COLOR_MUTED, 11, max_w=60)

        yy = y + 44
        label_w = int(w * 0.42)
        for name in rows:
            info = self.scan_detail.get(name, {})
            status = info.get("status", "scanning")
            count = info.get("count", 0)
            detail = info.get("detail", "")
            self._text(hdc, PROVIDER_LABELS.get(name, name), x + 18, yy,
                       COLOR_TEXT, 11.5, max_w=label_w)
            if status == "scanning":
                text, color = "扫描中…", COLOR_ACCENT
            elif status == "failed":
                text, color = "失败，已跳过", COLOR_WARN
            elif count:
                text, color = f"完成 · {count} 款", COLOR_TEXT
            else:
                text, color = "跳过 · 无结果", COLOR_MUTED
            self._text(hdc, text, x + label_w + 24, yy, color, 11.5, max_w=int(w * 0.3))
            if detail:
                self._text(hdc, detail, x + w - 92, yy, COLOR_MUTED, 10.5,
                           max_w=80, align="right")
            yy += 26
        return height

    # ---------- 详情面板 ----------

    def _draw_detail(self, hdc, dx, dy, dw, dh, w, h):
        g = self.selected
        if g is None:
            cx = dx + dw // 2
            cy = dy + dh // 2 - 30
            theme.ellipse(hdc, (cx - 26, cy - 26, cx + 26, cy + 26), theme.SECONDARY)
            theme.icon(hdc, "play", (cx - 9, cy - 11, cx + 11, cy + 11), COLOR_MUTED, 2)
            t = "选一张卡片查看详情"
            self._text(hdc, t, cx - self._measure(hdc, t, 12) // 2, cy + 42,
                       COLOR_MUTED, 12)
            return

        px = dx + 16
        inner = dw - 32

        # 顶部主视觉：同色系渐变卡 + 大图标 + 名称 + 标签
        hero = (px, dy + 14, dx + dw - 16, dy + 148)
        top_c, bottom_c = theme.soft_pair(g.name)
        theme.gradient_round(hdc, hero, top_c, bottom_c, 16)

        icon_rect = (hero[0] + 16, hero[1] + 28, hero[0] + 80, hero[1] + 92)
        theme.fill_round(hdc, icon_rect, theme.LETTER_TILE, 14)
        if not (g.icon_path and os.path.isfile(g.icon_path)
                and self._draw_bitmap(hdc, g.icon_path,
                                      (icon_rect[0] + 5, icon_rect[1] + 5,
                                       icon_rect[2] - 5, icon_rect[3] - 5))):
            letter = (g.name[:1] or "?").upper()
            lw = self._measure(hdc, letter, 26, bold=True)
            self._text(hdc, letter, icon_rect[0] + 32 - lw // 2, hero[1] + 46,
                       COLOR_ACCENT, 26, bold=True)

        text_x = hero[0] + 96
        self._text(hdc, g.name, text_x, hero[1] + 30, COLOR_TEXT, 15, bold=True,
                   max_w=hero[2] - text_x - 16)
        src_label = SOURCE_LABELS.get(g.source.lower(), g.source)
        sw = self._measure(hdc, src_label, 10, bold=True)
        p1 = (text_x, hero[1] + 62, text_x + sw + 16, hero[1] + 80)
        theme.fill_round(hdc, p1, COLOR_CARD, 9)
        self._text(hdc, src_label, p1[0] + 8, p1[1] + 2, COLOR_ACCENT, 10, bold=True)
        if g.is_favorite:
            p2 = (p1[2] + 6, hero[1] + 62, p1[2] + 6 + 46, hero[1] + 80)
            theme.fill_round(hdc, p2, COLOR_CARD, 9)
            theme.icon(hdc, "star", (p2[0] + 5, p2[1] + 4, p2[0] + 17, p2[1] + 16),
                       COLOR_ACCENT, 2)
            self._text(hdc, "已收藏", p2[0] + 20, p2[1] + 2, COLOR_MUTED, 10)

        # 两个数据块：体积 / 最近启动
        tile_w = (inner - 10) // 2
        tiles = [
            ("安装体积", format_size(g.install_size) if g.install_size else "计算中…"),
            ("最近启动", "从未启动" if not g.last_launched_at else g.last_launched_at[:10]),
        ]
        tx = px
        for label, value in tiles:
            tr = (tx, dy + 162, tx + tile_w, dy + 222)
            theme.fill_round(hdc, tr, theme.SECONDARY, 12)
            self._text(hdc, label, tr[0] + 12, tr[1] + 12, COLOR_MUTED, 10.5,
                       max_w=tile_w - 20)
            self._text(hdc, value, tr[0] + 12, tr[1] + 32, COLOR_TEXT, 12.5,
                       bold=True, max_w=tile_w - 20)
            tx += tile_w + 10

        # 位置与启动方式：常驻展示（用户最关心「东西在哪、怎么起的」）
        self._text(hdc, "位置", px, dy + 236, COLOR_MUTED, 10.5, max_w=56)
        loc = str(g.install_dir or g.launch_target or "—")
        wrapped = self._wrap_path(loc, inner - 8, per_char=5.5)[:2]
        self._text(hdc, "\n".join(wrapped), px, dy + 254, COLOR_TEXT, 10.5,
                   max_w=inner, wrap=True, lines=len(wrapped))
        info_y = dy + 254 + len(wrapped) * 17 + 8
        self._text(hdc, "启动方式", px, info_y, COLOR_MUTED, 10.5, max_w=56)
        method = {"protocol": "平台协议", "executable": "直接运行"}.get(
            g.launch_method, g.launch_method)
        self._text(hdc, method, px + 62, info_y - 1, COLOR_TEXT, 11, max_w=inner - 62)

        # 更多：收起 / 展开技术细节
        more_top = info_y + 26
        more = (px, more_top, dx + dw - 16, more_top + 38)
        hovered = self._hover == ("more", "")
        theme.fill_round(hdc, more, COLOR_CARD, 19)
        theme.outline_round(hdc, more, theme.ACCENT_SOFT_2 if hovered else COLOR_BORDER, 19)
        self._text(hdc, "更多信息", more[0] + 14, more[1] + 9, COLOR_TEXT, 11.5)
        arrow = "▴" if self.show_more else "▾"
        self._text(hdc, arrow, more[2] - 26, more[1] + 7, COLOR_MUTED, 12)
        self._hit[("more", "")] = more

        y = more[3] + 14
        if self.show_more:
            # 启动方式已在上面常驻展示，这里只放真正「技术性」的字段
            rows = [("ID", str(g.id))]
            if g.launch_args:
                rows.append(("启动参数", g.launch_args))
            for label, value in rows:
                self._text(hdc, label, px, y + 2, COLOR_MUTED, 10.5, max_w=56)
                self._text(hdc, value, px + 62, y, COLOR_TEXT, 11,
                           max_w=inner - 62)
                y += 24
            self._line(hdc, (px, y + 4, dx + dw - 16, y + 5), theme.HAIRLINE)
            y += 14

        # 打开安装目录：比「复制路径」更直接的兜底动作
        if g.install_dir and os.path.isdir(g.install_dir):
            ob = (px, y, dx + dw - 16, y + 36)
            hovered = self._hover == ("open_dir", "")
            theme.fill_round(hdc, ob, theme.SECONDARY if hovered else COLOR_CARD, 18)
            theme.outline_round(hdc, ob, COLOR_BORDER, 18)
            text = "打开安装目录"
            tw = self._measure(hdc, text, 11)
            self._text(hdc, text, ob[0] + ((ob[2] - ob[0]) - tw) // 2, ob[1] + 8,
                       COLOR_TEXT, 11)
            self._hit[("open_dir", "")] = ob

        # 底部主按钮：启动
        bottom = dy + dh - 18
        cta = (px, bottom - 34 - 10 - 44, dx + dw - 18, bottom - 34 - 10)
        if self.launch_state == "error":
            theme.fill_round(hdc, cta, COLOR_WARN, 22)
            label = "启动失败，点击重试"
        else:
            theme.fill_round(hdc, cta, COLOR_ACCENT, 22)
            label = "启动游戏" if self.launch_state != "launching" else "正在启动…"
        lw = self._measure(hdc, label, 13, bold=True)
        icon_w = 16
        total = icon_w + 8 + lw
        start = cta[0] + ((cta[2] - cta[0]) - total) // 2
        theme.icon(hdc, "play", (start, cta[1] + 14, start + icon_w, cta[1] + 30),
                   COLOR_WHITE, 2)
        self._text(hdc, label, start + icon_w + 8, cta[1] + 12, COLOR_WHITE, 13,
                   bold=True, max_w=lw + 6)
        self._hit[("launch", "")] = cta

        # 次级三按钮
        bw = (inner - 16) // 3
        by = bottom - 34
        labels = [("favorite", "已收藏" if g.is_favorite else "收藏", "star",
                   COLOR_ACCENT if g.is_favorite else COLOR_TEXT),
                  ("edit", "编辑", None, COLOR_TEXT),
                  ("delete", "删除", None, COLOR_WARN)]
        for i, (key, text, icon_name, color) in enumerate(labels):
            br = (px + i * (bw + 8), by, px + i * (bw + 8) + bw, by + 34)
            hovered = self._hover == (key, "")
            theme.fill_round(hdc, br, COLOR_CARD, 17)
            theme.outline_round(hdc, br, theme.ACCENT_SOFT_2 if hovered else COLOR_BORDER, 17)
            tw = self._measure(hdc, text, 11.5)
            start = br[0] + (bw - tw - (14 if icon_name else 0)) // 2
            if icon_name:
                theme.icon(hdc, icon_name, (start, br[1] + 10, start + 14, br[1] + 24),
                           color, 2)
                start += 18
            self._text(hdc, text, start, br[1] + 9, color, 11.5)
            self._hit[(key, "")] = br

        if self.launch_msg:
            self._text(hdc, self.launch_msg, px, cta[1] - 22,
                       COLOR_WARN if self.launch_state == "error" else COLOR_MUTED,
                       10.5, max_w=inner)

    # ---------- 设置页 ----------

    def _draw_settings(self, hdc, x, y, w, h):
        """设置页：只保留「添加游戏」与来源清单。"""
        self._text(hdc, "设置", x, y, COLOR_TEXT, 20, bold=True)
        self._text(hdc, "扫描全部自动完成，不需要配置路径", x, y + 32,
                   COLOR_MUTED, 11.5)

        card_w = min(w, 560)

        # 卡一：添加游戏
        c1 = (x, y + 62, x + card_w, y + 148)
        theme.fill_round(hdc, c1, COLOR_CARD, theme.RADIUS_CARD)
        theme.outline_round(hdc, c1, COLOR_BORDER, theme.RADIUS_CARD)
        theme.fill_round(hdc, (c1[0] + 18, c1[1] + 30, c1[0] + 66, c1[1] + 78),
                         theme.ACCENT_SOFT, 14)
        theme.icon(hdc, "plus", (c1[0] + 32, c1[1] + 44, c1[0] + 52, c1[1] + 64),
                   COLOR_ACCENT, 2)
        self._text(hdc, "添加游戏", c1[0] + 82, c1[1] + 26, COLOR_TEXT, 13.5, bold=True)
        self._text(hdc, "选一个游戏文件夹，自动识别里面的主程序", c1[0] + 82,
                   c1[1] + 50, COLOR_MUTED, 11, max_w=card_w - 260)
        btn = (c1[2] - 18 - 108, c1[1] + 32, c1[2] - 18, c1[1] + 74)
        hovered = self._hover == ("add_game", "")
        theme.fill_round(hdc, btn, theme.ACCENT_SOFT if hovered else COLOR_ACCENT, 21)
        tw = self._measure(hdc, "选择文件夹", 12, bold=True)
        self._text(hdc, "选择文件夹", btn[0] + (108 - tw) // 2, btn[1] + 10,
                   COLOR_ACCENT if hovered else COLOR_WHITE, 12, bold=True)
        self._hit[("add_game", "")] = btn

        # 卡二：扫描来源
        sy = c1[3] + 18
        self._text(hdc, "扫描来源", x, sy + 4, COLOR_TEXT, 13, bold=True)
        self._text(hdc, "自动识别，无需配置", x + card_w - 118, sy + 6,
                   COLOR_MUTED, 10.5, max_w=120)

        rows = (
            ("Steam", "steam", "Steam 库与安装清单", "library"),
            ("Epic", "epic", "Epic 启动器安装清单", "library"),
            ("本地", "local", "快捷方式 + 注册表卸载项", "library"),
        )
        ry = sy + 26
        for label, key, desc, icon_name in rows:
            rect = (x, ry, x + card_w, ry + 56)
            theme.fill_round(hdc, rect, COLOR_CARD, 12)
            theme.outline_round(hdc, rect, COLOR_BORDER, 12)
            theme.fill_round(hdc, (rect[0] + 12, ry + 14, rect[0] + 40, ry + 42),
                             theme.ACCENT_SOFT, 9)
            mark = label[:1]
            mw = self._measure(hdc, mark, 12, bold=True)
            self._text(hdc, mark, rect[0] + 26 - mw // 2, ry + 18, COLOR_ACCENT,
                       12, bold=True)
            self._text(hdc, label, rect[0] + 52, ry + 12, COLOR_TEXT, 12.5, bold=True)
            self._text(hdc, desc, rect[0] + 52, ry + 32, COLOR_MUTED, 10.5,
                       max_w=card_w - 180)
            count = sum(1 for g in self.games if g.source.lower() == key)
            ctext = "扫描中…" if self.scanning else f"{count} 款"
            cw = self._measure(hdc, ctext, 11.5, bold=True)
            self._text(hdc, ctext, rect[2] - 16 - cw, ry + 18,
                       COLOR_MUTED if self.scanning else COLOR_ACCENT, 11.5,
                       bold=not self.scanning)
            ry += 64

        self._text(hdc, "游戏列表可在「游戏库」直接启动；删除只移出列表，不动文件。",
                   x, ry + 6, COLOR_MUTED, 10.5, max_w=card_w)

    # ---------- 状态栏 ----------

    def _draw_status(self, hdc, w, h, count):
        # 状态栏从侧栏右侧开始，让侧栏一直是完整的一列
        theme.glass(hdc, (NAV_W, h - STATUS_H, w, h), theme.GLASS_ALPHA_TOP)
        self._line(hdc, (NAV_W, h - STATUS_H, w, h - STATUS_H + 1), theme.GLASS_BORDER)
        self._line(hdc, (NAV_W - 1, h - STATUS_H, NAV_W, h), theme.GLASS_BORDER)

        dot_color = COLOR_ACCENT if self.scanning else theme.SUCCESS
        theme.ellipse(hdc, (NAV_W + PAD, h - STATUS_H + 17, NAV_W + PAD + 6,
                            h - STATUS_H + 23), dot_color)
        self._text(hdc, self.status_msg, NAV_W + PAD + 14, h - STATUS_H + 12,
                   COLOR_MUTED, 11.5, max_w=w - NAV_W - 380)

        if self.errors:
            right = w - PAD
            count_text = f"共 {count} 款"
            cw = self._measure(hdc, count_text, 11)
            self._text(hdc, count_text, right - cw, h - STATUS_H + 13,
                       COLOR_MUTED, 11, max_w=cw + 4)
            text = f"{len(self.errors)} 条提示"
            tw = self._measure(hdc, text, 10.5)
            rect = (right - cw - 14 - tw - 20, h - STATUS_H + 9,
                    right - cw - 14, h - STATUS_H + 31)
            theme.fill_round(hdc, rect, theme.ACCENT_SOFT, 11)
            self._text(hdc, text, rect[0] + 10, rect[1] + 3, COLOR_ACCENT, 10.5,
                       max_w=tw + 4)
            self._hit[("errors", "")] = rect
        else:
            text = f"共 {count} 款"
            tw = self._measure(hdc, text, 11)
            self._text(hdc, text, w - PAD - tw, h - STATUS_H + 13, COLOR_MUTED, 11,
                       max_w=tw + 4)

    # ---------- 数据操作 ----------

    def _visible_games(self) -> list[Game]:
        games = list(self.games)
        if self.nav == "收藏":
            games = [g for g in games if g.is_favorite]
        elif self.nav == "最近":
            games = [g for g in games if g.last_launched_at]
        if self.source_filter != "all":
            games = [g for g in games if g.source == self.source_filter]
        if self.query:
            q = self.query.strip().lower()
            if q:
                games = [g for g in games if q in g.name.lower()]
        if self.sort_key == "recent":
            games.sort(key=lambda g: g.last_launched_at or "", reverse=True)
        elif self.sort_key == "name":
            games = sort_by_locale(games, key_func=lambda g: g.name)
        elif self.sort_key == "source":
            order = {"steam": 0, "epic": 1, "local": 2}
            games = sort_by_locale(games, key_func=lambda g: g.name)
            games.sort(key=lambda g: order.get(g.source, 9))
        elif self.sort_key == "size":
            games.sort(key=lambda g: (g.install_size == 0, -g.install_size))
        return games

    def set_results(self, games, errors):
        def apply():
            self.errors = errors
            self.scanning = False
            self.store.upsert_scanned(games)
            # 取库里的最终结果：手动添加的条目、用户改过的字段只存在于库中
            self.games = self.store.all()
            if self.selected:
                self.selected = self.store.get(self.selected.id)
            extra = f" · {len(errors)} 条提示" if errors else ""
            self.status_msg = f"扫描完成 · {len(self.games)} 款游戏"
            win32gui.InvalidateRect(self.hwnd, None, True)
        self._invoke(apply)

    def set_error(self, message):
        def apply():
            self.scanning = False
            self.status_msg = message
            win32gui.InvalidateRect(self.hwnd, None, True)
        self._invoke(apply)

    def set_scan_progress(self, name, status, count=0, detail=""):
        def apply():
            if name not in self.scan_order:
                self.scan_order.append(name)
            self.scan_detail[name] = {
                "status": status, "count": int(count or 0), "detail": detail,
            }
            self.scan_panel_visible = True
            if status == "scanning":
                self.status_msg = f"正在扫描 {PROVIDER_LABELS.get(name, name)} …"
            win32gui.InvalidateRect(self.hwnd, None, True)
        self._invoke(apply)

    def set_launch_state(self, state, message):
        def apply():
            self.launch_state = state
            self.launch_msg = message
            self.status_msg = message
            win32gui.InvalidateRect(self.hwnd, None, True)
        self._invoke(apply)

    def _invoke(self, fn):
        self._pending.append(fn)
        win32gui.PostMessage(self.hwnd, win32con.WM_APP + 1, 0, 0)

    def start_scan(self):
        if self.scanning:
            return
        self.scanning = True
        self.scan_order = []
        self.scan_detail = {}
        self.scan_panel_visible = True
        self.status_msg = "正在扫描 …"
        win32gui.InvalidateRect(self.hwnd, None, True)
        self.on_scan()

    def start_launch(self):
        if not self.selected:
            self.set_launch_state("error", "请先选择一款游戏")
            return
        game = self.selected
        self.set_launch_state("launching", f"正在启动 {game.name} ...")
        self.on_launch(game)

    def _refresh_from_store(self):
        self.games = self.store.all()
        if self.selected:
            self.selected = self.store.get(self.selected.id) or self.selected
        win32gui.InvalidateRect(self.hwnd, None, True)

    def start_compute_sizes(self):
        def worker():
            def progress(done_count, total, game):
                self._invoke(lambda: self._set_status(
                    f"计算体积 {done_count}/{total} · {game.name}"
                ))
            count = self.store.ensure_sizes(progress=progress)

            def apply():
                self._refresh_from_store()
                self.status_msg = f"体积计算完成 · {count} 款"
                win32gui.InvalidateRect(self.hwnd, None, True)
            self._invoke(apply)
        threading.Thread(target=worker, daemon=True).start()

    def _set_status(self, message):
        self.status_msg = message
        win32gui.InvalidateRect(self.hwnd, None, True)

    def toggle_favorite(self):
        if not self.selected:
            return
        new_value = not self.selected.is_favorite
        self.store.set_favorite(self.selected.id, new_value)
        self.status_msg = "已收藏" if new_value else "已取消收藏"
        self._refresh_from_store()

    def start_edit(self):
        from .dialogs import EditDialog
        edited = EditDialog(self.selected, "编辑游戏").show()
        if edited:
            self.store.update(edited.id,
                              name=edited.name, launch_target=edited.launch_target,
                              launch_args=edited.launch_args, work_dir=edited.work_dir,
                              icon_path=edited.icon_path)
            self._refresh_from_store()
            self.status_msg = f"已保存：{edited.name}"

    def start_add_game(self):
        """添加游戏 = 选一个游戏文件夹，自动识别主程序，不填任何表单。"""
        from .dialogs import pick_directory
        from .providers.directory import DirectoryProvider

        path = pick_directory("选择游戏文件夹（自动识别主程序）")
        if not path or not os.path.isdir(path):
            return

        provider = DirectoryProvider()
        game = provider.build_game(path)
        if game is None:
            win32api.MessageBox(
                self.hwnd,
                "这个文件夹里没有找到可执行文件。\n\n"
                "请选择游戏本体的安装目录（里面直接有游戏 .exe 的那一层）。",
                "未找到游戏", win32con.MB_OK | win32con.MB_ICONINFORMATION,
            )
            return

        target = normalize_path(game.launch_target)
        for existing in self.store.all():
            same_exe = bool(
                target and existing.launch_target
                and normalize_path(existing.launch_target) == target
            )
            same_dir = bool(
                existing.install_dir and game.install_dir
                and (is_path_prefix(existing.install_dir, game.install_dir)
                     or is_path_prefix(game.install_dir, existing.install_dir))
            )
            if existing.id == game.id or same_exe or same_dir:
                self.selected = existing
                self.nav = "游戏库"
                self.show_more = False
                self.status_msg = f"已在库中：{existing.name}"
                win32gui.InvalidateRect(self.hwnd, None, True)
                return

        self._cache_icon(game)
        self.store.add_manual(game)
        self.selected = game
        self.nav = "游戏库"
        self.show_more = False
        self.games = self.store.all()
        self.status_msg = f"已添加：{game.name}"
        win32gui.InvalidateRect(self.hwnd, None, True)

    def _cache_icon(self, game: Game) -> None:
        from .icons import extract_icon
        from .util import safe_filename

        exe = game.launch_target
        if not exe or not os.path.isfile(exe):
            return
        cache_dir = os.path.join(self.store.dir, "icons")
        os.makedirs(cache_dir, exist_ok=True)
        cached = extract_icon(exe, cache_dir, safe_filename(game.id.replace(":", "_"), 40))
        if cached:
            game.icon_path = cached

    def start_delete(self):
        if not self.selected:
            return
        ans = win32api.MessageBox(
            self.hwnd,
            f"确定从列表移除「{self.selected.name}」？\n不会删除任何文件。",
            "确认删除", win32con.MB_YESNO | win32con.MB_ICONQUESTION,
        )
        if ans == win32con.IDYES:
            self.store.delete(self.selected.id)
            self.selected = None
            self._refresh_from_store()
            self.status_msg = "已从列表移除（文件未删除）"

    def run(self):
        win32gui.PumpMessages()


def create_and_run(store, on_scan, on_launch) -> MainWindow:
    return MainWindow(store, on_scan, on_launch)
