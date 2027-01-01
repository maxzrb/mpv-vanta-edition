// 播放器入口只链接系统库。在加载实际核心之前固定整套 FFmpeg 的来源。
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>

#ifdef TOOL
#define RT L"runtime\\"
#else
#define RT L"runtimes\\ffmpeg\\runtime\\"
#endif
#define AV RT L"ffmpeg\\"
static wchar_t path[32768];
static size_t root;

static BOOL select_path(const wchar_t *relative)
{
    if (root + wcslen(relative) >= _countof(path)) {
        SetLastError(ERROR_FILENAME_EXCED_RANGE);
        return FALSE;
    }
    wcscpy(path + root, relative);
    return TRUE;
}

static int fail(void)
{
    DWORD code = GetLastError();
    wchar_t message[1024];
    swprintf(message, _countof(message),
             L"Vanta: cannot load %.800ls (Win32 %lu). Check runtimes\\ffmpeg and mpv-core.dll.",
             path + root, (unsigned long)code);
    HANDLE err = GetStdHandle(STD_ERROR_HANDLE);
    if (err && err != INVALID_HANDLE_VALUE) {
        fprintf(stderr, "%ls\n", message);
    } else if (AttachConsole(ATTACH_PARENT_PROCESS)) {
        WriteConsoleW(GetStdHandle(STD_ERROR_HANDLE), message, wcslen(message), NULL, NULL);
    } else {
        MessageBoxW(NULL, message, L"Vanta", MB_ICONERROR);
    }
    return 125;
}

static HMODULE load_selected(void)
{
    return LoadLibraryExW(path, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR |
                          LOAD_LIBRARY_SEARCH_USER_DIRS | LOAD_LIBRARY_SEARCH_SYSTEM32);
}

int main(int argc, char **argv)
{
    static const wchar_t *const libraries[] = {
        AV L"avutil-61.dll", AV L"swresample-7.dll", AV L"swscale-10.dll",
        AV L"avcodec-63.dll", AV L"avformat-63.dll", AV L"avfilter-12.dll",
        AV L"avdevice-63.dll",
    };
    static const wchar_t *const directories[] = {
        RT L"gcc", RT L"libs", RT L"apple", RT L"avisynth",
#ifdef TOOL
        RT L"python", RT L"python\\Lib\\site-packages\\vapoursynth",
#endif
    };
    DWORD n = GetModuleFileNameW(NULL, path, _countof(path));
    if (!n || n >= _countof(path)) return 125;
    root = wcsrchr(path, L'\\') + 1 - path;
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOOPENFILEERRORBOX);
    if (!SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_USER_DIRS | LOAD_LIBRARY_SEARCH_SYSTEM32))
        return fail();
    // 先检查全部文件，缺一即停止，禁止由其他目录补齐。
    for (size_t i = 0; i < _countof(libraries); i++) {
        if (!select_path(libraries[i]) || GetFileAttributesW(path) == INVALID_FILE_ATTRIBUTES)
            return fail();
    }
    // 轻量运行库没有 Python 等可选目录。它们只参与本进程的依赖解析。
    for (size_t i = 0; i < _countof(directories); i++) {
        if (!select_path(directories[i])) return fail();
        DWORD attr = GetFileAttributesW(path);
        if (attr != INVALID_FILE_ATTRIBUTES && !AddDllDirectory(path)) return fail();
    }
    // Max Shared 内有两份 libffi，FFmpeg 使用 libs 中的版本。
    static const wchar_t *const preload[] = {
        RT L"gcc\\libwinpthread-1.dll", RT L"gcc\\libgcc_s_seh-1.dll",
        RT L"gcc\\libstdc++-6.dll", RT L"libs\\libffi-8.dll",
#ifndef TOOL
        // 播放器单独使用按需枚举应用关联的 GIO。旧配置没有此组件时沿用 FFmpeg 自带库。
        L"runtimes\\gio\\libgio-2.0-0.dll",
#endif
    };
    for (size_t i = 0; i < _countof(preload); i++) {
        if (!select_path(preload[i])) return fail();
        if (GetFileAttributesW(path) != INVALID_FILE_ATTRIBUTES && !load_selected())
            return fail();
    }
    for (size_t i = 0; i < _countof(libraries); i++) {
        if (!select_path(libraries[i])) return fail();
        HMODULE dll = load_selected();
        if (!dll) return fail();
        static wchar_t actual[32768];
        DWORD len = GetModuleFileNameW(dll, actual, _countof(actual));
        if (!len || len >= _countof(actual) || _wcsicmp(actual, path)) {
            SetLastError(ERROR_BAD_PATHNAME);
            return fail();
        }
    }
#ifdef TOOL
    if (!select_path(AV TOOL L".dll")) return fail();
    HMODULE core = load_selected();
    if (!core) return fail();
    typedef int (*entry_fn)(int, char **);
    entry_fn entry = (entry_fn)GetProcAddress(core, "ff_entry");
    return entry ? entry(argc, argv) : fail();
#else
    (void)argc;
    (void)argv;
    // 核心会优先读取 VSSCRIPT_PATH。限定在播放器自己的运行库，避免宿主机
    // 或 FFmpeg 工具的 Python 抢先加载。未安装扩展时仅 VS 滤镜不可用。
    if (!select_path(L"VSScript.dll") || _wputenv_s(L"VSSCRIPT_PATH", path) != 0)
        return fail();
    // 注册播放器自己的目录只用于 Lua、VapourSynth 等核心依赖。
    if (!select_path(L"") || !AddDllDirectory(path) || !select_path(L"mpv-core.dll"))
        return fail();
    HMODULE core = load_selected();
    if (!core) return fail();
    typedef int (*entry_fn)(void);
    entry_fn entry = (entry_fn)GetProcAddress(core, "vanta_main");
    return entry ? entry() : fail();
#endif
}
