// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 desmou
//
// Mega Man V Recomp launcher. Asks for the player's ROM, runs
// scripts\build.ps1 to build the game from it, and starts the game.
//   MegaManVRecomp.exe                  window
//   MegaManVRecomp.exe --prepare <rom>  build without a window; prints progress lines
//   MegaManVRecomp.exe --play [args]    start the built game
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <bcrypt.h>
#include <commctrl.h>
#include <commdlg.h>
#include <shellapi.h>
#include <shlobj.h>
#include "view.h"
#include <algorithm>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

namespace fs = std::filesystem;

namespace {

const UINT WM_BUILD_PROGRESS = WM_APP + 1;  // wParam: permille, lParam: new std::wstring*
const UINT WM_BUILD_DONE = WM_APP + 2;      // wParam: exit code, lParam: new std::wstring* (last message)
const DWORD ROM_SIZE = 524288;
namespace view = launcher_view;
using view::Page;
using view::Stage;
enum { ID_FLICKER = 111, ID_SLOWDOWN, ID_AUTOSAVE, ID_ROM = 120, ID_REBUILD, ID_LOG, ID_SAVES, ID_GUIDE };
const wchar_t guide_url[] = L"https://github.com/desmou/MMVRecomp#set-it-up";

fs::path root, build_dir, game_exe, stamp_file, rom_note, log_file, game_prefs, launcher_prefs;
std::wstring version, expected_sha1;
HWND window, status, primary, secondary, flicker, slowdown, autosave, rom_button, rebuild_button, log_button, saves_button;
Stage stage = Stage::NeedRom;
HANDLE build_job = nullptr;

std::wstring widen(const std::string& text) {
    if (text.empty()) return {};
    int size = MultiByteToWideChar(CP_UTF8, 0, text.data(), (int)text.size(), nullptr, 0);
    std::wstring out(size, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, text.data(), (int)text.size(), out.data(), size);
    return out;
}

std::string narrow(const std::wstring& text) {
    if (text.empty()) return {};
    int size = WideCharToMultiByte(CP_UTF8, 0, text.data(), (int)text.size(), nullptr, 0, nullptr, nullptr);
    std::string out(size, '\0');
    WideCharToMultiByte(CP_UTF8, 0, text.data(), (int)text.size(), out.data(), size, nullptr, nullptr);
    return out;
}

std::string read_text(const fs::path& path) {
    std::ifstream in(path, std::ios::binary);
    std::stringstream buffer;
    buffer << in.rdbuf();
    return buffer.str();
}

std::string trim(std::string text) {
    const char* blank = " \t\r\n";
    size_t first = text.find_first_not_of(blank);
    if (first == std::string::npos) return {};
    return text.substr(first, text.find_last_not_of(blank) - first + 1);
}

// Value of `key=value` in a pins-style text file.
std::string key_value(const fs::path& path, const std::string& key) {
    std::istringstream lines(read_text(path));
    std::string line;
    while (std::getline(lines, line)) {
        line = line.substr(0, line.find('#'));
        size_t equals = line.find('=');
        if (equals != std::string::npos && trim(line.substr(0, equals)) == key) return trim(line.substr(equals + 1));
    }
    return {};
}

// Value of a "key": "value" pair in the small JSON stamp the build writes.
std::string json_string(const std::string& json, const std::string& key) {
    size_t at = json.find("\"" + key + "\"");
    if (at == std::string::npos) return {};
    at = json.find(':', at);
    size_t open = json.find('"', at);
    size_t close = json.find('"', open + 1);
    if (at == std::string::npos || open == std::string::npos || close == std::string::npos) return {};
    return json.substr(open + 1, close - open - 1);
}

std::wstring sha1_of(const fs::path& path) {
    HANDLE file = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
    if (file == INVALID_HANDLE_VALUE) return {};
    BCRYPT_ALG_HANDLE algorithm = nullptr;
    BCRYPT_HASH_HANDLE hash = nullptr;
    std::wstring hex;
    if (BCryptOpenAlgorithmProvider(&algorithm, BCRYPT_SHA1_ALGORITHM, nullptr, 0) == 0 &&
        BCryptCreateHash(algorithm, &hash, nullptr, 0, nullptr, 0, 0) == 0) {
        std::vector<BYTE> block(1 << 16);
        DWORD got = 0;
        while (ReadFile(file, block.data(), (DWORD)block.size(), &got, nullptr) && got) BCryptHashData(hash, block.data(), got, 0);
        BYTE digest[20];
        if (BCryptFinishHash(hash, digest, sizeof digest, 0) == 0) {
            wchar_t pair[3];
            for (BYTE byte : digest) { swprintf(pair, 3, L"%02x", byte); hex += pair; }
        }
    }
    if (hash) BCryptDestroyHash(hash);
    if (algorithm) BCryptCloseAlgorithmProvider(algorithm, 0);
    CloseHandle(file);
    return hex;
}

// Empty when the file is the supported ROM; otherwise what is wrong with it.
std::wstring rom_problem(const fs::path& rom) {
    std::error_code error;
    if (!fs::is_regular_file(rom, error)) return L"That file could not be opened.";
    if (fs::file_size(rom, error) != ROM_SIZE)
        return L"That file is not Mega Man V (USA). The ROM is exactly 524,288 bytes; a zipped ROM must be extracted first.";
    if (sha1_of(rom) != expected_sha1)
        return L"That file is not the supported ROM. Use Mega Man V (USA) (SGB Enhanced), CRC32 72e6d21d.";
    return {};
}

bool game_built() {
    std::error_code error;
    return fs::is_regular_file(game_exe, error) && fs::is_regular_file(stamp_file, error);
}

bool build_current() { return widen(json_string(read_text(stamp_file), "version")) == version; }

fs::path remembered_rom() {
    fs::path rom = widen(trim(read_text(rom_note)));
    std::error_code error;
    return (!rom.empty() && fs::is_regular_file(rom, error)) ? rom : fs::path();
}

std::wstring quoted(const std::wstring& text) { return L"\"" + text + L"\""; }

// Starts a process, optionally with its output on a pipe. Returns the process handle.
HANDLE start(std::wstring command, const fs::path& directory, HANDLE* output, bool hidden) {
    SECURITY_ATTRIBUTES inherit{sizeof inherit, nullptr, TRUE};
    STARTUPINFOW startup{sizeof startup};
    HANDLE write_end = nullptr, null_input = nullptr;
    if (output) {
        if (!CreatePipe(output, &write_end, &inherit, 0)) return nullptr;
        SetHandleInformation(*output, HANDLE_FLAG_INHERIT, 0);
        null_input = CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, &inherit, OPEN_EXISTING, 0, nullptr);
        startup.dwFlags = STARTF_USESTDHANDLES;
        startup.hStdInput = null_input;
        startup.hStdOutput = write_end;
        startup.hStdError = write_end;
    }
    PROCESS_INFORMATION process{};
    BOOL ok = CreateProcessW(nullptr, command.data(), nullptr, nullptr, output != nullptr,
                             (hidden ? CREATE_NO_WINDOW : 0) | CREATE_SUSPENDED, nullptr, directory.c_str(), &startup, &process);
    if (write_end) CloseHandle(write_end);
    if (null_input) CloseHandle(null_input);
    if (!ok) {
        if (output) CloseHandle(*output);
        return nullptr;
    }
    if (hidden && build_job) AssignProcessToJobObject(build_job, process.hProcess);
    ResumeThread(process.hThread);
    CloseHandle(process.hThread);
    return process.hProcess;
}

std::wstring build_command(const fs::path& rom) {
    wchar_t system[MAX_PATH];
    GetSystemDirectoryW(system, MAX_PATH);
    return quoted(std::wstring(system) + L"\\WindowsPowerShell\\v1.0\\powershell.exe") +
           L" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File " + quoted((root / L"scripts" / L"build.ps1").wstring()) +
           L" -Launcher -FetchTools -Rom " + quoted(rom.wstring());
}

// Runs the build and reports each output line. Returns the exit code and the last plain message.
template <typename Report>
DWORD run_build(const fs::path& rom, std::wstring& last_message, Report report) {
    std::error_code error;
    fs::create_directories(log_file.parent_path(), error);
    std::ofstream log(log_file, std::ios::binary | std::ios::trunc);
    HANDLE output = nullptr;
    HANDLE process = start(build_command(rom), root, &output, true);
    if (!process) { last_message = L"Windows PowerShell could not be started."; return 1; }
    std::string pending;
    char block[4096];
    DWORD got = 0;
    auto line_done = [&](std::string line) {
        line = trim(line);
        if (line.empty()) return;
        log << line << "\r\n";
        log.flush();
        if (line.rfind("progress ", 0) == 0) {
            size_t space = line.find(' ', 9);
            double fraction = atof(line.substr(9, space - 9).c_str());
            report((int)(fraction * 1000), widen(space == std::string::npos ? "" : line.substr(space + 1)));
        } else if (line.rfind("error ", 0) == 0) {
            last_message = widen(line.substr(6));
        }
    };
    while (ReadFile(output, block, sizeof block, &got, nullptr) && got) {
        pending.append(block, got);
        size_t newline;
        while ((newline = pending.find('\n')) != std::string::npos) {
            line_done(pending.substr(0, newline));
            pending.erase(0, newline + 1);
        }
    }
    line_done(pending);
    CloseHandle(output);
    WaitForSingleObject(process, INFINITE);
    DWORD code = 1;
    GetExitCodeProcess(process, &code);
    CloseHandle(process);
    if (code == 0) {
        std::ofstream(rom_note, std::ios::binary | std::ios::trunc) << narrow(rom.wstring());
    }
    return code;
}

bool play(const std::wstring& extra) {
    std::error_code error;
    fs::create_directories(build_dir / L"saves", error);
    std::wstring command = quoted(game_exe.wstring()) + L" --save-dir " + quoted((build_dir / L"saves").wstring()) + extra;
    HANDLE process = start(command, build_dir, nullptr, false);
    if (!process) return false;
    CloseHandle(process);
    return true;
}

// Settings. "No sprite flicker" and "No slowdown" live in the game's own
// preferences file, which its F10 menu also edits. Automatic save has no
// in-game switch, so the launcher keeps it and passes it on when it starts the game.
bool setting(const fs::path& file, const std::string& key, bool fallback) {
    std::error_code error;
    if (!fs::is_regular_file(file, error)) return fallback;
    std::string value = key_value(file, key);
    return value.empty() ? fallback : value != "0";
}

void store_setting(const fs::path& file, const std::string& key, bool value) {
    if (file.empty()) return;
    std::istringstream lines(read_text(file));
    std::string line, out;
    bool found = false;
    while (std::getline(lines, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line.rfind(key + "=", 0) == 0) {
            line = key + "=" + (value ? "1" : "0");
            found = true;
        }
        out += line + "\n";
    }
    if (!found) out += key + "=" + (value ? "1" : "0") + "\n";
    std::error_code error;
    fs::create_directories(file.parent_path(), error);
    fs::path fresh = file;
    fresh += L".new";
    {
        std::ofstream writer(fresh, std::ios::binary | std::ios::trunc);
        writer << out;
        if (!writer) return;
    }
    MoveFileExW(fresh.c_str(), file.c_str(), MOVEFILE_REPLACE_EXISTING);
}

bool start_game(const std::wstring& extra) {
    // An explicit MMV_AUTOSAVE from the caller wins over the launcher's setting.
    if (!GetEnvironmentVariableW(L"MMV_AUTOSAVE", nullptr, 0))
        SetEnvironmentVariableW(L"MMV_AUTOSAVE", setting(launcher_prefs, "autosave", true) ? L"1" : L"0");
    return play(extra);
}

void set_text(HWND control, const std::wstring& text) { SetWindowTextW(control, text.c_str()); }

void show_stage(Stage next, const std::wstring& message = L"") {
    stage = next;
    const bool busy = stage == Stage::Building, built = game_built(), known_rom = !remembered_rom().empty();
    std::error_code error;
    std::wstring primary_text, status_text, detail_text;
    switch (stage) {
    case Stage::NeedRom:
        primary_text = L"Choose ROM\x2026";
        status_text = L"Choose your Mega Man V (USA) ROM to build the game.\r\nThe first build needs the internet, "
                      L"downloads about 210 MB of build tools and takes a few minutes.";
        detail_text = L"Mega Man V (USA) (SGB Enhanced)  \x00B7  .gb, 524,288 bytes";
        break;
    case Stage::Outdated:
        primary_text = L"Rebuild";
        status_text = L"The game was built with a different version and must be rebuilt. Your saves are kept.";
        detail_text = L"This version needs a rebuild  \x00B7  Your saves are kept";
        break;
    case Stage::Building:
        primary_text = L"Building\x2026";
        status_text = L"Building from your ROM. Keep this window open; closing it stops the build.";
        break;
    case Stage::Ready:
        primary_text = L"Play";
        status_text = L"Your game is built and ready on this PC.";
        detail_text = L"Q and E switch weapons  \x00B7  F10 opens settings during play";
        break;
    case Stage::Failed:
        primary_text = known_rom ? L"Try again" : L"Choose ROM\x2026";
        status_text = (message.empty() ? L"The build failed." : message) + L"\r\nBuild & saves \x2192 Open build log shows the details.";
        detail_text = message.empty() ? L"The build failed" : message;
        break;
    }
    set_text(primary, primary_text);
    set_text(status, status_text);
    EnableWindow(primary, !busy);
    EnableWindow(rom_button, !busy);
    EnableWindow(rebuild_button, !busy && (built || known_rom));
    EnableWindow(log_button, fs::is_regular_file(log_file, error));
    EnableWindow(saves_button, built);
    std::wstring info = L"NOT BUILT YET";
    if (built) {
        const std::string stamp = read_text(stamp_file);
        std::wstring framework = widen(json_string(stamp, "framework")).substr(0, 7);
        for (auto& letter : framework) letter = towupper(letter);
        info = L"BUILT WITH v" + widen(json_string(stamp, "version")) + L"   /   GB RECOMPILED " + framework;
    }
    view::set_build_info(info);
    view::set_detail(detail_text);
    view::set_stage(stage, !busy && known_rom && (stage == Stage::Outdated || stage == Stage::Failed));
    if (GetFocus() == nullptr || !IsWindowEnabled(GetFocus()) || !IsWindowVisible(GetFocus())) SetFocus(primary);
}

struct BuildRequest { fs::path rom; };

DWORD WINAPI build_thread(void* parameter) {
    BuildRequest* request = static_cast<BuildRequest*>(parameter);
    std::wstring last;
    DWORD code = run_build(request->rom, last, [](int permille, const std::wstring& text) {
        PostMessageW(window, WM_BUILD_PROGRESS, (WPARAM)permille, (LPARAM) new std::wstring(text));
    });
    delete request;
    PostMessageW(window, WM_BUILD_DONE, (WPARAM)code, (LPARAM) new std::wstring(last));
    return 0;
}

void begin_build(const fs::path& rom) {
    std::wstring problem = rom_problem(rom);
    if (!problem.empty()) {
        MessageBoxW(window, problem.c_str(), L"Mega Man V Recomp", MB_OK | MB_ICONWARNING);
        return;
    }
    view::set_progress(0, L"Starting\x2026");
    show_stage(Stage::Building);
    view::change_page(Page::Home);
    HANDLE thread = CreateThread(nullptr, 0, build_thread, new BuildRequest{rom}, 0, nullptr);
    if (thread) CloseHandle(thread);
}

void choose_rom() {
    wchar_t file[1024] = L"";
    OPENFILENAMEW dialog{sizeof dialog};
    dialog.hwndOwner = window;
    dialog.lpstrFilter = L"Game Boy ROM (*.gb;*.sgb)\0*.gb;*.sgb\0All files (*.*)\0*.*\0";
    dialog.lpstrFile = file;
    dialog.nMaxFile = 1024;
    dialog.lpstrTitle = L"Choose your Mega Man V (USA) ROM";
    dialog.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_HIDEREADONLY | OFN_NOCHANGEDIR;
    if (GetOpenFileNameW(&dialog)) begin_build(file);
}

void rebuild() {
    fs::path rom = remembered_rom();
    if (rom.empty()) choose_rom(); else begin_build(rom);
}

void open_path(const fs::path& path) { ShellExecuteW(window, L"open", path.c_str(), nullptr, nullptr, SW_SHOWNORMAL); }

void create_controls() {
    primary = view::button(Page::All, L"Play", view::Primary, 28, 204, 265, 49);
    secondary = view::button(Page::All, L"Choose a different ROM\x2026", view::Secondary, 28, 261, 265, 29);
    view::button(Page::All, L"Home", view::Home, 28, 306, 265, 34);
    view::button(Page::All, L"Enhancements", view::Enhancements, 28, 343, 265, 34);
    view::button(Page::All, L"Controls", view::Controls, 28, 380, 265, 34);
    view::button(Page::All, L"Build & saves", view::Build, 28, 417, 265, 34);
    status = view::label(Page::All, L"", view::Status, 48, 520, 922, 43);

    flicker = view::checkbox(Page::Enhancements, L"No sprite flicker", ID_FLICKER, 376, 126, 560);
    slowdown = view::checkbox(Page::Enhancements, L"No slowdown", ID_SLOWDOWN, 376, 212, 560);
    autosave = view::checkbox(Page::Enhancements, L"Automatic save", ID_AUTOSAVE, 376, 298, 560);
    SendMessageW(flicker, BM_SETCHECK, setting(game_prefs, "enhance.no_sprite_flicker", true), 0);
    SendMessageW(slowdown, BM_SETCHECK, setting(game_prefs, "enhance.no_slowdown", true), 0);
    SendMessageW(autosave, BM_SETCHECK, setting(launcher_prefs, "autosave", true), 0);

    rom_button = view::button(Page::Build, L"Choose a different ROM\x2026", ID_ROM, 375, 126, 270, 38);
    rebuild_button = view::button(Page::Build, L"Rebuild", ID_REBUILD, 653, 126, 285, 38);
    log_button = view::button(Page::Build, L"Open build log", ID_LOG, 375, 176, 270, 38);
    saves_button = view::button(Page::Build, L"Open saves folder", ID_SAVES, 653, 176, 285, 38);
    view::button(Page::Build, L"Setup guide", ID_GUIDE, 375, 226, 270, 38);
}

bool checked(HWND box) { return SendMessageW(box, BM_GETCHECK, 0, 0) == BST_CHECKED; }

LRESULT CALLBACK window_proc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
    switch (message) {
    case WM_CREATE:
        window = hwnd;
        view::initialize(hwnd, version);
        create_controls();
        view::layout();
        if (!game_built()) show_stage(Stage::NeedRom);
        else if (!build_current()) show_stage(Stage::Outdated);
        else show_stage(Stage::Ready);
        return 0;
    case WM_SIZE:
        view::layout();
        return 0;
    case WM_PAINT:
        view::paint();
        return 0;
    case WM_ERASEBKGND:
        return 1;
    case WM_PRINTCLIENT:
        view::paint(reinterpret_cast<HDC>(wparam));
        return 0;
    case WM_DRAWITEM:
        if (lparam && view::draw_item(*reinterpret_cast<DRAWITEMSTRUCT*>(lparam))) return TRUE;
        break;
    case WM_CTLCOLORSTATIC:
    case WM_CTLCOLORBTN:
        return view::colors(reinterpret_cast<HDC>(wparam), reinterpret_cast<HWND>(lparam));
    case WM_DPICHANGED: {
        const RECT& r = *reinterpret_cast<const RECT*>(lparam);
        SetWindowPos(hwnd, nullptr, r.left, r.top, r.right - r.left, r.bottom - r.top, SWP_NOZORDER | SWP_NOACTIVATE);
        return 0;
    }
    case WM_GETMINMAXINFO: {
        auto limits = reinterpret_cast<MINMAXINFO*>(lparam);
        MONITORINFO monitor{sizeof(monitor)};
        GetMonitorInfoW(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &monitor);
        const int dpi = view::window_dpi(hwnd);
        limits->ptMinTrackSize.x = std::min<LONG>(MulDiv(740, dpi, 96), monitor.rcWork.right - monitor.rcWork.left);
        limits->ptMinTrackSize.y = std::min<LONG>(MulDiv(455, dpi, 96), monitor.rcWork.bottom - monitor.rcWork.top);
        return 0;
    }
    case WM_SETTINGCHANGE:
        if (window) view::theme_changed();
        break;
    case WM_COMMAND:
        switch (LOWORD(wparam)) {
        case view::Home: view::change_page(Page::Home); return 0;
        case view::Enhancements: view::change_page(Page::Enhancements); return 0;
        case view::Controls: view::change_page(Page::Controls); return 0;
        case view::Build: view::change_page(Page::Build); return 0;
        case view::Primary:
            if (stage == Stage::Ready) {
                if (start_game(L"")) DestroyWindow(hwnd);
                else MessageBoxW(hwnd, L"The game could not be started. Rebuild it and try again.", L"Mega Man V Recomp", MB_OK | MB_ICONERROR);
            } else if (stage == Stage::NeedRom) choose_rom();
            else if (stage != Stage::Building) rebuild();
            return 0;
        case view::Secondary:
        case ID_ROM: choose_rom(); return 0;
        case ID_REBUILD: rebuild(); return 0;
        case ID_LOG: open_path(log_file); return 0;
        case ID_SAVES: {
            std::error_code error;
            fs::create_directories(build_dir / L"saves", error);
            open_path(build_dir / L"saves");
            return 0;
        }
        case ID_GUIDE: ShellExecuteW(hwnd, L"open", guide_url, nullptr, nullptr, SW_SHOWNORMAL); return 0;
        case ID_FLICKER: store_setting(game_prefs, "enhance.no_sprite_flicker", checked(flicker)); return 0;
        case ID_SLOWDOWN: store_setting(game_prefs, "enhance.no_slowdown", checked(slowdown)); return 0;
        case ID_AUTOSAVE: store_setting(launcher_prefs, "autosave", checked(autosave)); return 0;
        }
        break;
    case WM_BUILD_PROGRESS: {
        std::wstring* text = reinterpret_cast<std::wstring*>(lparam);
        view::set_progress((int)wparam, text->empty() ? L"" : *text + L"\x2026");
        delete text;
        return 0;
    }
    case WM_BUILD_DONE: {
        std::wstring* text = reinterpret_cast<std::wstring*>(lparam);
        if (wparam == 0 && game_built()) show_stage(Stage::Ready);
        else show_stage(Stage::Failed, *text);
        delete text;
        FLASHWINFO flash{sizeof flash, hwnd, FLASHW_TRAY | FLASHW_TIMERNOFG, 3, 0};
        FlashWindowEx(&flash);
        return 0;
    }
    case WM_CLOSE:
        if (stage == Stage::Building &&
            MessageBoxW(hwnd, L"The game is still being built. Stop the build and close?", L"Mega Man V Recomp",
                        MB_YESNO | MB_ICONQUESTION | MB_DEFBUTTON2) != IDYES)
            return 0;
        DestroyWindow(hwnd);
        return 0;
    case WM_DESTROY:
        view::destroy();
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, message, wparam, lparam);
}

int run_window(int show) {
    view::enable_dpi();
    INITCOMMONCONTROLSEX common{sizeof common, ICC_STANDARD_CLASSES};
    InitCommonControlsEx(&common);

    HINSTANCE instance = GetModuleHandleW(nullptr);
    WNDCLASSEXW window_class{sizeof window_class};
    window_class.lpfnWndProc = window_proc;
    window_class.hInstance = instance;
    window_class.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    window_class.hbrBackground = nullptr;
    window_class.lpszClassName = L"MegaManVRecompLauncher";
    auto icon = [&](int width, int height) {
        return static_cast<HICON>(LoadImageW(instance, MAKEINTRESOURCEW(1), IMAGE_ICON, GetSystemMetrics(width),
                                             GetSystemMetrics(height), LR_SHARED));
    };
    window_class.hIcon = icon(SM_CXICON, SM_CYICON);
    window_class.hIconSm = icon(SM_CXSMICON, SM_CYSMICON);
    if (!RegisterClassExW(&window_class)) return 1;

    const DWORD style = WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN;
    const RECT bounds = view::initial_bounds(style);
    const std::wstring title = L"Mega Man V Recomp " + version;
    HWND made = CreateWindowExW(0, window_class.lpszClassName, title.c_str(), style, bounds.left, bounds.top,
                                bounds.right - bounds.left, bounds.bottom - bounds.top, nullptr, nullptr, instance, nullptr);
    if (!made) return 1;
    ShowWindow(made, show);
    SetFocus(primary);
    // Test hook: start a build at once with the ROM named here.
    wchar_t auto_rom[1024];
    if (GetEnvironmentVariableW(L"MMV_LAUNCHER_AUTO_ROM", auto_rom, 1024)) begin_build(auto_rom);

    MSG message;
    while (GetMessageW(&message, nullptr, 0, 0) > 0) {
        // Owner-drawn buttons have no default-button behavior of their own.
        if (message.message == WM_KEYDOWN && message.wParam == VK_RETURN && message.hwnd) {
            wchar_t kind[16]{};
            GetClassNameW(message.hwnd, kind, 16);
            if (_wcsicmp(kind, L"BUTTON") == 0) {
                SendMessageW(message.hwnd, BM_CLICK, 0, 0);
                continue;
            }
        }
        if (IsDialogMessageW(made, &message)) continue;
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }
    return 0;
}

void print_line(const std::wstring& text) {
    HANDLE out = GetStdHandle(STD_OUTPUT_HANDLE);
    if (!out || out == INVALID_HANDLE_VALUE) return;
    std::string bytes = narrow(text) + "\r\n";
    DWORD written;
    WriteFile(out, bytes.data(), (DWORD)bytes.size(), &written, nullptr);
}

}  // namespace

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int show) {
    wchar_t self[MAX_PATH * 4];
    GetModuleFileNameW(nullptr, self, MAX_PATH * 4);
    root = fs::path(self).parent_path();
    build_dir = root / L"build";
    game_exe = build_dir / L"MegaManV.exe";
    stamp_file = build_dir / L"launcher-build.json";
    rom_note = build_dir / L"launcher-rom.txt";
    log_file = root / L"work" / L"launcher.log";
    version = widen(trim(read_text(root / L"VERSION")));
    PWSTR roaming = nullptr;
    if (SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr, &roaming) == S_OK) {
        // The game keeps its preferences here (SDL's preference path).
        game_prefs = fs::path(roaming) / L"MegaManVRecomp" / L"runtime" / L"runtime_prefs.ini";
        launcher_prefs = fs::path(roaming) / L"MegaManVRecomp" / L"launcher.ini";
    }
    CoTaskMemFree(roaming);
    expected_sha1 = widen(key_value(root / L"rom_identity.txt", "sha1"));

    build_job = CreateJobObjectW(nullptr, nullptr);
    if (build_job) {
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        SetInformationJobObject(build_job, JobObjectExtendedLimitInformation, &limits, sizeof limits);
    }

    int count = 0;
    wchar_t** arguments = CommandLineToArgvW(GetCommandLineW(), &count);
    std::wstring mode = count > 1 ? arguments[1] : L"";
    std::error_code error;
    if (!fs::is_regular_file(root / L"scripts" / L"build.ps1", error) || expected_sha1.empty()) {
        const wchar_t* text = L"Files are missing beside the launcher. Extract the whole download into one folder and start it from there.";
        if (mode.empty()) MessageBoxW(nullptr, text, L"Mega Man V Recomp", MB_OK | MB_ICONERROR);
        else print_line(text);
        return 2;
    }
    if (mode == L"--prepare") {
        if (count < 3) { print_line(L"Usage: MegaManVRecomp.exe --prepare <path to ROM>"); return 2; }
        fs::path rom = arguments[2];
        std::wstring problem = rom_problem(rom);
        if (!problem.empty()) { print_line(problem); return 1; }
        std::wstring last;
        DWORD code = run_build(rom, last, [](int permille, const std::wstring& text) {
            wchar_t line[64];
            swprintf(line, 64, L"progress %.3f ", permille / 1000.0);
            print_line(line + text);
        });
        if (code != 0) print_line(last.empty() ? L"The build failed. See work\\launcher.log." : last);
        return (int)code;
    }
    if (mode == L"--play") {
        if (!game_built()) { print_line(L"The game has not been built yet."); return 1; }
        std::wstring extra;
        for (int i = 2; i < count; ++i) extra += L" " + quoted(arguments[i]);
        return start_game(extra) ? 0 : 1;
    }
    return run_window(show);
}
