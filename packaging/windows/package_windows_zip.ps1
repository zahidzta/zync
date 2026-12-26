# Packages the Flutter Windows release bundle into a portable ZIP archive.
param(
  [string]$Version = "",
  [string]$OutDir = "dist"
)

$ErrorActionPreference = "Stop"

$RootDir = Resolve-Path (Join-Path $PSScriptRoot "..\..")

if ([string]::IsNullOrWhiteSpace($Version)) {
  $PubspecPath = Join-Path $RootDir "pubspec.yaml"
  $VersionLine = Select-String -Path $PubspecPath -Pattern '^version:\s*([^\s+]+)' | Select-Object -First 1
  if (-not $VersionLine) {
    throw "Could not read version from $PubspecPath"
  }
  $Version = $VersionLine.Matches[0].Groups[1].Value.Trim()
}

$ReleaseDir = Join-Path $RootDir "build\windows\x64\runner\Release"
$ExePath = Join-Path $ReleaseDir "zync.exe"
if (-not (Test-Path $ExePath)) {
  throw "Windows release executable not found at $ExePath. Run 'flutter build windows --release' first."
}

if (-not [System.IO.Path]::IsPathRooted($OutDir)) {
  $OutDir = Join-Path $RootDir $OutDir
}
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$PackageName = "zync-$Version-windows-x64"
$StageRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("zync_pkg_" + [System.Guid]::NewGuid().ToString("N"))
$StageDir = Join-Path $StageRoot $PackageName
$ZipPath = Join-Path $OutDir "$PackageName.zip"

try {
  New-Item -ItemType Directory -Path $StageDir -Force | Out-Null
  Copy-Item -Path (Join-Path $ReleaseDir "*") -Destination $StageDir -Recurse -Force
  Get-ChildItem -Path $StageDir -Filter "*.lib" -ErrorAction SilentlyContinue | Remove-Item -Force
  if (Test-Path $ZipPath) {
    Remove-Item -Path $ZipPath -Force
  }
  Compress-Archive -Path $StageDir -DestinationPath $ZipPath -Force
  $SizeMb = [Math]::Round((Get-Item $ZipPath).Length / 1MB, 2)
  Write-Output "Built $ZipPath ($SizeMb MB)"
} finally {
  if (Test-Path $StageRoot) {
    Remove-Item -Path $StageRoot -Recurse -Force
  }
}
