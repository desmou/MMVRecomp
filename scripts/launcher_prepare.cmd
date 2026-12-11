@echo off
rem RecompLauncher's setup step on Windows: build the game from the player's
rem ROM, fetching build tools if none are installed.
rem Usage: launcher_prepare.cmd <path to ROM>. See recomplauncher.json.
setlocal EnableExtensions
set "ROOT=%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%\scripts\build.ps1" -Launcher -FetchTools -Rom "%~1"
exit /b %errorlevel%
