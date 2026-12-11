<#
  Builds dist\WoWAddons-Setup.exe : one installer for every addon in this folder.
  Also writes dist\manifest.json (publish it together with the zip for update checks).

  .\Build-Setup.ps1 -PackageVersion 1.0.0 [-ManifestUrl https://.../manifest.json] [-ZipUrl https://.../WoWAddons.zip]
#>
param(
    [string]$PackageVersion = "1.0.0",
    [string]$ManifestUrl = "",
    [string]$ZipUrl = "",
    [string]$Repo = ""   # "owner/repo" on GitHub: fills in all URLs below automatically
)
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$dist = Join-Path $root "dist"
New-Item -ItemType Directory -Force $dist | Out-Null

if ($Repo) {
    if (-not $ManifestUrl) { $ManifestUrl = "https://github.com/$Repo/releases/latest/download/manifest.json" }
    if (-not $ZipUrl)      { $ZipUrl      = "https://github.com/$Repo/releases/latest/download/WoWAddons.zip" }
}

# shared file into every addon
$addons = Get-ChildItem $root -Directory | Where-Object { Test-Path (Join-Path $_.FullName "$($_.Name).toc") }
foreach ($a in $addons) {
    Copy-Item (Join-Path $root "_shared\VersionCheck.lua") $a.FullName -Force
    Copy-Item (Join-Path $root "_shared\Lang.lua") $a.FullName -Force
    if ($Repo) {   # point the in-game "newer version" message at the release page
        $toc = Join-Path $a.FullName "$($a.Name).toc"
        $t = [IO.File]::ReadAllText($toc)
        $t = [regex]::Replace($t, '(?m)^## X-Website:.*$', "## X-Website: https://github.com/$Repo/releases/latest")
        [IO.File]::WriteAllText($toc, $t, (New-Object Text.UTF8Encoding $false))
    }
}

# manifest
$versions = @{}
foreach ($a in $addons) {
    $m = Select-String -Path (Join-Path $a.FullName "$($a.Name).toc") -Pattern '^## Version:\s*(.+)$'
    $versions[$a.Name] = $m.Matches[0].Groups[1].Value.Trim()
}
$manifest = [ordered]@{ version = $PackageVersion; built = (Get-Date -Format s); zipUrl = $ZipUrl; addons = $versions }
$manifest | ConvertTo-Json | Set-Content (Join-Path $dist "manifest.json") -Encoding UTF8

# zip with addon folders
$zip = Join-Path $dist "WoWAddons.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path $addons.FullName -DestinationPath $zip

# staging for the exe
$stage = Join-Path $dist "stage"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory $stage | Out-Null
Copy-Item (Join-Path $root "installer\Install.ps1"), (Join-Path $root "installer\Install.cmd"), $zip, (Join-Path $dist "manifest.json") $stage
if ($ManifestUrl) { Set-Content (Join-Path $stage "update.txt") $ManifestUrl -Encoding ASCII }

$exe = Join-Path $dist "WoWAddons-Setup.exe"
if (Test-Path $exe) { Remove-Item $exe -Force }
$files = Get-ChildItem $stage -File
$fileLines = ($files | ForEach-Object { "%FILE$($files.IndexOf($_))%=" }) -join "`r`n"
$decl = ""; $i = 0
foreach ($f in $files) { $decl += "FILE$i=`"$($f.Name)`"`r`n"; $i++ }
$src = ""; $i = 0
foreach ($f in $files) { $src += "%FILE$i%=`r`n"; $i++ }
$sed = @"
[Version]
Class=IEXPRESS
SEDVersion=3
[Options]
PackagePurpose=InstallApp
ShowInstallProgressWindow=1
HideExtractAnimation=1
UseLongFileName=1
InsideCompressed=0
CAB_FixedSize=0
CAB_ResvCodeSigning=0
RebootMode=N
InstallPrompt=%InstallPrompt%
DisplayLicense=%DisplayLicense%
FinishMessage=%FinishMessage%
TargetName=%TargetName%
FriendlyName=%FriendlyName%
AppLaunched=%AppLaunched%
PostInstallCmd=%PostInstallCmd%
AdminQuietInstCmd=%AdminQuietInstCmd%
UserQuietInstCmd=%UserQuietInstCmd%
SourceFiles=SourceFiles
[Strings]
InstallPrompt=
DisplayLicense=
FinishMessage=
TargetName=$exe
FriendlyName=WoW Addons Setup
AppLaunched=cmd /c Install.cmd
PostInstallCmd=<None>
AdminQuietInstCmd=
UserQuietInstCmd=
$decl
[SourceFiles]
SourceFiles0=$stage\
[SourceFiles0]
$src
"@
$sedPath = Join-Path $dist "setup.sed"
Set-Content $sedPath $sed -Encoding ASCII
$p = Start-Process "$env:WINDIR\System32\iexpress.exe" -ArgumentList "/N", $sedPath -Wait -PassThru -WindowStyle Hidden
Start-Sleep 3
if (-not (Test-Path $exe)) { throw "IExpress did not produce the exe (exit $($p.ExitCode))" }
Write-Host "Built: $exe"
Write-Host "Manifest: $(Join-Path $dist 'manifest.json')"
