<#
.SYNOPSIS
    Membuat dan menjalankan VM Ubuntu Server 24.04 baru secara instan dari template VHDX (Differencing Disk + cloud-init).

.EXAMPLE
    .\New-QuickVM.ps1 -Name web01
    .\New-QuickVM.ps1 -Name db01 -MemoryGB 4 -CpuCount 2 -DiskSizeGB 40 -Username admin -Password "PasswordKuat123"
    .\New-QuickVM.ps1 -Name app01 -StaticIP "192.168.1.50/24" -Gateway "192.168.1.1" -DnsServers "1.1.1.1,8.8.8.8"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[a-zA-Z0-9-]+$')]
    [string]$Name,

    [int]$CpuCount = 2,
    [double]$MemoryGB = 2,
    [int]$DiskSizeGB = 20,

    [string]$Username = "ubuntu",
    [string]$Password = "ubuntu123",
    [string]$SshPublicKey = "",

    [string]$SwitchName = "",
    [string]$StaticIP = "",
    [string]$Gateway = "",
    [string]$DnsServers = "1.1.1.1,8.8.8.8",

    [string]$ImageKey = "ubuntu-24.04-server",
    [string]$TemplatePath = "",
    [string]$VMBaseDir = "C:\HyperV\VMs",

    [switch]$NoStart
)

$ErrorActionPreference = "Stop"

# --- Validasi awal ---
if ([string]::IsNullOrWhiteSpace($TemplatePath)) {
    $catalogPath = "C:\HyperV\Templates\images.json"
    $catalog = Get-Content -Path $catalogPath -Raw | ConvertFrom-Json
    $entry = $catalog | Where-Object { $_.Key -eq $ImageKey } | Select-Object -First 1
    if (-not $entry) {
        throw "ImageKey '$ImageKey' tidak ditemukan di $catalogPath"
    }
    $TemplatePath = Join-Path "C:\HyperV\Templates" $entry.File
    if (-not (Test-Path $TemplatePath)) {
        if ($entry.Type -eq "windows" -or [string]::IsNullOrWhiteSpace($entry.Url)) {
            throw "Template Windows '$($entry.Name)' belum tersedia di: $TemplatePath. Gunakan C:\HyperV\Scripts\New-WindowsTemplate.ps1 dengan ISO resmi Windows untuk membuatnya sekali saja."
        }
        Write-Host "Template belum ada, mengunduh '$($entry.Name)'..." -ForegroundColor Yellow
        $downloader = Join-Path $PSScriptRoot "Get-VMTemplate.ps1"
        & $downloader -ImageKey $ImageKey | Out-Null
    }
}
if (-not (Test-Path $TemplatePath)) {
    throw "Template VHDX tidak ditemukan di: $TemplatePath"
}
if (Get-VM -Name $Name -ErrorAction SilentlyContinue) {
    throw "VM dengan nama '$Name' sudah ada di Hyper-V!"
}

# Auto-detect External Switch jika tidak diisi
if ([string]::IsNullOrWhiteSpace($SwitchName)) {
    $sw = Get-VMSwitch | Where-Object { $_.SwitchType -eq 'External' } | Select-Object -First 1
    if (-not $sw) {
        $sw = Get-VMSwitch | Select-Object -First 1
    }
    if (-not $sw) {
        throw "Tidak ditemukan Virtual Switch di Hyper-V."
    }
    $SwitchName = $sw.Name
}

$vmDir = Join-Path $VMBaseDir $Name
$vhdPath = Join-Path $vmDir "$Name.vhdx"
$seedDir = Join-Path $vmDir "seed"
$seedIso = Join-Path $vmDir "seed.iso"

New-Item -ItemType Directory -Path $seedDir -Force | Out-Null

# --- Fungsi pembuat ISO cloud-init (cidata) / config-2 tanpa tools eksternal ---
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

    if (-not ([System.Management.Automation.PSTypeName]'IsoWriter').Type) {
        Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

public static class IsoWriter {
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
    [IsoWriter]::WriteIStreamToFile($istream, $IsoPath)
    [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($istream)
    [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($result)
    [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($fsi)
}

Write-Host "========================================" -ForegroundColor Cyan
Write-Host " Creating Ubuntu VM: $Name" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  CPU      : $CpuCount vCPU"
Write-Host "  RAM      : $MemoryGB GB"
Write-Host "  Disk     : $DiskSizeGB GB (Differencing)"
Write-Host "  Switch   : $SwitchName"
Write-Host "  User     : $Username"
if ($StaticIP) {
    Write-Host "  Network  : Static ($StaticIP, GW $Gateway)"
} else {
    Write-Host "  Network  : DHCP"
}

# 1. Buat Differencing Disk dari template Read-Only
Write-Host "[1/4] Membuat Differencing Disk..." -ForegroundColor Yellow
New-VHD -ParentPath $TemplatePath -Path $vhdPath -Differencing | Out-Null
$vhdInfo = Get-VHD -Path $vhdPath
$targetBytes = [int64]$DiskSizeGB * 1GB
if ($targetBytes -gt $vhdInfo.Size) {
    Resize-VHD -Path $vhdPath -SizeBytes $targetBytes
}

$isFlatcar = ($ImageKey -like 'flatcar-*')
$isWindows = ($ImageKey -like 'windows-*')
$isUbuntuDesktop = ($ImageKey -like 'ubuntu-*-desktop')

# 2. Buat file konfigurasi seed.iso (cloud-init / Flatcar config-2 / Windows unattend)
Write-Host "[2/4] Membuat seed.iso ($(if ($isWindows) { 'Windows unattend' } elseif ($isFlatcar) { 'config-2 / Flatcar' } else { 'cloud-init' }))..." -ForegroundColor Yellow
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

if ($isWindows) {
    $winComputerName = $Name.Substring(0, [Math]::Min(15, $Name.Length))
    $escUser = [System.Security.SecurityElement]::Escape($Username)
    $escPass = [System.Security.SecurityElement]::Escape($Password)
    $netCmdBlock = ""
    $staticIpScript = ""
    if (-not [string]::IsNullOrWhiteSpace($StaticIP)) {
        if ([string]::IsNullOrWhiteSpace($Gateway)) {
            throw "Parameter -Gateway wajib diisi jika memakai -StaticIP."
        }
        $ipParts = $StaticIP -split '/'
        $ipAddr = $ipParts[0].Trim()
        $prefix = if ($ipParts.Count -gt 1) { [int]$ipParts[1].Trim() } else { 24 }
        $dnsArr = ($DnsServers -split ',' | ForEach-Object { "'$($_.Trim())'" } | Where-Object { $_ -ne "''" }) -join ','
        if (-not $dnsArr) { $dnsArr = "'1.1.1.1','8.8.8.8'" }

        $staticIpScript = @"
Start-Transcript -Path 'C:\Windows\Temp\quickdeploy-net.log' -Force | Out-Null
try {
    `$nic = `$null
    for (`$i = 0; `$i -lt 30; `$i++) {
        `$nic = Get-NetAdapter | Where-Object { `$_.Status -eq 'Up' -or `$_.InterfaceDescription -match 'Hyper-V' } | Select-Object -First 1
        if (`$nic) { break }
        Start-Sleep -Seconds 2
    }
    if (`$nic) {
        `$idx = `$nic.ifIndex
        Set-NetIPInterface -InterfaceIndex `$idx -AddressFamily IPv4 -Dhcp Disabled -ErrorAction SilentlyContinue
        Get-NetIPAddress -InterfaceIndex `$idx -AddressFamily IPv4 -ErrorAction SilentlyContinue | Remove-NetIPAddress -Confirm:`$false -ErrorAction SilentlyContinue
        Get-NetRoute -InterfaceIndex `$idx -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Remove-NetRoute -Confirm:`$false -ErrorAction SilentlyContinue
        New-NetIPAddress -InterfaceIndex `$idx -IPAddress '$ipAddr' -PrefixLength $prefix -DefaultGateway '$Gateway' -ErrorAction Stop | Out-Null
        Set-DnsClientServerAddress -InterfaceIndex `$idx -ServerAddresses @($dnsArr) -ErrorAction Stop
        Write-Host "OK: Static IP $ipAddr/$prefix applied on `$(`$nic.Name)"
    } else {
        Write-Host "ERR: No network adapter found."
    }
} catch {
    Write-Host "ERR: `$(`$_.Exception.Message)"
} finally {
    Stop-Transcript | Out-Null
}
"@
        $netCmdBlock = @"
        <SynchronousCommand wcm:action="add">
          <Order>1</Order>
          <CommandLine>powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Windows\Temp\quickdeploy-net.ps1</CommandLine>
          <Description>Apply Static IP</Description>
        </SynchronousCommand>
"@
    }
    $unattendXml = @"
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
  <settings pass="specialize">
    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <ComputerName>$winComputerName</ComputerName>
    </component>
  </settings>
  <settings pass="oobeSystem">
    <component name="Microsoft-Windows-International-Core" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <InputLocale>en-US</InputLocale>
      <SystemLocale>en-US</SystemLocale>
      <UILanguage>en-US</UILanguage>
      <UserLocale>en-US</UserLocale>
    </component>
    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <OOBE>
        <HideEULAPage>true</HideEULAPage>
        <HideLocalAccountScreen>true</HideLocalAccountScreen>
        <HideOEMRegistrationScreen>true</HideOEMRegistrationScreen>
        <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
        <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>
        <ProtectYourPC>3</ProtectYourPC>
      </OOBE>
      <UserAccounts>
        <LocalAccounts>
          <LocalAccount wcm:action="add">
            <Password>
              <Value>$escPass</Value>
              <PlainText>true</PlainText>
            </Password>
            <Description>QuickDeploy Local Admin</Description>
            <DisplayName>$escUser</DisplayName>
            <Group>Administrators</Group>
            <Name>$escUser</Name>
          </LocalAccount>
        </LocalAccounts>
      </UserAccounts>
      <AutoLogon>
        <Password>
          <Value>$escPass</Value>
          <PlainText>true</PlainText>
        </Password>
        <Enabled>true</Enabled>
        <LogonCount>1</LogonCount>
        <Username>$escUser</Username>
      </AutoLogon>
      <FirstLogonCommands>
$netCmdBlock
      </FirstLogonCommands>
    </component>
  </settings>
</unattend>
"@
    [System.IO.File]::WriteAllText((Join-Path $seedDir "unattend.xml"), $unattendXml, $utf8NoBom)

    # Inject unattend.xml directly into C:\Windows\Panther\unattend.xml on the child differencing disk
    # (Sysprepped Windows OOBE reads Panther\unattend.xml, NOT an attached DVD ISO!)
    Write-Host "   Injecting unattend.xml into Differencing Disk (\Windows\Panther\unattend.xml)..." -ForegroundColor Yellow
    $mounted = Mount-VHD -Path $vhdPath -Passthru
    try {
        $diskNum = $mounted.DiskNumber
        $winPart = Get-Partition -DiskNumber $diskNum | Where-Object { $_.Type -eq 'Basic' } | Sort-Object Size -Descending | Select-Object -First 1
        if (-not $winPart) {
            throw "Tidak ditemukan partisi Windows (Basic) di dalam template VHDX."
        }
        $assignedLetter = $false
        if (-not $winPart.DriveLetter) {
            $winPart | Add-PartitionAccessPath -AssignDriveLetter
            $assignedLetter = $true
            $winPart = Get-Partition -DiskNumber $diskNum | Where-Object { $_.PartitionNumber -eq $winPart.PartitionNumber }
        }
        $dl = $winPart.DriveLetter
        $pantherDir = "${dl}:\Windows\Panther"
        New-Item -ItemType Directory -Path $pantherDir -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $pantherDir "unattend.xml"), $unattendXml, $utf8NoBom)
        if (-not [string]::IsNullOrWhiteSpace($staticIpScript)) {
            $tempDir = "${dl}:\Windows\Temp"
            New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $tempDir "quickdeploy-net.ps1"), $staticIpScript, $utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $seedDir "quickdeploy-net.ps1"), $staticIpScript, $utf8NoBom)
        }
        if ($assignedLetter) {
            Remove-PartitionAccessPath -DiskNumber $diskNum -PartitionNumber $winPart.PartitionNumber -AccessPath "${dl}:\" -ErrorAction SilentlyContinue
        }
    } finally {
        Dismount-VHD -Path $vhdPath -ErrorAction SilentlyContinue
    }
} elseif ($isFlatcar) {
    $osLatestDir = Join-Path $seedDir "openstack\latest"
    New-Item -ItemType Directory -Path $osLatestDir -Force | Out-Null

    $sshBlock = ""
    if (-not [string]::IsNullOrWhiteSpace($SshPublicKey)) {
        $sshBlock = @"
ssh_authorized_keys:
  - $SshPublicKey
"@
    }

    $writeFilesBlock = ""
    $restartNetCmd = ""
    if (-not [string]::IsNullOrWhiteSpace($StaticIP)) {
        if ([string]::IsNullOrWhiteSpace($Gateway)) {
            throw "Parameter -Gateway wajib diisi jika memakai -StaticIP."
        }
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
    }

    $flatcarUserData = @"
#cloud-config
hostname: $Name
$sshBlock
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
    [System.IO.File]::WriteAllText((Join-Path $osLatestDir "user_data"), ($flatcarUserData -replace "`r`n", "`n"), $utf8NoBom)
    New-CloudInitIso -SourceDir $seedDir -IsoPath $seedIso -VolumeLabel "config-2"
} else {
    $instanceId = "$Name-$([guid]::NewGuid().ToString('N').Substring(0,8))"
    $metaData = @"
instance-id: $instanceId
local-hostname: $Name
"@

    $sshKeyBlock = ""
    if (-not [string]::IsNullOrWhiteSpace($SshPublicKey)) {
        $sshKeyBlock = @"
    ssh_authorized_keys:
      - $SshPublicKey
"@
    }

    $desktopBlock = ""
    if ($isUbuntuDesktop) {
        $desktopBlock = @"
output:
  all: "| tee -a /var/log/cloud-init-output.log > /dev/tty2"
bootcmd:
  - [ sh, -c, "chvt 2; clear > /dev/tty2; echo '==================================================' > /dev/tty2; echo '  Installing Ubuntu Desktop (GUI) in progress...' > /dev/tty2; echo '  Please wait (~5-10 min). Auto-reboot into GUI.' > /dev/tty2; echo '==================================================' > /dev/tty2" ]
package_update: true
package_upgrade: false
packages:
  - ubuntu-desktop-minimal
runcmd:
  - [ sh, -c, "echo 'Provisioned by Hyper-V QuickDeploy (Ubuntu Desktop)' > /etc/motd" ]
  - [ systemctl, set-default, graphical.target ]
power_state:
  mode: reboot
  message: "Rebooting into Ubuntu Desktop..."
  timeout: 30
"@
    } else {
        $desktopBlock = @"
package_update: false
runcmd:
  - [ sh, -c, "echo 'Provisioned by Hyper-V script' > /etc/motd" ]
"@
    }

    $userData = @"
#cloud-config
hostname: $Name
manage_etc_hosts: true
users:
  - name: $Username
    sudo: ALL=(ALL) NOPASSWD:ALL
    groups: users, admin, sudo
    shell: /bin/bash
    lock_passwd: false
$sshKeyBlock
chpasswd:
  expire: false
  list: |
    ${Username}:${Password}
ssh_pwauth: true
$desktopBlock
"@

    [System.IO.File]::WriteAllText((Join-Path $seedDir "meta-data"), ($metaData -replace "`r`n", "`n"), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $seedDir "user-data"), ($userData -replace "`r`n", "`n"), $utf8NoBom)

    if (-not [string]::IsNullOrWhiteSpace($StaticIP)) {
        if ([string]::IsNullOrWhiteSpace($Gateway)) {
            throw "Parameter -Gateway wajib diisi jika memakai -StaticIP."
        }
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
        [System.IO.File]::WriteAllText((Join-Path $seedDir "network-config"), ($netConfig -replace "`r`n", "`n"), $utf8NoBom)
    }

    New-CloudInitIso -SourceDir $seedDir -IsoPath $seedIso -VolumeLabel "cidata"
}

# 3. Buat VM Generation 2 di Hyper-V
Write-Host "[3/4] Mendaftarkan VM ke Hyper-V..." -ForegroundColor Yellow
$memBytes = [int64]($MemoryGB * 1GB)
New-VM -Name $Name -MemoryStartupBytes $memBytes -Generation 2 -VHDPath $vhdPath -Path $VMBaseDir -SwitchName $SwitchName | Out-Null
Set-VM -Name $Name -ProcessorCount $CpuCount -DynamicMemory -MemoryMinimumBytes ([Math]::Min($memBytes, 512MB)) -MemoryMaximumBytes $memBytes -AutomaticStartAction Nothing -AutomaticStopAction ShutDown
if ($isWindows) {
    Set-VMFirmware -VMName $Name -EnableSecureBoot On -SecureBootTemplate "MicrosoftWindows"
    if ($ImageKey -like 'windows-11*') {
        Set-VMKeyProtector -VMName $Name -NewLocalKeyProtector
        Enable-VMTPM -VMName $Name
    }
} elseif ($isFlatcar) {
    Set-VMFirmware -VMName $Name -EnableSecureBoot Off
} else {
    Set-VMFirmware -VMName $Name -EnableSecureBoot On -SecureBootTemplate "MicrosoftUEFICertificateAuthority"
}
if (-not $isWindows -and (Test-Path $seedIso)) {
    Add-VMDvdDrive -VMName $Name -Path $seedIso | Out-Null
}
Enable-VMIntegrationService -VMName $Name -Name "Guest Service Interface" -ErrorAction SilentlyContinue

# 4. Start VM
if (-not $NoStart) {
    Write-Host "[4/4] Menyalakan VM '$Name'..." -ForegroundColor Yellow
    Start-VM -Name $Name
} else {
    Write-Host "[4/4] Dilewati (-NoStart)." -ForegroundColor Yellow
}

Write-Host ""
Write-Host "SELESAI! VM '$Name' siap digunakan." -ForegroundColor Green
Write-Host "  Folder : $vmDir"
Write-Host "  Login  : $Username / $Password"
Write-Host "  Cek IP : .\List-QuickVMs.ps1 (tunggu ~30-60 detik pada boot pertama)" -ForegroundColor Gray
