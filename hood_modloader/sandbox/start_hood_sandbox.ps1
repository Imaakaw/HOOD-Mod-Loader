# Starts automatically in the guest when the session is generated with --automate.
$ErrorActionPreference = 'Stop'
try {
    if ($env:USERNAME -ne 'WDAGUtilityAccount' -or $PSScriptRoot -ne 'C:\HoodInput') {
        throw 'Run this script inside the HOOD Windows Sandbox session.'
    }
    Write-Host 'Install Steam and HOOD inside this Sandbox, then sign in to Steam.'
    Write-Host 'To keep personal cloud saves separate, disable Steam Cloud for HOOD if available.'
    if ((Read-Host 'Type YES when Steam and HOOD are ready and cloud sync is off') -ne 'YES') {
        throw 'Setup was not confirmed. HOOD was not started.'
    }
    $steam = Get-Process -Name 'steam' -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $steam -or -not $steam.Path -or -not (Test-Path -LiteralPath $steam.Path -PathType Leaf)) {
        throw 'Steam must be running inside this Sandbox.'
    }
    $gameDir = Join-Path (Split-Path -Parent $steam.Path) 'steamapps\common\HOOD'
    if (-not (Test-Path -LiteralPath (Join-Path $gameDir 'HOOD.exe') -PathType Leaf)) {
        $gameDir = Read-Host 'Full path of the HOOD folder inside this Sandbox'
    }
    & (Join-Path $PSScriptRoot 'Install-HoodMods.ps1') -GameDir $gameDir
    Start-Process -FilePath $steam.Path -ArgumentList @('-applaunch', '5165390')
    Write-Host 'Requested HOOD launch through Steam.'
}
catch {
    Write-Host ("Could not start HOOD: " + $_.Exception.Message) -ForegroundColor Red
    Read-Host 'Press Enter to close'
    exit 1
}
