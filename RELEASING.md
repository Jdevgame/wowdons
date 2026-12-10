# Releasing (GitHub Releases)

1. Bump `## Version:` in the changed addon's .toc (e.g. 1.0.0 -> 1.1.0).
2. Build (replace owner/repo with yours):
   `powershell -ExecutionPolicy Bypass -File .\Build-Setup.ps1 -PackageVersion 1.1.0 -Repo owner/repo`
3. On GitHub: Releases -> Draft a new release -> tag `v1.1.0`.
4. Attach these 3 files from `dist\`: `WoWAddons-Setup.exe`, `WoWAddons.zip`, `manifest.json`
   (the names must stay exactly like this, the update check uses `releases/latest/download/<name>`).
5. Publish. Users who run Setup.exe again get the new package; players in game see
   "a newer version is available" when they meet someone on the new version.
