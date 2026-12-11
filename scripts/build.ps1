# Builds Mega Man V from your own ROM.
#   powershell -ExecutionPolicy Bypass -File scripts\build.ps1 [-Rom <path>] [-Clean]
# Needs cmake, ninja and clang (MinGW target), plus git in a source checkout.
# -FetchTools downloads the pinned build-tool pack into toolchain\ when the
#  tools are not installed. -Launcher prints `progress <0..1> <text>` lines.
param(
    [string]$Rom,
    [switch]$Clean,
    [switch]$Launcher,
    [switch]$FetchTools
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
# For the launcher, report a failure as one unwrapped line.
trap { if ($Launcher) { Write-Host ('error ' + $_.Exception.Message); exit 1 } else { break } }

function Step([double]$fraction, [string]$text) {
    if ($Launcher) { Write-Host ('progress {0:0.000} {1}' -f $fraction, $text) } else { Write-Host $text }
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

# Windows' own tar: a tar from Git or MSYS on PATH misreads drive letters.
$tar = Join-Path $env:SystemRoot 'System32\tar.exe'

# 0. Build tools: on PATH, in a build-tool pack, or downloaded on request
function Test-Tools { -not ('cmake', 'ninja', 'clang' | Where-Object { -not (Get-Command $_ -ErrorAction SilentlyContinue) }) }
function Get-Download([string]$url, [string]$target, [string]$sha256, [double]$from, [double]$to, [string]$label) {
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    $part = "$target.part"
    if (Test-Path $part) { Remove-Item $part }
    $p = Start-Process -FilePath $curl -ArgumentList "-sSfL --retry 3 -o `"$part`" `"$url`"" -NoNewWindow -PassThru `
        -RedirectStandardError (Join-Path $work 'download.err')
    $null = $p.Handle  # PowerShell 5.1 loses the exit code unless the handle is held
    $total = 0
    try { $total = [int64]([Net.WebRequest]::Create($url).GetResponse().ContentLength) } catch { }
    while (-not $p.HasExited) {
        Start-Sleep -Milliseconds 700
        $done = 0
        if (Test-Path $part) { $done = (Get-Item $part).Length }
        if ($total -gt 0) { Step ($from + ($to - $from) * [Math]::Min(1.0, $done / $total)) ("{0}: {1:0} of {2:0} MB" -f $label, ($done / 1MB), ($total / 1MB)) }
        else { Step $from ("{0}: {1:0} MB" -f $label, ($done / 1MB)) }
    }
    $p.WaitForExit()
    if ($p.ExitCode -ne 0) { throw "Download failed: $url. Check your internet connection and try again." }
    $actual = (Get-FileHash $part -Algorithm SHA256).Hash.ToLower()
    if ($actual -ne $sha256) { Remove-Item $part; throw "Download does not match its expected checksum: $url" }
    Move-Item $part $target -Force
}
New-Item -ItemType Directory -Force $work, $deps | Out-Null
if (-not (Test-Tools)) {
    $packs = @((Join-Path $root 'toolchain'), $env:RETCOMM_TOOLCHAIN_DIR,
               (Join-Path $env:USERPROFILE '.local\share\retcomm\toolchains\cmake-clang-v1\latest')) | Where-Object { $_ }
    $pack = $packs | Where-Object { Test-Path (Join-Path $_ 'bin\clang.exe') } | Select-Object -First 1
    if (-not $pack) {
        if (-not $FetchTools) { throw "Build tools not found: cmake, ninja and clang. Install them, or run again with -FetchTools. See 'What you need' in README.md." }
        $pack = Join-Path $root 'toolchain'
        $archive = Join-Path $work 'toolchain.zip'
        Get-Download $pins['toolchain_url'] $archive $pins['toolchain_sha256'] 0.02 0.30 'Downloading build tools'
        Step 0.30 'Unpacking build tools'
        $stage = Join-Path $work 'toolchain-unpack'
        if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
        New-Item -ItemType Directory -Force $stage | Out-Null
        Invoke-Logged (Join-Path $work 'toolchain-unpack.log') $tar @('-xf', $archive, '-C', $stage)
        $inner = Get-ChildItem $stage -Recurse -Filter 'clang.exe' | Where-Object { $_.Directory.Name -eq 'bin' } | Select-Object -First 1
        if (-not $inner) { throw 'The build-tool download has no clang.' }
        if (Test-Path $pack) { Remove-Item -Recurse -Force $pack }
        Move-Item $inner.Directory.Parent.FullName $pack
        if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
        Remove-Item $archive
    }
    $env:PATH = (Join-Path $pack 'bin') + ';' + $env:PATH
    if (-not (Test-Tools)) { throw "The build tools in $pack are incomplete." }
}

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
Step 0.32 'ROM verified'

# 2. SDL2 development package
if (-not (Test-Path $sdlPrefix)) {
    $archive = Join-Path $deps 'sdl2.tar.gz'
    $url = "https://github.com/libsdl-org/SDL/releases/download/release-$sdlVersion/SDL2-devel-$sdlVersion-mingw.tar.gz"
    Get-Download $url $archive $pins['sdl2_sha256'] 0.33 0.36 "Downloading SDL2 $sdlVersion"
    Invoke-Logged (Join-Path $work 'sdl2-unpack.log') $tar @('-xzf', $archive, '-C', $deps)
}
$sdlCMake = $sdlPrefix -replace '\\', '/'
$toolArgs = @("-DCMAKE_PREFIX_PATH=$sdlCMake", '-DCMAKE_C_COMPILER=clang', '-DCMAKE_CXX_COMPILER=clang++')

# 3. Recompiler framework at the pinned commit, with this project's runtime patch.
#    A release download carries it already patched, marked by .mmv-prepared.
$patch = Join-Path $root 'patches\gb-recompiled-runtime.patch'
$wanted = $pins['gb-recompiled'] + ' ' + (Get-FileHash $patch -Algorithm SHA256).Hash.ToLower()
$marker = Join-Path $framework '.mmv-prepared'
if (Test-Path $marker) {
    if ((Get-Content $marker -Raw).Trim() -ne $wanted) { throw 'The bundled gb-recompiled does not match this version. Extract the download again.' }
} else {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw 'git not found on PATH. A source checkout needs it to fetch gb-recompiled.' }
    if (-not (Test-Path (Join-Path $framework '.git'))) {
        Step 0.37 'Fetching gb-recompiled'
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
    function Test-GitApply([string[]]$options) {
        # Exit code only; git's stderr must not reach PowerShell 5.1 as an error.
        $quoted = (@('-C', $framework, 'apply') + $options + @($patch) | ForEach-Object { '"' + $_ + '"' }) -join ' '
        $p = Start-Process -FilePath 'git' -ArgumentList $quoted -NoNewWindow -Wait -PassThru `
            -RedirectStandardOutput (Join-Path $work 'git-apply.log') -RedirectStandardError (Join-Path $work 'git-apply.err')
        return $p.ExitCode -eq 0
    }
    if (-not (Test-GitApply @('--reverse', '--check'))) {
        if (-not (Test-GitApply @('--check'))) { throw "Runtime patch does not apply to gb-recompiled $($pins['gb-recompiled']). See work\git-apply.err" }
        if (-not (Test-GitApply @())) { throw 'Applying the runtime patch failed. See work\git-apply.err' }
        Step 0.39 'Applied runtime patch'
    }
}
$fwBuild = Join-Path $framework 'build'
$gbrecomp = Join-Path $fwBuild 'bin\gbrecomp.exe'
if ($Clean -and (Test-Path $fwBuild)) { Remove-Item -Recurse -Force $fwBuild }
if (-not (Test-Path $gbrecomp)) {
    Step 0.40 'Building the recompiler'
    Invoke-Logged (Join-Path $work 'framework-configure.log') 'cmake' (@('-G', 'Ninja', '-S', $framework, '-B', $fwBuild) + $toolArgs)
    Invoke-Logged (Join-Path $work 'framework-build.log') 'ninja' @('-C', $fwBuild)
}

# 4. Generate C from the ROM
Step 0.60 'Recompiling the ROM to C'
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
Step 0.65 'Compiling the game'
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
