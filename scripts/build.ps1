# Builds Mega Man V from your own ROM.
#   powershell -ExecutionPolicy Bypass -File scripts\build.ps1 [-Rom <path>] [-Clean]
# Needs git, cmake, ninja and clang (MinGW target) on PATH.
# -Launcher prints `progress <0..1> <text>` lines for RecompLauncher.
param(
    [string]$Rom,
    [switch]$Clean,
    [switch]$Launcher
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

function Step([double]$fraction, [string]$text) {
    if ($Launcher) { Write-Host ('progress {0:0.000} {1}' -f $fraction, $text) } else { Write-Host $text }
}

foreach ($tool in 'git', 'cmake', 'ninja', 'clang') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Build tool not found on PATH: $tool. See 'What you need' in README.md."
    }
}

function Read-KeyValues([string]$path) {
    $map = @{}
    foreach ($line in Get-Content $path) {
        if ($line -match '^\s*([^#=]+?)\s*=\s*(.+?)\s*$') { $map[$Matches[1]] = $Matches[2] }
    }
    return $map
}

function Invoke-Logged([string]$log, [string]$exe, [string[]]$arguments) {
    # Start-Process does the redirection so PowerShell 5.1 does not turn stderr lines into errors.
    $quoted = ($arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
    $p = Start-Process -FilePath $exe -ArgumentList $quoted -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    Get-Content "$log.err" | Add-Content $log
    Remove-Item "$log.err"
    if ($p.ExitCode -ne 0) {
        Get-Content $log -Tail 30
        throw "$exe failed (exit $($p.ExitCode)). Full log: $log"
    }
}

$identity = Read-KeyValues (Join-Path $root 'rom_identity.txt')
$pins = Read-KeyValues (Join-Path $root 'framework_pins.txt')
$work = Join-Path $root 'work'
$gen = Join-Path $work 'gen'
$out = Join-Path $root 'build'
$stamp = Join-Path $out 'launcher-build.json'
if (Test-Path $stamp) { Remove-Item $stamp }
$framework = Join-Path $root 'gb-recompiled'
$deps = Join-Path $root 'deps'
$sdlVersion = $pins['sdl2']
$sdlPrefix = Join-Path $deps "SDL2-$sdlVersion\x86_64-w64-mingw32"

# 1. ROM
if (-not $Rom) {
    $found = Get-ChildItem -Path $root, (Split-Path -Parent $root) -Filter '*.gb' -File | Select-Object -First 1
    if (-not $found) { throw 'No ROM given. Pass -Rom <path to Mega Man V (USA).gb>.' }
    $Rom = $found.FullName
}
$Rom = (Resolve-Path $Rom).Path
$sha1 = (Get-FileHash $Rom -Algorithm SHA1).Hash.ToLower()
if ($sha1 -ne $identity['sha1']) {
    throw "ROM does not match Mega Man V (USA). Expected SHA-1 $($identity['sha1']), got $sha1."
}
Step 0.02 'ROM verified'

New-Item -ItemType Directory -Force $work, $deps | Out-Null

# 2. SDL2 development package
if (-not (Test-Path $sdlPrefix)) {
    Step 0.05 "Downloading SDL2 $sdlVersion"
    $archive = Join-Path $deps 'sdl2.tar.gz'
    $url = "https://github.com/libsdl-org/SDL/releases/download/release-$sdlVersion/SDL2-devel-$sdlVersion-mingw.tar.gz"
    curl.exe -sSfL -o $archive $url
    if ($LASTEXITCODE -ne 0) { throw "SDL2 download failed: $url" }
    # Windows' own tar: a tar from Git or MSYS on PATH misreads drive letters.
    & (Join-Path $env:SystemRoot 'System32\tar.exe') -xzf $archive -C $deps
    if ($LASTEXITCODE -ne 0) { throw 'SDL2 extraction failed.' }
}
$sdlCMake = $sdlPrefix -replace '\\', '/'
$toolArgs = @("-DCMAKE_PREFIX_PATH=$sdlCMake", '-DCMAKE_C_COMPILER=clang', '-DCMAKE_CXX_COMPILER=clang++')

# 3. Recompiler framework at the pinned commit
if (-not (Test-Path (Join-Path $framework '.git'))) {
    Step 0.10 'Fetching gb-recompiled'
    git clone -q https://github.com/arcanite24/gb-recompiled.git $framework
    if ($LASTEXITCODE -ne 0) { throw 'git clone failed.' }
}
$head = (git -C $framework rev-parse HEAD).Trim()
if ($head -ne $pins['gb-recompiled']) {
    git -C $framework fetch -q origin
    git -C $framework checkout -q $pins['gb-recompiled']
    if ($LASTEXITCODE -ne 0) { throw "Could not check out gb-recompiled $($pins['gb-recompiled'])." }
    $Clean = $true
}
# Runtime changes for the enhancements (patches/gb-recompiled-runtime.patch)
function Test-GitApply([string[]]$options) {
    # Exit code only; git's stderr must not reach PowerShell 5.1 as an error.
    $quoted = (@('-C', $framework, 'apply') + $options + @($patch) | ForEach-Object { '"' + $_ + '"' }) -join ' '
    $p = Start-Process -FilePath 'git' -ArgumentList $quoted -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput (Join-Path $work 'git-apply.log') -RedirectStandardError (Join-Path $work 'git-apply.err')
    return $p.ExitCode -eq 0
}
$patch = Join-Path $root 'patches\gb-recompiled-runtime.patch'
if (-not (Test-GitApply @('--reverse', '--check'))) {
    if (-not (Test-GitApply @('--check'))) { throw "Runtime patch does not apply to gb-recompiled $($pins['gb-recompiled']). See work\git-apply.err" }
    if (-not (Test-GitApply @())) { throw 'Applying the runtime patch failed. See work\git-apply.err' }
    Step 0.15 'Applied runtime patch'
}
$fwBuild = Join-Path $framework 'build'
$gbrecomp = Join-Path $fwBuild 'bin\gbrecomp.exe'
if ($Clean -and (Test-Path $fwBuild)) { Remove-Item -Recurse -Force $fwBuild }
if (-not (Test-Path $gbrecomp)) {
    Step 0.20 'Building the recompiler'
    Invoke-Logged (Join-Path $work 'framework-configure.log') 'cmake' (@('-G', 'Ninja', '-S', $framework, '-B', $fwBuild) + $toolArgs)
    Invoke-Logged (Join-Path $work 'framework-build.log') 'ninja' @('-C', $fwBuild)
}

# 4. Generate C from the ROM
Step 0.45 'Recompiling the ROM to C'
if (Test-Path $gen) { Remove-Item -Recurse -Force $gen }
$genArgs = @($Rom, '-o', $gen, '--output-prefix', 'mmv')
foreach ($line in Get-Content (Join-Path $root 'entry_points.txt')) {
    $entry = ($line -replace '#.*$', '').Trim()
    if ($entry) { $genArgs += @('--add-entry-point', $entry) }
}
Invoke-Logged (Join-Path $work 'generate.log') $gbrecomp $genArgs
$enhancements = (Join-Path $root 'src\mmv_enhancements.c') -replace '\\', '/'
Add-Content (Join-Path $gen 'CMakeLists.txt') "`ntarget_sources(mmv PRIVATE `"$enhancements`")`n"

# 5. Compile the game
Step 0.55 'Compiling the game'
$genBuild = Join-Path $gen 'build'
Invoke-Logged (Join-Path $work 'game-configure.log') 'cmake' (@('-G', 'Ninja', '-S', $gen, '-B', $genBuild) + $toolArgs)
Invoke-Logged (Join-Path $work 'game-build.log') 'ninja' @('-C', $genBuild)

# 6. Stage the playable build
New-Item -ItemType Directory -Force $out, (Join-Path $out 'saves') | Out-Null
Copy-Item (Join-Path $genBuild 'mmv.exe') (Join-Path $out 'MegaManV.exe') -Force
Copy-Item (Join-Path $sdlPrefix 'bin\SDL2.dll') $out -Force
foreach ($dll in 'libc++.dll', 'libunwind.dll', 'libwinpthread-1.dll') {
    $src = Join-Path (Split-Path -Parent (Get-Command clang).Source) $dll
    if (Test-Path $src) { Copy-Item $src $out -Force }
}
$version = (Get-Content (Join-Path $root 'VERSION') -Raw).Trim()
@{ version = $version; rom_sha1 = $sha1; framework = $pins['gb-recompiled'] } | ConvertTo-Json | Set-Content $stamp -Encoding ascii
Step 1.0 "Done: $(Join-Path $out 'MegaManV.exe')"
