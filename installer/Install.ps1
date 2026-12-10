<#
  Installs / updates all bundled addons.
  Bundle layout (next to this script): WoWAddons.zip, manifest.json, update.txt (optional)
  update.txt: one line, the https address of the latest manifest.json. When it is set and the
  remote version is newer, the newer zip is downloaded instead of the bundled one.
#>
param([string]$WowPath = "")
$ErrorActionPreference = "Stop"
$here = $PSScriptRoot

function Find-AddOnsFolders {
    $roots = @()
    try {
        $reg = Get-ItemProperty "HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft" -ErrorAction Stop
        if ($reg.InstallPath) { $roots += (Split-Path $reg.InstallPath.TrimEnd("\") -Parent) }
    } catch {}
    $roots += "C:\Program Files (x86)\World of Warcraft", "C:\Program Files\World of Warcraft",
              "D:\World of Warcraft", "D:\Games\World of Warcraft", "C:\Games\World of Warcraft"
    $found = @()
    foreach ($r in ($roots | Select-Object -Unique)) {
        if (-not (Test-Path $r)) { continue }
        Get-ChildItem $r -Directory -Filter "_*" -ErrorAction SilentlyContinue | ForEach-Object {
            $a = Join-Path $_.FullName "Interface\AddOns"
            if (Test-Path $a) { $found += $a }
        }
    }
    $found | Select-Object -Unique
}

function Pick-Target {
    if ($WowPath) { return (Join-Path $WowPath "Interface\AddOns") }
    $list = @(Find-AddOnsFolders)
    if ($list.Count -eq 0) { throw "World of Warcraft AddOns folder not found. Run: Install.cmd -WowPath <path to _forever_>" }
    if ($list.Count -eq 1) { return $list[0] }
    $forever = $list | Where-Object { $_ -like "*_forever_*" } | Select-Object -First 1
    Write-Host "Several game folders found:"
    for ($i = 0; $i -lt $list.Count; $i++) { Write-Host "  [$($i+1)] $($list[$i])" }
    $def = if ($forever) { [array]::IndexOf($list, $forever) + 1 } else { 1 }
    $ans = Read-Host "Install to which one? (Enter = $def)"
    if (-not $ans) { $ans = $def }
    return $list[[int]$ans - 1]
}

# --- decide which zip to use (bundled or newer from the web) ---
$zip = Join-Path $here "WoWAddons.zip"
$bundled = Get-Content (Join-Path $here "manifest.json") -Raw | ConvertFrom-Json
$updFile = Join-Path $here "update.txt"
if (Test-Path $updFile) {
    $url = (Get-Content $updFile -Raw).Trim()
    if ($url -like "https://*") {
        try {
            $remote = Invoke-RestMethod $url -TimeoutSec 10
            if ([version]$remote.version -gt [version]$bundled.version -and $remote.zipUrl -like "https://*") {
                Write-Host "A newer package exists: $($remote.version) (bundled: $($bundled.version))."
                $tmpZip = Join-Path $env:TEMP "WoWAddons-$($remote.version).zip"
                Invoke-WebRequest $remote.zipUrl -OutFile $tmpZip -TimeoutSec 120
                $zip = $tmpZip
                $bundled = $remote
            }
        } catch { Write-Host "Update check skipped: $($_.Exception.Message)" }
    }
}

# --- extract and install ---
$target = Pick-Target
if (-not (Test-Path $target)) { throw "Not found: $target" }
$tmp = Join-Path $env:TEMP ("wowaddons_" + [guid]::NewGuid().ToString("N"))
Expand-Archive $zip $tmp -Force
Write-Host "Installing to $target"
foreach ($d in Get-ChildItem $tmp -Directory) {
    if ($d.Name -notmatch '^[A-Za-z0-9_]+$') { continue }
    if (-not (Test-Path (Join-Path $d.FullName "$($d.Name).toc"))) { continue }
    $dest = Join-Path $target $d.Name
    New-Item -ItemType Directory -Force $dest | Out-Null
    Copy-Item (Join-Path $d.FullName "*") $dest -Recurse -Force
    Write-Host "  + $($d.Name)"
}
Remove-Item $tmp -Recurse -Force
Write-Host "`nDone (package $($bundled.version)). Restart the game or type /reload in game."
