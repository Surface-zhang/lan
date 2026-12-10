// 无标题栏窗口的原生操作（Windows）：拖动、最小化、最大化切换、关闭、状态查询。
//
// 窗口在 win32_window.cpp 里以 WS_OVERLAPPEDWINDOW & ~WS_CAPTION 创建，
// 因此没有系统标题栏与胶囊按钮，但可缩放边框、贴边、任务栏行为仍是系统原生。
// 拖动采用经典方案：ReleaseCapture + 发送 WM_NCLBUTTONDOWN(HTCAPTION)，
// 由系统接管移动/贴边——比手动 SetWindowPos 更顺滑（贴边吸附、多屏都对）。

import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';

const int _wmNcLButtonDown = 0x00A1;
const int _htCaption = 2;
const int _wmClose = 0x0010;
const int _swMaximize = 3;
const int _swMinimize = 6;
const int _swRestore = 9;

/// 缩放热区 → 系统 HT 命中码（与 Windows 的 HTLEFT…HTBOTTOMRIGHT 一致）。
/// 按下时把命中码发给窗口，系统会进入自己的缩放循环（跟原生边框一致）。
enum ResizeEdge {
  left(10),
  right(11),
  top(12),
  topLeft(13),
  topRight(14),
  bottom(15),
  bottomLeft(16),
  bottomRight(17);

  final int ht;
  const ResizeEdge(this.ht);
}

class _Win {
  _Win()
      : _user32 = ffi.DynamicLibrary.open('user32.dll'),
        _findWindow = ffi.DynamicLibrary.open('user32.dll').lookupFunction<
            ffi.IntPtr Function(ffi.Pointer<Utf16>, ffi.Pointer<Utf16>),
            int Function(ffi.Pointer<Utf16>, ffi.Pointer<Utf16>)>(
            'FindWindowW') {
    _releaseCapture = _user32.lookupFunction<ffi.Int32 Function(),
        int Function()>('ReleaseCapture');
    _sendMessage = _user32.lookupFunction<
        ffi.IntPtr Function(
            ffi.IntPtr, ffi.Uint32, ffi.UintPtr, ffi.IntPtr),
        int Function(int, int, int, int)>('SendMessageW');
    _postMessage = _user32.lookupFunction<
        ffi.Int32 Function(ffi.IntPtr, ffi.Uint32, ffi.UintPtr, ffi.IntPtr),
        int Function(int, int, int, int)>('PostMessageW');
    _showWindow = _user32.lookupFunction<ffi.Int32 Function(ffi.IntPtr, ffi.Int32),
        int Function(int, int)>('ShowWindow');
    _isZoomed = _user32.lookupFunction<ffi.Int32 Function(ffi.IntPtr),
        int Function(int)>('IsZoomed');
  }

  final ffi.DynamicLibrary _user32;
  final int Function(ffi.Pointer<Utf16>, ffi.Pointer<Utf16>) _findWindow;
  late final int Function() _releaseCapture;
  late final int Function(int, int, int, int) _sendMessage;
  late final int Function(int, int, int, int) _postMessage;
  late final int Function(int, int) _showWindow;
  late final int Function(int) _isZoomed;

  int get hwnd {
    final name = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
    try {
      return _findWindow(name, ffi.nullptr);
    } finally {
      calloc.free(name);
    }
  }
}

_Win? _win;
_Win? get _w {
  if (!Platform.isWindows) return null;
  return _win ??= _Win();
}

/// 鼠标在当前窗口按下时调用：交给系统接管窗口移动（保留贴边吸附）。
void startWindowDrag() {
  final w = _w;
  if (w == null) return;
  final hwnd = w.hwnd;
  if (hwnd == 0) return;
  w._releaseCapture();
  w._sendMessage(hwnd, _wmNcLButtonDown, _htCaption, 0);
}

/// 鼠标在窗口边缘按下时调用：交给系统接管缩放。
void startWindowResize(ResizeEdge edge) {
  final w = _w;
  if (w == null) return;
  final hwnd = w.hwnd;
  if (hwnd == 0) return;
  w._releaseCapture();
  w._sendMessage(hwnd, _wmNcLButtonDown, edge.ht, 0);
}

bool isWindowMaximized() {
  final w = _w;
  if (w == null) return false;
  final hwnd = w.hwnd;
  return hwnd != 0 && w._isZoomed(hwnd) != 0;
}

void minimizeWindow() {
  final w = _w;
  if (w == null) return;
  final hwnd = w.hwnd;
  if (hwnd != 0) w._showWindow(hwnd, _swMinimize);
}

/// 最大化 / 还原 切换。
void toggleMaximizeWindow() {
  final w = _w;
  if (w == null) return;
  final hwnd = w.hwnd;
  if (hwnd == 0) return;
  w._showWindow(hwnd, w._isZoomed(hwnd) != 0 ? _swRestore : _swMaximize);
}

void closeWindow() {
  final w = _w;
  if (w == null) return;
  final hwnd = w.hwnd;
  if (hwnd != 0) w._postMessage(hwnd, _wmClose, 0, 0);
}
