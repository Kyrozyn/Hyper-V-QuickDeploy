<#
.SYNOPSIS
    Mengedit konfigurasi VM Hyper-V (Rename, vCPU, RAM, Disk grow, User/Password, dan Static IP / DHCP via seed.iso).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Name,

    [string]$NewName = "",
    [int]$CpuCount = 0,
    [double]$MemoryGB = 0,
    [int]$DiskSizeGB = 0,

    [string]$Username = "",
    [string]$Password = "",

    [switch]$UseStaticIP,
    [string]$StaticIP = "",
    [string]$Gateway = "",
    [string]$DnsServers = "1.1.1.1,8.8.8.8",

    [string]$VMBaseDir = "C:\HyperV\VMs"
)

$ErrorActionPreference = "Stop"
Import-Module Hyper-V -ErrorAction Stop

$vm = Get-VM -Name $Name -ErrorAction SilentlyContinue
if (-not $vm) {
    throw "VM '$Name' tidak ditemukan di Hyper-V."
}

$targetName = if ([string]::IsNullOrWhiteSpace($NewName)) { $Name } else { $NewName.Trim() }
if ($targetName -notmatch '^[a-zA-Z0-9-]+$') {
    throw "VM Name hanya boleh berisi huruf, angka, dan tanda '-'."
}
if ($targetName -ne $Name -and (Get-VM -Name $targetName -ErrorAction SilentlyContinue)) {
    throw "VM dengan nama '$targetName' sudah ada."
}

# Cek perubahan hardware yang wajib saat VM mati (Off)
$needOff = $false
if ($targetName -ne $Name) { $needOff = $true }
if ($CpuCount -gt 0 -and $CpuCount -ne $vm.ProcessorCount) { $needOff = $true }
if ($MemoryGB -gt 0) {
    $targetMemBytes = [int64]($MemoryGB * 1GB)
    $currentMaxBytes = [int64]$vm.MemoryMaximum
    if ($currentMaxBytes -le 0) { $currentMaxBytes = [int64]$vm.MemoryStartup }
    if ([math]::Abs($targetMemBytes - $currentMaxBytes) -gt 16MB) { $needOff = $true }
}

$hdd = $vm | Get-VMHardDiskDrive | Select-Object -First 1
$currentVirtualBytes = 0
if ($hdd -and $hdd.Path -and (Test-Path $hdd.Path)) {
    $vhdInfo = Get-VHD -Path $hdd.Path
    $currentVirtualBytes = [int64]$vhdInfo.Size
    if ($DiskSizeGB -gt 0) {
        $targetDiskBytes = [int64]$DiskSizeGB * 1GB
        if ($targetDiskBytes -gt $currentVirtualBytes) { $needOff = $true }
        elseif ($targetDiskBytes -lt ($currentVirtualBytes - 16MB)) {
            throw "Ukuran disk tidak bisa diperkecil ($([math]::Round($currentVirtualBytes/1GB,1)) GB -> $DiskSizeGB GB). Hanya bisa diperbesar."
        }
    }
}

$hdd = $vm | Get-VMHardDiskDrive | Select-Object -First 1
$vmDir = if ($hdd -and $hdd.Path) { Split-Path -Path $hdd.Path -Parent } elseif ($vm.Path) { $vm.Path } else { Join-Path $VMBaseDir $Name }
$seedDir = Join-Path $vmDir "seed"
$seedIso = Join-Path $vmDir "seed.iso"
$hasSeed = (Test-Path $seedDir)
if ($hasSeed) { $needOff = $true }

if ($needOff -and $vm.State -ne 'Off') {
    throw "VM '$Name' sedang berjalan ($($vm.State)). Silakan Shut Down atau Turn Off dulu sebelum menyimpan perubahan."
}

# Helper pembuat ISO (cidata / config-2)
function New-CloudInitIso {
    param(
        [string]$SourceDir,
        [string]$IsoPath,
        [string]$VolumeLabel = "cidata"
    )
    $fsi = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
    $fsi.VolumeName = $VolumeLabel
    $fsi.FileSystemsToCreate = 3 # ISO9660 + Joliet
    $fsi.Root.AddTree($SourceDir, $false)
    $result = $fsi.CreateResultImage()
    $istream = $result.ImageStream

    if (-not ([System.Management.Automation.PSTypeName]'IsoWriterEdit').Type) {
        Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

public static class IsoWriterEdit {
    public static void WriteIStreamToFile(object comStream, string filePath) {
        IStream stream = (IStream)comStream;
        byte[] buffer = new byte[65536];
        IntPtr bytesReadPtr = Marshal.AllocCoTaskMem(sizeof(int));
        try {
            using (FileStream fs = new FileStream(filePath, FileMode.Create, FileAccess.Write)) {
                while (true) {
                    stream.Read(buffer, buffer.Length, bytesReadPtr);
                    int bytesRead = Marshal.ReadInt32(bytesReadPtr);
                    if (bytesRead <= 0) break;
                    fs.Write(buffer, 0, bytesRead);
                }
            }
        } finally {
            Marshal.FreeCoTaskMem(bytesReadPtr);
        }
    }
}
"@
    }
    [IsoWriterEdit]::WriteIStreamToFile($istream, $IsoPath)
    [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($istream)
    [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($result)
    [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($fsi)
}

# 1. Update CPU & RAM
$setVmParams = @{ Name = $Name }
if ($CpuCount -gt 0) {
    $setVmParams.ProcessorCount = $CpuCount
}
if ($MemoryGB -gt 0) {
    $memBytes = [int64]($MemoryGB * 1GB)
    $setVmParams.DynamicMemory      = $true
    $setVmParams.MemoryStartupBytes = $memBytes
    $setVmParams.MemoryMinimumBytes = [Math]::Min($memBytes, 512MB)
    $setVmParams.MemoryMaximumBytes = $memBytes
}
if ($setVmParams.Count -gt 1) {
    Set-VM @setVmParams
}

# 2. Resize VHDX (hanya grow)
if ($hdd -and $hdd.Path -and (Test-Path $hdd.Path) -and $DiskSizeGB -gt 0) {
    $targetDiskBytes = [int64]$DiskSizeGB * 1GB
    if ($targetDiskBytes -gt $currentVirtualBytes) {
        Resize-VHD -Path $hdd.Path -SizeBytes $targetDiskBytes
    }
}

# 3. Update seed.iso (cloud-init atau Flatcar config-2)
if ($hasSeed) {
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $flatcarUserDataPath = Join-Path $seedDir "openstack\latest\user_data"
    $isFlatcar = (Test-Path $flatcarUserDataPath)

    if (-not [string]::IsNullOrWhiteSpace($Username) -and -not [string]::IsNullOrWhiteSpace($Password)) {
        if ($UseStaticIP) {
            if ([string]::IsNullOrWhiteSpace($StaticIP) -or [string]::IsNullOrWhiteSpace($Gateway)) {
                throw "Static IP dan Gateway wajib diisi jika memilih Use Static IP."
            }
        }

        if ($isFlatcar) {
            $writeFilesBlock = ""
            $restartNetCmd = ""
            if ($UseStaticIP) {
                $dnsLines = ($DnsServers -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | ForEach-Object { "      DNS=$_" }) -join "`n"
                $writeFilesBlock = @"
write_files:
  - path: /etc/systemd/network/00-00-static.network
    permissions: '0644'
    content: |
      [Match]
      Name=eth*
      [Network]
      DHCP=no
      Address=$StaticIP
      Gateway=$Gateway
$dnsLines
"@
                $restartNetCmd = "; systemctl restart systemd-networkd"
            } else {
                $restartNetCmd = "; rm -f /etc/systemd/network/00-00-static.network /etc/systemd/network/00-eth0.network; systemctl restart systemd-networkd"
            }

            $flatcarUserData = @"
#cloud-config
hostname: $targetName
$writeFilesBlock
coreos:
  units:
    - name: set-user-pass.service
      command: start
      content: |
        [Unit]
        Description=Set default user password and apply static network
        [Service]
        Type=oneshot
        ExecStart=/bin/sh -c "id $Username >/dev/null 2>&1 || useradd -m -G sudo,docker $Username; echo '${Username}:${Password}' | chpasswd$restartNetCmd"
"@
            [System.IO.File]::WriteAllText($flatcarUserDataPath, ($flatcarUserData -replace "`r`n", "`n"), $utf8NoBom)
            $volLabel = "config-2"
        } else {
            $instanceId = "$targetName-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            $metaData = @"
instance-id: $instanceId
local-hostname: $targetName
"@
            $userData = @"
#cloud-config
hostname: $targetName
manage_etc_hosts: true
users:
  - name: $Username
    sudo: ALL=(ALL) NOPASSWD:ALL
    groups: users, admin, sudo
    shell: /bin/bash
    lock_passwd: false
chpasswd:
  expire: false
  list: |
    ${Username}:${Password}
ssh_pwauth: true
package_update: false
runcmd:
  - [ sh, -c, "echo 'Provisioned by Hyper-V script' > /etc/motd" ]
"@
            [System.IO.File]::WriteAllText((Join-Path $seedDir "meta-data"), ($metaData -replace "`r`n", "`n"), $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $seedDir "user-data"), ($userData -replace "`r`n", "`n"), $utf8NoBom)

            $netCfgPath = Join-Path $seedDir "network-config"
            if ($UseStaticIP) {
                $dnsList = ($DnsServers -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join ', '
                $netConfig = @"
version: 2
ethernets:
  eth0:
    dhcp4: false
    addresses:
      - $StaticIP
    routes:
      - to: default
        via: $Gateway
    nameservers:
      addresses: [$dnsList]
"@
                [System.IO.File]::WriteAllText($netCfgPath, ($netConfig -replace "`r`n", "`n"), $utf8NoBom)
            } else {
                if (Test-Path $netCfgPath) { Remove-Item $netCfgPath -Force }
            }
            $volLabel = "cidata"
        }

        # Rebuild seed.iso using a fresh unique ISO file (avoids Hyper-V stale ISO cache / object-not-found bugs)
        $stamp = Get-Date -Format "yyyyMMddHHmmssfff"
        $newIso = Join-Path $vmDir "seed_$stamp.iso"
        New-CloudInitIso -SourceDir $seedDir -IsoPath $newIso -VolumeLabel $volLabel

        # Remove old DVD drive(s) and attach fresh one pointing to the new ISO
        $oldDvds = @(Get-VMDvdDrive -VMName $Name -ErrorAction SilentlyContinue)
        foreach ($d in $oldDvds) {
            Remove-VMDvdDrive -VMDvdDrive $d -ErrorAction SilentlyContinue
        }
        Add-VMDvdDrive -VMName $Name -Path $newIso | Out-Null

        # Clean up unused old seed*.iso files
        Get-ChildItem -Path $vmDir -Filter "seed*.iso" -ErrorAction SilentlyContinue | Where-Object { $_.FullName -ne $newIso } | ForEach-Object {
            Remove-Item -Path $_.FullName -Force -ErrorAction SilentlyContinue
        }
    }
}

# 4. Rename VM display name in Hyper-V (keep disk/config folder path untouched so Hyper-V never loses VM references)
if ($targetName -ne $Name) {
    Rename-VM -Name $Name -NewName $targetName
}

Write-Host "VM '$targetName' berhasil diperbarui." -ForegroundColor Green
