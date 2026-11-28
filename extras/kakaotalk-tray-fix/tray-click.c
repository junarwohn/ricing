/* Position KakaoTalk's native menu in physical XWayland coordinates. */
#include <windows.h>
#include <tlhelp32.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "menu-position.h"

static HWND tray;
static unsigned int count;
static DWORD kakao_pid;
static HWND popup;
static unsigned int menu_count;

static BOOL CALLBACK find_menu(HWND window, LPARAM unused)
{
    char cls[64] = {0};
    DWORD pid = 0;
    GetWindowThreadProcessId(window, &pid);
    if (pid != kakao_pid || !IsWindowVisible(window)) return TRUE;
    GetClassNameA(window, cls, sizeof(cls));
    if (strcmp(cls, "#32768")) return TRUE;
    if (!popup) popup = window;
    menu_count++;
    return TRUE;
}

static void find_kakao(void)
{
    HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    PROCESSENTRY32W entry = {.dwSize = sizeof(entry)};
    if (snapshot == INVALID_HANDLE_VALUE) return;
    if (Process32FirstW(snapshot, &entry)) do {
        if (!lstrcmpiW(entry.szExeFile, L"KakaoTalk.exe")) {
            kakao_pid = entry.th32ProcessID;
            break;
        }
    } while (Process32NextW(snapshot, &entry));
    CloseHandle(snapshot);
}

static HWND wait_for_menu(unsigned int attempts)
{
    while (attempts--) {
        popup = NULL;
        menu_count = 0;
        EnumWindows(find_menu, 0);
        if (popup) return popup;
        Sleep(10);
    }
    return NULL;
}

static BOOL CALLBACK inspect(HWND window, LPARAM unused)
{
    char cls[128] = {0};
    GetClassNameA(window, cls, sizeof(cls));
    if (!strcmp(cls, "__wine_tray_icon")) {
        tray = window;
        count++;
    }
    return TRUE;
}

static BOOL CALLBACK inspect_top(HWND window, LPARAM unused)
{
    inspect(window, 0);
    EnumChildWindows(window, inspect, 0);
    return TRUE;
}

int main(int argc, char **argv)
{
    BOOL dismiss = argc == 2 && !strcmp(argv[1], "--dismiss");
    BOOL legacy = argc == 8;
    BOOL logical_anchor = argc == 10 && !strcmp(argv[1], "--context-menu-logical");
    if (!dismiss && !logical_anchor
        && ((argc != 10 && !legacy) || strcmp(argv[1], "--context-menu"))) return 1;
    SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    find_kakao();
    if (!kakao_pid) return 2;
    if (dismiss) {
        if (wait_for_menu(1)) {
            DWORD_PTR result;
            SendMessageTimeoutW(GetWindow(popup, GW_OWNER), WM_CANCELMODE, 0, 0,
                                SMTO_ABORTIFHUNG, 500, &result);
        }
        return 0;
    }
    EnumWindows(inspect_top, 0);
    /* This dedicated prefix should have exactly one tray icon. */
    if (count != 1) {
        fprintf(stderr, "Expected one Wine tray icon; found %u\n", count);
        return 2;
    }
    /* Let the original click create the menu. Fall back only if it fails. */
    if (!wait_for_menu(40)) {
        SendNotifyMessageW(tray, WM_RBUTTONDOWN, MK_RBUTTON, MAKELPARAM(10, 10));
        Sleep(50);
        SendNotifyMessageW(tray, WM_RBUTTONUP, 0, MAKELPARAM(10, 10));
        if (!wait_for_menu(50)) return 3;
    }
    /* XEmbed bypasses an open menu's mouse grab; repeated right-clicks can
       otherwise create nested copies. Cancel them before opening one menu. */
    if (menu_count > 1) {
        DWORD_PTR result;
        if (!SendMessageTimeoutW(GetWindow(popup, GW_OWNER), WM_CANCELMODE, 0, 0,
                                 SMTO_ABORTIFHUNG, 500, &result)) return 6;
        Sleep(30);
        SendNotifyMessageW(tray, WM_RBUTTONDOWN, MK_RBUTTON, MAKELPARAM(10, 10));
        Sleep(50);
        SendNotifyMessageW(tray, WM_RBUTTONUP, 0, MAKELPARAM(10, 10));
        if (!wait_for_menu(50)) return 3;
    }
    RECT rect;
    if (!GetWindowRect(popup, &rect)) return 4;
    struct tray_point anchor = {atoi(argv[2]), atoi(argv[3])}, position;
    int screen_left = GetSystemMetrics(SM_XVIRTUALSCREEN);
    int screen_top = GetSystemMetrics(SM_YVIRTUALSCREEN);
    struct tray_rect screen = {screen_left, screen_top,
        screen_left + GetSystemMetrics(SM_CXVIRTUALSCREEN),
        screen_top + GetSystemMetrics(SM_CYVIRTUALSCREEN)}, work;
    int width = rect.right - rect.left, height = rect.bottom - rect.top;
    int valid;
    if (legacy) {
        struct tray_rect reported_work = {atoi(argv[4]), atoi(argv[5]), atoi(argv[6]), atoi(argv[7])};
        valid = GetSystemMetrics(SM_CMONITORS) == 1 &&
            tray_legacy_menu_position(reported_work, screen, anchor, width, height, &work, &position);
    } else {
        int logical_width = atoi(argv[4]), logical_height = atoi(argv[5]);
        struct tray_rect logical_work = {atoi(argv[6]), atoi(argv[7]), atoi(argv[8]), atoi(argv[9])};
        valid = logical_anchor
            ? tray_menu_position_logical_anchor(logical_width, logical_height, logical_work,
                                                screen, anchor, width, height, &work, &position)
            : tray_menu_position(logical_width, logical_height, logical_work, screen,
                                 anchor, width, height, &work, &position);
    }
    if (!valid) {
        fprintf(stderr, "Incompatible menu geometry: Wine=%d,%d,%d,%d legacy=%d anchor=%d,%d\n",
                screen.left, screen.top, screen.right, screen.bottom,
                legacy, anchor.x, anchor.y);
        return 7;
    }
    fprintf(stdout, "Geometry v2 legacy=%d Wine screen=%d,%d,%d,%d work=%d,%d,%d,%d\n", legacy,
            screen.left, screen.top, screen.right, screen.bottom,
            work.left, work.top, work.right, work.bottom);
    if (!SetWindowPos(popup, NULL, position.x, position.y, 0, 0,
                      SWP_NOACTIVATE | SWP_NOSIZE | SWP_NOZORDER | SWP_ASYNCWINDOWPOS)) return 5;
    Sleep(80);
    if (!GetWindowRect(popup, &rect)) return 4;
    fprintf(stdout, "Menu positioned at %d,%d size=%dx%d\n", rect.left, rect.top,
            rect.right - rect.left, rect.bottom - rect.top);
    return 0;
}
