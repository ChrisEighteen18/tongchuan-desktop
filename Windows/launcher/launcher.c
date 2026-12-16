// LingoWave, Windows x64. Only launch an existing local Chrome in app mode.
// No command shell, user-provided arguments, network access or installation.
#if defined(LINGOWAVE_FREESTANDING) || defined(LINGOWAVE_TEST)
typedef unsigned short WCHAR;
typedef unsigned int DWORD;
typedef void *HKEY;
typedef long long INT_PTR;
#ifdef LINGOWAVE_TEST
#define API
#else
#define API __declspec(dllimport)
#endif
API DWORD GetModuleFileNameW(void *, WCHAR *, DWORD);
API DWORD GetFileAttributesW(const WCHAR *);
API DWORD GetEnvironmentVariableW(const WCHAR *, WCHAR *, DWORD);
API long RegGetValueW(HKEY, const WCHAR *, const WCHAR *, DWORD, DWORD *, void *, DWORD *);
API void *ShellExecuteW(void *, const WCHAR *, const WCHAR *, const WCHAR *, const WCHAR *, int);
API int MessageBoxW(void *, const WCHAR *, const WCHAR *, unsigned int);
API void ExitProcess(unsigned int);
#define HKEY_CURRENT_USER ((HKEY)(INT_PTR)-2147483647)
#define HKEY_LOCAL_MACHINE ((HKEY)(INT_PTR)-2147483646)
#define RRF_RT_REG_SZ 2u
#define RRF_RT_REG_EXPAND_SZ 4u
#define RRF_SUBKEY_WOW6432KEY 0x20000u
#define INVALID_FILE_ATTRIBUTES 0xffffffffu
#define FILE_ATTRIBUTE_DIRECTORY 0x10u
#define MB_ICONERROR 0x10u
#define SW_SHOWNORMAL 1
#else
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#endif

enum { limit = 32768 };
static WCHAR page[limit], chrome[limit], argument[limit];
static const WCHAR *const folders[] = { L"ProgramFiles", L"ProgramFiles(x86)", L"LOCALAPPDATA" };

static unsigned length(const WCHAR *s) {
    unsigned n = 0;
    while (s[n]) n++;
    return n;
}

static int append(WCHAR *dest, unsigned at, const WCHAR *tail) {
    while (*tail && at < limit - 1) dest[at++] = *tail++;
    dest[at] = 0;
    return !*tail;
}

static int drive_path(const WCHAR *s) {
    unsigned letter = s[0] | 32u;
    return letter >= 'a' && letter <= 'z' && s[1] == ':' && s[2] == '\\';
}

static int regular_file(const WCHAR *path) {
    DWORD f = GetFileAttributesW(path);
    return f != INVALID_FILE_ATTRIBUTES && !(f & FILE_ATTRIBUTE_DIRECTORY);
}

static int is_chrome(void) {
    const WCHAR *suffix = L"\\chrome.exe";
    unsigned n = length(chrome);
    if (n < 13 || !drive_path(chrome)) return 0;
    for (unsigned i = 0; i < 11; i++)
        if ((chrome[n - 11 + i] | 32u) != (suffix[i] | 32u)) return 0;
    return regular_file(chrome);
}

static int registered_chrome(HKEY hive, DWORD mode) {
    DWORD size = sizeof(chrome);
    long result = RegGetValueW(hive, L"SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\App Paths\\chrome.exe",
        0, mode | RRF_RT_REG_SZ | RRF_RT_REG_EXPAND_SZ, 0, chrome, &size);
    if (result || size < 2 || size > sizeof(chrome)) return 0;
    chrome[limit - 1] = 0;
    unsigned n = length(chrome);
    if (n > 2 && chrome[0] == '"' && chrome[n - 1] == '"') {
        for (unsigned i = 0; i < n - 2; i++) chrome[i] = chrome[i + 1];
        chrome[n - 2] = 0;
    }
    return is_chrome();
}

static int find_chrome(void) {
    for (unsigned i = 0; i < sizeof(folders) / sizeof(folders[0]); i++) {
        DWORD n = GetEnvironmentVariableW(folders[i], chrome, limit);
        if (n && n < limit && append(chrome, n, L"\\Google\\Chrome\\Application\\chrome.exe")
            && is_chrome()) return 1;
    }
    return registered_chrome(HKEY_CURRENT_USER, 0) || registered_chrome(HKEY_LOCAL_MACHINE, 0)
        || registered_chrome(HKEY_LOCAL_MACHINE, RRF_SUBKEY_WOW6432KEY);
}

// Encode the UTF-8 bytes of each path component. This preserves spaces, Chinese,
// non-BMP characters and literal '#', '%' etc. in the app's installation folder.
static unsigned escaped_byte(unsigned i, unsigned value) {
    const WCHAR *hex = L"0123456789ABCDEF";
    argument[i++] = '%';
    argument[i++] = hex[(value >> 4) & 15];
    argument[i++] = hex[value & 15];
    return i;
}

static int make_argument(const WCHAR *path) {
    if (!drive_path(path)) return 0;
    append(argument, 0, L"--app=file:///");
    unsigned i = length(argument);
    while (*path) {
        if (i > limit - 13) return 0;
        unsigned c = *path++;
        if (c == '\\') c = '/';
        if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')
            || c == '-' || c == '_' || c == '.' || c == '~' || c == '/' || c == ':') {
            argument[i++] = (WCHAR)c;
            continue;
        }
        if (c >= 0xd800 && c <= 0xdfff) {
            if (c > 0xdbff || *path < 0xdc00 || *path > 0xdfff) return 0;
            c = 0x10000 + ((c - 0xd800) << 10) + (*path++ - 0xdc00);
        }
        if (c < 0x80) {
            i = escaped_byte(i, c);
            continue;
        }
        if (c >= 0x10000) {
            i = escaped_byte(i, 0xf0 | (c >> 18));
            i = escaped_byte(i, 0x80 | ((c >> 12) & 63));
        } else if (c >= 0x800) {
            i = escaped_byte(i, 0xe0 | (c >> 12));
        }
        i = escaped_byte(i, (c >= 0x800 ? 0x80u : 0xc0u) | ((c >> 6) & 63));
        i = escaped_byte(i, 0x80 | (c & 63));
    }
    argument[i] = 0;
    return 1;
}

static unsigned fail(const WCHAR *reason) {
    MessageBoxW(0, reason, L"译澜", MB_ICONERROR);
    return 1;
}

static unsigned run_app(void) {
    DWORD n = GetModuleFileNameW(0, page, limit);
    if (!n || n >= limit) return fail(L"无法读取应用路径。请将整个文件夹移至本机磁盘后重试。");
    unsigned prefix = page[0] == '\\' && page[1] == '\\' && page[2] == '?' && page[3] == '\\' ? 4 : 0;
    while (n && page[n - 1] != '\\') n--;
    if (!n || !append(page, n, L"app\\index.html") || !make_argument(page + prefix))
        return fail(L"应用路径过长或不受支持。请将整个文件夹解压至本机较短的路径。");
    if (!regular_file(page))
        return fail(L"找不到 app\\index.html。请先完整解压安装包，并将 app 文件夹与启动程序放在同一目录。");
    if (!find_chrome())
        return fail(L"未找到桌面版 Google Chrome。请先安装 Google Chrome，再重新打开译澜。");
    if (length(argument) + length(chrome) + 4 >= limit ||
        (INT_PTR)ShellExecuteW(0, L"open", chrome, argument, 0, SW_SHOWNORMAL) <= 32)
        return fail(L"无法打开 Google Chrome。请确认浏览器能正常启动，或尝试缩短应用所在的目录路径。");
    return 0;
}

#ifdef LINGOWAVE_FREESTANDING
void startup(void) { ExitProcess(run_app()); }
#elif !defined(LINGOWAVE_TEST)
int WINAPI wWinMain(HINSTANCE instance, HINSTANCE previous, PWSTR args, int show) {
    (void)instance;
    (void)previous;
    (void)args;
    (void)show;
    return (int)run_app();
}
#endif
