import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Windows 系统级磨砂玻璃（Acrylic）：让桌面像素在窗口背后被模糊，
/// Morrow 风格的「通透」底子。调用失败时静默降级为普通深色画布。
///
/// 使用的是未公开 API SetWindowCompositionAttribute + ACCENT_POLICY：
///   ACCENT_ENABLE_ACRYLICBLURBEHIND = 4
///   WCA_ACCENT_POLICY = 19
///   GradientColor 为 AABBGGRR 半透明底色。

final class _AccentPolicy extends ffi.Struct {
  @ffi.Uint32()
  external int accentState;

  @ffi.Uint32()
  external int accentFlags;

  @ffi.Uint32()
  external int gradientColor; // 0xAABBGGRR

  @ffi.Uint32()
  external int animationId;
}

final class _AttrData extends ffi.Struct {
  @ffi.Uint32()
  external int attrib; // WCA_ACCENT_POLICY = 19

  external ffi.Pointer<_AccentPolicy> data;

  @ffi.Size()
  external int sizeOfData;
}

bool enableAcrylicBlur({bool dark = true}) {
  try {
    if (!Platform.isWindows) return false;
    final user32 = ffi.DynamicLibrary.open('user32.dll');
    final findWindow = user32.lookupFunction<
        ffi.IntPtr Function(ffi.Pointer<Utf16>, ffi.Pointer<Utf16>),
        int Function(ffi.Pointer<Utf16>, ffi.Pointer<Utf16>)>(
        'FindWindowW');
    final setAttr = user32.lookupFunction<
        ffi.Int32 Function(ffi.IntPtr, ffi.Pointer<_AttrData>),
        int Function(int, ffi.Pointer<_AttrData>)>(
        'SetWindowCompositionAttribute');

    final className = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
    final hwnd = findWindow(className, ffi.nullptr);
    calloc.free(className);

    if (hwnd == 0) return false;

    final policy = calloc<_AccentPolicy>();
    policy.ref.accentState = 4; // ACCENT_ENABLE_ACRYLICBLURBEHIND
    policy.ref.accentFlags = 2;
    // 半透明底与主题一致（AABBGGRR）
    policy.ref.gradientColor = dark ? 0x8C262623 : 0xA0F8F6F6;
    policy.ref.animationId = 0;

    final data = calloc<_AttrData>();
    data.ref.attrib = 19; // WCA_ACCENT_POLICY
    data.ref.data = policy;
    data.ref.sizeOfData = 16;

    final ok = setAttr(hwnd, data) != 0;
    calloc.free(data);
    calloc.free(policy);
    return ok;
  } catch (_) {
    return false;
  }
}


/// 让 Windows 原生标题栏跟随深浅主题（DWM 沉浸式深色 + 标题栏配色）。
/// 非 Win11 时前两项可能无效，静默忽略。
void applyWindowChrome({required bool dark}) {
  if (!Platform.isWindows) return;
  try {
    final user32 = ffi.DynamicLibrary.open('user32.dll');
    final findWindow = user32.lookupFunction<
        ffi.IntPtr Function(ffi.Pointer<Utf16>, ffi.Pointer<Utf16>),
        int Function(ffi.Pointer<Utf16>, ffi.Pointer<Utf16>)>(
        'FindWindowW');
    final className = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
    final hwnd = findWindow(className, ffi.nullptr);
    calloc.free(className);
    if (hwnd == 0) return;

    final dwm = ffi.DynamicLibrary.open('dwmapi.dll');
    final setAttr = dwm.lookupFunction<
        ffi.Int32 Function(ffi.IntPtr, ffi.Uint32, ffi.Pointer<ffi.Uint32>,
            ffi.Uint32),
        int Function(
            int, int, ffi.Pointer<ffi.Uint32>, int)>('DwmSetWindowAttribute');

    final v = calloc<ffi.Uint32>();
    v.value = dark ? 1 : 0;
    setAttr(hwnd, 20, v, 4); // DWMWA_USE_IMMERSIVE_DARK_MODE
    // 窗口是无边框的（客户区已铺满整个窗口矩形），没有系统标题栏，
    // 因此不再设置 DWMWA_CAPTION_COLOR / DWMWA_TEXT_COLOR：
    // 那两色只会被 DWM 用在窗口边缘的边框带上，浅色时就是那条白线。
    calloc.free(v);
  } catch (_) {
    // 老系统无该属性时保持系统默认标题栏
  }
}

/// 同步 Acrylic 底色与标题栏配色。
void syncWindowChrome(bool dark) {
  enableAcrylicBlur(dark: dark);
  applyWindowChrome(dark: dark);
}
