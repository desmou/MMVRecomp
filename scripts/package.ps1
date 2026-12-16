# Builds the launcher and assembles the release downloads in dist\: the Windows
# zip and, from the same files, the Linux archive (scripts\package_linux.py).
#   powershell -ExecutionPolicy Bypass -File scripts\package.ps1
# Needs git, clang (MinGW target) and Python 3. Each download holds a launcher,
# this project's source and the patched gb-recompiled source. Neither holds any
# game data.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$version = (Get-Content (Join-Path $root 'VERSION') -Raw).Trim()
$work = Join-Path $root 'work'
$name = "mega-man-v-$version-windows-x64"
$dist = Join-Path $root 'dist'
$stage = Join-Path $dist $name
$tar = Join-Path $env:SystemRoot 'System32\tar.exe'

if (-not (Get-Command clang++ -ErrorAction SilentlyContinue)) {
    $pack = Join-Path $env:USERPROFILE '.local\share\retcomm\toolchains\cmake-clang-v1\latest\bin'
    if (-not (Test-Path (Join-Path $pack 'clang++.exe'))) { throw 'clang++ not found on PATH.' }
    $env:PATH = "$pack;$env:PATH"
}
function Invoke-Tool([string]$exe, [string[]]$arguments, [string]$directory = $root) {
    $quoted = ($arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
    $log = Join-Path $work 'package.log'
    $p = Start-Process -FilePath $exe -ArgumentList $quoted -WorkingDirectory $directory -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    if ($p.ExitCode -ne 0) { Get-Content $log, "$log.err" -Tail 30; throw "$exe failed (exit $($p.ExitCode))." }
}

New-Item -ItemType Directory -Force $work | Out-Null
if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
New-Item -ItemType Directory -Force $stage | Out-Null

# 1. Launcher
$numbers = ($version -split '[.-]')[0..2] -join ','
@"
1 ICON "$((Join-Path $root 'launcher\icon.ico') -replace '\\', '/')"
1 24 "$((Join-Path $root 'launcher\launcher.manifest') -replace '\\', '/')"
1 VERSIONINFO
FILEVERSION $numbers,0
PRODUCTVERSION $numbers,0
BEGIN
  BLOCK "StringFileInfo"
  BEGIN
    BLOCK "040904b0"
    BEGIN
      VALUE "FileDescription", "Mega Man V Recomp"
      VALUE "ProductName", "Mega Man V Recomp"
      VALUE "FileVersion", "$version"
      VALUE "ProductVersion", "$version"
      VALUE "LegalCopyright", "Copyright (C) 2026 desmou. GPL-3.0-only."
      VALUE "OriginalFilename", "MegaManVRecomp.exe"
    END
  END
  BLOCK "VarFileInfo"
  BEGIN
    VALUE "Translation", 0x409, 1200
  END
END
"@ | Set-Content (Join-Path $work 'launcher.rc') -Encoding ascii
$resource = Join-Path $work 'launcher.res.o'
Invoke-Tool 'windres' @((Join-Path $work 'launcher.rc'), '-O', 'coff', '-o', $resource)
$launcher = Join-Path $stage 'MegaManVRecomp.exe'
Invoke-Tool 'clang++' @('-std=c++17', '-O2', '-Wall', '-municode', '-mwindows', '-static',
    (Join-Path $root 'launcher\launcher.cpp'), (Join-Path $root 'launcher\view.cpp'), $resource, '-o', $launcher,
    '-lgdiplus', '-ldwmapi', '-luxtheme', '-lcomctl32', '-lcomdlg32', '-lshell32', '-lole32', '-luuid', '-lbcrypt', '-lgdi32')

# 2. This project's tracked files
$files = git -C $root ls-files
if ($LASTEXITCODE -ne 0) { throw 'git ls-files failed.' }
foreach ($file in $files) {
    if ($file -like '.git*') { continue }
    $target = Join-Path $stage $file
    New-Item -ItemType Directory -Force (Split-Path -Parent $target) | Out-Null
    Copy-Item (Join-Path $root $file) $target
}

# 3. gb-recompiled at the pinned commit with the runtime patch applied
$pins = @{}
foreach ($line in Get-Content (Join-Path $root 'framework_pins.txt')) {
    if ($line -match '^\s*([^#=]+?)\s*=\s*(.+?)\s*$') { $pins[$Matches[1]] = $Matches[2] }
}
$framework = Join-Path $root 'gb-recompiled'
if (-not (Test-Path (Join-Path $framework '.git'))) { throw 'Run scripts\build.ps1 once first: it fetches gb-recompiled.' }
$bundle = Join-Path $stage 'gb-recompiled'
New-Item -ItemType Directory -Force $bundle | Out-Null
$archive = Join-Path $work 'gb-recompiled.tar'
Invoke-Tool 'git' @('-C', $framework, 'archive', '-o', $archive, $pins['gb-recompiled'], 'CMakeLists.txt', 'LICENSE', 'README.md', 'recompiler', 'runtime')
& $tar -xf $archive -C $bundle
if ($LASTEXITCODE -ne 0) { throw 'Unpacking gb-recompiled failed.' }
$patch = Join-Path $root 'patches\gb-recompiled-runtime.patch'
# Outside any repository, so git cannot skip the patch as "not in this subdirectory".
$env:GIT_CEILING_DIRECTORIES = $stage
Invoke-Tool 'git' @('apply', $patch) $bundle
if (-not (Select-String -Path (Join-Path $bundle 'runtime\include\gbrt.h') -Pattern 'GBRT_HOST_TRAP_ADDR' -Quiet)) {
    throw 'The runtime patch was not applied to the bundled gb-recompiled.'
}
($pins['gb-recompiled'] + ' ' + (Get-FileHash $patch -Algorithm SHA256).Hash.ToLower()) | Set-Content (Join-Path $bundle '.mmv-prepared') -Encoding ascii

# 4. What RecompLauncher and the launcher read beside the program
#    recomplauncher.json must be at the top of every download: without it
#    RecompLauncher cannot set the game up. BUILD_ID is the id of what this
#    version builds; the launcher compares it with a finished build's stamp.
$manifest = Join-Path $stage 'recomplauncher.json'
if (-not (Test-Path $manifest)) { throw 'recomplauncher.json is missing from the download.' }
$null = Get-Content $manifest -Raw | ConvertFrom-Json
$buildId = & (Join-Path $stage 'scripts\build.ps1') -PrintBuildId
if ($buildId -notmatch '^[0-9a-f]{16}$') { throw 'scripts\build.ps1 -PrintBuildId gave no build id.' }
Set-Content (Join-Path $stage 'BUILD_ID') $buildId -Encoding ascii

# 5. What the download was made from
$commit = (git -C $root rev-parse HEAD).Trim()
$dirty = if (git -C $root status --porcelain) { ' (with uncommitted changes)' } else { '' }
@("MMVRecomp $version $commit$dirty", "gb-recompiled $($pins['gb-recompiled']) + patches/gb-recompiled-runtime.patch") |
    Set-Content (Join-Path $stage 'SOURCE_REVISIONS') -Encoding ascii

# 6. Zip
$zip = Join-Path $dist "$name.zip"
if (Test-Path $zip) { Remove-Item $zip }
& $tar -a -cf $zip -C $dist $name
if ($LASTEXITCODE -ne 0) { throw 'Creating the zip failed.' }

# 7. The Linux archive, from the same staged files, with the Linux launcher in
#    place of the Windows one
$python = @('python', 'python3', 'py') | Where-Object { Get-Command $_ -ErrorAction SilentlyContinue } | Select-Object -First 1
if (-not $python) { throw 'Python 3 not found on PATH. It writes the Linux archive.' }
$linux = "mega-man-v-$version-linux-x64.tar.gz"
Invoke-Tool $python @((Join-Path $root 'scripts\package_linux.py'), '--stage', $stage, '--dist', $dist)
if (-not (Test-Path (Join-Path $dist $linux))) { throw "scripts\package_linux.py did not write $linux." }

# 8. Checksums, with LF line endings, so "sha256sum -c" accepts the file.
$sums = foreach ($file in "$name.zip", $linux) { "$((Get-FileHash (Join-Path $dist $file) -Algorithm SHA256).Hash.ToLower())  $file`n" }
[IO.File]::WriteAllText((Join-Path $dist 'SHA256SUMS'), (-join $sums))
foreach ($file in "$name.zip", $linux) {
    Write-Host "Done: $(Join-Path $dist $file) ($([Math]::Round((Get-Item (Join-Path $dist $file)).Length / 1MB, 1)) MB)"
}
