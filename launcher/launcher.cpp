// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 desmou
//
// Mega Man V Recomp launcher. Asks for the player's ROM, runs
// scripts\build.ps1 to build the game from it, and starts the game.
//   MegaManVRecomp.exe                  window
//   MegaManVRecomp.exe --prepare <rom>  build without a window; prints progress lines
//   MegaManVRecomp.exe --play [args]    start the built game
#define WIN32_LEAN_AND_MEAN
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <bcrypt.h>
#include <commctrl.h>
#include <commdlg.h>
#include <shellapi.h>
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
enum { ID_PRIMARY = 100, ID_ROM, ID_REBUILD, ID_LOG, ID_SAVES };
enum class State { NeedRom, Outdated, Building, Ready, Failed };

fs::path root, build_dir, game_exe, stamp_file, rom_note, log_file;
std::wstring version, expected_sha1;
HWND window, heading, status, detail, progress, primary, rom_button, rebuild_button, log_button, saves_button;
HFONT font, heading_font;
State state = State::NeedRom;
HANDLE build_job = nullptr;
int dpi = 96;

int px(int value) { return MulDiv(value, dpi, 96); }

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

void set_text(HWND control, const std::wstring& text) { SetWindowTextW(control, text.c_str()); }

void show_state(State next, const std::wstring& message = L"") {
    state = next;
    bool busy = state == State::Building;
    std::wstring primary_text, status_text, detail_text;
    switch (state) {
    case State::NeedRom:
        primary_text = L"Choose ROM\x2026";
        status_text = L"Choose your Mega Man V (USA) ROM to build the game.";
        detail_text = L"The game is built on this computer from your own ROM. The first build needs an internet "
                      L"connection, downloads about 210 MB of build tools if they are not installed, and takes a few minutes.";
        break;
    case State::Outdated:
        primary_text = L"Rebuild";
        status_text = L"The game was built with a different version and must be rebuilt.";
        detail_text = L"Your saves are kept.";
        break;
    case State::Building:
        primary_text = L"Building\x2026";
        status_text = message.empty() ? L"Starting\x2026" : message;
        detail_text = L"Keep this window open. Closing it stops the build.";
        break;
    case State::Ready:
        primary_text = L"Play";
        status_text = L"Ready to play.";
        detail_text = L"Q and E switch weapons. F10 opens settings. To continue a saved game, choose PASS WORD on the title screen and press Start.";
        break;
    case State::Failed:
        primary_text = remembered_rom().empty() && !game_built() ? L"Choose ROM\x2026" : L"Try Again";
        status_text = message.empty() ? L"The build failed." : message;
        detail_text = L"Open the log for details.";
        break;
    }
    set_text(primary, primary_text);
    set_text(status, status_text);
    set_text(detail, detail_text);
    EnableWindow(primary, !busy);
    ShowWindow(progress, busy ? SW_SHOW : SW_HIDE);
    bool built = game_built();
    ShowWindow(rom_button, (!busy && state != State::NeedRom) ? SW_SHOW : SW_HIDE);
    ShowWindow(rebuild_button, (!busy && built && state == State::Ready) ? SW_SHOW : SW_HIDE);
    std::error_code error;
    // Second row: only the buttons that apply, packed from the left.
    int x = 24;
    auto place = [&](HWND button, bool visible, int width) {
        ShowWindow(button, visible ? SW_SHOW : SW_HIDE);
        if (!visible) return;
        SetWindowPos(button, nullptr, px(x), px(232), px(width), px(28), SWP_NOZORDER);
        x += width + 10;
    };
    place(saves_button, built && !busy, 150);
    place(log_button, fs::is_regular_file(log_file, error), 130);
    SetFocus(primary);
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
    SendMessageW(progress, PBM_SETPOS, 0, 0);
    show_state(State::Building);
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

HWND control(const wchar_t* kind, const wchar_t* text, DWORD style, int x, int y, int w, int h, int id, HFONT use) {
    HWND made = CreateWindowExW(0, kind, text, WS_CHILD | WS_VISIBLE | style, px(x), px(y), px(w), px(h), window,
                                (HMENU)(INT_PTR)id, GetModuleHandleW(nullptr), nullptr);
    SendMessageW(made, WM_SETFONT, (WPARAM)use, TRUE);
    return made;
}

LRESULT CALLBACK window_proc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
    switch (message) {
    case WM_COMMAND:
        switch (LOWORD(wparam)) {
        case ID_PRIMARY:
            if (state == State::Ready) {
                if (play(L"")) DestroyWindow(hwnd);
                else MessageBoxW(hwnd, L"The game could not be started. Rebuild it and try again.", L"Mega Man V Recomp", MB_OK | MB_ICONERROR);
            } else if (state == State::NeedRom) choose_rom();
            else rebuild();
            return 0;
        case ID_ROM: choose_rom(); return 0;
        case ID_REBUILD: rebuild(); return 0;
        case ID_LOG: open_path(log_file); return 0;
        case ID_SAVES: {
            std::error_code error;
            fs::create_directories(build_dir / L"saves", error);
            open_path(build_dir / L"saves");
            return 0;
        }
        }
        break;
    case WM_BUILD_PROGRESS: {
        std::wstring* text = reinterpret_cast<std::wstring*>(lparam);
        SendMessageW(progress, PBM_SETPOS, wparam, 0);
        if (!text->empty()) set_text(status, *text + L"\x2026");
        delete text;
        return 0;
    }
    case WM_BUILD_DONE: {
        std::wstring* text = reinterpret_cast<std::wstring*>(lparam);
        if (wparam == 0 && game_built()) show_state(State::Ready);
        else show_state(State::Failed, *text);
        delete text;
        FLASHWINFO flash{sizeof flash, hwnd, FLASHW_TRAY | FLASHW_TIMERNOFG, 3, 0};
        FlashWindowEx(&flash);
        return 0;
    }
    case WM_CTLCOLORSTATIC:
        SetBkMode((HDC)wparam, TRANSPARENT);
        if ((HWND)lparam == detail) SetTextColor((HDC)wparam, GetSysColor(COLOR_GRAYTEXT));
        return (LRESULT)GetSysColorBrush(COLOR_WINDOW);
    case WM_CLOSE:
        if (state == State::Building &&
            MessageBoxW(hwnd, L"The game is still being built. Stop the build and close?", L"Mega Man V Recomp",
                        MB_YESNO | MB_ICONQUESTION | MB_DEFBUTTON2) != IDYES)
            return 0;
        DestroyWindow(hwnd);
        return 0;
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, message, wparam, lparam);
}

int run_window(int show) {
    INITCOMMONCONTROLSEX common{sizeof common, ICC_PROGRESS_CLASS | ICC_STANDARD_CLASSES};
    InitCommonControlsEx(&common);
    HDC screen = GetDC(nullptr);
    dpi = GetDeviceCaps(screen, LOGPIXELSX);
    ReleaseDC(nullptr, screen);

    NONCLIENTMETRICSW metrics{sizeof metrics};
    SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof metrics, &metrics, 0);
    font = CreateFontIndirectW(&metrics.lfMessageFont);
    LOGFONTW large = metrics.lfMessageFont;
    large.lfHeight = large.lfHeight * 18 / 10;
    large.lfWeight = FW_SEMIBOLD;
    heading_font = CreateFontIndirectW(&large);

    WNDCLASSEXW window_class{sizeof window_class};
    window_class.lpfnWndProc = window_proc;
    window_class.hInstance = GetModuleHandleW(nullptr);
    window_class.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    window_class.hbrBackground = GetSysColorBrush(COLOR_WINDOW);
    window_class.lpszClassName = L"MegaManVRecompLauncher";
    window_class.hIcon = LoadIconW(window_class.hInstance, MAKEINTRESOURCEW(1));
    window_class.hIconSm = window_class.hIcon;
    RegisterClassExW(&window_class);

    DWORD style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX;
    RECT area{0, 0, px(520), px(280)};
    AdjustWindowRect(&area, style, FALSE);
    std::wstring title = L"Mega Man V Recomp " + version;
    window = CreateWindowExW(0, window_class.lpszClassName, title.c_str(), style, CW_USEDEFAULT, CW_USEDEFAULT,
                             area.right - area.left, area.bottom - area.top, nullptr, nullptr, window_class.hInstance, nullptr);

    heading = control(L"STATIC", L"Mega Man V", SS_LEFT, 24, 20, 472, 34, 0, heading_font);
    status = control(L"STATIC", L"", SS_LEFT | SS_NOPREFIX, 24, 62, 472, 36, 0, font);
    progress = control(PROGRESS_CLASSW, L"", PBS_SMOOTH, 24, 102, 472, 8, 0, font);
    SendMessageW(progress, PBM_SETRANGE32, 0, 1000);
    detail = control(L"STATIC", L"", SS_LEFT | SS_NOPREFIX, 24, 120, 472, 56, 0, font);
    primary = control(L"BUTTON", L"", BS_DEFPUSHBUTTON | WS_TABSTOP, 24, 186, 150, 34, ID_PRIMARY, font);
    rom_button = control(L"BUTTON", L"Choose a different ROM\x2026", WS_TABSTOP, 184, 186, 180, 34, ID_ROM, font);
    rebuild_button = control(L"BUTTON", L"Rebuild", WS_TABSTOP, 374, 186, 122, 34, ID_REBUILD, font);
    saves_button = control(L"BUTTON", L"Open saves folder", WS_TABSTOP, 24, 232, 150, 28, ID_SAVES, font);
    log_button = control(L"BUTTON", L"Open build log", WS_TABSTOP, 184, 232, 130, 28, ID_LOG, font);

    if (!game_built()) show_state(State::NeedRom);
    else if (!build_current()) show_state(State::Outdated);
    else show_state(State::Ready);

    ShowWindow(window, show);
    UpdateWindow(window);
    // Test hook: start a build at once with the ROM named here.
    wchar_t auto_rom[1024];
    if (GetEnvironmentVariableW(L"MMV_LAUNCHER_AUTO_ROM", auto_rom, 1024)) begin_build(auto_rom);

    MSG message;
    while (GetMessageW(&message, nullptr, 0, 0) > 0) {
        if (IsDialogMessageW(window, &message)) continue;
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
        return play(extra) ? 0 : 1;
    }
    return run_window(show);
}
