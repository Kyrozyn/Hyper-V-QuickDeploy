<#
.SYNOPSIS
    Mematikan dan menghapus VM Ubuntu beserta differencing disk dan seed ISO-nya.

.EXAMPLE
    .\Remove-UbuntuVM.ps1 -Name web01
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true)]
    [string]$Name,
    [string]$VMBaseDir = "C:\HyperV\VMs",
    [switch]$Force
)

$ErrorActionPreference = "Stop"

$vm = Get-VM -Name $Name -ErrorAction SilentlyContinue
if (-not $vm) {
    Write-Warning "VM '$Name' tidak ditemukan di Hyper-V."
    return
}

if (-not $Force) {
    $confirm = Read-Host "Yakin mau hapus VM '$Name' beserta seluruh disk-nya? (y/N)"
    if ($confirm -notin @('y', 'Y', 'yes', 'YES')) {
        Write-Host "Dibatalkan." -ForegroundColor Yellow
        return
    }
}

if ($vm.State -ne 'Off') {
    Write-Host "Mematikan VM '$Name'..." -ForegroundColor Yellow
    Stop-VM -Name $Name -TurnOff -Force | Out-Null
}

Write-Host "Menghapus VM '$Name' dari Hyper-V..." -ForegroundColor Yellow
Remove-VM -Name $Name -Force

$vmDir = Join-Path $VMBaseDir $Name
if (Test-Path $vmDir) {
    Write-Host "Menghapus folder $vmDir..." -ForegroundColor Yellow
    Remove-Item -Path $vmDir -Recurse -Force
}

Write-Host "SELESAI! VM '$Name' telah dihapus." -ForegroundColor Green
