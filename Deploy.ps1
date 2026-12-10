<#
  Single deployment for all addons in this folder.

  .\Deploy.ps1            copy every addon folder into the game's AddOns folder
  .\Deploy.ps1 -Pack      also build dist\WoWAddons.zip (unzip into ...\Interface\AddOns on any PC)
  .\Deploy.ps1 -PackOnly  only build the zip, do not touch the game folder
  .\Deploy.ps1 -WowPath "D:\Games\World of Warcraft\_forever_"   non-default install

  An addon is any sub-folder that contains a .toc file named like the folder.
#>
param(
    [string]$WowPath = "C:\Program Files (x86)\World of Warcraft\_forever_",
    [switch]$Pack,
    [switch]$PackOnly
)
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$addons = Get-ChildItem $root -Directory | Where-Object { Test-Path (Join-Path $_.FullName "$($_.Name).toc") }
if (-not $addons) { throw "No addons found in $root" }
Write-Host "Addons:" ($addons.Name -join ", ")

if (-not $PackOnly) {
    $dest = Join-Path $WowPath "Interface\AddOns"
    if (-not (Test-Path $dest)) { throw "AddOns folder not found: $dest (use -WowPath)" }
    foreach ($a in $addons) {
        $target = Join-Path $dest $a.Name
        New-Item -ItemType Directory -Force $target | Out-Null
        # mirror files, but never delete the game's SavedVariables (they live in WTF, not here)
        Get-ChildItem $a.FullName -File -Recurse | Where-Object { $_.Extension -notin ".bak", ".orig" } | ForEach-Object {
            $rel = $_.FullName.Substring($a.FullName.Length).TrimStart("\")
            $out = Join-Path $target $rel
            New-Item -ItemType Directory -Force (Split-Path $out) | Out-Null
            Copy-Item $_.FullName $out -Force
        }
        Write-Host "  installed $($a.Name) -> $target"
    }
    Write-Host "Done. In game: /reload (full restart if you added image files)."
}

if ($Pack -or $PackOnly) {
    $dist = Join-Path $root "dist"
    New-Item -ItemType Directory -Force $dist | Out-Null
    $zip = Join-Path $dist "WoWAddons.zip"
    if (Test-Path $zip) { Remove-Item $zip -Force }
    Compress-Archive -Path ($addons.FullName) -DestinationPath $zip
    Write-Host "Packed: $zip"
}
