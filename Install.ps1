<#
.SYNOPSIS
    One-click installer for Hyper-V QuickDeploy.
    Copies scripts and template catalog to C:\HyperV, downloads portable qemu-img,
    and creates a Desktop shortcut.
#>
[CmdletBinding()]
param(
    [string]$InstallRoot = "C:\HyperV"
)

$ErrorActionPreference = "Stop"

Write-Host "=== Installing Hyper-V QuickDeploy ===" -ForegroundColor Cyan

# Ensure directories exist
foreach ($dir in @("Scripts", "Templates", "VMs", "ISOs", "Tools\qemu-img")) {
    New-Item -ItemType Directory -Path (Join-Path $InstallRoot $dir) -Force | Out-Null
}

# Copy scripts & catalog
$repoRoot = $PSScriptRoot
Copy-Item -Path (Join-Path $repoRoot "Scripts\*") -Destination (Join-Path $InstallRoot "Scripts") -Force
Copy-Item -Path (Join-Path $repoRoot "Templates\images.json") -Destination (Join-Path $InstallRoot "Templates\images.json") -Force
Write-Host "[OK] Scripts and images.json copied to $InstallRoot" -ForegroundColor Green

# Download portable qemu-img if missing
$qemuExe = Join-Path $InstallRoot "Tools\qemu-img\qemu-img.exe"
if (-not (Test-Path $qemuExe)) {
    Write-Host "[..] Downloading portable qemu-img.exe..." -ForegroundColor Yellow
    $zipPath = Join-Path $InstallRoot "Tools\qemu-img.zip"
    curl.exe -sSL --fail -o $zipPath "https://cloudbase.it/downloads/qemu-img-win-x64-2_3_0.zip"
    Expand-Archive -Path $zipPath -DestinationPath (Join-Path $InstallRoot "Tools\qemu-img") -Force
    Remove-Item $zipPath -Force -ErrorAction SilentlyContinue
    Write-Host "[OK] qemu-img.exe installed." -ForegroundColor Green
} else {
    Write-Host "[OK] qemu-img.exe already present." -ForegroundColor Green
}

# Create Desktop shortcut
$desktop = [Environment]::GetFolderPath("Desktop")
$lnkPath = Join-Path $desktop "Hyper-V QuickDeploy.lnk"
$wsh = New-Object -ComObject WScript.Shell
$sc = $wsh.CreateShortcut($lnkPath)
$sc.TargetPath = "wscript.exe"
$sc.Arguments = "`"$InstallRoot\Scripts\Launch-UbuntuVMManager.vbs`""
$sc.WorkingDirectory = "$InstallRoot\Scripts"
$sc.IconLocation = "C:\Windows\System32\vmconnect.exe,0"
$sc.Description = "Hyper-V QuickDeploy - Rapid VM Deployment (Differencing Disk & Cloud-Init)"
$sc.Save()

Write-Host "[OK] Desktop shortcut created: $lnkPath" -ForegroundColor Green
Write-Host ""
Write-Host "Installation complete! Launch 'Hyper-V QuickDeploy' from your Desktop." -ForegroundColor Cyan
