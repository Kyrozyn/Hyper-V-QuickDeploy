<#
.SYNOPSIS
    Menampilkan semua VM Hyper-V beserta status, RAM, CPU, ukuran differencing disk, dan IP address.
#>
$vms = Get-VM | Sort-Object Name
if (-not $vms) {
    Write-Host "Belum ada VM di Hyper-V." -ForegroundColor Yellow
    return
}

$vms | ForEach-Object {
    $vm = $_
    $ips = ($vm | Get-VMNetworkAdapter | Select-Object -ExpandProperty IPAddresses | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' }) -join ', '
    $diskSizeMB = 0
    $vm | Get-VMHardDiskDrive | ForEach-Object {
        if (Test-Path $_.Path) {
            $diskSizeMB += [math]::Round((Get-Item $_.Path).Length / 1MB, 1)
        }
    }
    [PSCustomObject]@{
        Name      = $vm.Name
        State     = $vm.State
        CPU       = $vm.ProcessorCount
        RAM_MB    = [math]::Round($vm.MemoryAssigned / 1MB, 0)
        Disk_MB   = $diskSizeMB
        IPAddress = if ($ips) { $ips } else { "-" }
    }
} | Format-Table -AutoSize
