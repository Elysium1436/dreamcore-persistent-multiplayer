param(
    [ValidateSet('Server','Client')]
    [string]$Mode = 'Client',
    [string]$ServerAddress = '127.0.0.1',
    [int]$Port = 8787,
    [string]$Name = 'Explorer',
    [string]$AvatarId = 'dreamcore_default',
    [string]$Instance = 'default',
    [string]$GameDir = 'C:\Program Files (x86)\Steam\steamapps\common\Dreamcore',
    [switch]$VisualTest,
    [switch]$TestControl
)

$ErrorActionPreference = 'Stop'
if ($Instance -notmatch '^[A-Za-z0-9][A-Za-z0-9 _-]{0,63}$') {
    throw 'Instance must be 1-64 letters, digits, spaces, underscores or hyphens, starting with a letter or digit.'
}
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$serverDir = Join-Path $root 'server'
$serverPy = Join-Path $serverDir 'server.py'
$bridgePy = Join-Path $serverDir 'bridge.py'
$python = (Get-Command python -ErrorAction Stop).Source

if ($Mode -eq 'Server') {
    & $python $serverPy --host 0.0.0.0 --port $Port --db (Join-Path $serverDir 'dreamcore-multiplayer.sqlite3')
    exit $LASTEXITCODE
}

$win64 = Join-Path $GameDir 'Dreamcore\Binaries\Win64'
$exe = Join-Path $win64 'Dreamcore-Win64-Shipping.exe'
$clientExe = Join-Path $win64 'DreamcoreClient.exe'
if (-not (Test-Path -LiteralPath $exe)) { throw "Dreamcore was not found at $GameDir" }
if (-not (Test-Path -LiteralPath $clientExe)) { New-Item -ItemType HardLink -Path $clientExe -Target $exe | Out-Null }

$identityDir = Join-Path $env:LOCALAPPDATA ("DreamcoreMP\" + $Instance)
$bridgeDir = Join-Path $identityDir ('session-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $bridgeDir -Force | Out-Null

$si = [System.Diagnostics.ProcessStartInfo]::new()
$si.FileName = $clientExe
$si.WorkingDirectory = $win64
$si.UseShellExecute = $false
$si.Arguments = '-NoSteam -windowed -ResX=1280 -ResY=720'
$si.Environment['DREAMCORE_ROLE'] = 'client'
$si.Environment['DREAMCORE_INSTANCE'] = $Instance
$si.Environment['DREAMCORE_BRIDGE_DIR'] = $bridgeDir
$si.Environment['DREAMCORE_PLAYER_NAME'] = $Name
$si.Environment['DREAMCORE_AVATAR_ID'] = $AvatarId
$si.Environment['DREAMCORE_STAGE'] = 'dreampools'
$si.Environment['DREAMCORE_VISUAL_TEST'] = if ($VisualTest) { '1' } else { '0' }
$si.Environment['DREAMCORE_TEST_CONTROL'] = if ($TestControl) { '1' } else { '0' }
$game = [System.Diagnostics.Process]::Start($si)
$bridgeArgs = @('"' + $bridgePy + '"', '--host', '"' + $ServerAddress + '"', '--port', "$Port", '--directory', '"' + $bridgeDir + '"', '--identity-directory', '"' + $identityDir + '"', '--name', '"' + $Name.Replace('"', '') + '"', '--avatar', '"' + $AvatarId.Replace('"', '') + '"', '--game-pid', "$($game.Id)")
$bridge = Start-Process -FilePath $python -ArgumentList $bridgeArgs -WorkingDirectory $serverDir -PassThru
Write-Host "Client $Name started (game PID $($game.Id), bridge PID $($bridge.Id))."
if ($TestControl) { Write-Host "Test-control directory: $bridgeDir" }

