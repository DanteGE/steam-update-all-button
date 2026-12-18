# Builds dist\steam-update-all-button-v<version>.zip for a GitHub release.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$version = [regex]::Match((Get-Content (Join-Path $root 'src\SteamUpdateAllButton.ps1') -Raw), "\`$AppVersion\s*=\s*'([^']+)'").Groups[1].Value
if (-not $version) { throw 'AppVersion not found in src\SteamUpdateAllButton.ps1' }

$name  = "steam-update-all-button-v$version"
$dist  = Join-Path $root 'dist'
$zip   = Join-Path $dist "$name.zip"
$files = @(
  'Install.cmd', 'Uninstall.cmd', 'README.md', 'README.de.md', 'LICENSE',
  'docs/screenshot.png', 'src/SteamUpdateAllButton.ps1', 'src/update-all-button.js'
)

New-Item -ItemType Directory -Path $dist -Force | Out-Null
if (Test-Path $zip) { Remove-Item $zip -Force }

# Entries are added one by one with forward slashes: Compress-Archive and ZipFile in Windows
# PowerShell 5.1 write backslashes, which other unzip tools warn about.
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::Open($zip, [IO.Compression.ZipArchiveMode]::Create)
try {
  foreach ($f in $files) {
    $source = Join-Path $root ($f -replace '/', '\')
    [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $source, "$name/$f", [IO.Compression.CompressionLevel]::Optimal)
  }
} finally {
  $archive.Dispose()
}
Write-Host "Built $zip"
