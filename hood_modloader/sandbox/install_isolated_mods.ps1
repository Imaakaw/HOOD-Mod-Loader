# Run from the read-only input folder of the Windows Sandbox session.
param([Parameter(Mandatory = $true)][string]$GameDir)

$ErrorActionPreference = 'Stop'
if ($env:USERNAME -ne 'WDAGUtilityAccount' -or $PSScriptRoot -ne 'C:\HoodInput') {
    throw 'Run this script inside the HOOD Windows Sandbox session.'
}
if ($GameDir -notmatch '^[a-zA-Z]:\\') {
    throw 'Specify the local game directory inside Windows Sandbox.'
}
$game = Get-Item -LiteralPath $GameDir
if (-not $game.PSIsContainer -or $game.FullName -like 'C:\HoodInput*') {
    throw 'Specify the local game directory inside Windows Sandbox.'
}
for ($folder = $game; $null -ne $folder; $folder = $folder.Parent) {
    if ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'The game directory must not use links or junctions.'
    }
}
if (-not (Test-Path -LiteralPath (Join-Path $game.FullName 'HOOD.exe') -PathType Leaf)) {
    throw 'Install HOOD through Steam in this session first.'
}
if (Get-Process -Name 'HOOD' -ErrorAction SilentlyContinue) {
    throw 'Close HOOD in the Sandbox before installing mods.'
}
$entries = @('override.cfg', 'hood_modloader', 'mods')
$joinName = 'hood_sandbox_join.json'
$existing = @(Get-ChildItem -LiteralPath $game.FullName -Force |
    Where-Object { $_.Name -in $entries -or $_.Name -eq $joinName })
if ($existing.Count -ne 0) {
    throw 'Use a clean HOOD installation in this Sandbox session.'
}
foreach ($name in $entries) {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $game.FullName -Recurse
}
$joinSource = Join-Path $PSScriptRoot 'join.json'
if (Test-Path -LiteralPath $joinSource -PathType Leaf) {
    Copy-Item -LiteralPath $joinSource -Destination (Join-Path $game.FullName $joinName)
}
Write-Output 'Mods installed in this Sandbox session. Start HOOD from Steam in this session.'
