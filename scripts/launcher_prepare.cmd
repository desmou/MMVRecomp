@echo off
rem RecompLauncher's setup step on Windows: build the game from the player's
rem ROM. Usage: launcher_prepare.cmd <path to ROM>. See recomplauncher.json.
setlocal EnableExtensions
set "ROOT=%~dp0.."
set "PACK=%USERPROFILE%\.local\share\retcomm\toolchains\cmake-clang-v1\latest\env.bat"
where clang >nul 2>&1
if errorlevel 1 if exist "%PACK%" call "%PACK%" >nul 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%\scripts\build.ps1" -Launcher -Rom "%~1"
exit /b %errorlevel%
