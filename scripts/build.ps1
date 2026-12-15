# Builds Mega Man V from your own ROM.
#   powershell -ExecutionPolicy Bypass -File scripts\build.ps1 [-Rom <path>] [-Dx <patch>] [-Buster <patch>] [-BusterDx <patch>] [-Clean]
# Needs cmake, ninja and clang (MinGW target), plus git in a source checkout.
# -Rom takes the .gb file, or a .zip that holds it. Without it, the copy kept
#  from the last build is used.
# -Dx takes the Mega Man World 5 DX patch (mmw5dx_v1_6_2.bps, or the .zip it
#  comes in) and also builds Mega Man V DX, as MegaManVDX.exe beside the game.
#  Without it, DX is rebuilt when an earlier build made it. The patch is by
#  Kensu William and Marc Max and is not part of this project.
# -Buster takes the Mega Buster Restoration patch for Mega Man V
#  (switch_buster_v201.ips) and also builds the game with it, as
#  MegaManVBuster.exe. -BusterDx takes the one for Mega Man V DX
#  (switch_buster_dx_v201.ips) and builds MegaManVDXBuster.exe; it needs
#  Mega Man V DX. Without them, each is rebuilt when an earlier build made it.
#  The patches are by Tony Jih and are not part of this project.
# -Only base, dx, buster or dxbuster builds just that game; several can be
#  given with commas between them.
# -FetchTools downloads the pinned build-tool pack when the tools are not
#  installed. -Offline downloads nothing and says what is missing instead.
# -Data <folder> keeps everything the build writes in that one folder, not
#  beside this project. -Launcher prints `progress <0..1> <text>` lines.
# -PrintBuildId prints the id of what this version builds, and stops.
param(
    [string]$Rom,
    [string]$Dx,
    [string]$Buster,
    [string]$BusterDx,
    [string]$Only,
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

# The games this build may make: all four, or the ones -Only names.
$all = 'base', 'dx', 'buster', 'dxbuster'
$onlyGames = @($Only -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
foreach ($name in $onlyGames) { if ($name -notin $all) { throw '-Only takes base, dx, buster or dxbuster.' } }
$want = @{}
foreach ($name in $all) { $want[$name] = $onlyGames.Count -eq 0 -or $name -in $onlyGames }
$identity = Read-KeyValues (Join-Path $root 'rom_identity.txt')
$dxIdentity = Read-KeyValues (Join-Path $root 'dx_identity.txt')
$busterIdentity = Read-KeyValues (Join-Path $root 'buster_identity.txt')
$pins = Read-KeyValues (Join-Path $root 'framework_pins.txt')
$framework = Join-Path $root 'gb-recompiled'
$patch = Join-Path $root 'patches\gb-recompiled-runtime.patch'

# What a build is made from, apart from the ROM. The launcher compares it with
# the id in the build's stamp to tell whether a new version needs a rebuild.
# Bump "format" when this script changes what a build produces.
$parts = @('format=2', "framework=$($pins['gb-recompiled'])", "sdl2=$($pins['sdl2'])")
foreach ($file in $patch, (Join-Path $root 'src\mmv_enhancements.c'), (Join-Path $root 'entry_points.txt'),
                  (Join-Path $root 'entry_points_dx.txt'), (Join-Path $root 'dx_identity.txt'),
                  (Join-Path $root 'entry_points_buster.txt'), (Join-Path $root 'entry_points_dxbuster.txt'),
                  (Join-Path $root 'buster_identity.txt')) {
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
$stamp = Join-Path $out 'launcher-build.json'
$keptRom = Join-Path $out 'MegaManV.gb'
$dxStamp = Join-Path $out 'launcher-build-dx.json'
$keptDx = Join-Path $out 'MegaManVDX.gbc'
$busterStamp = Join-Path $out 'launcher-build-buster.json'
$keptBuster = Join-Path $out 'MegaManVBuster.gb'
$dxBusterStamp = Join-Path $out 'launcher-build-dxbuster.json'
$keptDxBuster = Join-Path $out 'MegaManVDXBuster.gbc'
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

# 1b. Mega Man V DX: the player's patch applied to the ROM, else the patched ROM
#     the last build kept.
function Stop-WrongPatch([string]$reason) {
    if ($Launcher) { Write-Host "wrong-input dx $reason"; exit 3 }
    throw $reason
}
function Get-Sha256([byte[]]$bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return -join ($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
}
function Test-PatchedRom([string]$path, [string]$size, [string]$sha1) {
    return (Get-Item -LiteralPath $path).Length -eq [int64]$size -and
        (Get-FileHash -LiteralPath $path -Algorithm SHA1).Hash.ToLower() -eq $sha1
}
function Test-DxRom([string]$path) { return Test-PatchedRom $path $dxIdentity['rom_size'] $dxIdentity['rom_sha1'] }
# Applies a BPS patch to $source and returns the patched bytes.
function Invoke-BpsPatch([byte[]]$bps, [byte[]]$source) {
    $state = @{ at = 4 }
    $number = {
        $value = 0; $shift = 1
        while ($true) {
            $byte = $bps[$state.at]; $state.at++
            $value += ($byte -band 0x7f) * $shift
            if ($byte -band 0x80) { return $value }
            $shift *= 128; $value += $shift
        }
    }
    if ($bps.Length -lt 19 -or [Text.Encoding]::ASCII.GetString($bps, 0, 4) -ne 'BPS1') { throw 'The patch is not a BPS file.' }
    $sourceSize = & $number; $targetSize = & $number
    $metadata = & $number; $state.at += $metadata
    if ($sourceSize -ne $source.Length) { throw 'The patch is for a different ROM.' }
    $target = New-Object byte[] $targetSize
    $end = $bps.Length - 12; $o = 0; $sourceAt = 0; $targetAt = 0
    while ($state.at -lt $end) {
        $action = & $number
        $length = ($action -shr 2) + 1
        switch ($action -band 3) {
            0 { [Array]::Copy($source, $o, $target, $o, $length) }
            1 { [Array]::Copy($bps, $state.at, $target, $o, $length); $state.at += $length }
            2 {
                $move = & $number
                if ($move -band 1) { $sourceAt -= ($move -shr 1) } else { $sourceAt += ($move -shr 1) }
                [Array]::Copy($source, $sourceAt, $target, $o, $length); $sourceAt += $length
            }
            3 {
                $move = & $number
                if ($move -band 1) { $targetAt -= ($move -shr 1) } else { $targetAt += ($move -shr 1) }
                if ($targetAt -lt 0 -or $targetAt -ge $o) { throw 'The patch is damaged.' }
                # The run may reach into the bytes it is writing, which repeats
                # them: copy what is there, which doubles each time round.
                $written = 0
                while ($written -lt $length) {
                    $chunk = [Math]::Min($length - $written, $o + $written - $targetAt)
                    [Array]::Copy($target, $targetAt, $target, $o + $written, $chunk)
                    $written += $chunk
                }
                $targetAt += $length
            }
        }
        $o += $length
    }
    if ($o -ne $targetSize) { throw 'The patch is damaged.' }
    return ,$target
}
$dxRom = Join-Path $work 'rom-dx.gbc'
$haveDx = $false
if ($Dx -and ($want.dx -or $want.dxbuster)) {
    if (-not (Test-Path -LiteralPath $Dx -PathType Leaf)) { Stop-WrongPatch 'That file could not be opened.' }
    $Dx = (Resolve-Path -LiteralPath $Dx).ProviderPath
    $size = ([int]$dxIdentity['patch_size']).ToString('N0', [Globalization.CultureInfo]::InvariantCulture)
    $patchName = "the Mega Man World 5 DX 1.6.2 patch ($($dxIdentity['patch_name']), $size bytes)"
    $bps = $null
    if ([IO.Path]::GetExtension($Dx) -ieq '.zip') {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        try { $zip = [IO.Compression.ZipFile]::OpenRead($Dx) } catch { Stop-WrongPatch 'That .zip could not be read.' }
        try {
            foreach ($entry in $zip.Entries) {
                if ($entry.Length -ne [int64]$dxIdentity['patch_size']) { continue }
                $memory = New-Object IO.MemoryStream
                $stream = $entry.Open()
                try { $stream.CopyTo($memory) } finally { $stream.Dispose() }
                $bytes = $memory.ToArray()
                if ((Get-Sha256 $bytes) -eq $dxIdentity['patch_sha256']) { $bps = $bytes; break }
            }
        } finally { $zip.Dispose() }
        if (-not $bps) { Stop-WrongPatch "That .zip does not hold $patchName." }
    } else {
        if ((Get-Item -LiteralPath $Dx).Length -eq [int64]$dxIdentity['patch_size']) { $bps = [IO.File]::ReadAllBytes($Dx) }
        if (-not $bps -or (Get-Sha256 $bps) -ne $dxIdentity['patch_sha256']) {
            Stop-WrongPatch "That file is not $patchName. Other versions of the patch are not supported."
        }
    }
    [IO.File]::WriteAllBytes($dxRom, (Invoke-BpsPatch $bps ([IO.File]::ReadAllBytes($romCopy))))
    if (-not (Test-DxRom $dxRom)) { throw 'Applying the DX patch did not give Mega Man World 5 DX 1.6.2.' }
    $haveDx = $true
} elseif (($want.dx -or $want.dxbuster) -and (Test-Path -LiteralPath $keptDx) -and (Test-DxRom $keptDx)) {
    Copy-Item -LiteralPath $keptDx $dxRom -Force
    $haveDx = $true
}
if ('dx' -in $onlyGames -and -not $haveDx) {
    throw "Choose the Mega Man World 5 DX patch ($($dxIdentity['patch_name'])) to build Mega Man V DX."
}
$buildBase = $want.base
$buildDx = $haveDx -and $want.dx

# 1c. Mega Buster Restoration: the player's patches applied to the ROM and to
#     the DX ROM, else the patched ROMs the last build kept.
# Applies an IPS patch to $source and returns the patched bytes.
function Invoke-IpsPatch([byte[]]$ips, [byte[]]$source) {
    if ($ips.Length -lt 8 -or [Text.Encoding]::ASCII.GetString($ips, 0, 5) -ne 'PATCH') { throw 'The patch is not an IPS file.' }
    $target = New-Object byte[] $source.Length
    [Array]::Copy($source, $target, $source.Length)
    $at = 5
    while ($true) {
        if ($at + 3 -gt $ips.Length) { throw 'The patch is damaged.' }
        if ($ips[$at] -eq 0x45 -and $ips[$at + 1] -eq 0x4F -and $ips[$at + 2] -eq 0x46) { break }  # EOF
        if ($at + 5 -gt $ips.Length) { throw 'The patch is damaged.' }
        $offset = ([int]$ips[$at] -shl 16) -bor ([int]$ips[$at + 1] -shl 8) -bor $ips[$at + 2]
        $length = ([int]$ips[$at + 3] -shl 8) -bor $ips[$at + 4]
        $at += 5
        if ($length -gt 0) {
            if ($at + $length -gt $ips.Length -or $offset + $length -gt $target.Length) { throw 'The patch is damaged.' }
            [Array]::Copy($ips, $at, $target, $offset, $length)
            $at += $length
        } else {
            # A run: two bytes of length, then the byte to repeat.
            if ($at + 3 -gt $ips.Length) { throw 'The patch is damaged.' }
            $length = ([int]$ips[$at] -shl 8) -bor $ips[$at + 1]
            if ($offset + $length -gt $target.Length) { throw 'The patch is damaged.' }
            for ($i = 0; $i -lt $length; $i++) { $target[$offset + $i] = $ips[$at + 2] }
            $at += 3
        }
    }
    return ,$target
}
# The two patches, whichever option each was given with: 'base' or 'dx' -> bytes.
$busterPatches = @{}
foreach ($given in @(@{ path = $Buster; id = 'buster' }, @{ path = $BusterDx; id = 'busterdx' })) {
    if (-not $given.path) { continue }
    $reason = ''
    if (-not (Test-Path -LiteralPath $given.path -PathType Leaf)) { $reason = 'That file could not be opened.' }
    else {
        $bytes = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $given.path).ProviderPath)
        $hash = if ($bytes.Length -le 65536) { Get-Sha256 $bytes } else { '' }
        if ($hash -eq $busterIdentity['patch_sha256']) { $busterPatches['base'] = $bytes }
        elseif ($hash -eq $busterIdentity['dx_patch_sha256']) { $busterPatches['dx'] = $bytes }
        else {
            $reason = "That file is not a Mega Buster Restoration 2.0.1 patch: $($busterIdentity['patch_name']) for Mega Man V or " +
                "$($busterIdentity['dx_patch_name']) for Mega Man V DX. Other versions are not supported."
        }
    }
    if ($reason) {
        if ($Launcher) { Write-Host "wrong-input $($given.id) $reason"; exit 3 }
        throw $reason
    }
}
$busterRom = Join-Path $work 'rom-buster.gb'
$buildBuster = $false
if ($want.buster -and $busterPatches['base']) {
    [IO.File]::WriteAllBytes($busterRom, (Invoke-IpsPatch $busterPatches['base'] ([IO.File]::ReadAllBytes($romCopy))))
    if (-not (Test-PatchedRom $busterRom $busterIdentity['rom_size'] $busterIdentity['rom_sha1'])) {
        throw 'Applying the Mega Buster patch did not give the expected ROM.'
    }
    $buildBuster = $true
} elseif ($want.buster -and (Test-Path -LiteralPath $keptBuster) -and
          (Test-PatchedRom $keptBuster $busterIdentity['rom_size'] $busterIdentity['rom_sha1'])) {
    Copy-Item -LiteralPath $keptBuster $busterRom -Force
    $buildBuster = $true
} elseif ('buster' -in $onlyGames) {
    throw "Choose the Mega Buster Restoration patch for Mega Man V ($($busterIdentity['patch_name'])) to build it."
}
$dxBusterRom = Join-Path $work 'rom-dxbuster.gbc'
$buildDxBuster = $false
if ($want.dxbuster -and $busterPatches['dx']) {
    if (-not $haveDx) {
        $reason = "$($busterIdentity['dx_patch_name']) is for Mega Man V DX. Add the Mega Man World 5 DX patch as well."
        if ($Launcher) { Write-Host "wrong-input busterdx $reason"; exit 3 }
        throw $reason
    }
    [IO.File]::WriteAllBytes($dxBusterRom, (Invoke-IpsPatch $busterPatches['dx'] ([IO.File]::ReadAllBytes($dxRom))))
    if (-not (Test-PatchedRom $dxBusterRom $busterIdentity['dx_rom_size'] $busterIdentity['dx_rom_sha1'])) {
        throw 'Applying the Mega Buster patch for Mega Man V DX did not give the expected ROM.'
    }
    $buildDxBuster = $true
} elseif ($want.dxbuster -and (Test-Path -LiteralPath $keptDxBuster) -and
          (Test-PatchedRom $keptDxBuster $busterIdentity['dx_rom_size'] $busterIdentity['dx_rom_sha1'])) {
    Copy-Item -LiteralPath $keptDxBuster $dxBusterRom -Force
    $buildDxBuster = $true
} elseif ('dxbuster' -in $onlyGames) {
    throw "Choose the Mega Buster Restoration patch for Mega Man V DX ($($busterIdentity['dx_patch_name'])) to build it."
}
# From here what is being built is unfinished until its stamp is written again.
if ($buildBase -and (Test-Path $stamp)) { Remove-Item $stamp }
if ($buildDx -and (Test-Path $dxStamp)) { Remove-Item $dxStamp }
if ($buildBuster -and (Test-Path $busterStamp)) { Remove-Item $busterStamp }
if ($buildDxBuster -and (Test-Path $dxBusterStamp)) { Remove-Item $dxBusterStamp }
Step 0.02 $(if ($buildDx -or $buildBuster -or $buildDxBuster) { 'ROM and patches verified' } else { 'ROM verified' })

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
# A recompiler built for another folder (the game folder was moved or copied)
# is built again: its build files and the runtime it copies name that folder.
$cache = Join-Path $fwBuild 'CMakeCache.txt'
if (-not $Clean -and (Test-Path $cache)) {
    $source = (Select-String -Path $cache -Pattern '^CMAKE_HOME_DIRECTORY:INTERNAL=(.*)$' | Select-Object -First 1).Matches.Groups[1].Value
    if (-not $source -or [IO.Path]::GetFullPath($source).TrimEnd('\') -ne [IO.Path]::GetFullPath($framework).TrimEnd('\')) { $Clean = $true }
}
if ($Clean -and (Test-Path $fwBuild)) { Remove-Item -Recurse -Force $fwBuild }
# The runtime copied into each generated game is always this folder's.
$env:GBRECOMP_RUNTIME_DIR = Join-Path $framework 'runtime'
Step 0.40 'Building the recompiler'
if (-not (Test-Path (Join-Path $fwBuild 'build.ninja'))) {
    Invoke-Logged (Join-Path $work 'framework-configure.log') 'cmake' (@('-G', 'Ninja', '-S', $framework, '-B', $fwBuild) + $toolArgs)
}
Invoke-Logged (Join-Path $work 'framework-build.log') 'ninja' @('-C', $fwBuild)

# 5-7. Recompile a ROM to C, compile it and stage the playable game. The ROM is
#      kept beside it, so a later version can rebuild without asking for it
#      again. The stamp is written last.
$version = (Get-Content (Join-Path $root 'VERSION') -Raw).Trim()
function Build-Game([hashtable]$game, [double]$from, [double]$to) {
    $gen = Join-Path $work $game.gen
    Step $from $game.recompile
    if (Test-Path $gen) { Remove-Item -Recurse -Force $gen }
    $genArgs = @($game.rom, '-o', $gen, '--output-prefix', $game.prefix)
    foreach ($file in $game.entries) {
        foreach ($line in Get-Content (Join-Path $root $file)) {
            $entry = ($line -replace '#.*$', '').Trim()
            if ($entry) { $genArgs += @('--add-entry-point', $entry) }
        }
    }
    Invoke-Logged (Join-Path $work "$($game.gen)-generate.log") $gbrecomp $genArgs
    $enhancements = (Join-Path $root 'src\mmv_enhancements.c') -replace '\\', '/'
    $extra = "`ntarget_sources($($game.prefix) PRIVATE `"$enhancements`")`n"
    if ($game.define) { $extra += "target_compile_definitions($($game.prefix) PRIVATE $($game.define))`n" }
    Add-Content (Join-Path $gen 'CMakeLists.txt') $extra

    Step ($from + ($to - $from) * 0.12) $game.compile
    $genBuild = Join-Path $gen 'build'
    Invoke-Logged (Join-Path $work "$($game.gen)-configure.log") 'cmake' (@('-G', 'Ninja', '-S', $gen, '-B', $genBuild) + $toolArgs)
    Invoke-Logged (Join-Path $work "$($game.gen)-build.log") 'ninja' @('-C', $genBuild)

    New-Item -ItemType Directory -Force $out | Out-Null
    if (-not $Data) { New-Item -ItemType Directory -Force (Join-Path $out 'saves') | Out-Null }
    Copy-Item (Join-Path $genBuild "$($game.prefix).exe") (Join-Path $out $game.exe) -Force
    Copy-Item (Join-Path $sdlPrefix 'bin\SDL2.dll') $out -Force
    foreach ($dll in 'libc++.dll', 'libunwind.dll', 'libwinpthread-1.dll') {
        $src = Join-Path (Split-Path -Parent (Get-Command clang).Source) $dll
        if (Test-Path $src) { Copy-Item $src $out -Force }
    }
    Copy-Item $game.rom $game.kept -Force
    @{ version = $version; build_id = $id; rom_sha1 = $game.sha1; framework = $pins['gb-recompiled'] } |
        ConvertTo-Json | Set-Content $game.stamp -Encoding ascii
}
# The Mega Buster games save where the game they are made from saves: the patch
# keeps the password, and with it what the automatic save stores.
$games = @()
if ($buildBase) {
    $games += @{ recompile = 'Recompiling the ROM to C'; compile = 'Compiling the game'; rom = $romCopy; gen = 'gen'; prefix = 'mmv'
                 entries = @('entry_points.txt'); define = ''
                 exe = 'MegaManV.exe'; kept = $keptRom; stamp = $stamp; sha1 = $identity['sha1'] }
}
if ($buildDx) {
    $games += @{ recompile = 'Recompiling Mega Man V DX to C'; compile = 'Compiling Mega Man V DX'; rom = $dxRom; gen = 'gen-dx'; prefix = 'mmvdx'
                 entries = @('entry_points_dx.txt'); define = 'MMV_DX=1'
                 exe = 'MegaManVDX.exe'; kept = $keptDx; stamp = $dxStamp; sha1 = $dxIdentity['rom_sha1'] }
}
if ($buildBuster) {
    $games += @{ recompile = 'Recompiling Mega Man V with the Mega Buster to C'; compile = 'Compiling Mega Man V with the Mega Buster'
                 rom = $busterRom; gen = 'gen-buster'; prefix = 'mmvbuster'
                 entries = @('entry_points.txt', 'entry_points_buster.txt'); define = ''
                 exe = 'MegaManVBuster.exe'; kept = $keptBuster; stamp = $busterStamp; sha1 = $busterIdentity['rom_sha1'] }
}
if ($buildDxBuster) {
    $games += @{ recompile = 'Recompiling Mega Man V DX with the Mega Buster to C'; compile = 'Compiling Mega Man V DX with the Mega Buster'
                 rom = $dxBusterRom; gen = 'gen-dxbuster'; prefix = 'mmvdxbuster'
                 entries = @('entry_points_dx.txt', 'entry_points_dxbuster.txt'); define = 'MMV_DX=1'
                 exe = 'MegaManVDXBuster.exe'; kept = $keptDxBuster; stamp = $dxBusterStamp; sha1 = $busterIdentity['dx_rom_sha1'] }
}
$done = @()
for ($i = 0; $i -lt $games.Count; $i++) {
    Build-Game $games[$i] (0.60 + 0.40 * $i / $games.Count) (0.60 + 0.40 * ($i + 1) / $games.Count)
    $done += Join-Path $out $games[$i].exe
}
foreach ($file in $romCopy, $dxRom, $busterRom, $dxBusterRom) { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file } }
Step 1.0 "Done: $($done -join ', ')"
