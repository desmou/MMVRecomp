# Headless regression tests. Each replays an input script and compares frame hashes.
#   powershell -ExecutionPolicy Bypass -File scripts\test.ps1 [-Record]
# -Record rewrites the expected hashes from the current build.
param([switch]$Record)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$exe = Join-Path $root 'build\MegaManV.exe'
$dxExe = Join-Path $root 'build\MegaManVDX.exe'
$busterExe = Join-Path $root 'build\MegaManVBuster.exe'
$dxBusterExe = Join-Path $root 'build\MegaManVDXBuster.exe'
if (-not (Test-Path $exe)) { throw 'Build first: scripts\build.ps1' }
$tests = Join-Path $root 'tests'
$failed = 0

# $fixed: the expected frames belong to another game's test, so -Record leaves them alone.
# $savedAfter: what the automatic save must hold when the run ends.
function Invoke-Route([string]$name, [string]$route, [string]$framesFile, [hashtable]$environment, [string]$autosave,
                      [string]$game = $exe, [string]$saveName = 'MegaManV.autosave', [switch]$fixed, [string]$savedAfter) {
    $expected = [ordered]@{}
    foreach ($line in Get-Content (Join-Path $tests $framesFile)) {
        if ($line -match '^(\d+)=([0-9A-Fa-f]+)$') { $expected[$Matches[1]] = $Matches[2].ToUpper() }
    }
    $frames = @($expected.Keys)
    $last = ($frames | ForEach-Object { [int]$_ } | Measure-Object -Maximum).Maximum
    $input = (Get-Content (Join-Path $tests $route) -Raw).Trim()
    $dir = Join-Path $root "work\test-$name"
    if (Test-Path $dir) { Remove-Item -Recurse -Force $dir }
    New-Item -ItemType Directory -Force $dir | Out-Null
    if ($autosave) { Copy-Item (Join-Path $tests $autosave) (Join-Path $dir $saveName) }
    $log = Join-Path $dir 'run.log'
    $saved = @{}
    foreach ($key in $environment.Keys) { $saved[$key] = [Environment]::GetEnvironmentVariable($key); [Environment]::SetEnvironmentVariable($key, $environment[$key]) }
    try {
        $p = Start-Process -FilePath $game -WorkingDirectory $dir -NoNewWindow -Wait -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err" `
            -ArgumentList "--headless --no-audio --limit-frames $last --input $input --dump-frames $($frames -join ',') --screenshot-prefix t --save-dir `"$dir`" --report-interpreter-hotspots"
    } finally {
        foreach ($key in $saved.Keys) { [Environment]::SetEnvironmentVariable($key, $saved[$key]) }
    }
    Get-Content "$log.err" | Add-Content $log
    if ($p.ExitCode -ne 0) { throw "$name`: game exited with code $($p.ExitCode). See $log" }
    $actual = @{}
    foreach ($line in Get-Content $log) {
        if ($line -match 'Frame (\d+) hash: ([0-9A-F]+)') { $actual[$Matches[1]] = $Matches[2] }
    }
    if ($Record -and -not $fixed) {
        $header = Get-Content (Join-Path $tests $framesFile) | Where-Object { $_ -match '^#' }
        @($header) + ($frames | ForEach-Object { "$_=$($actual[$_])" }) | Set-Content (Join-Path $tests $framesFile) -Encoding ascii
        Write-Host "RECORDED $name ($($frames.Count) frames)"
        return
    }
    $bad = 0
    foreach ($f in $frames) {
        if ($actual[$f] -ne $expected[$f]) { $bad++; Write-Host "  $name frame $f expected $($expected[$f]) got $($actual[$f])" }
    }
    $fallback = Get-Content $log | Where-Object { $_ -match '^\[INTERP\] Summary' }
    if ($fallback) { Write-Host "  $name $fallback" }
    if ($savedAfter) {
        $kept = @(Get-Content (Join-Path $dir $saveName) -ErrorAction SilentlyContinue)
        if ($kept.Count -lt 2 -or $kept[1] -ne $savedAfter) { $bad++; Write-Host "  $name automatic save holds '$($kept[1])', expected '$savedAfter'" }
    }
    if ($bad) { $script:failed++; Write-Host "FAIL $name ($bad of $($frames.Count) frames differ)" }
    else { Write-Host "PASS $name ($($frames.Count) frames)" }
}

# Rumble: replays a route and compares the rumbles the game asked for, with their
# frames, lengths and motor strengths, against the expected list. No controller is needed: they are logged.
function Invoke-Rumble([string]$name, [string]$route, [string]$expectedFile, [string]$game, [string]$saveName, [switch]$fixed, [int]$last = 4300, [string]$strength = 'medium') {
    $dir = Join-Path $root "work\test-$name"
    if (Test-Path $dir) { Remove-Item -Recurse -Force $dir }
    New-Item -ItemType Directory -Force $dir | Out-Null
    Copy-Item (Join-Path $tests 'route2.autosave') (Join-Path $dir $saveName)
    $expected = @(Get-Content (Join-Path $tests $expectedFile) | Where-Object { $_ -match '^\d' })
    $input = (Get-Content (Join-Path $tests $route) -Raw).Trim()
    $log = Join-Path $dir 'run.log'
    $environment = @{ MMV_NO_SLOWDOWN = '0'; MMV_AUTOSAVE = '1'; MMV_NO_SPRITE_FLICKER = '0'; MMV_RUMBLE = '1'; MMV_RUMBLE_STRENGTH = $strength; MMV_DEBUG = '1' }
    $saved = @{}
    foreach ($key in $environment.Keys) { $saved[$key] = [Environment]::GetEnvironmentVariable($key); [Environment]::SetEnvironmentVariable($key, $environment[$key]) }
    try {
        $p = Start-Process -FilePath $game -WorkingDirectory $dir -NoNewWindow -Wait -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err" `
            -ArgumentList "--headless --no-audio --limit-frames $last --input $input --save-dir `"$dir`""
    } finally {
        foreach ($key in $saved.Keys) { [Environment]::SetEnvironmentVariable($key, $saved[$key]) }
    }
    Get-Content "$log.err" | Add-Content $log
    if ($p.ExitCode -ne 0) { throw "$name`: game exited with code $($p.ExitCode). See $log" }
    $actual = @(Get-Content $log | ForEach-Object { if ($_ -match '^\[MMV\] rumble (\S+) frame=(\d+) ms=(\d+) low=(\w+) high=(\w+)') { "$($Matches[2]) $($Matches[1]) $($Matches[3]) $($Matches[4]) $($Matches[5])" } })
    if ($Record -and -not $fixed) {
        $header = Get-Content (Join-Path $tests $expectedFile) | Where-Object { $_ -match '^#' }
        @($header) + $actual | Set-Content (Join-Path $tests $expectedFile) -Encoding ascii
        Write-Host "RECORDED $name ($($actual.Count) rumbles)"
        return
    }
    if (($actual -join '|') -eq ($expected -join '|')) { Write-Host "PASS $name ($($actual.Count) rumbles)"; return }
    $script:failed++
    Write-Host "  $name expected: $($expected -join ', ')"
    Write-Host "  $name got:      $($actual -join ', ')"
    Write-Host "FAIL $name"
}

# Every case sets all three switches, so a player's saved settings cannot change the result.
$plain = @{ MMV_NO_SLOWDOWN = '0'; MMV_AUTOSAVE = '0'; MMV_NO_SPRITE_FLICKER = '0' }
# 1. Unmodified behaviour: hashes come from a build pixel-checked against PyBoy.
Invoke-Route 'original' 'route1.input' 'route1.frames' $plain $null
# 2. Sprite-limit removal must not change a scene that never exceeds the limit,
#    even when all but one sprite per line go through the extra-sprite path.
Invoke-Route 'sprites' 'route1.input' 'route1.frames' @{ MMV_NO_SLOWDOWN = '0'; MMV_AUTOSAVE = '0'; MMV_NO_SPRITE_FLICKER = '1'; MMV_TEST_SPRITE_SELECT_LIMIT = '1' } $null
# 3. Slowdown removal: same route, frames arrive sooner.
Invoke-Route 'no-slowdown' 'route1.input' 'route1-noslowdown.frames' @{ MMV_NO_SLOWDOWN = '1'; MMV_AUTOSAVE = '0'; MMV_NO_SPRITE_FLICKER = '1' } $null
# 4. Automatic save pre-fills the password screen; then every owned weapon is
#    selected in turn with quick-switch.
Invoke-Route 'save-and-weapons' 'route2.input' 'route2.frames' @{ MMV_NO_SLOWDOWN = '1'; MMV_AUTOSAVE = '1'; MMV_NO_SPRITE_FLICKER = '1'
    MMV_TEST_ACTIONS = (Get-Content (Join-Path $tests 'route2.actions') -Raw).Trim() } 'route2.autosave'
# 5. Rumble: a charged shot, then three hits, each followed by Mega Man being
#    destroyed. The frames are those at which PyBoy requests the same sounds.
Invoke-Rumble 'rumble' 'rumble.input' 'rumble.expected' $exe 'MegaManV.autosave'
#    And a route that destroys enemies, compared only with earlier runs.
Invoke-Rumble 'rumble-enemies' 'rumble-enemies.input' 'rumble-enemies.expected' $exe 'MegaManV.autosave' -last 3700
#    And the first route at the High and Low strengths.
Invoke-Rumble 'rumble-high' 'rumble.input' 'rumble-high.expected' $exe 'MegaManV.autosave' -strength 'high'
Invoke-Rumble 'rumble-low' 'rumble.input' 'rumble-low.expected' $exe 'MegaManV.autosave' -strength 'low'

# Mega Man V DX, when it has been built (scripts\build.ps1 -Dx <patch>): the same
# four checks on its own routes. Its saved progress is in MegaManVDX.autosave.
if (Test-Path $dxExe) {
    Invoke-Route 'dx-original' 'dx-route1.input' 'dx-route1.frames' $plain $null $dxExe
    Invoke-Route 'dx-sprites' 'dx-route1.input' 'dx-route1.frames' @{ MMV_NO_SLOWDOWN = '0'; MMV_AUTOSAVE = '0'; MMV_NO_SPRITE_FLICKER = '1'; MMV_TEST_SPRITE_SELECT_LIMIT = '1' } $null $dxExe
    Invoke-Route 'dx-no-slowdown' 'dx-route1.input' 'dx-route1-noslowdown.frames' @{ MMV_NO_SLOWDOWN = '1'; MMV_AUTOSAVE = '0'; MMV_NO_SPRITE_FLICKER = '1' } $null $dxExe
    Invoke-Route 'dx-save-and-weapons' 'dx-route2.input' 'dx-route2.frames' @{ MMV_NO_SLOWDOWN = '1'; MMV_AUTOSAVE = '1'; MMV_NO_SPRITE_FLICKER = '1'
        MMV_TEST_ACTIONS = (Get-Content (Join-Path $tests 'dx-route2.actions') -Raw).Trim() } 'route2.autosave' $dxExe 'MegaManVDX.autosave'
    Invoke-Rumble 'dx-rumble' 'dx-rumble.input' 'dx-rumble.expected' $dxExe 'MegaManVDX.autosave'
} else {
    Write-Host 'SKIP Mega Man V DX: not built. Build it with scripts\build.ps1 -Dx <patch>.'
}

# Mega Buster Restoration, when it has been built (scripts\build.ps1 -Buster <patch>).
# Until the Mega Buster Mk II is bought the game must play exactly as it does
# without the patch, so the first two checks use the unpatched game's frames.
# The third buys the Mk II in Dr. Light's lab, switches to it on the pause
# screen, fires it, and goes round the weapons with quick-switch. The automatic
# save must then hold the purchase: 3 P-chips left and the Mk II flag set.
$weapons = @{ MMV_NO_SLOWDOWN = '1'; MMV_AUTOSAVE = '1'; MMV_NO_SPRITE_FLICKER = '1' }
$bought = '0300000000000100000000030000'
if (Test-Path $busterExe) {
    Invoke-Route 'buster-original' 'route1.input' 'route1.frames' $plain $null $busterExe -fixed
    Invoke-Route 'buster-save-and-weapons' 'route2.input' 'route2.frames' ($weapons + @{
        MMV_TEST_ACTIONS = (Get-Content (Join-Path $tests 'route2.actions') -Raw).Trim() }) 'route2.autosave' $busterExe -fixed
    Invoke-Route 'buster-mk2' 'buster-route.input' 'buster-route.frames' @{ MMV_NO_SLOWDOWN = '0'; MMV_AUTOSAVE = '1'; MMV_NO_SPRITE_FLICKER = '0'
        MMV_TEST_ACTIONS = (Get-Content (Join-Path $tests 'buster-route.actions') -Raw).Trim() } 'route2.autosave' $busterExe -savedAfter $bought
    Invoke-Rumble 'buster-rumble' 'rumble.input' 'rumble.expected' $busterExe 'MegaManV.autosave' -fixed
    Invoke-Rumble 'buster-rumble-enemies' 'rumble-enemies.input' 'rumble-enemies.expected' $busterExe 'MegaManV.autosave' -fixed -last 3700
} else {
    Write-Host 'SKIP Mega Buster Restoration: not built. Build it with scripts\build.ps1 -Buster <patch>.'
}
if (Test-Path $dxBusterExe) {
    Invoke-Route 'dx-buster-original' 'dx-route1.input' 'dx-route1.frames' $plain $null $dxBusterExe -fixed
    Invoke-Route 'dx-buster-save-and-weapons' 'dx-route2.input' 'dx-route2.frames' ($weapons + @{
        MMV_TEST_ACTIONS = (Get-Content (Join-Path $tests 'dx-route2.actions') -Raw).Trim() }) 'route2.autosave' $dxBusterExe 'MegaManVDX.autosave' -fixed
    Invoke-Route 'dx-buster-mk2' 'dx-buster-route.input' 'dx-buster-route.frames' @{ MMV_NO_SLOWDOWN = '0'; MMV_AUTOSAVE = '1'; MMV_NO_SPRITE_FLICKER = '0'
        MMV_TEST_ACTIONS = (Get-Content (Join-Path $tests 'dx-buster-route.actions') -Raw).Trim() } 'route2.autosave' $dxBusterExe 'MegaManVDX.autosave' -savedAfter $bought
    Invoke-Rumble 'dx-buster-rumble' 'dx-rumble.input' 'dx-rumble.expected' $dxBusterExe 'MegaManVDX.autosave' -fixed
} else {
    Write-Host 'SKIP Mega Buster Restoration for Mega Man V DX: not built. Build it with scripts\build.ps1 -BusterDx <patch>.'
}

if ($failed) { throw "$failed test(s) failed." }
if (-not $Record) { Write-Host 'All tests passed.' }
