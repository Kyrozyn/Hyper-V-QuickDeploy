<#
.SYNOPSIS
    Download dan konversi Ubuntu LTS Cloud Image ke template Hyper-V VHDX (Read-Only).

.EXAMPLE
    .\Get-UbuntuTemplate.ps1 -ImageKey ubuntu-26.04-server
    .\Get-UbuntuTemplate.ps1 -ImageKey ubuntu-22.04-minimal
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ImageKey,

    [string]$CatalogPath = "C:\HyperV\Templates\images.json",
    [string]$TemplatesDir = "C:\HyperV\Templates",
    [string]$QemuImgPath = "C:\HyperV\Tools\qemu-img\qemu-img.exe"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $CatalogPath)) {
    throw "Catalog tidak ditemukan: $CatalogPath"
}
if (-not (Test-Path $QemuImgPath)) {
    throw "qemu-img.exe tidak ditemukan: $QemuImgPath"
}

$catalog = Get-Content -Path $CatalogPath -Raw | ConvertFrom-Json
$entry = $catalog | Where-Object { $_.Key -eq $ImageKey } | Select-Object -First 1
if (-not $entry) {
    throw "ImageKey '$ImageKey' tidak ada di images.json."
}

$vhdxPath = Join-Path $TemplatesDir $entry.File
if (Test-Path $vhdxPath) {
    Write-Host "Template '$($entry.Name)' sudah ada: $vhdxPath" -ForegroundColor Green
    return $vhdxPath
}

$isZip = $entry.Url -match '\.zip$'
$tempFile = Join-Path $TemplatesDir ($(if ($isZip) { "$($entry.Key).zip" } else { "$($entry.Key).img" }))
Write-Host "Downloading $($entry.Name)..." -ForegroundColor Yellow
Write-Host "  URL: $($entry.Url)"
curl.exe -sSL --fail -o $tempFile $entry.Url
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $tempFile)) {
    throw "Gagal download image dari $($entry.Url)"
}

if ($isZip) {
    Write-Host "Extracting Hyper-V VHDX from ZIP..." -ForegroundColor Yellow
    $extDir = Join-Path $TemplatesDir "$($entry.Key)_extract"
    if (Test-Path $extDir) { Remove-Item $extDir -Recurse -Force }
    Expand-Archive -Path $tempFile -DestinationPath $extDir -Force
    $foundVhdx = Get-ChildItem -Path $extDir -Filter "*.vhdx" -Recurse | Select-Object -First 1
    if (-not $foundVhdx) {
        Remove-Item $extDir -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        throw "Tidak ditemukan file .vhdx di dalam arsip ZIP."
    }
    Move-Item -Path $foundVhdx.FullName -Destination $vhdxPath -Force
    Remove-Item $extDir -Recurse -Force -ErrorAction SilentlyContinue
} else {
    Write-Host "Converting to Hyper-V VHDX (dynamic)..." -ForegroundColor Yellow
    & $QemuImgPath convert -f qcow2 -O vhdx -o subformat=dynamic $tempFile $vhdxPath
    if ($LASTEXITCODE -ne 0) {
        Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        throw "qemu-img convert gagal (exit code $LASTEXITCODE)."
    }
}

Set-ItemProperty -Path $vhdxPath -Name IsReadOnly -Value $true
Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
Write-Host "SELESAI: $vhdxPath ($([math]::Round((Get-Item $vhdxPath).Length/1MB, 1)) MB)" -ForegroundColor Green
return $vhdxPath
