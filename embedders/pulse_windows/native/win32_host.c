// T-030 Win32/DIBSection C runner for Pulse.
//
// Plays the role of Flutter's Windows embedder
// (engine/src/flutter/shell/platform/windows/flutter_window.cc HandleMessage,
// OnBitmapSurfaceUpdated) against pulse_embedder_abi.h:
//   pulse_embedder_create / send_pointer / pump_frame / copy_rgba /
//   copy_semantics_json / destroy.
//
// Pointer coordinates arrive as physical client pixels (GET_X_LPARAM). The
// Pulse ABI currently lays out in the size passed to create(), so this host
// converts physical pixels to logical pixels with dpi/96 before talking to
// the ABI, matching FlutterWindow::GetDpiScale and the Blood
// WindowsEmbedderHost translator.
//
// Rendering: Pulse rasterizes at the logical size (ViewConfiguration is
// logical). WM_PAINT StretchBlts that DIB to the physical client rect, so at
// 192 DPI an 800x600 logical frame fills a 1600x1200 client (upscaled, not
// rendered at native resolution; see docs/evidence/T-030.md deviations).
//
// Live Windows compilation and GUI execution are untested on the macOS
// founding host. This file is written so a Windows toolchain can compile it
// against a generated pulse_embedder_abi.h.
//
// Build (Windows, after emitting the ABI staticlib + header):
//   cmake -S embedders/pulse_windows/native -B build/pulse_windows \
//     -DPULSE_ABI_LIB=... -DPULSE_ABI_INCLUDE=...
//   cmake --build build/pulse_windows

#ifdef _WIN32

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "pulse_embedder_abi.h"

enum {
    PHASE_UP = 1,
    PHASE_DOWN = 2,
    PHASE_MOVE = 3
};

static const UINT kDefaultDpi = 96;
static const wchar_t kClassName[] = L"PulseWindowsHost";
static const wchar_t kWindowTitle[] = L"Pulse";

typedef struct HostState {
    int32_t engine;
    UINT dpi;
    UINT physical_width;
    UINT physical_height;
    uint32_t logical_width;
    uint32_t logical_height;
    int pointer_down;
    uint8_t *bgra;
    size_t bgra_len;
    HBITMAP dib;
    void *dib_bits;
    HDC dib_dc;
    uint32_t dib_width;
    uint32_t dib_height;
} HostState;

static HostState g_host;

static UINT query_dpi(HWND hwnd) {
    HMODULE user32 = GetModuleHandleW(L"user32.dll");
    if (user32 != NULL) {
        typedef UINT(WINAPI * GetDpiForWindowFn)(HWND);
        // Cast through void(*)(void) so clang/MinGW -Wcast-function-type
        // accept the FARPROC conversion.
        GetDpiForWindowFn fn =
            (GetDpiForWindowFn)(void (*)(void))GetProcAddress(user32, "GetDpiForWindow");
        if (fn != NULL && hwnd != NULL) {
            UINT dpi = fn(hwnd);
            if (dpi != 0) {
                return dpi;
            }
        }
    }
    HDC dc = GetDC(hwnd);
    UINT dpi = kDefaultDpi;
    if (dc != NULL) {
        int caps = GetDeviceCaps(dc, LOGPIXELSX);
        if (caps > 0) {
            dpi = (UINT)caps;
        }
        ReleaseDC(hwnd, dc);
    }
    return dpi;
}

static uint32_t physical_to_logical_extent(UINT physical, UINT dpi) {
    if (dpi == 0) {
        dpi = kDefaultDpi;
    }
    // Round to nearest logical pixel so an 800x600 @ 96 DPI stays 800x600.
    return (uint32_t)((physical * kDefaultDpi + dpi / 2) / dpi);
}

static double physical_to_logical_coord(int physical, UINT dpi) {
    if (dpi == 0) {
        dpi = kDefaultDpi;
    }
    return ((double)physical * (double)kDefaultDpi) / (double)dpi;
}

static void destroy_dib(HostState *host) {
    if (host->dib_dc != NULL) {
        if (host->dib != NULL) {
            SelectObject(host->dib_dc, GetStockObject(BLACK_BRUSH));
        }
        DeleteDC(host->dib_dc);
        host->dib_dc = NULL;
    }
    if (host->dib != NULL) {
        DeleteObject(host->dib);
        host->dib = NULL;
        host->dib_bits = NULL;
    }
    host->dib_width = 0;
    host->dib_height = 0;
}

static int ensure_dib(HostState *host, uint32_t width, uint32_t height) {
    // Compare against the DIB's own extent: recreate_engine updates
    // logical_width/height before calling here.
    if (host->dib != NULL && host->dib_width == width && host->dib_height == height) {
        return 1;
    }
    destroy_dib(host);
    BITMAPINFO bmi;
    memset(&bmi, 0, sizeof bmi);
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = (LONG)width;
    bmi.bmiHeader.biHeight = -(LONG)height; // top-down, matching Flutter OnBitmapSurfaceUpdated
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;
    HDC screen = GetDC(NULL);
    host->dib = CreateDIBSection(screen, &bmi, DIB_RGB_COLORS, &host->dib_bits, NULL, 0);
    ReleaseDC(NULL, screen);
    if (host->dib == NULL || host->dib_bits == NULL) {
        return 0;
    }
    host->dib_dc = CreateCompatibleDC(NULL);
    if (host->dib_dc == NULL) {
        destroy_dib(host);
        return 0;
    }
    SelectObject(host->dib_dc, host->dib);
    host->dib_width = width;
    host->dib_height = height;
    return 1;
}

static int recreate_engine(HostState *host) {
    uint32_t lw = physical_to_logical_extent(host->physical_width, host->dpi);
    uint32_t lh = physical_to_logical_extent(host->physical_height, host->dpi);
    if (lw == 0 || lh == 0) {
        return 0;
    }
    if (host->engine > 0) {
        pulse_embedder_destroy(host->engine);
        host->engine = 0;
    }
    host->engine = pulse_embedder_create(lw, lh);
    if (host->engine <= 0) {
        return 0;
    }
    host->logical_width = lw;
    host->logical_height = lh;
    if (!ensure_dib(host, lw, lh)) {
        return 0;
    }
    pulse_embedder_pump_frame(host->engine, 0);
    return 1;
}

static void rgba_to_bgra(const uint8_t *rgba, uint8_t *bgra, size_t nbytes) {
    size_t i;
    for (i = 0; i + 3 < nbytes; i += 4) {
        bgra[i + 0] = rgba[i + 2];
        bgra[i + 1] = rgba[i + 1];
        bgra[i + 2] = rgba[i + 0];
        bgra[i + 3] = rgba[i + 3];
    }
}

static int pull_frame(HostState *host) {
    int32_t need = pulse_embedder_copy_rgba(host->engine, NULL, 0);
    if (need <= 0) {
        return 0;
    }
    uint8_t *rgba = (uint8_t *)malloc((size_t)need);
    if (rgba == NULL) {
        return 0;
    }
    int32_t got = pulse_embedder_copy_rgba(host->engine, rgba, (size_t)need);
    if (got != need) {
        free(rgba);
        return 0;
    }
    if (host->bgra_len != (size_t)need) {
        free(host->bgra);
        host->bgra = (uint8_t *)malloc((size_t)need);
        host->bgra_len = host->bgra == NULL ? 0 : (size_t)need;
    }
    if (host->bgra == NULL) {
        free(rgba);
        return 0;
    }
    rgba_to_bgra(rgba, host->bgra, (size_t)need);
    free(rgba);
    if (host->dib_bits != NULL &&
        (size_t)need == (size_t)host->dib_width * (size_t)host->dib_height * 4u) {
        memcpy(host->dib_bits, host->bgra, (size_t)need);
    }
    return 1;
}

static void send_pointer(HostState *host, int phase, int x, int y) {
    if (host->engine <= 0) {
        return;
    }
    double lx = physical_to_logical_coord(x, host->dpi);
    double ly = physical_to_logical_coord(y, host->dpi);
    pulse_embedder_send_pointer(host->engine, phase, lx, ly, 0);
}

static LRESULT CALLBACK wnd_proc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam) {
    HostState *host = &g_host;
    switch (msg) {
    case WM_CREATE: {
        RECT rc;
        GetClientRect(hwnd, &rc);
        host->physical_width = (UINT)(rc.right - rc.left);
        host->physical_height = (UINT)(rc.bottom - rc.top);
        host->dpi = query_dpi(hwnd);
        if (!recreate_engine(host)) {
            return -1;
        }
        pull_frame(host);
        return 0;
    }
    case WM_DPICHANGED: {
        UINT new_dpi = HIWORD(wparam);
        RECT *suggested = (RECT *)lparam;
        RECT rc;
        host->dpi = new_dpi != 0 ? new_dpi : kDefaultDpi;
        if (suggested != NULL) {
            SetWindowPos(hwnd, NULL, suggested->left, suggested->top,
                         suggested->right - suggested->left,
                         suggested->bottom - suggested->top,
                         SWP_NOZORDER | SWP_NOACTIVATE);
        }
        // SetWindowPos only sends WM_SIZE when the size changes. Re-apply
        // metrics here so a DPI change with an unchanged suggested size still
        // rebuilds the logical viewport at the new scale.
        GetClientRect(hwnd, &rc);
        if (rc.right - rc.left > 0 && rc.bottom - rc.top > 0) {
            host->physical_width = (UINT)(rc.right - rc.left);
            host->physical_height = (UINT)(rc.bottom - rc.top);
            uint32_t lw = physical_to_logical_extent(host->physical_width, host->dpi);
            uint32_t lh = physical_to_logical_extent(host->physical_height, host->dpi);
            if (host->engine <= 0 || lw != host->logical_width || lh != host->logical_height) {
                recreate_engine(host);
                pull_frame(host);
            }
            InvalidateRect(hwnd, NULL, FALSE);
        }
        return 0;
    }
    case WM_SIZE: {
        UINT w = (UINT)LOWORD(lparam);
        UINT h = (UINT)HIWORD(lparam);
        // flutter_window.cc: 0x0 is WindowStateEvent::kHide. Keep the last
        // non-empty extent so a later DPI change or restore is well-defined.
        if (w == 0 || h == 0) {
            return 0;
        }
        host->physical_width = w;
        host->physical_height = h;
        {
            uint32_t lw = physical_to_logical_extent(w, host->dpi);
            uint32_t lh = physical_to_logical_extent(h, host->dpi);
            if (host->engine > 0 && lw == host->logical_width && lh == host->logical_height) {
                InvalidateRect(hwnd, NULL, FALSE);
                return 0;
            }
        }
        recreate_engine(host);
        pull_frame(host);
        InvalidateRect(hwnd, NULL, FALSE);
        return 0;
    }
    case WM_LBUTTONDOWN:
        SetCapture(hwnd);
        host->pointer_down = 1;
        send_pointer(host, PHASE_DOWN, (int)(short)LOWORD(lparam), (int)(short)HIWORD(lparam));
        return 0;
    case WM_MOUSEMOVE:
        if (host->pointer_down) {
            send_pointer(host, PHASE_MOVE, (int)(short)LOWORD(lparam), (int)(short)HIWORD(lparam));
        }
        return 0;
    case WM_LBUTTONUP:
        send_pointer(host, PHASE_UP, (int)(short)LOWORD(lparam), (int)(short)HIWORD(lparam));
        host->pointer_down = 0;
        ReleaseCapture();
        pulse_embedder_pump_frame(host->engine, 16667);
        pull_frame(host);
        InvalidateRect(hwnd, NULL, FALSE);
        return 0;
    case WM_KEYDOWN:
        // Key delivery is implemented in the Blood WindowsEmbedderHost.
        // The current pulse_embedder_abi C surface has no send_key entry.
        return 0;
    case WM_PAINT: {
        PAINTSTRUCT ps;
        HDC dc = BeginPaint(hwnd, &ps);
        if (host->dib_dc != NULL) {
            // The DIB holds the logical-size frame Pulse rasterizes; scale it
            // up to the physical client so it lines up with pointer input,
            // which send_pointer divides by dpi/96.
            SetStretchBltMode(dc, HALFTONE);
            SetBrushOrgEx(dc, 0, 0, NULL);
            StretchBlt(dc, 0, 0, (int)host->physical_width, (int)host->physical_height,
                       host->dib_dc, 0, 0, (int)host->dib_width, (int)host->dib_height,
                       SRCCOPY);
        }
        EndPaint(hwnd, &ps);
        return 0;
    }
    case WM_DESTROY:
        if (host->engine > 0) {
            pulse_embedder_destroy(host->engine);
            host->engine = 0;
        }
        destroy_dib(host);
        free(host->bgra);
        host->bgra = NULL;
        PostQuitMessage(0);
        return 0;
    default:
        return DefWindowProcW(hwnd, msg, wparam, lparam);
    }
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE prev, PWSTR cmd, int show) {
    WNDCLASSW wc;
    HWND hwnd;
    MSG msg;
    (void)prev;
    (void)cmd;
    memset(&wc, 0, sizeof wc);
    wc.lpfnWndProc = wnd_proc;
    wc.hInstance = instance;
    wc.hCursor = LoadCursor(NULL, IDC_ARROW);
    wc.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
    wc.lpszClassName = kClassName;
    if (!RegisterClassW(&wc)) {
        return 1;
    }
    memset(&g_host, 0, sizeof g_host);
    hwnd = CreateWindowExW(0, kClassName, kWindowTitle, WS_OVERLAPPEDWINDOW,
                           CW_USEDEFAULT, CW_USEDEFAULT, 800, 600,
                           NULL, NULL, instance, NULL);
    if (hwnd == NULL) {
        return 1;
    }
    ShowWindow(hwnd, show);
    UpdateWindow(hwnd);
    while (GetMessageW(&msg, NULL, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    return (int)msg.wParam;
}

#else

// Non-Windows hosts cannot compile the GUI runner. Keep a translation unit so
// the file is a valid C source on macOS syntax checkers that define no _WIN32.
int pulse_windows_host_untested_on_this_platform(void) {
    return 0;
}

#endif
