// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 desmou
//
// Mega Man V Recomp launcher. Asks for the player's ROM, runs
// scripts\build.ps1 to build the game from it, and starts the game.
//   MegaManVRecomp.exe            window
//   MegaManVRecomp.exe --prepare [--game=<rom>] [--dx=<patch>] [--fetch-tools] [--rebuild]
//                                 build without a window; prints progress lines
//   MegaManVRecomp.exe --play [--dx|--original] [--fullscreen|--windowed] [args for the game]
//                                 start the built game and wait for it
// Mega Man V DX is a second game built beside the first when the player adds
// the Mega Man World 5 DX patch, which is by Kensu William and Marc Max and is
// not part of this project.
// --data <folder>, RECOMPLAUNCHER_DATA or MMV_DATA_DIR names one folder for
// everything this program and the game write: build, saves, settings, logs, cache.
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
const UINT WM_GAME_DONE = WM_APP + 3;       // wParam: the game's exit code
// Exit codes of this program; recomplauncher.json explains the last five to the player.
// EXIT_WRONG_ROM is also the code for a wrong patch.
enum { EXIT_FAILED = 1, EXIT_USAGE = 2, EXIT_WRONG_ROM = 3, EXIT_NOT_BUILT = 64, EXIT_NO_START = 65, EXIT_BAD_FOLDER = 66, EXIT_NO_DX = 67, EXIT_NO_BUSTER = 68 };
const DWORD ROM_SIZE = 524288;
namespace view = launcher_view;
using view::Page;
using view::Stage;
enum { ID_FLICKER = 111, ID_SLOWDOWN, ID_AUTOSAVE, ID_DX, ID_BUSTER, ID_RUMBLE, ID_RUMBLE_LOW, ID_RUMBLE_MEDIUM, ID_RUMBLE_HIGH, ID_ROM = 120, ID_REBUILD, ID_LOG, ID_SAVES, ID_GUIDE, ID_PATCHES };
const wchar_t guide_url[] = L"https://github.com/desmou/MMVRecomp#set-it-up";
const wchar_t hacks_url[] = L"https://github.com/desmou/MMVRecomp#hacks";

// The games this builds: Mega Man V and Mega Man V DX, each also with Mega
// Buster Restoration. A game's number is two bits: DX and BUSTER.
enum { BASE = 0, DX = 1, BUSTER = 2, DXBUSTER = 3, GAMES = 4 };
struct Game {
    const wchar_t* key;  // its name for scripts\build.ps1 -Only
    const wchar_t* title;
    const wchar_t* exe_name;
    const wchar_t* stamp_name;
    const wchar_t* kept_name;
    fs::path exe, stamp, kept;  // kept: the ROM it was built from, for a rebuild that does not ask again
};
Game games[GAMES] = {
    {L"base", L"Mega Man V", L"MegaManV.exe", L"launcher-build.json", L"MegaManV.gb"},
    {L"dx", L"Mega Man V DX", L"MegaManVDX.exe", L"launcher-build-dx.json", L"MegaManVDX.gbc"},
    {L"buster", L"Mega Man V with Mega Buster Restoration", L"MegaManVBuster.exe", L"launcher-build-buster.json", L"MegaManVBuster.gb"},
    {L"dxbuster", L"Mega Man V DX with Mega Buster Restoration", L"MegaManVDXBuster.exe", L"launcher-build-dxbuster.json",
     L"MegaManVDXBuster.gbc"},
};
// A patch the player supplies, known by its size and SHA-256.
struct Patch {
    std::wstring name, sha256;
    uintmax_t size = 0;
};
Patch dx_patch, buster_patch, buster_dx_patch;

// data_dir is empty unless a launcher named one folder for everything.
fs::path root, data_dir, build_dir, saves_dir, log_file, game_prefs, launcher_prefs;
std::wstring version, build_id, expected_sha1;
bool under_recomplauncher = false;
int adding = -1;  // the game the build in progress was asked to add, or -1
int window_exit_code = 0;
HWND window, status, primary, secondary, flicker, slowdown, autosave, rumble, rumble_levels[3], dx_box, buster_box, rom_button, rebuild_button, log_button, saves_button;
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

// Lowercase hex digest of a file: 20 bytes for SHA-1, 32 for SHA-256.
std::wstring hash_of(const fs::path& path, const wchar_t* kind, size_t size) {
    HANDLE file = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
    if (file == INVALID_HANDLE_VALUE) return {};
    BCRYPT_ALG_HANDLE algorithm = nullptr;
    BCRYPT_HASH_HANDLE hash = nullptr;
    std::wstring hex;
    if (BCryptOpenAlgorithmProvider(&algorithm, kind, nullptr, 0) == 0 &&
        BCryptCreateHash(algorithm, &hash, nullptr, 0, nullptr, 0, 0) == 0) {
        std::vector<BYTE> block(1 << 16);
        DWORD got = 0;
        while (ReadFile(file, block.data(), (DWORD)block.size(), &got, nullptr) && got) BCryptHashData(hash, block.data(), got, 0);
        std::vector<BYTE> digest(size);
        if (BCryptFinishHash(hash, digest.data(), (ULONG)digest.size(), 0) == 0) {
            wchar_t pair[3];
            for (BYTE byte : digest) { swprintf(pair, 3, L"%02x", byte); hex += pair; }
        }
    }
    if (hash) BCryptDestroyHash(hash);
    if (algorithm) BCryptCloseAlgorithmProvider(algorithm, 0);
    CloseHandle(file);
    return hex;
}

std::wstring sha1_of(const fs::path& path) { return hash_of(path, BCRYPT_SHA1_ALGORITHM, 20); }

bool is_zip(const fs::path& file) { return _wcsicmp(file.extension().c_str(), L".zip") == 0; }

// Empty when the file is the supported ROM; otherwise what is wrong with it.
// What a .zip holds is checked by the build, which takes the ROM out of it.
std::wstring rom_problem(const fs::path& rom) {
    std::error_code error;
    if (!fs::is_regular_file(rom, error)) return L"That file could not be opened.";
    if (is_zip(rom)) return {};
    if (fs::file_size(rom, error) != ROM_SIZE)
        return L"That file is not Mega Man V (USA). The ROM is exactly 524,288 bytes; a .7z or .rar must be extracted first.";
    if (sha1_of(rom) != expected_sha1)
        return L"That file is not the supported ROM. Use Mega Man V (USA) (SGB Enhanced), CRC32 72e6d21d.";
    return {};
}

bool matches(const fs::path& file, const Patch& patch) {
    std::error_code error;
    return fs::file_size(file, error) == patch.size && hash_of(file, BCRYPT_SHA256_ALGORITHM, 32) == patch.sha256;
}

// Empty when the file is the supported DX patch; otherwise what is wrong with it.
// What a .zip holds is checked by the build, which takes the patch out of it.
std::wstring patch_problem(const fs::path& patch) {
    std::error_code error;
    if (!fs::is_regular_file(patch, error)) return L"That file could not be opened.";
    if (is_zip(patch)) return {};
    if (!matches(patch, dx_patch))
        return L"That file is not the Mega Man World 5 DX 1.6.2 patch, mmw5dx_v1_6_2.bps. Other versions of the patch are not supported.";
    return {};
}

// Empty when the file is a Mega Buster Restoration patch: the one for `game`
// (BUSTER or DXBUSTER), or either of the two when game is BASE.
std::wstring buster_problem(const fs::path& patch, int game) {
    std::error_code error;
    if (!fs::is_regular_file(patch, error)) return L"That file could not be opened.";
    const bool plain = matches(patch, buster_patch), dx = !plain && matches(patch, buster_dx_patch);
    if (!plain && !dx)
        return L"That file is not a Mega Buster Restoration 2.0.1 patch: " + buster_patch.name + L" for Mega Man V or " +
               buster_dx_patch.name + L" for Mega Man V DX. Other versions are not supported.";
    if (game == BUSTER && dx) return L"That is the patch for Mega Man V DX. Choose " + buster_patch.name + L" for Mega Man V.";
    if (game == DXBUSTER && plain) return L"That is the patch for Mega Man V. Choose " + buster_dx_patch.name + L" for Mega Man V DX.";
    return {};
}

bool both_files(const fs::path& one, const fs::path& other) {
    std::error_code error;
    return fs::is_regular_file(one, error) && fs::is_regular_file(other, error);
}

// Built from what this version builds from: scripts\build.ps1 writes the id into the stamp.
bool current(const fs::path& stamp) { return widen(json_string(read_text(stamp), "build_id")) == build_id; }

bool built(int game) { return both_files(games[game].exe, games[game].stamp); }
bool ready(int game) { return built(game) && current(games[game].stamp); }

// The ROM the last build of a game kept beside it, for a rebuild that does not ask again.
fs::path remembered(int game) {
    std::error_code error;
    return fs::is_regular_file(games[game].kept, error) ? games[game].kept : fs::path();
}

std::wstring env(const wchar_t* name) {
    wchar_t value[2048];
    DWORD size = GetEnvironmentVariableW(name, value, 2048);
    return (size > 0 && size < 2048) ? std::wstring(value, size) : std::wstring();
}

std::wstring quoted(const std::wstring& text) { return L"\"" + text + L"\""; }

// Starts a process, optionally with its output on a pipe (output) or in a file
// (log, which is closed here). Returns the process handle.
HANDLE start(std::wstring command, const fs::path& directory, HANDLE* output, HANDLE log, bool hidden, bool in_job) {
    SECURITY_ATTRIBUTES inherit{sizeof inherit, nullptr, TRUE};
    STARTUPINFOW startup{sizeof startup};
    HANDLE write_end = log, null_input = nullptr;
    if (output && !CreatePipe(output, &write_end, &inherit, 0)) return nullptr;
    if (output) SetHandleInformation(*output, HANDLE_FLAG_INHERIT, 0);
    if (write_end) {
        null_input = CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, &inherit, OPEN_EXISTING, 0, nullptr);
        startup.dwFlags = STARTF_USESTDHANDLES;
        startup.hStdInput = null_input;
        startup.hStdOutput = write_end;
        startup.hStdError = write_end;
    }
    PROCESS_INFORMATION process{};
    BOOL ok = CreateProcessW(nullptr, command.data(), nullptr, nullptr, write_end != nullptr,
                             (hidden ? CREATE_NO_WINDOW : 0) | CREATE_SUSPENDED, nullptr, directory.c_str(), &startup, &process);
    if (write_end) CloseHandle(write_end);
    if (null_input) CloseHandle(null_input);
    if (!ok) {
        if (output) CloseHandle(*output);
        return nullptr;
    }
    if (in_job && build_job) AssignProcessToJobObject(build_job, process.hProcess);
    ResumeThread(process.hThread);
    CloseHandle(process.hThread);
    return process.hProcess;
}

// What to build. An empty rom builds from the copy the last build kept. patch
// adds Mega Man V DX; buster and buster_dx add Mega Buster Restoration to
// Mega Man V and to Mega Man V DX. Without them each is rebuilt if it was built before.
// only: the games to build, as scripts\build.ps1 -Only takes them; empty for
// all there is. Without fetch, nothing is downloaded.
struct BuildRequest {
    fs::path rom, patch, buster, buster_dx;
    std::wstring only;
    bool fetch = true;
};

std::wstring build_command(const BuildRequest& request) {
    wchar_t system[MAX_PATH];
    GetSystemDirectoryW(system, MAX_PATH);
    std::wstring command = quoted(std::wstring(system) + L"\\WindowsPowerShell\\v1.0\\powershell.exe") +
                           L" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File " +
                           quoted((root / L"scripts" / L"build.ps1").wstring()) + L" -Launcher " + (request.fetch ? L"-FetchTools" : L"-Offline");
    if (!data_dir.empty()) command += L" -Data " + quoted(data_dir.wstring());
    if (!request.rom.empty()) command += L" -Rom " + quoted(request.rom.wstring());
    if (!request.patch.empty()) command += L" -Dx " + quoted(request.patch.wstring());
    if (!request.buster.empty()) command += L" -Buster " + quoted(request.buster.wstring());
    if (!request.buster_dx.empty()) command += L" -BusterDx " + quoted(request.buster_dx.wstring());
    if (!request.only.empty()) command += L" -Only " + request.only;
    return command;
}

// Runs the build. report gets each progress line and said every other line.
// Returns the exit code, with the reason for a failure in last_message.
template <typename Report, typename Said>
DWORD run_build(const BuildRequest& request, std::wstring& last_message, Report report, Said said) {
    std::error_code error;
    fs::create_directories(log_file.parent_path(), error);
    std::ofstream log(log_file, std::ios::binary | std::ios::trunc);
    HANDLE output = nullptr;
    HANDLE process = start(build_command(request), root, &output, nullptr, true, true);
    if (!process) { last_message = L"Windows PowerShell could not be started."; return EXIT_FAILED; }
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
        } else {
            // "wrong-input <game, dx, buster or busterdx> <reason>": the ROM or that patch is not the right one.
            const size_t space = line.rfind("wrong-input ", 0) == 0 ? line.find(' ', 12) : std::string::npos;
            if (space != std::string::npos) last_message = widen(line.substr(space + 1));
            said(widen(line));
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
    return code;
}

// The game reads its command line and environment in the PC's ANSI code page,
// so a folder with letters outside it cannot be named to the game.
bool passable(const fs::path& path) {
    if (GetACP() == CP_UTF8) return true;
    BOOL lost = FALSE;
    const std::wstring& text = path.native();
    WideCharToMultiByte(CP_ACP, WC_NO_BEST_FIT_CHARS, text.data(), (int)text.size(), nullptr, 0, nullptr, &lost);
    return !lost;
}

// Starts the game and returns its process. Folders are named from the working
// folder, so the command line stays plain whatever the folder is called.
// tied: the game ends with this program, for a caller that waits for it.
// game: which of the games to start.
HANDLE play(const std::wstring& extra, bool tied, int game) {
    std::error_code error;
    fs::create_directories(saves_dir, error);
    HANDLE log = nullptr;
    if (!data_dir.empty()) {
        // What the game prints goes to a log per run, the last three kept: game.log is the newest.
        const fs::path logs = data_dir / L"logs";
        fs::create_directories(logs, error);
        MoveFileExW((logs / L"game.1.log").c_str(), (logs / L"game.2.log").c_str(), MOVEFILE_REPLACE_EXISTING);
        MoveFileExW((logs / L"game.log").c_str(), (logs / L"game.1.log").c_str(), MOVEFILE_REPLACE_EXISTING);
        SECURITY_ATTRIBUTES inherit{sizeof inherit, nullptr, TRUE};
        log = CreateFileW((logs / L"game.log").c_str(), GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_DELETE, &inherit, CREATE_ALWAYS,
                          FILE_ATTRIBUTE_NORMAL, nullptr);
        if (log == INVALID_HANDLE_VALUE) log = nullptr;
    } else {
        // No log folder: a null output, so the game's own --log-file option has an output to redirect.
        SECURITY_ATTRIBUTES inherit{sizeof inherit, nullptr, TRUE};
        log = CreateFileW(L"NUL", GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, &inherit, OPEN_EXISTING, 0, nullptr);
        if (log == INVALID_HANDLE_VALUE) log = nullptr;
    }
    return start(quoted(games[game].exe.wstring()) + L" --save-dir saves" + extra, saves_dir.parent_path(), nullptr, log, false, tied);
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

std::string text_setting(const fs::path& file, const std::string& key, const std::string& fallback) {
    std::error_code error;
    if (!fs::is_regular_file(file, error)) return fallback;
    std::string value = key_value(file, key);
    return value.empty() ? fallback : value;
}

void store_value(const fs::path& file, const std::string& key, const std::string& value) {
    if (file.empty()) return;
    std::istringstream lines(read_text(file));
    std::string line, out;
    bool found = false;
    while (std::getline(lines, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line.rfind(key + "=", 0) == 0) {
            line = key + "=" + value;
            found = true;
        }
        out += line + "\n";
    }
    if (!found) out += key + "=" + value + "\n";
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

void store_setting(const fs::path& file, const std::string& key, bool value) { store_value(file, key, value ? "1" : "0"); }

// Rumble strength, also in the game's preferences: one of three, chosen only while Rumble is on.
const char* const rumble_level_names[3] = {"low", "medium", "high"};
void show_rumble_level() {
    const std::string level = text_setting(game_prefs, "enhance.rumble_strength", "medium");
    for (int i = 0; i < 3; i++) {
        SendMessageW(rumble_levels[i], BM_SETCHECK, level == rumble_level_names[i] || (i == 1 && level != "low" && level != "high"), 0);
        EnableWindow(rumble_levels[i], SendMessageW(rumble, BM_GETCHECK, 0, 0) == BST_CHECKED);
    }
}

// Which game Play starts is the launcher's "dx" and "buster" settings.
int wanted() { return (setting(launcher_prefs, "dx", false) ? DX : 0) | (setting(launcher_prefs, "buster", false) ? BUSTER : 0); }

void choose(int game) {
    store_setting(launcher_prefs, "dx", (game & DX) != 0);
    store_setting(launcher_prefs, "buster", (game & BUSTER) != 0);
}

// What Play starts now: the chosen game once it is built, Mega Man V until then.
int playing() {
    const int game = wanted();
    return ready(game) ? game : BASE;
}

// A hack is chosen but nothing is left to build it from: back to the nearest game there is.
void settle_choice() {
    auto available = [](int game) { return game == BASE || ready(game) || !remembered(game).empty(); };
    const int game = wanted();
    if (available(game)) return;
    choose(game == DXBUSTER && available(DX) ? DX : game == DXBUSTER && available(BUSTER) ? BUSTER : BASE);
}

HANDLE start_game(const std::wstring& extra, bool tied, int game) {
    // An explicit MMV_AUTOSAVE from the caller wins over the launcher's setting.
    if (!GetEnvironmentVariableW(L"MMV_AUTOSAVE", nullptr, 0))
        SetEnvironmentVariableW(L"MMV_AUTOSAVE", setting(launcher_prefs, "autosave", true) ? L"1" : L"0");
    // RecompLauncher's Big Picture mode is for a controller and a TV: open in full screen.
    if (!GetEnvironmentVariableW(L"MMV_FULLSCREEN", nullptr, 0) && env(L"RECOMPLAUNCHER_MODE") == L"bigpicture")
        SetEnvironmentVariableW(L"MMV_FULLSCREEN", L"1");
    return play(extra, tied, game);
}

DWORD wait_for(HANDLE process) {
    WaitForSingleObject(process, INFINITE);
    DWORD code = EXIT_FAILED;
    GetExitCodeProcess(process, &code);
    CloseHandle(process);
    return code;
}

// RecompLauncher follows the program it started, so the window stays, hidden, until the game ends.
DWORD WINAPI game_thread(void* process) {
    PostMessageW(window, WM_GAME_DONE, (WPARAM)wait_for(static_cast<HANDLE>(process)), 0);
    return 0;
}

void set_text(HWND control, const std::wstring& text) { SetWindowTextW(control, text.c_str()); }

void show_stage(Stage next, const std::wstring& message = L"") {
    stage = next;
    const bool busy = stage == Stage::Building, base_built = built(BASE), known_rom = !remembered(BASE).empty();
    const int game = playing();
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
        status_text = std::wstring(game == BASE ? L"Your game" : games[game].title) + L" is built and ready on this PC.";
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
    EnableWindow(rebuild_button, !busy && (base_built || known_rom));
    EnableWindow(log_button, fs::is_regular_file(log_file, error));
    EnableWindow(saves_button, base_built);
    EnableWindow(dx_box, !busy);
    EnableWindow(buster_box, !busy);
    SendMessageW(dx_box, BM_SETCHECK, (game & DX) ? BST_CHECKED : BST_UNCHECKED, 0);
    SendMessageW(buster_box, BM_SETCHECK, (game & BUSTER) ? BST_CHECKED : BST_UNCHECKED, 0);
    std::wstring info = L"NOT BUILT YET";
    if (base_built) {
        const std::string stamp = read_text(games[BASE].stamp);
        std::wstring framework = widen(json_string(stamp, "framework")).substr(0, 7);
        for (auto& letter : framework) letter = towupper(letter);
        info = L"BUILT WITH v" + widen(json_string(stamp, "version")) + L"   /   GB RECOMPILED " + framework;
        const bool dx = ready(DX) || ready(DXBUSTER), buster = ready(BUSTER) || ready(DXBUSTER);
        if (dx || buster) info += std::wstring(L"\nHACKS   /   ") + (dx ? L"DX 1.6.2" : L"") + (dx && buster ? L"   /   " : L"") + (buster ? L"MEGA BUSTER 2.0.1" : L"");
    }
    view::set_build_info(info);
    view::set_edition(std::wstring((game & DX) ? L"MEGA MAN V DX   /   GAME BOY COLOR" : L"MEGA MAN V (USA)   /   GAME BOY") +
                      ((game & BUSTER) ? L"   /   MEGA BUSTER" : L""));
    view::set_detail(detail_text);
    view::set_stage(stage, !busy && known_rom && (stage == Stage::Outdated || stage == Stage::Failed));
    if (GetFocus() == nullptr || !IsWindowEnabled(GetFocus()) || !IsWindowVisible(GetFocus())) SetFocus(primary);
}

// Where the window rests when nothing is being built.
Stage resting_stage() {
    if (!built(BASE)) return Stage::NeedRom;
    if (!current(games[BASE].stamp)) return Stage::Outdated;
    // A hack is chosen but its build is from an older version: Rebuild makes it again from the ROM it kept.
    if (!ready(wanted())) return Stage::Outdated;
    return Stage::Ready;
}

DWORD WINAPI build_thread(void* parameter) {
    BuildRequest* request = static_cast<BuildRequest*>(parameter);
    std::wstring last;
    DWORD code = run_build(*request, last, [](int permille, const std::wstring& text) {
        PostMessageW(window, WM_BUILD_PROGRESS, (WPARAM)permille, (LPARAM) new std::wstring(text));
    }, [](const std::wstring&) {});
    delete request;
    PostMessageW(window, WM_BUILD_DONE, (WPARAM)code, (LPARAM) new std::wstring(last));
    return 0;
}

// Checks the files and starts the build. add: the game the player asked to add, or -1.
void begin_build(const BuildRequest& request, int add = -1) {
    std::wstring problem = rom_problem(request.rom);
    if (problem.empty() && !request.patch.empty()) problem = patch_problem(request.patch);
    if (problem.empty() && !request.buster.empty()) problem = buster_problem(request.buster, BUSTER);
    if (problem.empty() && !request.buster_dx.empty()) problem = buster_problem(request.buster_dx, DXBUSTER);
    if (!problem.empty()) {
        MessageBoxW(window, problem.c_str(), L"Mega Man V Recomp", MB_OK | MB_ICONWARNING);
        return;
    }
    adding = add;
    view::set_progress(0, L"Starting\x2026");
    show_stage(Stage::Building);
    view::change_page(Page::Home);
    HANDLE thread = CreateThread(nullptr, 0, build_thread, new BuildRequest(request), 0, nullptr);
    if (thread) CloseHandle(thread);
}

// Asks the player for a patch file. Empty when they cancel.
fs::path choose_patch(const wchar_t* title, const wchar_t* filter) {
    wchar_t file[1024] = L"";
    OPENFILENAMEW dialog{sizeof dialog};
    dialog.hwndOwner = window;
    dialog.lpstrFilter = filter;
    dialog.lpstrFile = file;
    dialog.nMaxFile = 1024;
    dialog.lpstrTitle = title;
    dialog.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_HIDEREADONLY | OFN_NOCHANGEDIR;
    return GetOpenFileNameW(&dialog) ? fs::path(file) : fs::path();
}

// Ticking a hack that is not built yet: ask for its patch and build it from the kept ROM.
// A game an earlier version built kept its patched ROM, so its patch is not asked for again.
void add_game(int game) {
    BuildRequest request;
    request.rom = remembered(BASE);
    if (!ready(BASE) || request.rom.empty()) {
        MessageBoxW(window, L"Build the game from your ROM first. Then tick this again.", L"Mega Man V Recomp", MB_OK | MB_ICONINFORMATION);
        return;
    }
    // Mega Man V DX: the game itself, and what its Mega Buster patch is applied to.
    if (game == DX || (game == DXBUSTER && !ready(DX))) {
        request.only = games[DX].key;
        if (remembered(DX).empty()) {
            request.patch = choose_patch(L"Choose the Mega Man World 5 DX patch (mmw5dx_v1_6_2.bps)",
                                         L"Mega Man World 5 DX patch (*.bps;*.zip)\0*.bps;*.zip\0All files (*.*)\0*.*\0");
            if (request.patch.empty()) return;
        }
    }
    if (game & BUSTER) {
        request.only += (request.only.empty() ? L"" : L",") + std::wstring(games[game].key);
        if (remembered(game).empty()) {
            fs::path& patch = game == DXBUSTER ? request.buster_dx : request.buster;
            const std::wstring title = L"Choose the Mega Buster Restoration patch for " + std::wstring(games[game & DX].title) + L" (" +
                                       (game == DXBUSTER ? buster_dx_patch : buster_patch).name + L")";
            patch = choose_patch(title.c_str(), L"Mega Buster Restoration patch (*.ips)\0*.ips\0All files (*.*)\0*.*\0");
            if (patch.empty()) return;
        }
    }
    begin_build(request, game);
}

void choose_rom() {
    wchar_t file[1024] = L"";
    OPENFILENAMEW dialog{sizeof dialog};
    dialog.hwndOwner = window;
    dialog.lpstrFilter = L"Game Boy ROM (*.gb;*.sgb;*.zip)\0*.gb;*.sgb;*.zip\0All files (*.*)\0*.*\0";
    dialog.lpstrFile = file;
    dialog.nMaxFile = 1024;
    dialog.lpstrTitle = L"Choose your Mega Man V (USA) ROM";
    dialog.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_HIDEREADONLY | OFN_NOCHANGEDIR;
    if (GetOpenFileNameW(&dialog)) begin_build({file});
}

void rebuild() {
    fs::path rom = remembered(BASE);
    if (rom.empty()) choose_rom(); else begin_build({rom});
}

void open_path(const fs::path& path) { ShellExecuteW(window, L"open", path.c_str(), nullptr, nullptr, SW_SHOWNORMAL); }

void create_controls() {
    primary = view::button(Page::All, L"Play", view::Primary, 28, 204, 265, 49);
    secondary = view::button(Page::All, L"Choose a different ROM\x2026", view::Secondary, 28, 261, 265, 29);
    view::button(Page::All, L"Home", view::Home, 28, 306, 265, 34);
    view::button(Page::All, L"Enhancements", view::Enhancements, 28, 343, 265, 34);
    view::button(Page::All, L"Hacks", view::Hacks, 28, 380, 265, 34);
    view::button(Page::All, L"Controls", view::Controls, 28, 417, 265, 34);
    view::button(Page::All, L"Build & saves", view::Build, 28, 454, 265, 34);
    status = view::label(Page::All, L"", view::Status, 48, 520, 922, 43);

    flicker = view::checkbox(Page::Enhancements, L"No sprite flicker", ID_FLICKER, 376, 112, 560);
    slowdown = view::checkbox(Page::Enhancements, L"No slowdown", ID_SLOWDOWN, 376, 184, 560);
    autosave = view::checkbox(Page::Enhancements, L"Automatic save", ID_AUTOSAVE, 376, 256, 560);
    rumble = view::checkbox(Page::Enhancements, L"Rumble", ID_RUMBLE, 376, 328, 150);
    rumble_levels[0] = view::radio(Page::Enhancements, L"Low", ID_RUMBLE_LOW, 560, 328, 80);
    rumble_levels[1] = view::radio(Page::Enhancements, L"Medium", ID_RUMBLE_MEDIUM, 650, 328, 110);
    rumble_levels[2] = view::radio(Page::Enhancements, L"High", ID_RUMBLE_HIGH, 770, 328, 90);
    dx_box = view::checkbox(Page::Hacks, L"Mega Man V DX (color)", ID_DX, 376, 108, 560);
    buster_box = view::checkbox(Page::Hacks, L"Mega Buster Restoration", ID_BUSTER, 376, 188, 560);
    view::button(Page::Hacks, L"Where to get the patches", ID_PATCHES, 375, 412, 270, 38);
    SendMessageW(flicker, BM_SETCHECK, setting(game_prefs, "enhance.no_sprite_flicker", true), 0);
    SendMessageW(slowdown, BM_SETCHECK, setting(game_prefs, "enhance.no_slowdown", true), 0);
    SendMessageW(autosave, BM_SETCHECK, setting(launcher_prefs, "autosave", true), 0);
    SendMessageW(rumble, BM_SETCHECK, setting(game_prefs, "enhance.rumble", true), 0);
    show_rumble_level();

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
        settle_choice();
        show_stage(resting_stage());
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
        case view::Hacks: view::change_page(Page::Hacks); return 0;
        case view::Controls: view::change_page(Page::Controls); return 0;
        case view::Build: view::change_page(Page::Build); return 0;
        case view::Primary:
            if (stage == Stage::Ready) {
                HANDLE game = passable(saves_dir) ? start_game(L"", under_recomplauncher, playing()) : nullptr;
                if (!game) {
                    MessageBoxW(hwnd, passable(saves_dir) ? L"The game could not be started. Rebuild it and try again."
                                                          : L"The game cannot be started from this folder: its name has letters this PC "
                                                            L"cannot pass on to the game. Move the game to a folder with a plain name.",
                                L"Mega Man V Recomp", MB_OK | MB_ICONERROR);
                } else if (under_recomplauncher) {
                    ShowWindow(hwnd, SW_HIDE);
                    HANDLE thread = CreateThread(nullptr, 0, game_thread, game, 0, nullptr);
                    if (thread) CloseHandle(thread);
                } else {
                    CloseHandle(game);
                    DestroyWindow(hwnd);
                }
            } else if (stage == Stage::NeedRom) choose_rom();
            else if (stage != Stage::Building) rebuild();
            return 0;
        case view::Secondary:
        case ID_ROM: choose_rom(); return 0;
        case ID_REBUILD: rebuild(); return 0;
        case ID_LOG: open_path(log_file); return 0;
        case ID_SAVES: {
            std::error_code error;
            fs::create_directories(saves_dir, error);
            open_path(saves_dir);
            return 0;
        }
        case ID_GUIDE: ShellExecuteW(hwnd, L"open", guide_url, nullptr, nullptr, SW_SHOWNORMAL); return 0;
        case ID_PATCHES: ShellExecuteW(hwnd, L"open", hacks_url, nullptr, nullptr, SW_SHOWNORMAL); return 0;
        case ID_FLICKER: store_setting(game_prefs, "enhance.no_sprite_flicker", checked(flicker)); return 0;
        case ID_SLOWDOWN: store_setting(game_prefs, "enhance.no_slowdown", checked(slowdown)); return 0;
        case ID_AUTOSAVE: store_setting(launcher_prefs, "autosave", checked(autosave)); return 0;
        case ID_RUMBLE: store_setting(game_prefs, "enhance.rumble", checked(rumble)); show_rumble_level(); return 0;
        case ID_RUMBLE_LOW:
        case ID_RUMBLE_MEDIUM:
        case ID_RUMBLE_HIGH:
            store_value(game_prefs, "enhance.rumble_strength", rumble_level_names[LOWORD(wparam) - ID_RUMBLE_LOW]);
            show_rumble_level();
            return 0;
        case ID_DX:
        case ID_BUSTER: {
            if (stage == Stage::Building) return 0;
            // The two boxes together name the game to play.
            const int game = (checked(dx_box) ? DX : 0) | (checked(buster_box) ? BUSTER : 0);
            if (game == BASE || ready(game)) choose(game);
            show_stage(resting_stage());  // puts the boxes back to what Play starts
            if (game != BASE && !ready(game)) add_game(game);
            return 0;
        }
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
        // A game the player asked to add: Play starts it from now on.
        if (wparam == 0 && adding >= 0 && ready(adding)) choose(adding);
        // Adding it failed but the game itself is untouched: say why and stay ready to play.
        const int added = adding;
        const bool only_add_failed = wparam != 0 && adding >= 0 && ready(BASE);
        adding = -1;
        if ((wparam == 0 && built(BASE)) || only_add_failed) show_stage(resting_stage());
        else show_stage(Stage::Failed, *text);
        if (only_add_failed) {
            const std::wstring why = std::wstring(games[added].title) + L" could not be added.\n\n" +
                                     (text->empty() ? L"Build & saves \x2192 Open build log shows the details." : *text);
            MessageBoxW(hwnd, why.c_str(), L"Mega Man V Recomp", MB_OK | MB_ICONWARNING);
        }
        delete text;
        FLASHWINFO flash{sizeof flash, hwnd, FLASHW_TRAY | FLASHW_TIMERNOFG, 3, 0};
        FlashWindowEx(&flash);
        return 0;
    }
    case WM_GAME_DONE:
        window_exit_code = (int)wparam;
        DestroyWindow(hwnd);
        return 0;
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
    if (GetEnvironmentVariableW(L"MMV_LAUNCHER_AUTO_ROM", auto_rom, 1024)) begin_build({auto_rom});
    // And another: add Mega Man V DX at once from the patch named here.
    else if (GetEnvironmentVariableW(L"MMV_LAUNCHER_AUTO_DX", auto_rom, 1024) && !remembered(BASE).empty())
        begin_build({remembered(BASE), auto_rom, {}, {}, games[DX].key}, DX);
    // And a third: add Mega Buster Restoration to the game being played, from the patch named here.
    else if (GetEnvironmentVariableW(L"MMV_LAUNCHER_AUTO_BUSTER", auto_rom, 1024) && !remembered(BASE).empty()) {
        const int game = playing() | BUSTER;
        BuildRequest request{remembered(BASE)};
        (game == DXBUSTER ? request.buster_dx : request.buster) = auto_rom;
        request.only = games[game].key;
        begin_build(request, game);
    }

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
    return window_exit_code;
}

void print_line(const std::wstring& text) {
    HANDLE out = GetStdHandle(STD_OUTPUT_HANDLE);
    if (!out || out == INVALID_HANDLE_VALUE) return;
    std::string bytes = narrow(text) + "\r\n";
    DWORD written;
    WriteFile(out, bytes.data(), (DWORD)bytes.size(), &written, nullptr);
}

// Wine and Proton have no Windows PowerShell, which the build is written in.
bool under_wine() { return GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "wine_get_version") != nullptr; }

// The setup step: RecompLauncher runs it after every new version, with the ROM
// the player picked or, once the game has been built, with none.
int prepare(const std::vector<std::wstring>& options) {
    BuildRequest request;
    request.fetch = false;
    bool rebuild = false;
    for (const std::wstring& option : options) {
        if (option.rfind(L"--game=", 0) == 0) request.rom = option.substr(7);
        else if (option.rfind(L"--dx=", 0) == 0) request.patch = option.substr(5);
        else if (option.rfind(L"--buster=", 0) == 0) request.buster = option.substr(9);
        else if (option.rfind(L"--buster-dx=", 0) == 0) request.buster_dx = option.substr(12);
        else if (option == L"--fetch-tools") request.fetch = true;
        else if (option == L"--rebuild") rebuild = true;
        else if (option.rfind(L"--", 0) != 0 && request.rom.empty()) { request.rom = option; request.fetch = true; }  // 0.2.0: --prepare <rom>
        else {
            print_line(L"Usage: MegaManVRecomp.exe --prepare [--game=<path to ROM>] [--dx=<path to DX patch>] "
                       L"[--buster=<path to Mega Buster patch>] [--buster-dx=<path to Mega Buster patch for DX>] [--fetch-tools] [--rebuild]");
            return EXIT_USAGE;
        }
    }
    if (!request.rom.empty()) {
        std::wstring problem = rom_problem(request.rom);
        if (!problem.empty()) { print_line(L"wrong-input game " + problem); return EXIT_WRONG_ROM; }
    }
    if (!request.patch.empty()) {
        std::wstring problem = patch_problem(request.patch);
        if (!problem.empty()) { print_line(L"wrong-input dx " + problem); return EXIT_WRONG_ROM; }
    }
    // Either Mega Buster patch is taken with either option: the build tells them apart.
    bool given[GAMES] = {false, !request.patch.empty(), false, false};
    for (const auto& [file, name] : {std::pair{request.buster, L"buster"}, std::pair{request.buster_dx, L"busterdx"}}) {
        if (file.empty()) continue;
        std::wstring problem = buster_problem(file, BASE);
        if (!problem.empty()) { print_line(L"wrong-input " + std::wstring(name) + L" " + problem); return EXIT_WRONG_ROM; }
        const int game = matches(file, buster_patch) ? BUSTER : DXBUSTER;
        // The patch for Mega Man V DX is applied to the DX ROM, so that has to be there or on its way.
        if (game == DXBUSTER && !given[DX] && remembered(DX).empty()) {
            print_line(L"wrong-input " + std::wstring(name) + L" " + buster_dx_patch.name +
                       L" is for Mega Man V DX. Add the Mega Man World 5 DX patch as well.");
            return EXIT_WRONG_ROM;
        }
        given[game] = true;
    }
    // A hack is built when its patch is given, and again after an update from the ROM it kept.
    bool need[GAMES], first[GAMES], any = false;
    for (int game = 0; game < GAMES; ++game) {
        first[game] = !built(game);
        need[game] = (game == BASE || given[game] || !remembered(game).empty()) && (rebuild || !ready(game));
        if (need[game]) request.only += (any ? L"," : L"") + std::wstring(games[game].key);
        any = any || need[game];
    }
    if (!any) { print_line(L"progress 1 Already built"); return 0; }
    if (request.rom.empty() && remembered(BASE).empty()) {
        print_line(L"Choose your Mega Man V (USA) ROM to build the game.");
        return EXIT_FAILED;
    }
    std::wstring last;
    DWORD code = run_build(request, last, [](int permille, const std::wstring& text) {
        wchar_t line[64];
        swprintf(line, 64, L"progress %.3f ", permille / 1000.0);
        print_line(line + text);
    }, print_line);
    for (int game = 0; game < GAMES; ++game)
        if (code == 0 && (!built(BASE) || (need[game] && !ready(game)))) code = EXIT_FAILED;
    if (code != 0 && code != EXIT_WRONG_ROM) {
        if (under_wine()) print_line(L"This recomp is built with Windows PowerShell, which Proton and Wine do not have. On Linux, use the Linux download instead.");
        print_line(last.empty() ? L"The build failed. See " + log_file.wstring() : last);
    }
    // The player has just added a hack: Play starts it from now on. Later rebuilds leave the choice alone.
    for (int game : {DXBUSTER, DX, BUSTER}) {
        if (code != 0 || !(need[game] && first[game] && given[game])) continue;
        choose(game);
        break;
    }
    return (int)code;
}

// Play, for RecompLauncher and scripts: starts the game, waits, and returns its exit code.
int play_and_wait(const std::vector<std::wstring>& options) {
    if (!built(BASE)) { print_line(L"The game has not been built yet."); return EXIT_NOT_BUILT; }
    if (!passable(saves_dir)) { print_line(L"The game's folder has letters this PC cannot pass on to the game."); return EXIT_BAD_FOLDER; }
    std::wstring extra;
    int game = wanted();
    for (const std::wstring& option : options) {
        if (option == L"--dx") game |= DX;
        else if (option == L"--original") game &= ~DX;
        else if (option == L"--buster") game |= BUSTER;
        else if (option == L"--no-buster") game &= ~BUSTER;
        else if (option == L"--fullscreen") SetEnvironmentVariableW(L"MMV_FULLSCREEN", L"1");
        else if (option == L"--windowed") SetEnvironmentVariableW(L"MMV_FULLSCREEN", L"0");
        else extra += L" " + quoted(option);
    }
    if ((game & DX) && !built(DX) && !built(game)) {
        print_line(L"Mega Man V DX has not been built yet. Add the Mega Man World 5 DX patch in setup, or choose Mega Man V.");
        return EXIT_NO_DX;
    }
    if (!built(game)) {
        print_line(L"Mega Buster Restoration has not been built for " + std::wstring(games[game & DX].title) + L" yet. Add its patch, " +
                   (game == DXBUSTER ? buster_dx_patch : buster_patch).name + L", in setup, or turn the Mega Buster off.");
        return EXIT_NO_BUSTER;
    }
    HANDLE process = start_game(extra, true, game);
    if (!process) { print_line(L"The game could not be started."); return EXIT_NO_START; }
    return (int)wait_for(process);
}

}  // namespace

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int show) {
    wchar_t self[MAX_PATH * 4];
    GetModuleFileNameW(nullptr, self, MAX_PATH * 4);
    root = fs::path(self).parent_path();
    version = widen(trim(read_text(root / L"VERSION")));
    build_id = widen(trim(read_text(root / L"BUILD_ID")));
    expected_sha1 = widen(key_value(root / L"rom_identity.txt", "sha1"));
    auto patch = [](const wchar_t* file, const std::string& prefix) {
        const fs::path identity = root / file;
        Patch known;
        known.name = widen(key_value(identity, prefix + "patch_name"));
        known.sha256 = widen(key_value(identity, prefix + "patch_sha256"));
        known.size = strtoull(key_value(identity, prefix + "patch_size").c_str(), nullptr, 10);
        return known;
    };
    dx_patch = patch(L"dx_identity.txt", "");
    buster_patch = patch(L"buster_identity.txt", "");
    buster_dx_patch = patch(L"buster_identity.txt", "dx_");
    under_recomplauncher = env(L"RECOMPLAUNCHER") == L"1";

    int count = 0;
    wchar_t** arguments = CommandLineToArgvW(GetCommandLineW(), &count);
    std::vector<std::wstring> options(arguments + (count > 0 ? 1 : 0), arguments + count);
    for (size_t i = 0; i + 1 < options.size(); ++i) {
        if (options[i] != L"--data") continue;
        data_dir = options[i + 1];
        options.erase(options.begin() + i, options.begin() + i + 2);
        break;
    }
    if (data_dir.empty()) data_dir = env(L"RECOMPLAUNCHER_DATA");
    if (data_dir.empty()) data_dir = env(L"MMV_DATA_DIR");
    std::error_code error;
    if (!data_dir.empty()) {
        // One folder for everything. The game reads the same folder from MMV_DATA_DIR.
        data_dir = fs::absolute(data_dir, error).lexically_normal();
        if (!data_dir.has_filename()) data_dir = data_dir.parent_path();
        SetEnvironmentVariableW(L"MMV_DATA_DIR", data_dir.c_str());
        build_dir = data_dir / L"build";
        saves_dir = data_dir / L"saves";
        log_file = data_dir / L"logs" / L"build.log";
        game_prefs = data_dir / L"settings" / L"runtime_prefs.ini";
        launcher_prefs = data_dir / L"settings" / L"launcher.ini";
    } else {
        build_dir = root / L"build";
        saves_dir = build_dir / L"saves";
        log_file = root / L"work" / L"launcher.log";
        PWSTR roaming = nullptr;
        if (SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr, &roaming) == S_OK) {
            // The game keeps its preferences here (SDL's preference path).
            game_prefs = fs::path(roaming) / L"MegaManVRecomp" / L"runtime" / L"runtime_prefs.ini";
            launcher_prefs = fs::path(roaming) / L"MegaManVRecomp" / L"launcher.ini";
        }
        CoTaskMemFree(roaming);
    }
    for (Game& game : games) {
        game.exe = build_dir / game.exe_name;
        game.stamp = build_dir / game.stamp_name;
        game.kept = build_dir / game.kept_name;
    }

    build_job = CreateJobObjectW(nullptr, nullptr);
    if (build_job) {
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        SetInformationJobObject(build_job, JobObjectExtendedLimitInformation, &limits, sizeof limits);
    }

    std::wstring mode = options.empty() ? L"" : options[0];
    if (!fs::is_regular_file(root / L"scripts" / L"build.ps1", error) || expected_sha1.empty() || build_id.empty() || dx_patch.sha256.empty() ||
        buster_patch.sha256.empty() || buster_dx_patch.sha256.empty()) {
        const wchar_t* text = L"Files are missing beside the launcher. Extract the whole download into one folder and start it from there.";
        if (mode.empty()) MessageBoxW(nullptr, text, L"Mega Man V Recomp", MB_OK | MB_ICONERROR);
        else print_line(text);
        return EXIT_USAGE;
    }
    if (mode == L"--prepare") return prepare({options.begin() + 1, options.end()});
    if (mode == L"--play") return play_and_wait({options.begin() + 1, options.end()});
    return run_window(show);
}
