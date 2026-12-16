// Native, offline tests. Win32 calls are captured instead of invoking any GUI.
#include <assert.h>
#include <stdio.h>
#define INNAIO_TEST
#include "launcher.c"

static const WCHAR *program, *browser, *install_root, *registered, *message;
static int page_exists, started, shell_status;

static int equal(const WCHAR *a, const WCHAR *b) {
    while (*a && *a == *b) { a++; b++; }
    return *a == *b;
}

DWORD GetModuleFileNameW(void *module, WCHAR *dest, DWORD count) {
    assert(!module && count == limit);
    return append(dest, 0, program) ? length(dest) : count;
}
DWORD GetFileAttributesW(const WCHAR *path) {
    if (path == page) return page_exists ? 0 : INVALID_FILE_ATTRIBUTES;
    return browser && equal(path, browser) ? 0 : INVALID_FILE_ATTRIBUTES;
}
DWORD GetEnvironmentVariableW(const WCHAR *key, WCHAR *dest, DWORD count) {
    if (install_root && equal(key, L"LOCALAPPDATA")) {
        assert(append(dest, 0, install_root) && length(dest) < count);
        return length(dest);
    }
    return 0;
}
long RegGetValueW(HKEY hive, const WCHAR *key, const WCHAR *value, DWORD flags,
                  DWORD *type, void *dest, DWORD *bytes) {
    assert(!value && !type && key && flags);
    if (!registered || hive != HKEY_CURRENT_USER) return 2;
    assert(*bytes > length(registered) * 2 && append(dest, 0, registered));
    *bytes = (length(registered) + 1) * 2;
    return 0;
}
void *ShellExecuteW(void *owner, const WCHAR *verb, const WCHAR *file, const WCHAR *args,
                    const WCHAR *cwd, int show) {
    assert(!owner && equal(verb, L"open") && equal(file, browser) && args == argument);
    assert(!cwd && show == SW_SHOWNORMAL);
    started++;
    return (void *)(INT_PTR)shell_status;
}
int MessageBoxW(void *owner, const WCHAR *text, const WCHAR *title, unsigned style) {
    assert(!owner && equal(title, L"音诺同传") && style == MB_ICONERROR);
    message = text;
    return 1;
}

int main(void) {
    program = L"C:\\音诺 100% #&🎵\\InnAIOLive.exe";
    install_root = L"D:\\用户 1\\AppData\\Local";
    browser = L"D:\\用户 1\\AppData\\Local\\Google\\Chrome\\Application\\chrome.exe";
    page_exists = 1;
    shell_status = 33;
    assert(run_app() == 0 && !message && started == 1);
    assert(equal(page, L"C:\\音诺 100% #&🎵\\app\\index.html"));
    assert(equal(argument, L"--app=file:///C:/%E9%9F%B3%E8%AF%BA%20100%25%20%23%26%F0%9F%8E%B5/app/index.html"));
    install_root = 0;
    program = L"\\\\?\\D:\\Café\\My version\\InnAIOLive.exe";
    registered = browser = L"D:\\My Browser\\CHROME.EXE";
    assert(run_app() == 0 && !message && started == 2);
    assert(equal(argument, L"--app=file:///D:/Caf%C3%A9/My%20version/app/index.html"));
    registered = L"\"D:\\My Browser\\CHROME.EXE\"";
    shell_status = 31;
    assert(run_app() && message && started == 3);
    const WCHAR *failed = message;
    registered = 0;
    assert(run_app() && started == 3 && !equal(failed, message));
    const WCHAR *missing = message;
    page_exists = 0;
    assert(run_app() && started == 3 && !equal(missing, message));
    page_exists = 1;
    program = L"\\\\server\\example\\InnAIOLive.exe";
    assert(run_app() && started == 3);
    assert(!make_argument(L"C:\\\xd800"));
    static WCHAR huge[limit];
    append(huge, 0, L"C:\\");
    for (unsigned i = 3; i < limit - 1; i++) huge[i] = 0x4e00;
    assert(!make_argument(huge));
    puts("PASS launcher logic: Unicode, reserved characters, spaces, registry, Chrome/page errors and limits");
}
