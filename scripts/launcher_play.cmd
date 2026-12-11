@echo off
rem Starts a game built by scripts\build.ps1, with its saves in build\saves.
rem For a source checkout; a release download has MegaManVRecomp.exe for this.
rem Options: --dx (plays Mega Man V DX)  --flicker-fix-on|off  --slowdown-fix-on|off  --autosave-on|off
rem Anything else is passed to the game.
setlocal EnableExtensions
set "ROOT=%~dp0.."
set "EXTRA="
set "GAME=MegaManV.exe"
:next
if "%~1"=="" goto run
set "KNOWN="
if /i "%~1"=="--dx" set "GAME=MegaManVDX.exe" & set "KNOWN=1"
if /i "%~1"=="--flicker-fix-on" set "MMV_NO_SPRITE_FLICKER=1" & set "KNOWN=1"
if /i "%~1"=="--flicker-fix-off" set "MMV_NO_SPRITE_FLICKER=0" & set "KNOWN=1"
if /i "%~1"=="--slowdown-fix-on" set "MMV_NO_SLOWDOWN=1" & set "KNOWN=1"
if /i "%~1"=="--slowdown-fix-off" set "MMV_NO_SLOWDOWN=0" & set "KNOWN=1"
if /i "%~1"=="--autosave-on" set "MMV_AUTOSAVE=1" & set "KNOWN=1"
if /i "%~1"=="--autosave-off" set "MMV_AUTOSAVE=0" & set "KNOWN=1"
if not defined KNOWN set EXTRA=%EXTRA% %1
shift
goto next
:run
if not exist "%ROOT%\build\%GAME%" goto missing
if not exist "%ROOT%\build\saves" mkdir "%ROOT%\build\saves"
"%ROOT%\build\%GAME%" --save-dir "%ROOT%\build\saves"%EXTRA%
exit /b %errorlevel%
:missing
if "%GAME%"=="MegaManVDX.exe" goto missing_dx
echo The game has not been built yet. Run scripts\build.ps1 with your ROM first.
exit /b 1
:missing_dx
echo Mega Man V DX has not been built yet. Run scripts\build.ps1 with -Dx and the Mega Man World 5 DX patch first.
exit /b 1
