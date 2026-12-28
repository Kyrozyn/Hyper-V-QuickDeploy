<#
.SYNOPSIS
    Membuat VM builder untuk menyiapkan Golden Template Windows 10 Pro / Windows 11 Pro (.vhdx).
    Setelah install Windows selesai di VM builder:
      1) Jalankan di dalam VM: C:\Windows\System32\Sysprep\sysprep.exe /generalize /oobe /shutdown
      2) Setelah VM mati, hapus VM builder (JANGAN hapus file .vhdx di C:\HyperV\Templates\)
      3) Set file .vhdx menjadi Read-Only:
         Set-ItemProperty "C:\HyperV\Templates\windows-11-pro.vhdx" -Name IsReadOnly -Value $true

.EXAMPLE
    .\New-WindowsTemplate.ps1 -Target windows-11-pro -IsoPath "C:\HyperV\ISOs\Win11_Pro.iso"
    .\New-WindowsTemplate.ps1 -Target windows-10-pro -IsoPath "C:\HyperV\ISOs\Win10_Pro.iso"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("windows-10-pro", "windows-11-pro")]
    [string]$Target,

    [Parameter(Mandatory = $true)]
    [string]$IsoPath,

    [int]$CpuCount = 4,
    [double]$MemoryGB = 4,
    [int]$DiskSizeGB = 0,
    [string]$SwitchName = ""
)

$ErrorActionPreference = "Stop"
Import-Module Hyper-V -ErrorAction Stop

if ($DiskSizeGB -le 0) {
    $DiskSizeGB = if ($Target -eq "windows-11-pro") { 60 } else { 40 }
} elseif ($Target -eq "windows-11-pro" -and $DiskSizeGB -lt 52) {
    throw "Windows 11 Setup membutuhkan disk minimal 52 GB (disarankan 60 GB)."
}

if (-not (Test-Path $IsoPath)) {
    throw "File ISO tidak ditemukan: $IsoPath"
}

$templatesDir = "C:\HyperV\Templates"
New-Item -ItemType Directory -Path $templatesDir -Force | Out-Null

$vhdxPath = Join-Path $templatesDir "$Target.vhdx"
$builderName = "TEMPLATE-BUILD-$Target"

if (Get-VM -Name $builderName -ErrorAction SilentlyContinue) {
    throw "VM builder '$builderName' sudah ada."
}
if (Test-Path $vhdxPath) {
    throw "Template '$vhdxPath' sudah ada! Hapus/backup dulu jika ingin membuat ulang."
}

if ([string]::IsNullOrWhiteSpace($SwitchName)) {
    $sw = Get-VMSwitch | Where-Object { $_.SwitchType -eq 'External' } | Select-Object -First 1
    if (-not $sw) { $sw = Get-VMSwitch | Select-Object -First 1 }
    if (-not $sw) { throw "Tidak ditemukan Virtual Switch di Hyper-V." }
    $SwitchName = $sw.Name
}

Write-Host "Membuat dynamic VHDX ($DiskSizeGB GB): $vhdxPath..." -ForegroundColor Yellow
New-VHD -Path $vhdxPath -SizeBytes ([int64]$DiskSizeGB * 1GB) -Dynamic | Out-Null

Write-Host "Membuat VM builder Generation 2: $builderName..." -ForegroundColor Yellow
$memBytes = [int64]($MemoryGB * 1GB)
New-VM -Name $builderName -MemoryStartupBytes $memBytes -Generation 2 -VHDPath $vhdxPath -Path "C:\HyperV\VMs" -SwitchName $SwitchName | Out-Null
Set-VM -Name $builderName -ProcessorCount $CpuCount -DynamicMemory -MemoryMinimumBytes ([Math]::Min($memBytes, 2GB)) -MemoryMaximumBytes $memBytes
Set-VMFirmware -VMName $builderName -EnableSecureBoot On -SecureBootTemplate "MicrosoftWindows"

if ($Target -eq "windows-11-pro") {
    Write-Host "Mengaktifkan vTPM untuk Windows 11..." -ForegroundColor Yellow
    Set-VMKeyProtector -VMName $builderName -NewLocalKeyProtector
    Enable-VMTPM -VMName $builderName
}

$dvd = Add-VMDvdDrive -VMName $builderName -Path $IsoPath -Passthru
Set-VMFirmware -VMName $builderName -FirstBootDevice $dvd

Write-Host "Menyalakan VM builder..." -ForegroundColor Yellow
Start-VM -Name $builderName
Start-Process "vmconnect.exe" -ArgumentList "localhost", "`"$builderName`""

Write-Host ""
Write-Host "LANGKAH SELANJUTNYA:" -ForegroundColor Green
Write-Host "  1. Install Windows Pro seperti biasa di console VM '$builderName'."
Write-Host "  2. (Opsional) Install update/tools dasar yang diinginkan."
Write-Host "  3. Di dalam VM Windows, buka CMD (Admin) dan jalankan:"
Write-Host "     C:\Windows\System32\Sysprep\sysprep.exe /generalize /oobe /shutdown" -ForegroundColor Cyan
Write-Host "  4. Setelah VM mati, jalankan di PowerShell host:"
Write-Host "     Remove-VM -Name '$builderName' -Force" -ForegroundColor Cyan
Write-Host "     Set-ItemProperty -Path '$vhdxPath' -Name IsReadOnly -Value `$true" -ForegroundColor Cyan
Write-Host "  5. Buka Hyper-V QuickDeploy -> template '$Target' akan langsung status Ready!"
