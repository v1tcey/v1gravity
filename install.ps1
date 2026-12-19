#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Repo = 'v1tcey/v1gravity'
$ManifestUrl = "https://raw.githubusercontent.com/$Repo/main/version.json?t=$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())"

function Get-V1gRid {
    if ($env:OS -eq 'Windows_NT') {
        $arch = switch ($env:PROCESSOR_ARCHITECTURE) {
            'AMD64' { 'x64' }
            'ARM64' { 'arm64' }
            default { if ([Environment]::Is64BitOperatingSystem) { 'x64' } else { 'x86' } }
        }
        return "win-$arch"
    }
    throw 'This installer currently supports Windows only.'
}

$rid = Get-V1gRid
Write-Host "Installing V1Gravity CLI ($rid)..." -ForegroundColor Cyan

$manifest = Invoke-RestMethod -Uri $ManifestUrl -UseBasicParsing
if ($manifest -is [string]) {
    $manifest = $manifest.TrimStart([char]0xFEFF).Trim() | ConvertFrom-Json
}
$version = $manifest.version
$asset = $manifest.assets.$rid

if (-not $asset -or -not $asset.url -or -not $asset.sha256) {
    throw "No release asset found for platform '$rid' in version.json."
}

$installDir = Join-Path $env:LOCALAPPDATA 'V1Gravity\bin'
$exePath = Join-Path $installDir 'v1g.exe'
$tmpPath = "$exePath.download"

New-Item -ItemType Directory -Path $installDir -Force | Out-Null

Write-Host "Downloading v$version..." -ForegroundColor Gray
Invoke-WebRequest -Uri $asset.url -OutFile $tmpPath -UseBasicParsing

$actualHash = (Get-FileHash -Path $tmpPath -Algorithm SHA256).Hash.ToLowerInvariant()
$expectedHash = $asset.sha256.Trim().ToLowerInvariant()

if ($actualHash -ne $expectedHash) {
    Remove-Item -Path $tmpPath -Force -ErrorAction SilentlyContinue
    throw "SHA-256 verification failed! Expected $expectedHash, got $actualHash."
}

if (Test-Path $exePath) {
    $oldPath = "$exePath.old"
    Remove-Item -Path $oldPath -Force -ErrorAction SilentlyContinue
    Move-Item -Path $exePath -Destination $oldPath -Force
}

Move-Item -Path $tmpPath -Destination $exePath -Force

# Update User PATH idempotently (works in both CMD and PowerShell without admin)
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$segments = @()
if ($userPath) {
    $segments = $userPath -split ';' | Where-Object { $_ -and $_.Trim() -ne '' }
}

if (-not ($segments | Where-Object { $_.TrimEnd('\') -ieq $installDir.TrimEnd('\') })) {
    $newUserPath = (@($segments) + $installDir) -join ';'
    [Environment]::SetEnvironmentVariable('Path', $newUserPath, 'User')
}

if (-not (($env:Path -split ';') | Where-Object { $_.TrimEnd('\') -ieq $installDir.TrimEnd('\') })) {
    $env:Path = "$env:Path;$installDir"
}

Write-Host "V1Gravity CLI v$version installed!" -ForegroundColor Green
Write-Host "Run 'v1g' from any CMD or PowerShell window (restart already open terminals if needed)." -ForegroundColor Gray