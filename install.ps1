param(
    [string]$GameDir = 'C:\Program Files (x86)\Steam\steamapps\common\Dreamcore',
    [switch]$SkipUE4SS
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$win64 = Join-Path $GameDir 'Dreamcore\Binaries\Win64'
$ue4ssDir = Join-Path $win64 'ue4ss'
$modDir = Join-Path $ue4ssDir 'Mods\DreamcorePersistentMP\Scripts'
$exe = Join-Path $win64 'Dreamcore-Win64-Shipping.exe'

if (-not (Test-Path -LiteralPath $exe)) {
    throw "Dreamcore was not found at $GameDir. Pass -GameDir with the Steam install path."
}

if (-not $SkipUE4SS) {
    $url = 'https://github.com/UE4SS-RE/RE-UE4SS/releases/download/experimental2/UE4SS_v3.0.1-1217-g4fb9b615.zip'
    $expected = 'FBDACD0FAE434E23D53B1181F6B085219D7CBF7E2CC8A13A00303F842C38194F'
    $download = Join-Path $env:TEMP 'UE4SS_v3.0.1-1217-g4fb9b615.zip'
    Invoke-WebRequest -Uri $url -OutFile $download
    $actual = (Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash
    if ($actual -ne $expected) { throw "UE4SS checksum mismatch: $actual" }
    $extract = Join-Path $env:TEMP ('dreamcore-ue4ss-' + [guid]::NewGuid())
    Expand-Archive -LiteralPath $download -DestinationPath $extract -Force
    Copy-Item -LiteralPath (Join-Path $extract 'dwmapi.dll') -Destination $win64 -Force
    Copy-Item -LiteralPath (Join-Path $extract 'ue4ss') -Destination $win64 -Recurse -Force
}

New-Item -ItemType Directory -Path $modDir -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $root 'mod\DreamcorePersistentMP\main.lua') -Destination (Join-Path $modDir 'main.lua') -Force
Copy-Item -LiteralPath (Join-Path $root 'mod\DreamcorePersistentMP\chat_ui.lua') -Destination (Join-Path $modDir 'chat_ui.lua') -Force
Copy-Item -LiteralPath (Join-Path $root 'mod\DreamcorePersistentMP\stage_map.lua') -Destination (Join-Path $modDir 'stage_map.lua') -Force
Copy-Item -LiteralPath (Join-Path $root 'mod\DreamcorePersistentMP\stage_ui.lua') -Destination (Join-Path $modDir 'stage_ui.lua') -Force
Copy-Item -LiteralPath (Join-Path $root 'mod\DreamcorePersistentMP\avatar_animation.lua') -Destination (Join-Path $modDir 'avatar_animation.lua') -Force
Copy-Item -LiteralPath (Join-Path $root 'mod\DreamcorePersistentMP\procedural_avatar.lua') -Destination (Join-Path $modDir 'procedural_avatar.lua') -Force
Copy-Item -LiteralPath (Join-Path $root 'mod\DreamcorePersistentMP\avatar_registry.lua') -Destination (Join-Path $modDir 'avatar_registry.lua') -Force
Copy-Item -LiteralPath (Join-Path $root 'mod\DreamcorePersistentMP\avatar_ui.lua') -Destination (Join-Path $modDir 'avatar_ui.lua') -Force
Copy-Item -LiteralPath (Join-Path $root 'mod\DreamcorePersistentMP\interpolation.lua') -Destination (Join-Path $modDir 'interpolation.lua') -Force
$modsTxt = Join-Path $ue4ssDir 'Mods\mods.txt'
if (-not (Test-Path -LiteralPath $modsTxt)) {
    New-Item -ItemType File -Path $modsTxt -Force | Out-Null
}
$entries = @(Get-Content -LiteralPath $modsTxt)
if ($entries -match '^\s*DreamcorePersistentMP\s*:') {
    $entries = @($entries | ForEach-Object {
        if ($_ -match '^\s*DreamcorePersistentMP\s*:') { 'DreamcorePersistentMP : 1' } else { $_ }
    })
    [System.IO.File]::WriteAllLines($modsTxt, [string[]]$entries, [System.Text.UTF8Encoding]::new($false))
} else {
    Add-Content -LiteralPath $modsTxt -Value "`nDreamcorePersistentMP : 1"
}

$clientExe = Join-Path $win64 'DreamcoreClient.exe'
if (-not (Test-Path -LiteralPath $clientExe)) {
    New-Item -ItemType HardLink -Path $clientExe -Target $exe | Out-Null
}

Write-Host 'Dreamcore Persistent Multiplayer installed.'
Write-Host "Game: $GameDir"
Write-Host 'Next: run .\Dreamcore-Multiplayer.ps1 -Mode Server, then start clients with -Mode Client.'

