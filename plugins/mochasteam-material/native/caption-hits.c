/* Windows draws the dot hover only when the window's hit test names a caption button, and
   Steam never does. DwmDefWindowProc is Windows' own answer for exactly the dots it drew,
   so it is asked first; everything else goes to Steam untouched. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <dwmapi.h>

/* The plugin runs in Millennium's own program, not the one that owns Steam's window, so the
   hook has to carry this DLL across and the DLL has to stay there once it is in. */
static HINSTANCE g_self;

BOOL WINAPI DllMain(HINSTANCE self, DWORD reason, LPVOID reserved) {
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) g_self = self;
    return TRUE;
}

static LRESULT CALLBACK Proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    WNDPROC old = (WNDPROC)GetPropW(hwnd, L"MochaOldProc5");
    LRESULT dr = 0;
    if (old == Proc) old = NULL;
    if (msg == WM_NCDESTROY) {
        if (old) SetWindowLongPtrW(hwnd, GWLP_WNDPROC, (LONG_PTR)old);
        RemovePropW(hwnd, L"MochaOldProc5");
        if (old) return CallWindowProcW(old, hwnd, msg, wp, lp);
        return DefWindowProcW(hwnd, msg, wp, lp);
    }
    if (msg == WM_NCHITTEST) {
        if (DwmDefWindowProc(hwnd, msg, wp, lp, &dr) &&
            (dr == HTMINBUTTON || dr == HTMAXBUTTON || dr == HTCLOSE))
            return dr;
    } else if (msg == WM_NCMOUSEMOVE || msg == WM_NCMOUSELEAVE || msg == WM_MOUSELEAVE) {
        if (DwmDefWindowProc(hwnd, msg, wp, lp, &dr)) return dr;
    }
    /* Steam swallows these, so the dots never get their hot or pressed look. */
    if (msg == WM_NCMOUSEMOVE || msg == 0x02A2 /* WM_NCMOUSELEAVE */)
        return DefWindowProcW(hwnd, msg, wp, lp);
    if ((msg == WM_NCLBUTTONDOWN || msg == WM_NCLBUTTONUP || msg == WM_NCLBUTTONDBLCLK) &&
        (wp == HTMINBUTTON || wp == HTMAXBUTTON || wp == HTCLOSE))
        return DefWindowProcW(hwnd, msg, wp, lp);
    if (old) return CallWindowProcW(old, hwnd, msg, wp, lp);
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static LRESULT CALLBACK OnThread(int code, WPARAM wp, LPARAM lp) {
    if (code == HC_ACTION) {
        const CWPSTRUCT* msg = (const CWPSTRUCT*)lp;
        if (msg && msg->hwnd && GetPropW(msg->hwnd, L"MochaCaptionHits") == (HANDLE)1) {
            HMODULE pinned;
            WNDPROC old = (WNDPROC)GetWindowLongPtrW(msg->hwnd, GWLP_WNDPROC);
            RemovePropW(msg->hwnd, L"MochaCaptionHits");
            /* Never unload: the window keeps calling into this DLL after the hook is gone. */
            if (old && old != Proc &&
                GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_PIN | GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS,
                                   (LPCWSTR)(void*)Proc, &pinned) &&
                SetPropW(msg->hwnd, L"MochaOldProc5", (HANDLE)old))
                SetWindowLongPtrW(msg->hwnd, GWLP_WNDPROC, (LONG_PTR)Proc);
        }
    }
    return CallNextHookEx(NULL, code, wp, lp);
}

__declspec(dllexport) DWORD WINAPI InstallCaptionHits(LPVOID hwnd) {
    DWORD tid, err;
    HHOOK hook;
    if (!hwnd || !IsWindow((HWND)hwnd)) return 2;
    if (GetPropW((HWND)hwnd, L"MochaOldProc5")) return 1;
    SetPropW((HWND)hwnd, L"MochaCaptionHits", (HANDLE)1);
    tid = GetWindowThreadProcessId((HWND)hwnd, NULL);
    hook = SetWindowsHookExW(WH_CALLWNDPROC, OnThread, g_self, tid);
    if (!hook) {
        RemovePropW((HWND)hwnd, L"MochaCaptionHits");
        err = GetLastError();
        return err ? 1000 + err : 4;
    }
    SendMessageW((HWND)hwnd, WM_NULL, 0, 0);
    UnhookWindowsHookEx(hook);
    return GetPropW((HWND)hwnd, L"MochaOldProc5") ? 1 : 5;
}
