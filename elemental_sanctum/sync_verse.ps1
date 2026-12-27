# sync_verse.ps1 - downloads every Elemental Sanctum Release 2 Verse file from
# GrindedOnSol/uefn-islands into the UEFN project Content folder.
$ErrorActionPreference = 'Stop'
$Base = 'https://raw.githubusercontent.com/GrindedOnSol/uefn-islands/main/elemental_sanctum/verse'
$Dest = 'C:\Users\user\Documents\Fortnite Projects\ElementalSanctum\Content'
$Files = @(
    'code_terminal_keypad.verse',
    'daily_rewards_device.verse',
    'elemental_roguelike_manager.verse',
    'elemental_synergy_combos.verse',
    'hub_lounge_cinema.verse',
    'in_island_shop.verse',
    'lobby_crystal_miner.verse',
    'player_persistence.verse',
    'tycoon_economy_module.verse'
)
if (-not (Test-Path -LiteralPath $Dest)) { New-Item -ItemType Directory -Path $Dest | Out-Null }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
foreach ($f in $Files) {
    $target = Join-Path $Dest $f
    if (Test-Path -LiteralPath $target) { Copy-Item -LiteralPath $target -Destination ($target + '.bak') -Force }
    Invoke-WebRequest -UseBasicParsing -Uri ($Base + '/' + $f + '?t=' + [DateTime]::UtcNow.Ticks) -OutFile $target
    Write-Host ('SYNCED ' + $f + ' (' + (Get-Item -LiteralPath $target).Length + ' bytes)')
}
Write-Host 'All Elemental Sanctum Verse files synced. Now run Verse > Build Verse Code in UEFN.'
