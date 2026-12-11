# Builds Mega Man V from your own ROM.
#   powershell -ExecutionPolicy Bypass -File scripts\build.ps1 [-Rom <path>] [-Clean]
# Needs cmake, ninja and clang (MinGW target), plus git in a source checkout.
# -Rom takes the .gb file, or a .zip that holds it. Without it, the copy kept
#  from the last build is used.
# -FetchTools downloads the pinned build-tool pack when the tools are not
#  installed. -Offline downloads nothing and says what is missing instead.
# -Data <folder> keeps everything the build writes in that one folder, not
#  beside this project. -Launcher prints `progress <0..1> <text>` lines.
# -PrintBuildId prints the id of what this version builds, and stops.
param(
    [string]$Rom,
    [string]$Data,
    [switch]$Clean,
    [switch]$Launcher,
    [switch]$FetchTools,
    [switch]$Offline,
    [switch]$PrintBuildId
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
# For the launcher: UTF-8 output, and a failure reported as one unwrapped line.
if ($Launcher) { try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { } }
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
$framework = Join-Path $root 'gb-recompiled'
$patch = Join-Path $root 'patches\gb-recompiled-runtime.patch'

# What a build is made from, apart from the ROM. The launcher compares it with
# the id in the build's stamp to tell whether a new version needs a rebuild.
# Bump "format" when this script changes what a build produces.
$parts = @('format=1', "framework=$($pins['gb-recompiled'])", "sdl2=$($pins['sdl2'])")
foreach ($file in $patch, (Join-Path $root 'src\mmv_enhancements.c'), (Join-Path $root 'entry_points.txt')) {
    $parts += (Get-FileHash $file -Algorithm SHA256).Hash.ToLower()
}
$digest = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::ASCII.GetBytes($parts -join ' '))
$id = (-join ($digest | ForEach-Object { $_.ToString('x2') })).Substring(0, 16)
if ($PrintBuildId) { Write-Output $id; exit 0 }

if ($Data) {
    # One folder for everything the build writes: RecompLauncher's {data}.
    $Data = [IO.Path]::GetFullPath($Data)
    $out = Join-Path $Data 'build'
    $work = Join-Path $Data 'cache\work'
    $deps = Join-Path $Data 'cache\deps'
    $toolchain = Join-Path $Data 'cache\toolchain'
    $fwBuild = Join-Path $Data 'cache\gb-recompiled-build'
} else {
    $out = Join-Path $root 'build'
    $work = Join-Path $root 'work'
    $deps = Join-Path $root 'deps'
    $toolchain = Join-Path $root 'toolchain'
    $fwBuild = Join-Path $framework 'build'
}
$gen = Join-Path $work 'gen'
$stamp = Join-Path $out 'launcher-build.json'
$keptRom = Join-Path $out 'MegaManV.gb'
$sdlVersion = $pins['sdl2']
$sdlPrefix = Join-Path $deps "SDL2-$sdlVersion\x86_64-w64-mingw32"
New-Item -ItemType Directory -Force $work, $deps | Out-Null

# Windows' own tar: a tar from Git or MSYS on PATH misreads drive letters.
$tar = Join-Path $env:SystemRoot 'System32\tar.exe'

# 1. ROM: the file given or the one inside a .zip, else the copy the last build kept
function Stop-WrongRom([string]$reason) {
    # RecompLauncher marks the player's file as wrong and shows the reason.
    if ($Launcher) { Write-Host "wrong-input game $reason"; exit 3 }
    throw $reason
}
function Test-RomFile([string]$path) {
    return (Get-Item -LiteralPath $path).Length -eq [int64]$identity['size'] -and
        (Get-FileHash -LiteralPath $path -Algorithm SHA1).Hash.ToLower() -eq $identity['sha1']
}
if (-not $Rom) {
    if (Test-Path -LiteralPath $keptRom) { $Rom = $keptRom }
    elseif ($Launcher) { throw 'Choose your Mega Man V (USA) ROM to build the game.' }
    else {
        $found = Get-ChildItem -Path $root, (Split-Path -Parent $root) -Filter '*.gb' -File | Select-Object -First 1
        if (-not $found) { throw 'No ROM given. Pass -Rom <path to Mega Man V (USA).gb>.' }
        $Rom = $found.FullName
    }
}
if (-not (Test-Path -LiteralPath $Rom -PathType Leaf)) { Stop-WrongRom 'That file could not be opened.' }
$Rom = (Resolve-Path -LiteralPath $Rom).ProviderPath
$romCopy = Join-Path $work 'rom.gb'
if ([IO.Path]::GetExtension($Rom) -ieq '.zip') {
    # Take out the files of the ROM's size and keep the one that matches.
    $unpack = Join-Path $work 'rom-unpack'
    if (Test-Path $unpack) { Remove-Item -Recurse -Force $unpack }
    New-Item -ItemType Directory -Force $unpack | Out-Null
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    try { $zip = [IO.Compression.ZipFile]::OpenRead($Rom) } catch { Stop-WrongRom 'That .zip could not be read.' }
    try {
        $number = 0
        foreach ($entry in $zip.Entries) {
            if ($entry.Length -ne [int64]$identity['size']) { continue }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $unpack "$number.gb"))
            $number++
        }
    } finally { $zip.Dispose() }
    $inside = Get-ChildItem $unpack -File | Where-Object { Test-RomFile $_.FullName } | Select-Object -First 1
    if (-not $inside) { Stop-WrongRom 'That .zip does not hold Mega Man V (USA) (SGB Enhanced), CRC32 72e6d21d.' }
    Copy-Item -LiteralPath $inside.FullName $romCopy -Force
    Remove-Item -Recurse -Force $unpack
} else {
    if (-not (Test-RomFile $Rom)) {
        Stop-WrongRom "That file is not Mega Man V (USA) (SGB Enhanced): 524,288 bytes, CRC32 72e6d21d, SHA-1 $($identity['sha1'])."
    }
    Copy-Item -LiteralPath $Rom $romCopy -Force
}
# From here the build is unfinished until the stamp is written again.
if (Test-Path $stamp) { Remove-Item $stamp }
Step 0.02 'ROM verified'

# 2. Build tools: on PATH, in a build-tool pack, or downloaded on request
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
# An unpack that was cut short must not pass for a finished one: unpack beside, then move.
function Expand-Download([string]$archive, [string]$log, [string[]]$tarOptions) {
    $stage = Join-Path $work 'unpack'
    if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
    New-Item -ItemType Directory -Force $stage | Out-Null
    Invoke-Logged $log $tar ($tarOptions + @($archive, '-C', $stage))
    return $stage
}
if (-not (Test-Tools)) {
    $packs = @($toolchain, $env:RETCOMM_TOOLCHAIN_DIR,
               (Join-Path $env:USERPROFILE '.local\share\retcomm\toolchains\cmake-clang-v1\latest')) | Where-Object { $_ }
    $pack = $packs | Where-Object { Test-Path (Join-Path $_ 'bin\clang.exe') } | Select-Object -First 1
    if (-not $pack) {
        if ($Offline) { throw 'The build tools (cmake, ninja and clang) are not on this PC. Turn on "Download the build tools" and set the game up again.' }
        if (-not $FetchTools) { throw "Build tools not found: cmake, ninja and clang. Install them, or run again with -FetchTools. See 'What you need' in README.md." }
        $pack = $toolchain
        $archive = Join-Path $work 'toolchain.zip'
        Get-Download $pins['toolchain_url'] $archive $pins['toolchain_sha256'] 0.03 0.30 'Downloading build tools'
        Step 0.30 'Unpacking build tools'
        $stage = Expand-Download $archive (Join-Path $work 'toolchain-unpack.log') @('-xf')
        $inner = Get-ChildItem $stage -Recurse -Filter 'clang.exe' | Where-Object { $_.Directory.Name -eq 'bin' } | Select-Object -First 1
        if (-not $inner) { throw 'The build-tool download has no clang.' }
        if (Test-Path $pack) { Remove-Item -Recurse -Force $pack }
        New-Item -ItemType Directory -Force (Split-Path -Parent $pack) | Out-Null
        Move-Item $inner.Directory.Parent.FullName $pack
        if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
        Remove-Item $archive
    }
    $env:PATH = (Join-Path $pack 'bin') + ';' + $env:PATH
    if (-not (Test-Tools)) { throw "The build tools in $pack are incomplete." }
}

# 3. SDL2 development package
if (-not (Test-Path $sdlPrefix)) {
    if ($Offline) { throw "SDL2 $sdlVersion is not on this PC. Turn on `"Download the build tools`" and set the game up again." }
    $archive = Join-Path $deps 'sdl2.tar.gz'
    $url = "https://github.com/libsdl-org/SDL/releases/download/release-$sdlVersion/SDL2-devel-$sdlVersion-mingw.tar.gz"
    Get-Download $url $archive $pins['sdl2_sha256'] 0.33 0.36 "Downloading SDL2 $sdlVersion"
    $stage = Expand-Download $archive (Join-Path $work 'sdl2-unpack.log') @('-xzf')
    $unpacked = Join-Path $deps "SDL2-$sdlVersion"
    if (Test-Path $unpacked) { Remove-Item -Recurse -Force $unpacked }
    Move-Item (Join-Path $stage "SDL2-$sdlVersion") $unpacked
    Remove-Item -Recurse -Force $stage
    Remove-Item $archive
}
$sdlCMake = $sdlPrefix -replace '\\', '/'
$toolArgs = @("-DCMAKE_PREFIX_PATH=$sdlCMake", '-DCMAKE_C_COMPILER=clang', '-DCMAKE_CXX_COMPILER=clang++')

# 4. Recompiler framework at the pinned commit, with this project's runtime patch.
#    A release download carries it already patched, marked by .mmv-prepared.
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
        if (-not (Test-GitApply @('--check'))) { throw "Runtime patch does not apply to gb-recompiled $($pins['gb-recompiled']). See $(Join-Path $work 'git-apply.err')" }
        if (-not (Test-GitApply @())) { throw "Applying the runtime patch failed. See $(Join-Path $work 'git-apply.err')" }
        Step 0.39 'Applied runtime patch'
    }
}
# Ninja runs every time: it does nothing when the recompiler is up to date, and
# finishes a build that was cut short.
$gbrecomp = Join-Path $fwBuild 'bin\gbrecomp.exe'
if ($Clean -and (Test-Path $fwBuild)) { Remove-Item -Recurse -Force $fwBuild }
Step 0.40 'Building the recompiler'
if (-not (Test-Path (Join-Path $fwBuild 'build.ninja'))) {
    Invoke-Logged (Join-Path $work 'framework-configure.log') 'cmake' (@('-G', 'Ninja', '-S', $framework, '-B', $fwBuild) + $toolArgs)
}
Invoke-Logged (Join-Path $work 'framework-build.log') 'ninja' @('-C', $fwBuild)

# 5. Generate C from the ROM
Step 0.60 'Recompiling the ROM to C'
if (Test-Path $gen) { Remove-Item -Recurse -Force $gen }
$genArgs = @($romCopy, '-o', $gen, '--output-prefix', 'mmv')
foreach ($line in Get-Content (Join-Path $root 'entry_points.txt')) {
    $entry = ($line -replace '#.*$', '').Trim()
    if ($entry) { $genArgs += @('--add-entry-point', $entry) }
}
Invoke-Logged (Join-Path $work 'generate.log') $gbrecomp $genArgs
$enhancements = (Join-Path $root 'src\mmv_enhancements.c') -replace '\\', '/'
Add-Content (Join-Path $gen 'CMakeLists.txt') "`ntarget_sources(mmv PRIVATE `"$enhancements`")`n"

# 6. Compile the game
Step 0.65 'Compiling the game'
$genBuild = Join-Path $gen 'build'
Invoke-Logged (Join-Path $work 'game-configure.log') 'cmake' (@('-G', 'Ninja', '-S', $gen, '-B', $genBuild) + $toolArgs)
Invoke-Logged (Join-Path $work 'game-build.log') 'ninja' @('-C', $genBuild)

# 7. Stage the playable build. The ROM is kept beside it, so a later version
#    can rebuild without asking for it again. The stamp is written last.
New-Item -ItemType Directory -Force $out | Out-Null
if (-not $Data) { New-Item -ItemType Directory -Force (Join-Path $out 'saves') | Out-Null }
Copy-Item (Join-Path $genBuild 'mmv.exe') (Join-Path $out 'MegaManV.exe') -Force
Copy-Item (Join-Path $sdlPrefix 'bin\SDL2.dll') $out -Force
foreach ($dll in 'libc++.dll', 'libunwind.dll', 'libwinpthread-1.dll') {
    $src = Join-Path (Split-Path -Parent (Get-Command clang).Source) $dll
    if (Test-Path $src) { Copy-Item $src $out -Force }
}
Copy-Item $romCopy $keptRom -Force
Remove-Item $romCopy
$version = (Get-Content (Join-Path $root 'VERSION') -Raw).Trim()
@{ version = $version; build_id = $id; rom_sha1 = $identity['sha1']; framework = $pins['gb-recompiled'] } |
    ConvertTo-Json | Set-Content $stamp -Encoding ascii
Step 1.0 "Done: $(Join-Path $out 'MegaManV.exe')"
