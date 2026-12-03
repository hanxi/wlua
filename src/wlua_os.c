#ifndef _WIN32
#define _GNU_SOURCE
#endif
#include <lua.h>
#include <lauxlib.h>

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <sys/stat.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <direct.h>
#include <fcntl.h>
#include <io.h>
typedef HANDLE handle;
#define INVALID INVALID_HANDLE_VALUE
#else
#include <dirent.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/file.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
typedef int handle;
#define INVALID (-1)
#endif

static int failure(lua_State *L, const char *message) {
    lua_pushnil(L);
    lua_pushstring(L, message);
    return 2;
}

static int system_failure(lua_State *L) {
#ifdef _WIN32
    unsigned long code = GetLastError();
    char message[256];
    if (FormatMessageA(FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
            NULL, code, 0, message, sizeof(message), NULL)) {
        return failure(L, message);
    }
    lua_pushnil(L);
    lua_pushfstring(L, "Windows error %I", (lua_Integer)code);
    return 2;
#else
    return failure(L, strerror(errno));
#endif
}

static int close_handle(lua_State *L) {
    handle *h = lua_touserdata(L, 1);
    if (*h != INVALID) {
#ifdef _WIN32
        CloseHandle(*h);
#else
        close(*h);
#endif
        *h = INVALID;
    }
    return 0;
}

static int push_handle(lua_State *L, handle h) {
    *(handle *)lua_newuserdatauv(L, sizeof(h), 0) = h;
    luaL_setmetatable(L, "wlua.handle");
    return 1;
}

static int lock_file(lua_State *L) {
    const char *path = luaL_checkstring(L, 1);
#ifdef _WIN32
    handle h = CreateFileA(path, GENERIC_READ | GENERIC_WRITE,
        FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID) {
        return system_failure(L);
    }
    OVERLAPPED offset = {0};
    if (!LockFileEx(h, LOCKFILE_EXCLUSIVE_LOCK | LOCKFILE_FAIL_IMMEDIATELY, 0, 1, 0, &offset)) {
        DWORD reason = GetLastError();
        CloseHandle(h);
        if (reason == ERROR_LOCK_VIOLATION) {
            lua_pushboolean(L, 0);
            return 1;
        }
        SetLastError(reason);
        return system_failure(L);
    }
#else
    handle h = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (h == INVALID) {
        return system_failure(L);
    }
    if (flock(h, LOCK_EX | LOCK_NB) != 0) {
        int reason = errno;
        close(h);
        if (reason == EWOULDBLOCK) {
            lua_pushboolean(L, 0);
            return 1;
        }
        errno = reason;
        return system_failure(L);
    }
#endif
    return push_handle(L, h);
}

static int current_dir(lua_State *L) {
#ifdef _WIN32
    char *path = _getcwd(NULL, 0);
#else
    char *path = getcwd(NULL, 0);
#endif
    if (!path) {
        return failure(L, strerror(errno));
    }
    lua_pushstring(L, path);
    free(path);
    return 1;
}

static int path_kind(lua_State *L) {
    const char *path = luaL_checkstring(L, 1);
    int follow = lua_toboolean(L, 2);
#ifdef _WIN32
    DWORD attributes = GetFileAttributesA(path);
    if (attributes == INVALID_FILE_ATTRIBUTES) {
        DWORD reason = GetLastError();
        if (reason == ERROR_FILE_NOT_FOUND || reason == ERROR_PATH_NOT_FOUND) {
            return 0;
        }
        return system_failure(L);
    }
    const char *kind = !follow && (attributes & FILE_ATTRIBUTE_REPARSE_POINT) ? "link" :
        attributes & FILE_ATTRIBUTE_DIRECTORY ? "directory" : "file";
#else
    struct stat st;
    if ((follow ? stat(path, &st) : lstat(path, &st)) != 0) {
        if (errno == ENOENT || errno == ENOTDIR) {
            return 0;
        }
        return system_failure(L);
    }
    const char *kind = S_ISDIR(st.st_mode) ? "directory" : S_ISREG(st.st_mode) ? "file" : "link";
#endif
    lua_pushstring(L, kind);
    return 1;
}

static int make_dir(lua_State *L) {
    const char *path = luaL_checkstring(L, 1);
    int private = lua_toboolean(L, 2);
#ifdef _WIN32
    (void)private;
    int result = _mkdir(path);
#else
    int result = mkdir(path, private ? 0700 : 0777);
#endif
    if (result != 0) {
        return failure(L, strerror(errno));
    }
    lua_pushboolean(L, 1);
    return 1;
}

static int remove_dir(lua_State *L) {
    const char *path = luaL_checkstring(L, 1);
#ifdef _WIN32
    int result = _rmdir(path);
#else
    int result = rmdir(path);
#endif
    if (result != 0) {
        return failure(L, strerror(errno));
    }
    lua_pushboolean(L, 1);
    return 1;
}

static int list_dir(lua_State *L) {
    const char *path = luaL_checkstring(L, 1);
    lua_newtable(L);
    int index = 1;
#ifdef _WIN32
    lua_pushfstring(L, "%s/*", path);
    WIN32_FIND_DATAA entry;
    HANDLE dir = FindFirstFileA(lua_tostring(L, -1), &entry);
    lua_pop(L, 1);
    if (dir == INVALID) {
        if (GetLastError() == ERROR_FILE_NOT_FOUND) {
            return 1;
        }
        return system_failure(L);
    }
    do {
        const char *name = entry.cFileName;
#else
    DIR *dir = opendir(path);
    if (!dir) {
        return system_failure(L);
    }
    int reason;
    for (;;) {
        errno = 0;
        struct dirent *entry = readdir(dir);
        if (!entry) {
            reason = errno;
            break;
        }
        const char *name = entry->d_name;
#endif
        if (strcmp(name, ".") && strcmp(name, "..")) {
            lua_pushstring(L, name);
            lua_rawseti(L, -2, index++);
        }
#ifdef _WIN32
    } while (FindNextFileA(dir, &entry));
    DWORD reason = GetLastError();
    FindClose(dir);
    if (reason != ERROR_NO_MORE_FILES) {
        SetLastError(reason);
        return system_failure(L);
    }
#else
    }
    closedir(dir);
    if (reason) {
        errno = reason;
        return system_failure(L);
    }
#endif
    return 1;
}

static int replace_file(lua_State *L) {
    const char *src = luaL_checkstring(L, 1);
    const char *dst = luaL_checkstring(L, 2);
#ifdef _WIN32
    if (!MoveFileExA(src, dst, MOVEFILE_REPLACE_EXISTING)) {
#else
    if (rename(src, dst) != 0) {
#endif
        return system_failure(L);
    }
    lua_pushboolean(L, 1);
    return 1;
}

static int executable(lua_State *L) {
#ifndef _WIN32
    const char *path = luaL_checkstring(L, 1);
    if (chmod(path, 0755) != 0) {
        return system_failure(L);
    }
#else
    (void)L;
#endif
    lua_pushboolean(L, 1);
    return 1;
}

static int monotonic(lua_State *L) {
#ifdef _WIN32
    lua_pushnumber(L, GetTickCount64() / 1000.0);
#else
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    lua_pushnumber(L, now.tv_sec + now.tv_nsec / 1e9);
#endif
    return 1;
}

static int sleep_for(lua_State *L) {
    int milliseconds = (int)luaL_checkinteger(L, 1);
#ifdef _WIN32
    Sleep(milliseconds);
#else
    struct timespec delay = { milliseconds / 1000, (milliseconds % 1000) * 1000000L };
    while (nanosleep(&delay, &delay) != 0 && errno == EINTR) {}
#endif
    return 0;
}

#ifdef _WIN32
static uint64_t birth_time(HANDLE process) {
    FILETIME start, exit, kernel, user;
    if (!GetProcessTimes(process, &start, &exit, &kernel, &user)) {
        return 0;
    }
    return ((uint64_t)start.dwHighDateTime << 32) | start.dwLowDateTime;
}
#else
static uint64_t birth_time(pid_t pid) {
    char path[64], line[4096];
    snprintf(path, sizeof(path), "/proc/%ld/stat", (long)pid);
    FILE *file = fopen(path, "r");
    if (!file) {
        return 0;
    }
    char *end = fgets(line, sizeof(line), file) ? strrchr(line, ')') : NULL;
    fclose(file);
    if (!end || end[2] == 'Z') {
        return 0;
    }
    char *field = end + 2;
    for (int index = 3; index < 22; index++) {
        field = strchr(field, ' ');
        if (!field) {
            return 0;
        }
        field++;
    }
    return strtoull(field, NULL, 10);
}
#endif

static int identity(lua_State *L) {
#ifdef _WIN32
    DWORD pid = GetCurrentProcessId();
    uint64_t birth = birth_time(GetCurrentProcess());
#else
    pid_t pid = getpid();
    uint64_t birth = birth_time(pid);
#endif
    if (!birth) {
        return failure(L, "cannot read process creation time");
    }
    lua_pushinteger(L, pid);
    lua_pushinteger(L, (lua_Integer)birth);
    return 2;
}

static int instance_alive(lua_State *L) {
    lua_Integer pid = luaL_checkinteger(L, 1);
    uint64_t birth = (uint64_t)luaL_checkinteger(L, 2);
#ifdef _WIN32
    HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE, FALSE, (DWORD)pid);
    if (!process) {
        if (GetLastError() != ERROR_INVALID_PARAMETER) {
            return system_failure(L);
        }
        lua_pushboolean(L, 0);
        return 1;
    }
    int alive = birth_time(process) == birth && WaitForSingleObject(process, 0) == WAIT_TIMEOUT;
    CloseHandle(process);
#else
    int alive = birth_time(pid) == birth;
#endif
    lua_pushboolean(L, alive);
    return 1;
}

static int kill_instance(lua_State *L) {
    lua_Integer pid = luaL_checkinteger(L, 1);
    uint64_t birth = (uint64_t)luaL_checkinteger(L, 2);
#ifdef _WIN32
    HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_TERMINATE, FALSE, (DWORD)pid);
    if (!process) {
        return system_failure(L);
    }
    UINT status = (UINT)luaL_optinteger(L, 3, 1);
    BOOL killed = birth_time(process) == birth && TerminateProcess(process, status);
    CloseHandle(process);
    if (!killed) {
        return failure(L, "cannot terminate the verified process");
    }
#else
#if defined(SYS_pidfd_open) && defined(SYS_pidfd_send_signal)
    int fd = syscall(SYS_pidfd_open, (pid_t)pid, 0);
    if (fd < 0) {
        return system_failure(L);
    }
    int killed = birth_time(pid) == birth && syscall(SYS_pidfd_send_signal, fd, SIGKILL, NULL, 0) == 0;
    close(fd);
    if (!killed) {
        return failure(L, "cannot terminate the verified process");
    }
#else
    (void)pid;
    (void)birth;
    return failure(L, "kill requires Linux pidfd support");
#endif
#endif
    lua_pushboolean(L, 1);
    return 1;
}

struct child {
#ifdef _WIN32
    HANDLE process;
#else
    pid_t pid;
#endif
    int finished;
    int status;
};

#ifndef _WIN32
/* A service manager may signal the foreground CLI rather than its process group. */
static volatile sig_atomic_t foreground_pid;

static void forward_signal(int signal_number) {
    if (foreground_pid > 0) {
        kill((pid_t)foreground_pid, signal_number);
    }
}
#endif

#ifdef _WIN32
/* Quote one argument for the Windows C runtime, including trailing backslashes. */
static void quote_argument(luaL_Buffer *buffer, const char *argument) {
    luaL_addchar(buffer, '"');
    while (*argument) {
        size_t slashes = 0;
        while (*argument == '\\') {
            slashes++;
            argument++;
        }
        if (*argument == '"' || !*argument) {
            slashes *= 2;
        }
        for (size_t i = 0; i < slashes; i++) {
            luaL_addchar(buffer, '\\');
        }
        if (*argument == '"') {
            luaL_addchar(buffer, '\\');
        }
        if (*argument) {
            luaL_addchar(buffer, *argument++);
        }
    }
    luaL_addchar(buffer, '"');
}
#endif

#ifdef _WIN32
static wchar_t *wide_string(const char *value) {
    int length = MultiByteToWideChar(CP_ACP, 0, value, -1, NULL, 0);
    if (!length) {
        return NULL;
    }
    wchar_t *wide = malloc((size_t)length * sizeof(*wide));
    if (!wide) {
        SetLastError(ERROR_OUTOFMEMORY);
        return NULL;
    }
    if (!MultiByteToWideChar(CP_ACP, 0, value, -1, wide, length)) {
        free(wide);
        return NULL;
    }
    return wide;
}
#endif

static int spawn(lua_State *L) {
    const char *program = luaL_checkstring(L, 1);
    const char *config = luaL_checkstring(L, 2);
    const char *log = luaL_optstring(L, 3, NULL);
    struct child *child = lua_newuserdatauv(L, sizeof(*child), 0);
    memset(child, 0, sizeof(*child));
    luaL_setmetatable(L, "wlua.child");
#ifdef _WIN32
    luaL_Buffer command;
    luaL_buffinit(L, &command);
    quote_argument(&command, program);
    luaL_addchar(&command, ' ');
    quote_argument(&command, config);
    luaL_pushresult(&command);
    wchar_t *wide_program = wide_string(program);
    wchar_t *mutable_command = wide_string(lua_tostring(L, -1));
    if (!wide_program || !mutable_command) {
        free(wide_program);
        free(mutable_command);
        return system_failure(L);
    }
    STARTUPINFOW startup = {0};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION process;
    if (log) {
        SECURITY_ATTRIBUTES inheritable = { sizeof(inheritable), NULL, TRUE };
        startup.hStdOutput = CreateFileA(log, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE,
            &inheritable, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
        startup.hStdInput = CreateFileA("NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
            &inheritable, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
        startup.hStdError = startup.hStdOutput;
        startup.dwFlags = STARTF_USESTDHANDLES;
    }
    BOOL created = (!log || (startup.hStdInput != INVALID && startup.hStdOutput != INVALID)) &&
        CreateProcessW(wide_program, mutable_command, NULL, NULL, TRUE, log ? CREATE_NO_WINDOW : 0,
            NULL, NULL, &startup, &process);
    DWORD reason = GetLastError();
    if (log) {
        CloseHandle(startup.hStdInput);
        CloseHandle(startup.hStdOutput);
    }
    free(wide_program);
    free(mutable_command);
    lua_pop(L, 1);
    if (!created) {
        SetLastError(reason);
        return system_failure(L);
    }
    CloseHandle(process.hThread);
    child->process = process.hProcess;
#else
    int output = -1, input = -1;
    if (log) {
        output = open(log, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0600);
        if (output < 0) {
            return system_failure(L);
        }
        input = open("/dev/null", O_RDONLY | O_CLOEXEC);
        if (input < 0) {
            int reason = errno;
            close(output);
            errno = reason;
            return system_failure(L);
        }
    }
    pid_t pid = fork();
    if (pid == 0) {
        if (log && (setsid() < 0 || dup2(input, STDIN_FILENO) < 0 ||
                dup2(output, STDOUT_FILENO) < 0 || dup2(output, STDERR_FILENO) < 0)) {
            _exit(126);
        }
        execl(program, program, config, (char *)NULL);
        _exit(127);
    }
    int reason = errno;
    if (log) {
        close(output);
        close(input);
    }
    if (pid < 0) {
        errno = reason;
        return system_failure(L);
    }
    child->pid = pid;
    if (!log) {
        struct sigaction action = {0};
        action.sa_handler = forward_signal;
        sigemptyset(&action.sa_mask);
        foreground_pid = pid;
        sigaction(SIGINT, &action, NULL);
        sigaction(SIGTERM, &action, NULL);
    }
#endif
    return 1;
}

static int child_status(lua_State *L) {
    struct child *child = luaL_checkudata(L, 1, "wlua.child");
    if (!child->finished) {
#ifdef _WIN32
        DWORD wait = WaitForSingleObject(child->process, lua_toboolean(L, 2) ? INFINITE : 0);
        if (wait == WAIT_TIMEOUT) {
            return 0;
        }
        DWORD status;
        if (wait != WAIT_OBJECT_0 || !GetExitCodeProcess(child->process, &status)) {
            return system_failure(L);
        }
        child->status = (int)status;
#else
        int status;
        pid_t result;
        do {
            result = waitpid(child->pid, &status, lua_toboolean(L, 2) ? 0 : WNOHANG);
        } while (result < 0 && errno == EINTR);
        if (result < 0) {
            return system_failure(L);
        }
        if (!result) {
            return 0;
        }
        child->status = WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
        if (foreground_pid == child->pid) {
            foreground_pid = 0;
        }
#endif
        child->finished = 1;
    }
    lua_pushinteger(L, child->status);
    return 1;
}

static int cancel_child(lua_State *L) {
    struct child *child = luaL_checkudata(L, 1, "wlua.child");
    if (!child->finished) {
#ifdef _WIN32
        TerminateProcess(child->process, 1);
#else
        kill(child->pid, SIGKILL);
#endif
    }
    return 0;
}

static int close_child(lua_State *L) {
#ifdef _WIN32
    struct child *child = lua_touserdata(L, 1);
    if (child->process) {
        CloseHandle(child->process);
        child->process = NULL;
    }
#else
    (void)L;
#endif
    return 0;
}

#ifdef _WIN32
__declspec(dllexport)
#endif
int luaopen_wlua_os(lua_State *L) {
    luaL_newmetatable(L, "wlua.handle");
    lua_pushcfunction(L, close_handle);
    lua_setfield(L, -2, "__close");
    lua_pushcfunction(L, close_handle);
    lua_setfield(L, -2, "__gc");
    lua_pop(L, 1);
    luaL_newmetatable(L, "wlua.child");
    lua_pushcfunction(L, close_child);
    lua_setfield(L, -2, "__gc");
    lua_pop(L, 1);
    const luaL_Reg functions[] = {
        {"lock", lock_file}, {"cwd", current_dir}, {"kind", path_kind},
        {"mkdir", make_dir}, {"rmdir", remove_dir}, {"list", list_dir},
        {"replace", replace_file}, {"executable", executable},
        {"now", monotonic}, {"sleep", sleep_for}, {"identity", identity},
        {"alive", instance_alive}, {"kill", kill_instance}, {"spawn", spawn}, {"wait", child_status},
        {"cancel", cancel_child}, {NULL, NULL},
    };
    luaL_newlib(L, functions);
    return 1;
}
