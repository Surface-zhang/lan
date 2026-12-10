"""原生对话框：文件/目录选择、游戏编辑、设置。

用 win32gui 直接建模态窗口，避免引入任何 GUI 运行时依赖。
"""

from __future__ import annotations

import ctypes
import ntpath
import os
import win32api
import win32con
import win32gui
from win32com.shell import shell

from .models import Game, ScanError

FONT = "Microsoft YaHei"


class LogDialog:
    """扫描提示查看器：列出 provider / stage / level / 消息。只读。"""

    def __init__(self, errors: list[ScanError], title: str = "扫描提示"):
        self.errors = list(errors)
        self.title = title
        self.hwnd = None
        self._register()

    def _register(self):
        wc = win32gui.WNDCLASS()
        wc.style = win32con.CS_HREDRAW | win32con.CS_VREDRAW
        wc.lpfnWndProc = self._wndproc
        wc.hInstance = win32gui.GetModuleHandle(None)
        wc.hIcon = 0
        wc.hCursor = win32gui.LoadCursor(0, win32con.IDC_ARROW)
        wc.hbrBackground = win32gui.CreateSolidBrush(win32api.RGB(245, 246, 248))
        wc.lpszMenuName = ""
        wc.lpszClassName = "LanLogDialog"
        try:
            win32gui.RegisterClass(wc)
        except win32gui.error:
            pass

    def _wndproc(self, hwnd, msg, wparam, lparam):
        if msg == win32con.WM_COMMAND:
            if win32api.LOWORD(wparam) == 1:  # 关闭
                win32gui.DestroyWindow(hwnd)
            return 0
        if msg == win32con.WM_CLOSE:
            win32gui.DestroyWindow(hwnd)
            return 0
        if msg == win32con.WM_DESTROY:
            win32gui.PostQuitMessage(0)
            return 0
        return win32gui.DefWindowProc(hwnd, msg, wparam, lparam)

    def show(self) -> None:
        self.hwnd = win32gui.CreateWindowEx(
            win32con.WS_EX_DLGMODALFRAME, "LanLogDialog", self.title,
            win32con.WS_POPUP | win32con.WS_VISIBLE | win32con.WS_SYSMENU | win32con.WS_CAPTION,
            200, 150, 720, 460, 0, 0, win32gui.GetModuleHandle(None), None,
        )
        style = (win32con.WS_CHILD | win32con.WS_VISIBLE | win32con.WS_BORDER |
                 win32con.WS_VSCROLL | win32con.LBS_NOINTEGRALHEIGHT | win32con.ES_READONLY)
        listbox = win32gui.CreateWindowEx(
            0, "ListBox", "", style, 16, 16, 688, 380,
            self.hwnd, None, win32gui.GetModuleHandle(None), None,
        )
        for e in self.errors:
            line = f"[{e.level}] {e.provider}/{e.stage}  {e.message}"
            if e.detail:
                line += f"  — {e.detail[:80]}"
            win32gui.SendMessage(listbox, win32con.LB_ADDSTRING, 0, line)
        if not self.errors:
            win32gui.SendMessage(listbox, win32con.LB_ADDSTRING, 0, "（无提示）")

        win32gui.CreateWindowEx(
            0, "Button", "关闭",
            win32con.WS_CHILD | win32con.WS_VISIBLE | win32con.BS_PUSHBUTTON,
            616, 408, 88, 32, self.hwnd, 1, win32gui.GetModuleHandle(None), None,
        )
        win32gui.SetForegroundWindow(self.hwnd)
        while win32gui.IsWindow(self.hwnd):
            win32gui.PumpWaitingMessages()
            import time
            time.sleep(0.01)


def _launcher_hwnd() -> int:
    """找到启动器主窗口句柄，作为选择对话框的属主。

    不挂属主时对话框会弹在最大化+磨砂置顶的启动器窗口后面，
    且抢不到前台焦点，用户看不到（实测不可用）。挂属主后
    对话框居中于主窗口之上并继承其 z-order。
    """
    try:
        return win32gui.FindWindow("FLUTTER_RUNNER_WIN32_WINDOW", None) or 0
    except Exception:
        return 0


class _OPENFILENAMEW(ctypes.Structure):
    """comdlg32 OPENFILENAMEW 结构体（含 FlagsEx，XP+ 完整布局）。"""

    _fields_ = [
        ("lStructSize", ctypes.c_ulong),
        ("hwndOwner", ctypes.c_void_p),
        ("hInstance", ctypes.c_void_p),
        ("lpstrFilter", ctypes.c_wchar_p),
        ("lpstrCustomFilter", ctypes.c_wchar_p),
        ("nMaxCustFilter", ctypes.c_ulong),
        ("nFilterIndex", ctypes.c_ulong),
        ("lpstrFile", ctypes.c_void_p),
        ("nMaxFile", ctypes.c_ulong),
        ("lpstrFileTitle", ctypes.c_wchar_p),
        ("nMaxFileTitle", ctypes.c_ulong),
        ("lpstrInitialDir", ctypes.c_wchar_p),
        ("lpstrTitle", ctypes.c_wchar_p),
        ("Flags", ctypes.c_ulong),
        ("nFileOffset", ctypes.c_ushort),
        ("nFileExtension", ctypes.c_ushort),
        ("lpstrDefExt", ctypes.c_wchar_p),
        ("lCustData", ctypes.c_void_p),
        ("lpfnHook", ctypes.c_void_p),
        ("lpTemplateName", ctypes.c_wchar_p),
        ("pvReserved", ctypes.c_void_p),
        ("dwReserved", ctypes.c_ulong),
        ("FlagsEx", ctypes.c_ulong),
    ]


def pick_file(title: str = "选择可执行文件", filter_str: str = "EXE\0*.exe\0所有文件\0*.*\0\0") -> str:
    """ctypes 直调 GetOpenFileNameW 弹原生「打开文件」对话框。

    注意：pywin32 的 win32gui.GetOpenFileName 只接受单个 OPENFILENAME
    结构体参数，直接传字段参数会抛 TypeError——旧实现因此被 except
    静默吞掉，「选 exe」按钮从未弹出过对话框（实测根因）。
    """
    try:
        buf = ctypes.create_unicode_buffer(1024)
        ofn = _OPENFILENAMEW()
        ofn.lStructSize = ctypes.sizeof(_OPENFILENAMEW)
        ofn.hwndOwner = _launcher_hwnd() or None
        # c_wchar_p 字段直接赋字符串（ctypes 在结构体里自动保活）；
        # lpstrFile 需要可写缓冲，用 c_void_p 指向 create_unicode_buffer
        ofn.lpstrFilter = filter_str
        ofn.lpstrFile = ctypes.cast(buf, ctypes.c_void_p)
        ofn.nMaxFile = 1024
        ofn.lpstrInitialDir = os.environ.get("USERPROFILE", "C:\\") or None
        ofn.lpstrTitle = title
        # OFN_EXPLORER | OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_HIDEREADONLY
        ofn.Flags = 0x00080000 | 0x00001000 | 0x00000800 | 0x00000004
        if ctypes.windll.comdlg32.GetOpenFileNameW(ctypes.byref(ofn)):
            return buf.value
        return ""
    except Exception:
        return ""


def pick_directory(title: str = "选择目录") -> str:
    """用 shell.SHBrowseForFolder 打开目录选择对话框（属主=启动器窗口）。

    注意：pywin32 返回的是 (pidl, DisplayName, iImage) 三元组——
    旧实现把整个元组传给 SHGetPathFromIDList 抛 TypeError 后被
    except 静默吞掉，返回空串。表现为"对话框能选、确认后界面
    毫无反应"（实测根因）。
    """
    try:
        result = shell.SHBrowseForFolder(_launcher_hwnd(), None, title, 0, None, None)
        pidl = result[0] if isinstance(result, tuple) else result
        if pidl is None:
            return ""
        path = shell.SHGetPathFromIDList(pidl)
        if isinstance(path, bytes):
            path = path.decode("mbcs", errors="replace")
        return path or ""
    except Exception:
        return ""


class EditDialog:
    """游戏编辑对话框：名称 / 启动目标 / 参数 / 工作目录 / 封面。"""

    def __init__(self, game: Game | None = None, title: str = "编辑游戏"):
        self.game = game
        self.title = title
        self.result: Game | None = None
        self.hwnd = None
        self._edits: dict[str, int] = {}
        self._register()

    def _register(self):
        wc = win32gui.WNDCLASS()
        wc.style = win32con.CS_HREDRAW | win32con.CS_VREDRAW
        wc.lpfnWndProc = self._wndproc
        wc.hInstance = win32gui.GetModuleHandle(None)
        wc.hIcon = 0
        wc.hCursor = win32gui.LoadCursor(0, win32con.IDC_ARROW)
        wc.hbrBackground = win32gui.CreateSolidBrush(win32api.RGB(245, 246, 248))
        wc.lpszMenuName = ""
        wc.lpszClassName = "LanEditDialog"
        try:
            win32gui.RegisterClass(wc)
        except win32gui.error:
            pass

    def _child(self, cls, text, style, x, y, w, h):
        return win32gui.CreateWindowEx(
            0, cls, text, style, x, y, w, h,
            self.hwnd, None, win32gui.GetModuleHandle(None), None,
        )

    def _add_field(self, key, label, value, y, browses=()):
        """browses: [(按钮文案, 类型)]，类型取 file / dir / cover。"""
        self.hwnd_static = self._child(
            "Static", label, win32con.WS_CHILD | win32con.WS_VISIBLE, 20, y + 4, 90, 20
        )
        edit_w = 430 if len(browses) <= 1 else 430 - (len(browses) - 1) * 76
        edit = self._child(
            "Edit", value,
            win32con.WS_CHILD | win32con.WS_VISIBLE | win32con.WS_BORDER | win32con.ES_AUTOHSCROLL,
            115, y, edit_w, 24,
        )
        self._edits[key] = edit
        bx = 115 + edit_w + 6
        for text, kind in browses:
            btn = self._child(
                "Button", text,
                win32con.WS_CHILD | win32con.WS_VISIBLE | win32con.BS_PUSHBUTTON,
                bx, y - 2, 70, 28,
            )
            self._browse_targets[btn] = (key, kind)
            bx += 74

    def _wndproc(self, hwnd, msg, wparam, lparam):
        if msg == win32con.WM_COMMAND:
            code = win32api.HIWORD(wparam)
            ctrl = win32api.LOWORD(wparam)
            if code == win32con.BN_CLICKED:
                if ctrl == 1:  # 保存
                    self._save()
                elif ctrl == 2:  # 取消
                    win32gui.EndDialog(hwnd, 0) if False else win32gui.DestroyWindow(hwnd)
                elif ctrl in self._browse_targets:
                    key, kind = self._browse_targets[ctrl]
                    self._do_browse(key, kind)
            return 0
        if msg == win32con.WM_CLOSE:
            win32gui.DestroyWindow(hwnd)
            return 0
        if msg == win32con.WM_DESTROY:
            win32gui.PostQuitMessage(0)
            return 0
        return win32gui.DefWindowProc(hwnd, msg, wparam, lparam)

    def _do_browse(self, key: str, kind: str) -> None:
        """按类型打开选择器；选目录时自动识别主 exe（FR-11）。"""
        if kind == "cover":
            path = pick_file("选择封面或图标",
                             "图片\0*.ico;*.png;*.jpg;*.jpeg;*.bmp\0所有文件\0*.*\0\0")
            if path:
                win32gui.SetWindowText(self._edits[key], path)
            return

        if kind == "dir":
            path = pick_directory("选择目录")
            if not path:
                return
            if key != "target":
                win32gui.SetWindowText(self._edits[key], path)
                return
            from .providers.directory import DirectoryProvider
            exe = DirectoryProvider()._find_main_exe(path)
            self._picked_install_dir = path
            if not exe:
                win32api.MessageBox(
                    self.hwnd,
                    f"该目录下没有找到可执行文件：\n{path}\n\n请改用「选 exe」手动指定。",
                    "提示", win32con.MB_OK | win32con.MB_ICONINFORMATION,
                )
                return
            win32gui.SetWindowText(self._edits["target"], exe)
            if not win32gui.GetWindowText(self._edits["name"]):
                win32gui.SetWindowText(self._edits["name"], ntpath.basename(path))
            if not win32gui.GetWindowText(self._edits["workdir"]):
                win32gui.SetWindowText(self._edits["workdir"], os.path.dirname(exe))
            return

        path = pick_file()
        if not path:
            return
        win32gui.SetWindowText(self._edits[key], path)
        if key == "target":
            if not win32gui.GetWindowText(self._edits["name"]):
                win32gui.SetWindowText(
                    self._edits["name"], ntpath.splitext(ntpath.basename(path))[0]
                )
            if not win32gui.GetWindowText(self._edits["workdir"]):
                win32gui.SetWindowText(self._edits["workdir"], os.path.dirname(path))

    def _save(self):
        name = win32gui.GetWindowText(self._edits["name"])
        target = win32gui.GetWindowText(self._edits["target"])
        if not name or not target:
            win32api.MessageBox(self.hwnd, "名称与启动目标不能为空", "提示", win32con.MB_OK)
            return
        g = self.game or Game(
            id=f"local:{ntpath.normpath(target).lower()}",
            source="local", launch_method="executable",
        )
        g.name = name
        g.launch_target = target
        g.launch_args = win32gui.GetWindowText(self._edits["args"])
        g.work_dir = win32gui.GetWindowText(self._edits["workdir"])
        g.icon_path = win32gui.GetWindowText(self._edits["cover"])
        # executable 方式必须显式设置工作目录：为空时取 exe 所在目录（FR-09/FR-11）
        if not g.work_dir and g.launch_method == "executable" and os.path.isfile(target):
            g.work_dir = os.path.dirname(target)
        if not g.install_dir:
            if getattr(self, "_picked_install_dir", "") and os.path.isdir(self._picked_install_dir):
                g.install_dir = self._picked_install_dir
            elif os.path.isfile(target):
                g.install_dir = os.path.dirname(target)
            else:
                g.install_dir = target
        g.user_edited = True
        self.result = g
        win32gui.DestroyWindow(self.hwnd)

    def show(self) -> Game | None:
        self._browse_targets = {}
        self._picked_install_dir = ""
        self.hwnd = win32gui.CreateWindowEx(
            win32con.WS_EX_DLGMODALFRAME, "LanEditDialog", self.title,
            win32con.WS_POPUP | win32con.WS_VISIBLE | win32con.WS_SYSMENU | win32con.WS_CAPTION,
            200, 150, 720, 360, 0, 0, win32gui.GetModuleHandle(None), None,
        )

        g = self.game
        self._add_field("name", "名称", g.name if g else "", 20)
        self._add_field("target", "启动目标", g.launch_target if g else "", 56,
                        (("选 exe", "file"), ("选目录", "dir")))
        self._add_field("args", "启动参数", g.launch_args if g else "", 92)
        self._add_field("workdir", "工作目录", g.work_dir if g else "", 128, (("浏览", "dir"),))
        self._add_field("cover", "封面/图标", g.icon_path if g else "", 164, (("浏览", "cover"),))

        win32gui.CreateWindowEx(
            0, "Button", "保存",
            win32con.WS_CHILD | win32con.WS_VISIBLE | win32con.BS_PUSHBUTTON,
            490, 240, 90, 32, self.hwnd, 1, win32gui.GetModuleHandle(None), None,
        )
        win32gui.CreateWindowEx(
            0, "Button", "取消",
            win32con.WS_CHILD | win32con.WS_VISIBLE | win32con.BS_PUSHBUTTON,
            600, 240, 90, 32, self.hwnd, 2, win32gui.GetModuleHandle(None), None,
        )

        # 模态消息循环
        win32gui.SetForegroundWindow(self.hwnd)
        while win32gui.IsWindow(self.hwnd):
            win32gui.PumpWaitingMessages()
            import time
            time.sleep(0.01)
        return self.result
