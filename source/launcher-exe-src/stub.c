/* AMRIATO.exe: opens the launcher (launcher\Launcher.ps1 beside this file) with Windows' own
   PowerShell and no console window. Anything after the exe's name is handed on to the script. */
#define UNICODE
#define _UNICODE
#include <windows.h>

static void fail(const wchar_t *text) { MessageBoxW(NULL, text, L"AMRIATO", MB_OK | MB_ICONERROR); }

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, LPWSTR args, int show)
{
    static wchar_t dir[1024], script[1200], sys[MAX_PATH], shell[MAX_PATH + 64], line[4096];
    (void)inst; (void)prev; (void)show;
    DWORD n = GetModuleFileNameW(NULL, dir, 1000);
    if (n == 0 || n >= 1000) { fail(L"The launcher could not find its own folder."); return 1; }
    wchar_t *cut = wcsrchr(dir, L'\\');
    if (!cut) { fail(L"The launcher could not find its own folder."); return 1; }
    *cut = 0;
    lstrcpyW(script, dir);
    lstrcatW(script, L"\\launcher\\Launcher.ps1");
    if (GetFileAttributesW(script) == INVALID_FILE_ATTRIBUTES) {
        fail(L"The \"launcher\" folder is missing next to AMRIATO.exe.\n\nKeep AMRIATO.exe and the launcher folder together.");
        return 2;
    }
    if (!GetSystemDirectoryW(sys, MAX_PATH)) { fail(L"Windows did not give its system folder."); return 3; }
    lstrcpyW(shell, sys);
    lstrcatW(shell, L"\\WindowsPowerShell\\v1.0\\powershell.exe");
    if (GetFileAttributesW(shell) == INVALID_FILE_ATTRIBUTES) { fail(L"Windows PowerShell was not found on this PC."); return 3; }
    if (lstrlenW(shell) + lstrlenW(script) + lstrlenW(args) + 96 >= 4096) { fail(L"The folder path is too long."); return 4; }
    lstrcpyW(line, L"\"");
    lstrcatW(line, shell);
    lstrcatW(line, L"\" -NoLogo -NoProfile -ExecutionPolicy Bypass -STA -File \"");
    lstrcatW(line, script);
    lstrcatW(line, L"\"");
    if (args && *args) { lstrcatW(line, L" "); lstrcatW(line, args); }
    STARTUPINFOW si;
    PROCESS_INFORMATION pi;
    ZeroMemory(&si, sizeof si);
    si.cb = sizeof si;
    if (!CreateProcessW(shell, line, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, sys, &si, &pi)) {
        fail(L"The launcher could not be started.");
        return 5;
    }
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    return 0;
}
