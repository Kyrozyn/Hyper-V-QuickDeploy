<#
.SYNOPSIS
    GUI Manager bergaya klasik Hyper-V Manager (Full Async + Live Download Progress) untuk Ubuntu LTS (CLI) di Hyper-V.
#>
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# Single-instance guard: if already running, bring existing window to front and exit
$script:mutexName = "Local\HyperVQuickDeploy_SingleInstance"
$script:appMutex = $null
try {
    $createdNew = $false
    $script:appMutex = New-Object System.Threading.Mutex($true, $script:mutexName, [ref]$createdNew)
    if (-not $createdNew) {
        try {
            Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class WinActivate {
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr FindWindow(string lpClassName, string lpWindowName);
    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);
}
"@ -ErrorAction SilentlyContinue
            $hwnd = [WinActivate]::FindWindow($null, "Hyper-V QuickDeploy")
            if ($hwnd -ne [IntPtr]::Zero) {
                [void][WinActivate]::ShowWindow($hwnd, 9) # SW_RESTORE
                [void][WinActivate]::SetForegroundWindow($hwnd)
            }
        } catch {}
        exit 0
    }
} catch {}

$scriptDir      = "C:\HyperV\Scripts"
$newVmScript    = Join-Path $scriptDir "New-QuickVM.ps1"
$editVmScript   = Join-Path $scriptDir "Edit-QuickVM.ps1"
$removeVmScript = Join-Path $scriptDir "Remove-QuickVM.ps1"
$catalogPath    = "C:\HyperV\Templates\images.json"
$templatesDir   = "C:\HyperV\Templates"
$qemuImgPath    = "C:\HyperV\Tools\qemu-img\qemu-img.exe"

$imageCatalog = New-Object System.Collections.Generic.List[object]
if (Test-Path $catalogPath) {
    $parsed = Get-Content -Path $catalogPath -Raw | ConvertFrom-Json
    foreach ($item in $parsed) {
        $imageCatalog.Add($item)
    }
}

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Hyper-V QuickDeploy"
        Height="700" Width="1000"
        MinHeight="600" MinWidth="880"
        WindowStartupLocation="CenterScreen"
        Background="#F0F0F0"
        Foreground="#111111"
        FontFamily="Segoe UI"
        FontSize="12">
    <Window.Resources>
        <Style TargetType="Button">
            <Setter Property="Background" Value="#E1E1E1"/>
            <Setter Property="Foreground" Value="#111111"/>
            <Setter Property="BorderBrush" Value="#ADADAD"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="10,5"/>
            <Setter Property="Margin" Value="0,0,0,6"/>
            <Setter Property="HorizontalContentAlignment" Value="Center"/>
            <Setter Property="Cursor" Value="Arrow"/>
        </Style>
        <Style TargetType="TextBox">
            <Setter Property="Background" Value="#FFFFFF"/>
            <Setter Property="Foreground" Value="#111111"/>
            <Setter Property="BorderBrush" Value="#ABADB3"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="4,3"/>
            <Setter Property="Margin" Value="0,0,0,6"/>
        </Style>
        <Style TargetType="ComboBox">
            <Setter Property="Background" Value="#FFFFFF"/>
            <Setter Property="Foreground" Value="#111111"/>
            <Setter Property="BorderBrush" Value="#ABADB3"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="4,3"/>
            <Setter Property="Margin" Value="0,0,0,4"/>
        </Style>
        <Style TargetType="Label">
            <Setter Property="Foreground" Value="#111111"/>
            <Setter Property="Padding" Value="0,2,0,2"/>
        </Style>
        <Style TargetType="GroupBox">
            <Setter Property="BorderBrush" Value="#D0D0D0"/>
            <Setter Property="Foreground" Value="#111111"/>
            <Setter Property="Padding" Value="8"/>
        </Style>
    </Window.Resources>

    <Grid Margin="10">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- Classic Header -->
        <Grid Grid.Row="0" Margin="0,0,0,8">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0" VerticalAlignment="Center">
                <TextBlock Text="Hyper-V QuickDeploy" FontSize="15" FontWeight="SemiBold"/>
                <TextBlock Text="Rapid VM Deployment (Differencing Disk &amp; Cloud-Init) on Hyper-V" FontSize="11" Foreground="#555555"/>
            </StackPanel>
            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                <Button x:Name="BtnTemplates" Content="Templates..." Width="95" Margin="0,0,6,0"/>
                <Button x:Name="BtnRefresh" Content="Refresh" Width="80" Margin="0,0,6,0"/>
                <Button x:Name="BtnOpenHyperV" Content="Hyper-V Manager" Width="120" Margin="0"/>
            </StackPanel>
        </Grid>

        <!-- Main Layout: Left Create Form | Center VM List | Right Actions Pane -->
        <Grid Grid.Row="1">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="285"/>
                <ColumnDefinition Width="10"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="10"/>
                <ColumnDefinition Width="145"/>
            </Grid.ColumnDefinitions>

            <!-- Left: New VM Form -->
            <GroupBox Grid.Column="0" Header="New VM">
                <StackPanel>
                    <Label Content="OS Image:"/>
                    <ComboBox x:Name="CmbOs" DisplayMemberPath="Name" SelectedValuePath="Key"/>
                    <Grid Margin="0,0,0,6">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <TextBlock x:Name="TxtTemplateStatus" Grid.Column="0" Text="-" FontSize="11" Foreground="#555555" VerticalAlignment="Center"/>
                        <Button x:Name="BtnDownloadImg" Grid.Column="1" Content="Download" Padding="8,2" Margin="6,0,0,0" FontSize="11"/>
                    </Grid>

                    <!-- Compact Windows Golden Template Guide (shown only for Windows before finalized) -->
                    <Border x:Name="PanelWinGuide" Background="#FFFFFF" BorderBrush="#D0D0D0" BorderThickness="1" Padding="6" Margin="0,0,0,6" Visibility="Collapsed">
                        <StackPanel>
                            <TextBlock Text="Windows Template Guide:" FontSize="11" FontWeight="SemiBold" Foreground="#222222"/>
                            <TextBlock Text="1) Build ISO   2) Di OOBE tekan Ctrl+Shift+F3 (Audit Mode)" FontSize="10" Foreground="#555555" TextWrapping="Wrap" Margin="0,2,0,1"/>
                            <TextBlock Text="3) Jalankan sysprep (CMD Admin)   4) Klik Finalize" FontSize="10" Foreground="#555555" TextWrapping="Wrap" Margin="0,0,0,4"/>
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBox x:Name="TxtSysprepCmd" Grid.Column="0" IsReadOnly="True" FontSize="10" Padding="3,2" Margin="0" FontFamily="Consolas" Text="C:\Windows\System32\Sysprep\sysprep.exe /generalize /oobe /shutdown"/>
                                <Button x:Name="BtnCopySysprep" Grid.Column="1" Content="Copy" FontSize="10" Padding="6,2" Margin="4,0,0,0"/>
                            </Grid>
                        </StackPanel>
                    </Border>

                    <Label Content="VM Name (Hostname):"/>
                    <TextBox x:Name="TxtName" Text="ubuntu-01"/>

                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="6"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="6"/>
                            <ColumnDefinition Width="*"/>
                        </Grid.ColumnDefinitions>
                        <StackPanel Grid.Column="0">
                            <Label Content="vCPU:"/>
                            <TextBox x:Name="TxtCpu" Text="2"/>
                        </StackPanel>
                        <StackPanel Grid.Column="2">
                            <Label Content="RAM (GB):"/>
                            <TextBox x:Name="TxtRam" Text="2"/>
                        </StackPanel>
                        <StackPanel Grid.Column="4">
                            <Label Content="Disk (GB):"/>
                            <TextBox x:Name="TxtDisk" Text="20"/>
                        </StackPanel>
                    </Grid>

                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="6"/>
                            <ColumnDefinition Width="*"/>
                        </Grid.ColumnDefinitions>
                        <StackPanel Grid.Column="0">
                            <Label Content="Username:"/>
                            <TextBox x:Name="TxtUser" Text="ubuntu"/>
                        </StackPanel>
                        <StackPanel Grid.Column="2">
                            <Label Content="Password:"/>
                            <TextBox x:Name="TxtPass" Text="ubuntu123"/>
                        </StackPanel>
                    </Grid>

                    <CheckBox x:Name="ChkStaticIp" Content="Use Static IP" Margin="0,4,0,4"/>
                    <StackPanel x:Name="PanelStaticIp" IsEnabled="False">
                        <Label Content="IP / Prefix:"/>
                        <TextBox x:Name="TxtStaticIp" Text="192.168.1.50/24"/>
                        <Label Content="Gateway:"/>
                        <TextBox x:Name="TxtGateway" Text="192.168.1.1"/>
                        <Label Content="DNS (comma-separated):"/>
                        <TextBox x:Name="TxtDns" Text="1.1.1.1,8.8.8.8"/>
                    </StackPanel>

                    <Button x:Name="BtnCreate" Content="Create &amp; Start VM" Padding="10,6" Margin="0,10,0,0" FontWeight="SemiBold"/>
                </StackPanel>
            </GroupBox>

            <!-- Center: Virtual Machines List -->
            <GroupBox Grid.Column="2" Header="Virtual Machines" Padding="4">
                <DataGrid x:Name="GridVMs"
                          AutoGenerateColumns="False"
                          IsReadOnly="True"
                          SelectionMode="Single"
                          Background="#FFFFFF"
                          Foreground="#111111"
                          RowBackground="#FFFFFF"
                          AlternatingRowBackground="#F9F9F9"
                          BorderBrush="#C8C8C8"
                          BorderThickness="1"
                          GridLinesVisibility="Horizontal"
                          HorizontalGridLinesBrush="#E8E8E8"
                          HeadersVisibility="Column"
                          CanUserResizeRows="False"
                          RowHeaderWidth="0">
                    <DataGrid.ContextMenu>
                        <ContextMenu x:Name="VmContextMenu">
                            <MenuItem x:Name="MnuConnect" Header="Connect..."/>
                            <MenuItem x:Name="MnuStart" Header="Start"/>
                            <MenuItem x:Name="MnuStop" Header="Shut Down"/>
                            <MenuItem x:Name="MnuForceOff" Header="Turn Off"/>
                            <Separator/>
                            <MenuItem x:Name="MnuEdit" Header="Edit..."/>
                            <MenuItem x:Name="MnuProperties" Header="Properties..."/>
                            <MenuItem x:Name="MnuLocate" Header="Open VM Folder (Locate)"/>
                            <MenuItem x:Name="MnuCopyIp" Header="Copy IP Address"/>
                            <Separator/>
                            <MenuItem x:Name="MnuDelete" Header="Delete..."/>
                        </ContextMenu>
                    </DataGrid.ContextMenu>
                    <DataGrid.Columns>
                        <DataGridTextColumn Header="Name" Binding="{Binding Name}" Width="140"/>
                        <DataGridTextColumn Header="State" Binding="{Binding State}" Width="75"/>
                        <DataGridTextColumn Header="CPU" Binding="{Binding CPU}" Width="45"/>
                        <DataGridTextColumn Header="RAM (MB)" Binding="{Binding RAM_MB}" Width="75"/>
                        <DataGridTextColumn Header="Disk (MB)" Binding="{Binding Disk_MB}" Width="75"/>
                        <DataGridTextColumn Header="IP Address" Binding="{Binding IPAddress}" Width="*"/>
                    </DataGrid.Columns>
                </DataGrid>
            </GroupBox>

            <!-- Right: Actions Pane (like Hyper-V Manager) -->
            <GroupBox Grid.Column="4" Header="Actions">
                <StackPanel>
                    <Button x:Name="BtnConnect" Content="Connect..."/>
                    <Button x:Name="BtnStart" Content="Start"/>
                    <Button x:Name="BtnStop" Content="Shut Down"/>
                    <Button x:Name="BtnForceOff" Content="Turn Off"/>
                    <Separator Margin="0,4,0,8" Background="#D0D0D0"/>
                    <Button x:Name="BtnEdit" Content="Edit..."/>
                    <Button x:Name="BtnDelete" Content="Delete..."/>
                </StackPanel>
            </GroupBox>
        </Grid>

        <!-- Classic Status Bar with Live ProgressBar -->
        <Border Grid.Row="2" Background="#E8E8E8" BorderBrush="#D0D0D0" BorderThickness="0,1,0,0" Padding="6,5" Margin="0,8,0,0">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="220"/>
                </Grid.ColumnDefinitions>
                <TextBlock x:Name="TxtStatus" Grid.Column="0" Text="Ready." FontSize="11" Foreground="#333333" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                <TextBlock x:Name="TxtPercent" Grid.Column="1" Text="" FontSize="11" FontWeight="SemiBold" Foreground="#222222" Margin="8,0,8,0" VerticalAlignment="Center"/>
                <ProgressBar x:Name="PbProgress" Grid.Column="2" Height="14" Minimum="0" Maximum="100" Value="0" Visibility="Collapsed"/>
            </Grid>
        </Border>
    </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [Windows.Markup.XamlReader]::Load($reader)

$btnOpenHyperV     = $window.FindName("BtnOpenHyperV")
$btnTemplates      = $window.FindName("BtnTemplates")
$btnRefresh        = $window.FindName("BtnRefresh")
$btnDownloadImg    = $window.FindName("BtnDownloadImg")
$btnCreate         = $window.FindName("BtnCreate")
$btnStart          = $window.FindName("BtnStart")
$btnStop           = $window.FindName("BtnStop")
$btnForceOff       = $window.FindName("BtnForceOff")
$btnConnect        = $window.FindName("BtnConnect")
$btnEdit           = $window.FindName("BtnEdit")
$btnDelete         = $window.FindName("BtnDelete")

$cmbOs             = $window.FindName("CmbOs")
$txtTemplateStatus = $window.FindName("TxtTemplateStatus")
$panelWinGuide     = $window.FindName("PanelWinGuide")
$txtSysprepCmd     = $window.FindName("TxtSysprepCmd")
$btnCopySysprep    = $window.FindName("BtnCopySysprep")
$txtName           = $window.FindName("TxtName")
$txtCpu            = $window.FindName("TxtCpu")
$txtRam            = $window.FindName("TxtRam")
$txtDisk           = $window.FindName("TxtDisk")
$txtUser           = $window.FindName("TxtUser")
$txtPass           = $window.FindName("TxtPass")
$chkStaticIp       = $window.FindName("ChkStaticIp")
$panelStaticIp     = $window.FindName("PanelStaticIp")
$txtStaticIp       = $window.FindName("TxtStaticIp")
$txtGateway        = $window.FindName("TxtGateway")
$txtDns            = $window.FindName("TxtDns")
$gridVMs           = $window.FindName("GridVMs")
$vmContextMenu     = $window.FindName("VmContextMenu")
$mnuConnect        = $window.FindName("MnuConnect")
$mnuStart          = $window.FindName("MnuStart")
$mnuStop           = $window.FindName("MnuStop")
$mnuForceOff       = $window.FindName("MnuForceOff")
$mnuEdit           = $window.FindName("MnuEdit")
$mnuProperties     = $window.FindName("MnuProperties")
$mnuLocate         = $window.FindName("MnuLocate")
$mnuCopyIp         = $window.FindName("MnuCopyIp")
$mnuDelete         = $window.FindName("MnuDelete")
$txtStatus         = $window.FindName("TxtStatus")
$txtPercent        = $window.FindName("TxtPercent")
$pbProgress        = $window.FindName("PbProgress")

# Shared state for async background job
$script:sync = [hashtable]::Synchronized(@{
    Busy          = $false
    Done          = $false
    Success       = $false
    Percent       = 0
    Indeterminate = $false
    Status        = "Ready."
    Title         = ""
    Message       = ""
    Error         = ""
    Rows          = $null
    NeedRefresh   = $false
})
$script:activeRunspace = $null
$script:activePS       = $null
$script:activeAsync    = $null

function Set-Status([string]$msg) {
    $txtStatus.Text = "[$(Get-Date -Format 'HH:mm:ss')] $msg"
}

function Set-UiBusy([bool]$busy) {
    $btnCreate.IsEnabled   = -not $busy
    $cmbOs.IsEnabled       = -not $busy
    $btnRefresh.IsEnabled   = -not $busy
    $btnTemplates.IsEnabled = -not $busy
    $btnStart.IsEnabled    = -not $busy
    $btnStop.IsEnabled     = -not $busy
    $btnForceOff.IsEnabled = -not $busy
    $btnEdit.IsEnabled     = -not $busy
    $btnDelete.IsEnabled   = -not $busy
    if ($busy) {
        $btnDownloadImg.IsEnabled = $false
        $pbProgress.Visibility = "Visible"
    } else {
        $pbProgress.Visibility = "Collapsed"
        $pbProgress.IsIndeterminate = $false
        $txtPercent.Text = ""
        Update-TemplateStatus
    }
}

function Get-NextVmName([string]$imageKey) {
    $prefix = ($imageKey -replace '\.', '' -replace '-server$', '' -replace '-generic$', '' -replace '-minimal$', '-min')
    if (-not $prefix) { $prefix = "vm" }
    $existing = @()
    if ($gridVMs.Items.Count -gt 0) {
        foreach ($r in $gridVMs.Items) {
            if ($r.Name) { $existing += $r.Name.ToLower() }
        }
    }
    for ($n = 1; $n -le 99; $n++) {
        $candidate = "{0}-{1:D2}" -f $prefix, $n
        if ($existing -notcontains $candidate.ToLower()) {
            return $candidate
        }
    }
    return "$prefix-01"
}

function Set-OsDefaults([string]$imageKey) {
    $txtName.Text = Get-NextVmName $imageKey
    $distro = ($imageKey -split '-')[0]
    if ($distro -eq "flatcar") {
        $txtUser.Text = "core"
        $txtPass.Text = "core123"
        $txtCpu.Text  = "2"
        $txtRam.Text  = "2"
        $txtDisk.Text = "20"
    } elseif ($distro -eq "windows") {
        $txtUser.Text = "admin"
        $txtPass.Text = "Admin123!"
        $txtCpu.Text  = "4"
        $txtRam.Text  = "4"
        $txtDisk.Text = if ($imageKey -like 'windows-11*') { "60" } else { "40" }
    } elseif ($imageKey -like 'ubuntu-*-desktop') {
        $txtUser.Text = "ubuntu"
        $txtPass.Text = "ubuntu123"
        $txtCpu.Text  = "4"
        $txtRam.Text  = "4"
        $txtDisk.Text = "30"
    } else {
        if (-not $distro) { $distro = "user" }
        $txtUser.Text = $distro
        $txtPass.Text = "${distro}123"
        $txtCpu.Text  = "2"
        $txtRam.Text  = "2"
        $txtDisk.Text = "20"
    }
}

function Update-TemplateStatus {
    $sel = $cmbOs.SelectedItem
    if (-not $sel) {
        $txtTemplateStatus.Text = "-"
        $btnDownloadImg.Content = "Download"
        $btnDownloadImg.IsEnabled = $false
        $panelWinGuide.Visibility = "Collapsed"
        return
    }
    $path = Join-Path $templatesDir $sel.File
    $isWin = ($sel.Type -eq "windows" -or [string]::IsNullOrWhiteSpace($sel.Url))
    if (Test-Path $path) {
        $builderName = "TEMPLATE-BUILD-$($sel.Key)"
        $hasBuilder = $false
        if ($isWin -and $gridVMs.Items.Count -gt 0) {
            foreach ($r in $gridVMs.Items) {
                if ($r.Name -eq $builderName) { $hasBuilder = $true; break }
            }
        }
        if ($hasBuilder) {
            $txtTemplateStatus.Text = "Builder exists (sysprep then Finalize)"
            $btnDownloadImg.Content = "Finalize"
            $btnDownloadImg.IsEnabled = (-not $script:sync.Busy)
            $panelWinGuide.Visibility = "Visible"
        } else {
            $mb = [math]::Round((Get-Item $path).Length / 1MB, 0)
            $txtTemplateStatus.Text = "Ready ($mb MB)"
            $btnDownloadImg.Content = "Download"
            $btnDownloadImg.IsEnabled = $false
            $panelWinGuide.Visibility = "Collapsed"
        }
    } elseif ($isWin) {
        $txtTemplateStatus.Text = "No template yet � pick ISO"
        $btnDownloadImg.Content = "Build ISO..."
        $btnDownloadImg.IsEnabled = (-not $script:sync.Busy)
        $panelWinGuide.Visibility = "Visible"
    } else {
        $txtTemplateStatus.Text = "Not downloaded (auto on create)"
        $btnDownloadImg.Content = "Download"
        $btnDownloadImg.IsEnabled = (-not $script:sync.Busy)
        $panelWinGuide.Visibility = "Collapsed"
    }
}

# Helper script text (compiled inside background runspace to avoid cross-runspace scope corruption)
$queryVmsCode = @'
    Import-Module Hyper-V -ErrorAction SilentlyContinue
    $rows = New-Object System.Collections.Generic.List[object]
    $vms = Get-VM -ErrorAction SilentlyContinue | Sort-Object Name
    $neighbors = @()
    try {
        Import-Module NetTCPIP -ErrorAction SilentlyContinue
        $neighbors = @(Get-NetNeighbor -AddressFamily IPv4 -ErrorAction SilentlyContinue)
    } catch { $neighbors = @() }
    foreach ($vm in $vms) {
        $nic = $vm | Get-VMNetworkAdapter -ErrorAction SilentlyContinue | Select-Object -First 1
        # 1) Hyper-V KVP IP (requires hyperv-daemons / integration services inside guest)
        $ips = @()
        if ($nic -and $nic.IPAddresses) {
            $ips = @($nic.IPAddresses | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' })
        }
        # 2) Fallback: Windows ARP cache match by VM MAC address
        if ($ips.Count -eq 0 -and $nic -and $nic.MacAddress -and $neighbors) {
            $macDash = ($nic.MacAddress -replace '(.{2})(?=.)', '$1-').ToUpper()
            $arp = $neighbors | Where-Object { $_.LinkLayerAddress -eq $macDash -and $_.IPAddress -match '^\d+\.\d+\.\d+\.\d+$' -and $_.State -ne 'Unreachable' }
            if ($arp) {
                $ips = @($arp | Select-Object -ExpandProperty IPAddress -Unique)
            }
        }
        # 3) Fallback: Static IP from cloud-init seed\network-config, Flatcar config-2 user_data, or Windows quickdeploy-net.ps1
        if ($ips.Count -eq 0) {
            $hddFirst = $vm | Get-VMHardDiskDrive -ErrorAction SilentlyContinue | Select-Object -First 1
            $vmFolder = if ($hddFirst -and $hddFirst.Path) { Split-Path -Path $hddFirst.Path -Parent } elseif ($vm.Path) { $vm.Path } else { "C:\HyperV\VMs\$($vm.Name)" }
            $netCfg = Join-Path "$vmFolder\seed" "network-config"
            $flatCfg = Join-Path "$vmFolder\seed\openstack\latest" "user_data"
            $winNetCfg = Join-Path "$vmFolder\seed" "quickdeploy-net.ps1"
            $winUnattend = Join-Path "$vmFolder\seed" "unattend.xml"
            if (Test-Path $netCfg) {
                $rawCfg = Get-Content -Path $netCfg -Raw -ErrorAction SilentlyContinue
                $m = [regex]::Match($rawCfg, '-\s*(\d+\.\d+\.\d+\.\d+)/\d+')
                if ($m.Success) { $ips = @("$($m.Groups[1].Value) (cfg)") }
            } elseif (Test-Path $flatCfg) {
                $rawCfg = Get-Content -Path $flatCfg -Raw -ErrorAction SilentlyContinue
                $m = [regex]::Match($rawCfg, 'Address=(\d+\.\d+\.\d+\.\d+)/\d+')
                if ($m.Success) { $ips = @("$($m.Groups[1].Value) (cfg)") }
            } elseif (Test-Path $winNetCfg) {
                $rawCfg = Get-Content -Path $winNetCfg -Raw -ErrorAction SilentlyContinue
                $m = [regex]::Match($rawCfg, "-IPAddress\s+'(\d+\.\d+\.\d+\.\d+)'")
                if ($m.Success) { $ips = @("$($m.Groups[1].Value) (cfg)") }
            } elseif (Test-Path $winUnattend) {
                $rawCfg = Get-Content -Path $winUnattend -Raw -ErrorAction SilentlyContinue
                $m = [regex]::Match($rawCfg, "-IPAddress\s+'(\d+\.\d+\.\d+\.\d+)'")
                if ($m.Success) { $ips = @("$($m.Groups[1].Value) (cfg)") }
            }
        }
        $ipText = if ($ips.Count -gt 0) { $ips -join ', ' } else { "-" }

        $diskMB = 0.0
        foreach ($hdd in ($vm | Get-VMHardDiskDrive -ErrorAction SilentlyContinue)) {
            if ($hdd.Path -and (Test-Path $hdd.Path)) {
                $vhd = Get-VHD -Path $hdd.Path -ErrorAction SilentlyContinue
                if ($vhd -and $vhd.FileSize -gt 0) {
                    $diskMB += [math]::Round($vhd.FileSize / 1MB, 1)
                } else {
                    $diskMB += [math]::Round((Get-Item $hdd.Path).Length / 1MB, 1)
                }
            }
        }
        $rows.Add([PSCustomObject]@{
            Name      = $vm.Name
            State     = $vm.State.ToString()
            CPU       = $vm.ProcessorCount
            RAM_MB    = [math]::Round($vm.MemoryAssigned / 1MB, 0)
            Disk_MB   = [math]::Round($diskMB, 1)
            IPAddress = $ipText
        })
    }
    return $rows
'@

function Start-BackgroundTask {
    param(
        [scriptblock]$ScriptBlock,
        [hashtable]$JobArgs
    )
    if ($script:sync.Busy) { return }

    $script:sync.Busy          = $true
    $script:sync.Done          = $false
    $script:sync.Success       = $false
    $script:sync.Percent       = 0
    $script:sync.Indeterminate = $false
    $script:sync.Status        = "Starting..."
    $script:sync.Title         = ""
    $script:sync.Message       = ""
    $script:sync.Error         = ""
    $script:sync.Rows          = $null

    Set-UiBusy $true
    $pbProgress.Value = 0

    $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    $iss.ImportPSModule(@("Hyper-V", "NetTCPIP"))
    $rs = [runspacefactory]::CreateRunspace($iss)
    $rs.Open()
    $rs.SessionStateProxy.SetVariable("sync", $script:sync)
    $rs.SessionStateProxy.SetVariable("jobArgs", $JobArgs)
    $rs.SessionStateProxy.SetVariable("queryVmsCode", $queryVmsCode)

    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    $bootstrap = "`$queryVmsBlock = [scriptblock]::Create(`$queryVmsCode)`n" + $ScriptBlock.ToString()
    [void]$ps.AddScript($bootstrap)

    $script:activeRunspace = $rs
    $script:activePS = $ps
    $script:activeAsync = $ps.BeginInvoke()
    $script:timer.Start()
}

# Timer polling shared state at ApplicationIdle priority (250 ms) to avoid PowerShell scope collisions
$script:tickBusy = $false
$script:timer = New-Object System.Windows.Threading.DispatcherTimer([System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
$script:timer.Interval = [TimeSpan]::FromMilliseconds(250)
$script:timer.Add_Tick({
    if ($script:tickBusy) { return }
    $script:tickBusy = $true
    try {
        $pbProgress.IsIndeterminate = [bool]$script:sync.Indeterminate
        $pbProgress.Value = [double]$script:sync.Percent
        $txtStatus.Text = "[$(Get-Date -Format 'HH:mm:ss')] $($script:sync.Status)"
        if ($script:sync.Indeterminate) {
            $txtPercent.Text = ""
        } else {
            $txtPercent.Text = "$([int]$script:sync.Percent)%"
        }

        if ($script:sync.Done) {
            $script:timer.Stop()
            try {
                if ($script:activePS) { $script:activePS.EndInvoke($script:activeAsync) | Out-Null; $script:activePS.Dispose() }
                if ($script:activeRunspace) { $script:activeRunspace.Close(); $script:activeRunspace.Dispose() }
            } catch {}
            $script:activePS = $null
            $script:activeRunspace = $null
            $script:activeAsync = $null

            $wasSuccess = $script:sync.Success
            $rows       = $script:sync.Rows
            $statusMsg  = $script:sync.Status
            $title      = $script:sync.Title
            $msg        = $script:sync.Message
            $err        = $script:sync.Error

            $script:sync.Busy = $false
            $script:sync.Done = $false

            if ($rows -ne $null) {
                $selectedName = if ($gridVMs.SelectedItem) { $gridVMs.SelectedItem.Name } else { $null }
                $gridVMs.Items.Clear()
                foreach ($r in $rows) {
                    if ($r -ne $null) {
                        [void]$gridVMs.Items.Add($r)
                    }
                }
                if ($selectedName) {
                    foreach ($r in $gridVMs.Items) {
                        if ($r.Name -eq $selectedName) { $gridVMs.SelectedItem = $r; break }
                    }
                }
            }

            Set-UiBusy $false

            if ($wasSuccess) {
                if ($title -eq "Hyper-V QuickDeploy" -and $cmbOs.SelectedItem) {
                    $txtName.Text = Get-NextVmName $cmbOs.SelectedItem.Key
                }
                Set-Status $statusMsg
                if ($msg) {
                    [System.Windows.MessageBox]::Show($msg, $title, "OK", "Information") | Out-Null
                }
            } else {
                Set-Status "Failed: $err"
                if ($err) {
                    [System.Windows.MessageBox]::Show($err, $(if ($title) { $title } else { "Error" }), "OK", "Error") | Out-Null
                }
            }
        }
    } catch {
        try {
            Add-Content -Path "C:\HyperV\Scripts\quickdeploy-error.log" -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] Tick error: $($_.Exception.Message)`r`n"
        } catch {}
    } finally {
        $script:tickBusy = $false
    }
})

# Async Refresh
function Start-AsyncRefresh {
    Start-BackgroundTask -JobArgs @{} -ScriptBlock {
        $ErrorActionPreference = "Stop"
        try {
            $sync.Indeterminate = $true
            $sync.Status = "Refreshing VM list..."
            $list = New-Object System.Collections.Generic.List[object]
            foreach ($item in (& $queryVmsBlock)) {
                if ($item -ne $null) { $list.Add($item) }
            }
            $sync.Rows = $list
            $sync.Status = "Loaded $($list.Count) VM(s)."
            $sync.Success = $true
        } catch {
            $sync.Success = $false
            $sync.Title = "Refresh Failed"
            $sync.Error = $_.Exception.Message
        } finally {
            $sync.Done = $true
        }
    }
}

# Async Download / Create VM
$createOrDownloadWorker = {
    $ErrorActionPreference = "Stop"
    try {
        $entry        = $jobArgs.Entry
        $templatesDir = $jobArgs.TemplatesDir
        $qemuImgPath  = $jobArgs.QemuImgPath
        $newVmScript  = $jobArgs.NewVmScript
        $vmParams     = $jobArgs.VmParams
        $doCreateVm   = [bool]$jobArgs.DoCreateVm

        $vhdxPath = Join-Path $templatesDir $entry.File
        if (-not (Test-Path $vhdxPath)) {
            if ($entry.Type -eq "windows" -or [string]::IsNullOrWhiteSpace($entry.Url)) {
                throw "Windows template '$($entry.Name)' not found at:`n$vhdxPath`n`nPut your official Windows ISO in C:\HyperV\ISOs\ and run:`nC:\HyperV\Scripts\New-WindowsTemplate.ps1 -Target $($entry.Key) -IsoPath C:\HyperV\ISOs\<your-file>.iso"
            }
            $isZip = $entry.Url -match '\.zip$'
            $tempFile = Join-Path $templatesDir ($(if ($isZip) { "$($entry.Key).zip" } else { "$($entry.Key).img" }))
            if (Test-Path $tempFile) { Remove-Item $tempFile -Force -ErrorAction SilentlyContinue }

            $sync.Indeterminate = $false
            $sync.Percent = 0
            $sync.Status = "Connecting to download $($entry.Name)..."

            $req = [System.Net.HttpWebRequest]::Create($entry.Url)
            $req.AllowAutoRedirect = $true
            $req.Timeout = 30000
            $resp = $req.GetResponse()
            $totalBytes = [int64]$resp.ContentLength
            $totalMB = if ($totalBytes -gt 0) { [math]::Round($totalBytes / 1MB, 1) } else { 0 }

            $inStream = $resp.GetResponseStream()
            $outStream = [System.IO.File]::Create($tempFile)
            $buffer = New-Object byte[] 65536
            [int64]$downloaded = 0
            $sw = [System.Diagnostics.Stopwatch]::StartNew()

            try {
                while (($read = $inStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                    $outStream.Write($buffer, 0, $read)
                    $downloaded += $read
                    if ($sw.ElapsedMilliseconds -ge 150) {
                        $dlMB = [math]::Round($downloaded / 1MB, 1)
                        if ($totalBytes -gt 0) {
                            $pct = [math]::Min(99, [math]::Floor(($downloaded * 100.0) / $totalBytes))
                            $remMB = [math]::Max(0, [math]::Round(($totalBytes - $downloaded) / 1MB, 1))
                            $sync.Percent = $pct
                            $sync.Status = "Downloading $($entry.Name): $dlMB / $totalMB MB ($remMB MB left)"
                        } else {
                            $sync.Indeterminate = $true
                            $sync.Status = "Downloading $($entry.Name): $dlMB MB..."
                        }
                        $sw.Restart()
                    }
                }
            } finally {
                $outStream.Close()
                $inStream.Close()
                $resp.Close()
            }

            $sync.Indeterminate = $true
            $sync.Percent = 100
            if ($isZip) {
                $sync.Status = "Extracting Hyper-V VHDX for $($entry.Name)..."
                $extDir = Join-Path $templatesDir "$($entry.Key)_extract"
                if (Test-Path $extDir) { Remove-Item $extDir -Recurse -Force }
                Expand-Archive -Path $tempFile -DestinationPath $extDir -Force
                $foundVhdx = Get-ChildItem -Path $extDir -Filter "*.vhdx" -Recurse | Select-Object -First 1
                if (-not $foundVhdx) {
                    Remove-Item $extDir -Recurse -Force -ErrorAction SilentlyContinue
                    Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
                    throw "No .vhdx file found inside downloaded ZIP archive."
                }
                Move-Item -Path $foundVhdx.FullName -Destination $vhdxPath -Force
                Remove-Item $extDir -Recurse -Force -ErrorAction SilentlyContinue
            } else {
                $sync.Status = "Converting $($entry.Name) to Hyper-V VHDX..."
                & $qemuImgPath convert -f qcow2 -O vhdx -o subformat=dynamic $tempFile $vhdxPath
                if ($LASTEXITCODE -ne 0) {
                    Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
                    throw "qemu-img convert failed (exit code $LASTEXITCODE)."
                }
            }
            Set-ItemProperty -Path $vhdxPath -Name IsReadOnly -Value $true
            Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        }

        if ($doCreateVm) {
            $sync.Indeterminate = $true
            $sync.Status = "Creating & starting VM '$($vmParams.Name)'..."
            & $newVmScript @vmParams | Out-Null
            $list = New-Object System.Collections.Generic.List[object]
            foreach ($item in (& $queryVmsBlock)) {
                if ($item -ne $null) { $list.Add($item) }
            }
            $sync.Rows = $list
            $sync.Indeterminate = $false
            $sync.Percent = 100
            $sync.Status = "VM '$($vmParams.Name)' created and started."
            $sync.Title = "Hyper-V QuickDeploy"
            $sync.Message = "VM '$($vmParams.Name)' ($($entry.Name)) created and started.`n`nLogin: $($vmParams.Username) / $($vmParams.Password)`nWait ~30-60 seconds then click Refresh to see its IP."
        } else {
            $sync.Indeterminate = $false
            $sync.Percent = 100
            $sync.Status = "Template '$($entry.Name)' ready."
            $sync.Title = "Download Complete"
            $sync.Message = "Template '$($entry.Name)' downloaded and ready."
        }

        $sync.Success = $true
    } catch {
        $sync.Success = $false
        $sync.Title = "Operation Failed"
        $sync.Error = $_.Exception.Message
    } finally {
        $sync.Done = $true
    }
}

# Async VM action worker (Start / Shut Down / Turn Off / Delete)
$vmActionWorker = {
    $ErrorActionPreference = "Stop"
    try {
        $action   = $jobArgs.Action
        $vmName   = $jobArgs.Name
        $rmScript = $jobArgs.RemoveScript

        $sync.Indeterminate = $true
        switch ($action) {
            "Start" {
                $sync.Status = "Starting VM '$vmName'..."
                Start-VM -Name $vmName -ErrorAction Stop
                $sync.Status = "Started '$vmName'."
            }
            "Shutdown" {
                $sync.Status = "Shutting down VM '$vmName'..."
                Stop-VM -Name $vmName -ErrorAction Stop
                $sync.Status = "Shut down completed for '$vmName'."
            }
            "TurnOff" {
                $sync.Status = "Turning off VM '$vmName'..."
                Stop-VM -Name $vmName -TurnOff -Force -ErrorAction Stop
                $sync.Status = "Turned off '$vmName'."
            }
            "Delete" {
                $sync.Status = "Deleting VM '$vmName' and disk files..."
                & $rmScript -Name $vmName -Force | Out-Null
                $sync.Status = "Deleted '$vmName'."
            }
            "Edit" {
                $ep = $jobArgs.EditParams
                $sync.Status = "Updating VM '$vmName'..."
                & $jobArgs.EditScript @ep | Out-Null
                $newN = if ($ep.NewName) { $ep.NewName } else { $vmName }
                $sync.Status = "Updated VM '$newN'."
                $sync.Title = "Hyper-V QuickDeploy"
                $sync.Message = "VM '$newN' updated successfully.`n`nNote: User/password & static IP changes are applied via seed.iso (cloud-init / config-2)."
            }
        }
        $list = New-Object System.Collections.Generic.List[object]
        foreach ($item in (& $queryVmsBlock)) {
            if ($item -ne $null) { $list.Add($item) }
        }
        $sync.Rows = $list
        $sync.Success = $true
    } catch {
        $sync.Success = $false
        $sync.Title = "VM Action Failed"
        $sync.Error = $_.Exception.Message
    } finally {
        $sync.Done = $true
    }
}

# Populate OS dropdown (default to Ubuntu 24.04 LTS Server)
$cmbOs.Items.Clear()
foreach ($img in $imageCatalog) {
    [void]$cmbOs.Items.Add($img)
}
$defaultIdx = 0
for ($i = 0; $i -lt $imageCatalog.Count; $i++) {
    if ($imageCatalog[$i].Key -eq 'ubuntu-24.04-server') {
        $defaultIdx = $i
        break
    }
}
if ($cmbOs.Items.Count -gt 0) {
    $cmbOs.SelectedIndex = $defaultIdx
    Set-OsDefaults $cmbOs.SelectedItem.Key
}

$cmbOs.Add_SelectionChanged({
    Update-TemplateStatus
    if ($cmbOs.SelectedItem) {
        Set-OsDefaults $cmbOs.SelectedItem.Key
    }
})
$chkStaticIp.Add_Checked({ $panelStaticIp.IsEnabled = $true })
$chkStaticIp.Add_Unchecked({ $panelStaticIp.IsEnabled = $false })

$btnRefresh.Add_Click({
    Update-TemplateStatus
    Start-AsyncRefresh
})

$btnCopySysprep.Add_Click({
    try {
        [System.Windows.Clipboard]::SetText($txtSysprepCmd.Text)
        Set-Status "Copied sysprep command to clipboard."
    } catch {}
})

$btnOpenHyperV.Add_Click({
    Start-Process "virtmgmt.msc"
    if (-not $script:sync.Busy) { Set-Status "Opened Hyper-V Manager." }
})

$btnTemplates.Add_Click({
    if ($script:sync.Busy) { return }

    [xml]$tplXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Template Manager"
        Height="460" Width="760"
        MinHeight="380" MinWidth="680"
        WindowStartupLocation="CenterOwner"
        Background="#F0F0F0"
        Foreground="#111111"
        FontFamily="Segoe UI"
        FontSize="12">
    <Window.Resources>
        <Style TargetType="Button">
            <Setter Property="Background" Value="#E1E1E1"/>
            <Setter Property="Foreground" Value="#111111"/>
            <Setter Property="BorderBrush" Value="#ADADAD"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="10,5"/>
            <Setter Property="Margin" Value="0,0,6,0"/>
        </Style>
    </Window.Resources>
    <Grid Margin="12">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <StackPanel Grid.Row="0" Margin="0,0,0,8">
            <TextBlock Text="Template Manager" FontSize="14" FontWeight="SemiBold"/>
            <TextBlock Text="Manage cached Linux cloud images and Windows Golden Templates (C:\HyperV\Templates)" FontSize="11" Foreground="#555555"/>
        </StackPanel>
        <DataGrid Grid.Row="1" x:Name="TGrid"
                  AutoGenerateColumns="False"
                  IsReadOnly="True"
                  SelectionMode="Single"
                  Background="#FFFFFF"
                  Foreground="#111111"
                  RowBackground="#FFFFFF"
                  AlternatingRowBackground="#F9F9F9"
                  BorderBrush="#C8C8C8"
                  BorderThickness="1"
                  GridLinesVisibility="Horizontal"
                  HorizontalGridLinesBrush="#E8E8E8"
                  HeadersVisibility="Column"
                  CanUserResizeRows="False"
                  RowHeaderWidth="0">
            <DataGrid.Columns>
                <DataGridTextColumn Header="OS Template" Binding="{Binding Name}" Width="245"/>
                <DataGridTextColumn Header="Type" Binding="{Binding Type}" Width="65"/>
                <DataGridTextColumn Header="Status" Binding="{Binding Status}" Width="110"/>
                <DataGridTextColumn Header="Size (MB)" Binding="{Binding SizeMB}" Width="75"/>
                <DataGridTextColumn Header="VMs Using" Binding="{Binding UsedBy}" Width="75"/>
                <DataGridTextColumn Header="File" Binding="{Binding File}" Width="*"/>
            </DataGrid.Columns>
        </DataGrid>
        <Grid Grid.Row="2" Margin="0,10,0,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0" Orientation="Horizontal">
                <Button x:Name="TBtnBuild" Content="Download / Build ISO..."/>
                <Button x:Name="TBtnFinalize" Content="Finalize"/>
                <Button x:Name="TBtnDelete" Content="Delete Template"/>
                <Button x:Name="TBtnOpenDir" Content="Open Folder" Margin="0"/>
            </StackPanel>
            <Button x:Name="TBtnClose" Grid.Column="1" Content="Close" Width="75" Margin="0"/>
        </Grid>
    </Grid>
</Window>
"@

    $tReader = New-Object System.Xml.XmlNodeReader $tplXaml
    $tWin = [Windows.Markup.XamlReader]::Load($tReader)
    $tWin.Owner = $window

    $tGrid        = $tWin.FindName("TGrid")
    $tBtnBuild    = $tWin.FindName("TBtnBuild")
    $tBtnFinalize = $tWin.FindName("TBtnFinalize")
    $tBtnDelete   = $tWin.FindName("TBtnDelete")
    $tBtnOpenDir  = $tWin.FindName("TBtnOpenDir")
    $tBtnClose    = $tWin.FindName("TBtnClose")

    $refreshTplGrid = {
        $allVms = @(Get-VM -ErrorAction SilentlyContinue)
        $parentCounts = @{}
        foreach ($v in $allVms) {
            foreach ($hdd in ($v | Get-VMHardDiskDrive -ErrorAction SilentlyContinue)) {
                if ($hdd.Path -and (Test-Path $hdd.Path)) {
                    try {
                        $vh = Get-VHD -Path $hdd.Path -ErrorAction Stop
                        if ($vh.ParentPath) {
                            $k = $vh.ParentPath.ToLower()
                            if ($parentCounts.ContainsKey($k)) { $parentCounts[$k]++ } else { $parentCounts[$k] = 1 }
                        }
                    } catch {}
                }
            }
        }
        $tGrid.Items.Clear()
        foreach ($entry in $imageCatalog) {
            $p = Join-Path $templatesDir $entry.File
            $isWin = ($entry.Type -eq "windows" -or [string]::IsNullOrWhiteSpace($entry.Url))
            $builderName = "TEMPLATE-BUILD-$($entry.Key)"
            $hasBuilder = [bool]($allVms | Where-Object { $_.Name -eq $builderName })
            $exists = (Test-Path $p)
            $usedBy = 0
            if ($exists -and $parentCounts.ContainsKey($p.ToLower())) {
                $usedBy = $parentCounts[$p.ToLower()]
            }
            $sizeMB = if ($exists) { [math]::Round((Get-Item $p).Length / 1MB, 0) } else { "-" }
            $status = if ($hasBuilder) {
                "Builder Exists"
            } elseif ($exists) {
                "Ready"
            } elseif ($isWin) {
                "No Template"
            } else {
                "Not Downloaded"
            }
            [void]$tGrid.Items.Add([PSCustomObject]@{
                Key        = $entry.Key
                Name       = $entry.Name
                Type       = if ($isWin) { "Windows" } else { "Linux" }
                Status     = $status
                SizeMB     = $sizeMB
                UsedBy     = $usedBy
                File       = $entry.File
                FullPath   = $p
                IsWin      = $isWin
                HasBuilder = $hasBuilder
                Exists     = $exists
            })
        }
    }

    $updateTplButtons = {
        $sel = $tGrid.SelectedItem
        if (-not $sel) {
            $tBtnBuild.IsEnabled = $false
            $tBtnFinalize.IsEnabled = $false
            $tBtnDelete.IsEnabled = $false
            return
        }
        $tBtnBuild.Content = if ($sel.IsWin) { "Build ISO..." } else { "Download" }
        $tBtnBuild.IsEnabled = (-not $sel.Exists -and -not $sel.HasBuilder)
        $tBtnFinalize.IsEnabled = ($sel.IsWin -and $sel.HasBuilder)
        $tBtnDelete.IsEnabled = ($sel.Exists -or $sel.HasBuilder)
    }

    $tGrid.Add_SelectionChanged($updateTplButtons)
    $tBtnOpenDir.Add_Click({ Start-Process "explorer.exe" -ArgumentList $templatesDir })
    $tBtnClose.Add_Click({ $tWin.Close() })

    $tBtnBuild.Add_Click({
        $sel = $tGrid.SelectedItem
        if (-not $sel) { return }
        for ($i = 0; $i -lt $cmbOs.Items.Count; $i++) {
            if ($cmbOs.Items[$i].Key -eq $sel.Key) { $cmbOs.SelectedIndex = $i; break }
        }
        $tWin.Close()
        $btnDownloadImg.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    })

    $tBtnFinalize.Add_Click({
        $sel = $tGrid.SelectedItem
        if (-not $sel) { return }
        for ($i = 0; $i -lt $cmbOs.Items.Count; $i++) {
            if ($cmbOs.Items[$i].Key -eq $sel.Key) { $cmbOs.SelectedIndex = $i; break }
        }
        $tWin.Close()
        $btnDownloadImg.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    })

    $tBtnDelete.Add_Click({
        $sel = $tGrid.SelectedItem
        if (-not $sel) { return }
        if ($sel.UsedBy -gt 0) {
            $warn = [System.Windows.MessageBox]::Show("WARNING: $($sel.UsedBy) existing VM(s) depend on '$($sel.File)' as a Differencing Disk parent!`nDeleting it will break those VMs.`n`nDelete anyway?", "Template In Use", "YesNo", "Warning")
            if ($warn -ne "Yes") { return }
        } else {
            $confirm = [System.Windows.MessageBox]::Show("Delete template '$($sel.Name)' ($($sel.File))?$(if ($sel.HasBuilder) { "`nThis will also remove builder VM 'TEMPLATE-BUILD-$($sel.Key)'." })", "Confirm Delete Template", "YesNo", "Question")
            if ($confirm -ne "Yes") { return }
        }
        try {
            if ($sel.HasBuilder) {
                $bName = "TEMPLATE-BUILD-$($sel.Key)"
                $bVm = Get-VM -Name $bName -ErrorAction SilentlyContinue
                if ($bVm) {
                    if ($bVm.State -ne 'Off') { Stop-VM -Name $bName -TurnOff -Force -ErrorAction SilentlyContinue }
                    Remove-VM -Name $bName -Force -ErrorAction Stop
                }
            }
            if (Test-Path $sel.FullPath) {
                Set-ItemProperty -Path $sel.FullPath -Name IsReadOnly -Value $false -ErrorAction SilentlyContinue
                Remove-Item -Path $sel.FullPath -Force -ErrorAction Stop
            }
            & $refreshTplGrid
            & $updateTplButtons
            Update-TemplateStatus
            Start-AsyncRefresh
        } catch {
            [System.Windows.MessageBox]::Show("Failed to delete template: $($_.Exception.Message)", "Delete Failed", "OK", "Error") | Out-Null
        }
    })

    & $refreshTplGrid
    & $updateTplButtons
    [void]$tWin.ShowDialog()
    Update-TemplateStatus
})

$btnDownloadImg.Add_Click({
    $selImg = $cmbOs.SelectedItem
    if (-not $selImg -or $script:sync.Busy) { return }

    $isWin = ($selImg.Type -eq "windows" -or [string]::IsNullOrWhiteSpace($selImg.Url))
    if ($isWin) {
        $builderName = "TEMPLATE-BUILD-$($selImg.Key)"
        $templateVhdx = Join-Path $templatesDir $selImg.File

        if ($btnDownloadImg.Content -eq "Finalize") {
            $bVm = Get-VM -Name $builderName -ErrorAction SilentlyContinue
            if (-not $bVm) {
                Update-TemplateStatus
                return
            }
            if ($bVm.State -ne 'Off') {
                [System.Windows.MessageBox]::Show("VM '$builderName' is still $($bVm.State).`n`nInside Windows, run:`nsysprep /generalize /oobe /shutdown`nand wait until it is Off before clicking Finalize.", "Builder Still Running", "OK", "Warning") | Out-Null
                return
            }
            $ans = [System.Windows.MessageBox]::Show("Finalize template '$($selImg.Name)'?`nThis removes builder VM '$builderName' and marks '$($selImg.File)' as Read-Only.", "Confirm Finalize", "YesNo", "Question")
            if ($ans -ne "Yes") { return }

            Start-BackgroundTask -JobArgs @{ BuilderName = $builderName; VhdxPath = $templateVhdx; Label = $selImg.Name } -ScriptBlock {
                $ErrorActionPreference = "Stop"
                try {
                    $sync.Indeterminate = $true
                    $sync.Status = "Finalizing template '$($jobArgs.Label)'..."
                    Remove-VM -Name $jobArgs.BuilderName -Force -ErrorAction Stop
                    if (Test-Path $jobArgs.VhdxPath) {
                        Set-ItemProperty -Path $jobArgs.VhdxPath -Name IsReadOnly -Value $true
                    }
                    $list = New-Object System.Collections.Generic.List[object]
                    foreach ($item in (& $queryVmsBlock)) {
                        if ($item -ne $null) { $list.Add($item) }
                    }
                    $sync.Rows = $list
                    $sync.Status = "Template '$($jobArgs.Label)' is Ready!"
                    $sync.Title = "Hyper-V QuickDeploy"
                    $sync.Message = "Template '$($jobArgs.Label)' finalized and set Read-Only.`nYou can now create VMs instantly!"
                    $sync.Success = $true
                } catch {
                    $sync.Success = $false
                    $sync.Title = "Finalize Failed"
                    $sync.Error = $_.Exception.Message
                } finally {
                    $sync.Done = $true
                }
            }
            return
        }

        # Open File Dialog to select Windows ISO
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = "Select Windows ISO for $($selImg.Name)"
        $dlg.Filter = "ISO Images (*.iso)|*.iso|All Files (*.*)|*.*"
        $dlg.InitialDirectory = if (Test-Path "C:\HyperV\ISOs") { "C:\HyperV\ISOs" } else { [Environment]::GetFolderPath("Desktop") }
        if ($dlg.ShowDialog() -ne $true) { return }
        $isoPath = $dlg.FileName

        $minBuildDisk = if ($selImg.Key -like 'windows-11*') { 60 } else { 32 }
        $cpu = 4; $ram = 4; $disk = $minBuildDisk
        try {
            $cpu = [Math]::Max(2, [int]$txtCpu.Text)
            $ram = [Math]::Max(2, [double]$txtRam.Text)
            $disk = [Math]::Max($minBuildDisk, [int]$txtDisk.Text)
        } catch {}

        Start-BackgroundTask -JobArgs @{
            Target = $selImg.Key
            IsoPath = $isoPath
            Cpu = $cpu
            Ram = $ram
            Disk = $disk
            BuilderScript = (Join-Path $scriptDir "New-WindowsTemplate.ps1")
            Label = $selImg.Name
            BuilderName = $builderName
        } -ScriptBlock {
            $ErrorActionPreference = "Stop"
            try {
                $sync.Indeterminate = $true
                $sync.Status = "Creating Windows builder VM for $($jobArgs.Label)..."
                & $jobArgs.BuilderScript -Target $jobArgs.Target -IsoPath $jobArgs.IsoPath -CpuCount $jobArgs.Cpu -MemoryGB $jobArgs.Ram -DiskSizeGB $jobArgs.Disk | Out-Null
                $list = New-Object System.Collections.Generic.List[object]
                foreach ($item in (& $queryVmsBlock)) {
                    if ($item -ne $null) { $list.Add($item) }
                }
                $sync.Rows = $list
                $sync.Status = "Builder VM '$($jobArgs.BuilderName)' started."
                $sync.Title = "Windows Template Builder"
                $sync.Message = "Builder VM '$($jobArgs.BuilderName)' is running!`n`n1. Install Windows Pro in the VM console.`n2. Inside Windows, run CMD (Admin):`n   C:\Windows\System32\Sysprep\sysprep.exe /generalize /oobe /shutdown`n3. Once VM is Off, select '$($jobArgs.Label)' and click 'Finalize'."
                $sync.Success = $true
            } catch {
                $sync.Success = $false
                $sync.Title = "Build Failed"
                $sync.Error = $_.Exception.Message
            } finally {
                $sync.Done = $true
            }
        }
        return
    }

    Start-BackgroundTask -ScriptBlock $createOrDownloadWorker -JobArgs @{
        Entry        = $selImg
        TemplatesDir = $templatesDir
        QemuImgPath  = $qemuImgPath
        NewVmScript  = $newVmScript
        VmParams     = $null
        DoCreateVm   = $false
    }
})

$btnCreate.Add_Click({
    if ($script:sync.Busy) { return }
    $selImg = $cmbOs.SelectedItem
    if (-not $selImg) {
        [System.Windows.MessageBox]::Show("Please select an OS image.", "Validation", "OK", "Warning") | Out-Null
        return
    }
    $name = $txtName.Text.Trim()
    if (-not ($name -match '^[a-zA-Z0-9-]+$')) {
        [System.Windows.MessageBox]::Show("VM Name may only contain letters, numbers, and '-'.", "Validation", "OK", "Warning") | Out-Null
        return
    }
    try {
        $cpu = [int]$txtCpu.Text
        $ram = [double]$txtRam.Text
        $disk = [int]$txtDisk.Text
    } catch {
        [System.Windows.MessageBox]::Show("vCPU, RAM, and Disk must be numeric.", "Validation", "OK", "Warning") | Out-Null
        return
    }
    if ($cpu -lt 1) {
        [System.Windows.MessageBox]::Show("vCPU must be at least 1.", "Validation", "OK", "Warning") | Out-Null
        return
    }
    if ($ram -le 0) {
        [System.Windows.MessageBox]::Show("RAM (GB) must be greater than 0.", "Validation", "OK", "Warning") | Out-Null
        return
    }
    $tplCheckPath = Join-Path $templatesDir $selImg.File
    if (Test-Path $tplCheckPath) {
        try {
            $tplVhd = Get-VHD -Path $tplCheckPath -ErrorAction Stop
            $minDiskGB = [int][math]::Ceiling($tplVhd.Size / 1GB)
            if ($disk -lt $minDiskGB) {
                [System.Windows.MessageBox]::Show("Disk size ($disk GB) is smaller than the template minimum ($minDiskGB GB).`nPlease enter at least $minDiskGB GB.", "Validation", "OK", "Warning") | Out-Null
                return
            }
        } catch {}
    } elseif ($selImg.Type -eq "windows") {
        $minWinDisk = if ($selImg.Key -like 'windows-11*') { 60 } else { 32 }
        if ($disk -lt $minWinDisk) {
            [System.Windows.MessageBox]::Show("$($selImg.Name) requires at least $minWinDisk GB disk.", "Validation", "OK", "Warning") | Out-Null
            return
        }
    }

    $params = @{
        Name       = $name
        ImageKey   = $selImg.Key
        CpuCount   = $cpu
        MemoryGB   = $ram
        DiskSizeGB = $disk
        Username   = $txtUser.Text.Trim()
        Password   = $txtPass.Text
    }
    if ($chkStaticIp.IsChecked -eq $true) {
        $params.StaticIP   = $txtStaticIp.Text.Trim()
        $params.Gateway    = $txtGateway.Text.Trim()
        $params.DnsServers = $txtDns.Text.Trim()
    }

    Start-BackgroundTask -ScriptBlock $createOrDownloadWorker -JobArgs @{
        Entry        = $selImg
        TemplatesDir = $templatesDir
        QemuImgPath  = $qemuImgPath
        NewVmScript  = $newVmScript
        VmParams     = $params
        DoCreateVm   = $true
    }
})

$btnStart.Add_Click({
    $sel = $gridVMs.SelectedItem
    if (-not $sel -or $script:sync.Busy) { return }
    Start-BackgroundTask -ScriptBlock $vmActionWorker -JobArgs @{
        Action       = "Start"
        Name         = $sel.Name
        RemoveScript = $removeVmScript
    }
})

$btnStop.Add_Click({
    $sel = $gridVMs.SelectedItem
    if (-not $sel -or $script:sync.Busy) { return }
    Start-BackgroundTask -ScriptBlock $vmActionWorker -JobArgs @{
        Action       = "Shutdown"
        Name         = $sel.Name
        RemoveScript = $removeVmScript
    }
})

$btnForceOff.Add_Click({
    $sel = $gridVMs.SelectedItem
    if (-not $sel -or $script:sync.Busy) { return }
    Start-BackgroundTask -ScriptBlock $vmActionWorker -JobArgs @{
        Action       = "TurnOff"
        Name         = $sel.Name
        RemoveScript = $removeVmScript
    }
})

$btnConnect.Add_Click({
    $sel = $gridVMs.SelectedItem
    if (-not $sel) { return }
    Start-Process "vmconnect.exe" -ArgumentList "localhost", "`"$($sel.Name)`""
    if (-not $script:sync.Busy) { Set-Status "Opened console for '$($sel.Name)'." }
})

$btnEdit.Add_Click({
    $sel = $gridVMs.SelectedItem
    if (-not $sel -or $script:sync.Busy) { return }
    $vmName = $sel.Name

    # Baca konfigurasi VM saat ini untuk mengisi form Edit
    try {
        $vmObj = Get-VM -Name $vmName -ErrorAction Stop
    } catch {
        Set-Status "Error reading VM '$vmName': $($_.Exception.Message)"
        return
    }
    $curCpu = [int]$vmObj.ProcessorCount
    $curRamBytes = [int64]$vmObj.MemoryMaximum
    if ($curRamBytes -le 0) { $curRamBytes = [int64]$vmObj.MemoryStartup }
    $curRamGB = [math]::Round($curRamBytes / 1GB, 1)
    $curDiskGB = 20
    $hdd = $vmObj | Get-VMHardDiskDrive | Select-Object -First 1
    if ($hdd -and $hdd.Path -and (Test-Path $hdd.Path)) {
        $vhd = Get-VHD -Path $hdd.Path -ErrorAction SilentlyContinue
        if ($vhd) { $curDiskGB = [int][math]::Ceiling($vhd.Size / 1GB) }
    }

    $curUser = ""
    $curPass = ""
    $curUseStatic = $false
    $curIp = "192.168.1.50/24"
    $curGw = "192.168.1.1"
    $curDns = "1.1.1.1,8.8.8.8"

    $vmFolder = if ($hdd -and $hdd.Path) { Split-Path -Path $hdd.Path -Parent } elseif ($vmObj.Path) { $vmObj.Path } else { "C:\HyperV\VMs\$vmName" }
    $seedDir = Join-Path $vmFolder "seed"
    $flatCfg = Join-Path $seedDir "openstack\latest\user_data"
    $udCfg   = Join-Path $seedDir "user-data"
    $netCfg  = Join-Path $seedDir "network-config"
    if (Test-Path $flatCfg) {
        $raw = Get-Content $flatCfg -Raw -ErrorAction SilentlyContinue
        $mu = [regex]::Match($raw, "echo '([^:]+):([^']+)' \| chpasswd")
        if ($mu.Success) { $curUser = $mu.Groups[1].Value; $curPass = $mu.Groups[2].Value }
        $mi = [regex]::Match($raw, 'Address=(\d+\.\d+\.\d+\.\d+/\d+)')
        $mg = [regex]::Match($raw, 'Gateway=(\d+\.\d+\.\d+\.\d+)')
        $md = [regex]::Matches($raw, 'DNS=(\d+\.\d+\.\d+\.\d+)')
        if ($mi.Success) { $curUseStatic = $true; $curIp = $mi.Groups[1].Value }
        if ($mg.Success) { $curGw = $mg.Groups[1].Value }
        if ($md.Count -gt 0) { $curDns = ($md | ForEach-Object { $_.Groups[1].Value }) -join ',' }
    } else {
        if (Test-Path $udCfg) {
            $raw = Get-Content $udCfg -Raw -ErrorAction SilentlyContinue
            $mu = [regex]::Match($raw, '-\s*name:\s*(\S+)')
            $mp = [regex]::Match($raw, "list:\s*\|\s*\r?\n\s*[^:]+:([^\r\n]+)")
            if ($mu.Success) { $curUser = $mu.Groups[1].Value }
            if ($mp.Success) { $curPass = $mp.Groups[1].Value.Trim() }
        }
        if (Test-Path $netCfg) {
            $raw = Get-Content $netCfg -Raw -ErrorAction SilentlyContinue
            $mi = [regex]::Match($raw, '-\s*(\d+\.\d+\.\d+\.\d+/\d+)')
            $mg = [regex]::Match($raw, 'via:\s*(\d+\.\d+\.\d+\.\d+)')
            $md = [regex]::Match($raw, 'addresses:\s*\[([^\]]+)\]')
            if ($mi.Success) { $curUseStatic = $true; $curIp = $mi.Groups[1].Value }
            if ($mg.Success) { $curGw = $mg.Groups[1].Value }
            if ($md.Success) { $curDns = ($md.Groups[1].Value -replace '\s+', '') }
        }
    }

    [xml]$editXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Edit Virtual Machine - $vmName"
        Height="455" Width="340"
        WindowStartupLocation="CenterOwner"
        ResizeMode="NoResize"
        Background="#F0F0F0"
        Foreground="#111111"
        FontFamily="Segoe UI"
        FontSize="12">
    <Window.Resources>
        <Style TargetType="Button">
            <Setter Property="Background" Value="#E1E1E1"/>
            <Setter Property="Foreground" Value="#111111"/>
            <Setter Property="BorderBrush" Value="#ADADAD"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="12,5"/>
        </Style>
        <Style TargetType="TextBox">
            <Setter Property="Background" Value="#FFFFFF"/>
            <Setter Property="Foreground" Value="#111111"/>
            <Setter Property="BorderBrush" Value="#ABADB3"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="4,3"/>
            <Setter Property="Margin" Value="0,0,0,6"/>
        </Style>
        <Style TargetType="Label">
            <Setter Property="Padding" Value="0,2,0,2"/>
        </Style>
    </Window.Resources>
    <Grid Margin="12">
        <Grid.RowDefinitions>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <StackPanel Grid.Row="0">
            <Label Content="VM Name (Hostname):"/>
            <TextBox x:Name="ETxtName"/>
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="6"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="6"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0">
                    <Label Content="vCPU:"/>
                    <TextBox x:Name="ETxtCpu"/>
                </StackPanel>
                <StackPanel Grid.Column="2">
                    <Label Content="RAM (GB):"/>
                    <TextBox x:Name="ETxtRam"/>
                </StackPanel>
                <StackPanel Grid.Column="4">
                    <Label Content="Disk (GB):"/>
                    <TextBox x:Name="ETxtDisk"/>
                </StackPanel>
            </Grid>
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="6"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0">
                    <Label Content="Username:"/>
                    <TextBox x:Name="ETxtUser"/>
                </StackPanel>
                <StackPanel Grid.Column="2">
                    <Label Content="Password:"/>
                    <TextBox x:Name="ETxtPass"/>
                </StackPanel>
            </Grid>
            <CheckBox x:Name="EChkStatic" Content="Use Static IP" Margin="0,4,0,4"/>
            <StackPanel x:Name="EPanelStatic">
                <Label Content="IP / Prefix:"/>
                <TextBox x:Name="ETxtIp"/>
                <Label Content="Gateway:"/>
                <TextBox x:Name="ETxtGw"/>
                <Label Content="DNS (comma-separated):"/>
                <TextBox x:Name="ETxtDns"/>
            </StackPanel>
            <TextBlock Text="Note: VM must be Off to save changes. Disk can only be increased." FontSize="11" Foreground="#555555" TextWrapping="Wrap" Margin="0,4,0,0"/>
        </StackPanel>
        <StackPanel Grid.Row="1" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,12,0,0">
            <Button x:Name="EBtnSave" Content="Save Changes" Width="105" Margin="0,0,8,0" FontWeight="SemiBold"/>
            <Button x:Name="EBtnCancel" Content="Cancel" Width="75"/>
        </StackPanel>
    </Grid>
</Window>
"@
    $eReader = New-Object System.Xml.XmlNodeReader $editXaml
    $eWin = [Windows.Markup.XamlReader]::Load($eReader)
    $eWin.Owner = $window

    $eTxtName   = $eWin.FindName("ETxtName")
    $eTxtCpu    = $eWin.FindName("ETxtCpu")
    $eTxtRam    = $eWin.FindName("ETxtRam")
    $eTxtDisk   = $eWin.FindName("ETxtDisk")
    $eTxtUser   = $eWin.FindName("ETxtUser")
    $eTxtPass   = $eWin.FindName("ETxtPass")
    $eChkStatic = $eWin.FindName("EChkStatic")
    $ePanelStat = $eWin.FindName("EPanelStatic")
    $eTxtIp     = $eWin.FindName("ETxtIp")
    $eTxtGw     = $eWin.FindName("ETxtGw")
    $eTxtDns    = $eWin.FindName("ETxtDns")
    $eBtnSave   = $eWin.FindName("EBtnSave")
    $eBtnCancel = $eWin.FindName("EBtnCancel")

    $eTxtName.Text = $vmName
    $eTxtCpu.Text  = "$curCpu"
    $eTxtRam.Text  = "$curRamGB"
    $eTxtDisk.Text = "$curDiskGB"
    $eTxtUser.Text = $curUser
    $eTxtPass.Text = $curPass
    $eChkStatic.IsChecked = $curUseStatic
    $ePanelStat.IsEnabled = $curUseStatic
    $eTxtIp.Text   = $curIp
    $eTxtGw.Text   = $curGw
    $eTxtDns.Text  = $curDns

    $eChkStatic.Add_Checked({ $ePanelStat.IsEnabled = $true })
    $eChkStatic.Add_Unchecked({ $ePanelStat.IsEnabled = $false })
    $eBtnCancel.Add_Click({ $eWin.Close() })

    $script:editPayload = $null
    $eBtnSave.Add_Click({
        $newN = $eTxtName.Text.Trim()
        if (-not ($newN -match '^[a-zA-Z0-9-]+$')) {
            [System.Windows.MessageBox]::Show("VM Name may only contain letters, numbers, and '-'.", "Validation", "OK", "Warning") | Out-Null
            return
        }
        try {
            $ecpu = [int]$eTxtCpu.Text
            $eram = [double]$eTxtRam.Text
            $edisk = [int]$eTxtDisk.Text
        } catch {
            [System.Windows.MessageBox]::Show("vCPU, RAM, and Disk must be numeric.", "Validation", "OK", "Warning") | Out-Null
            return
        }
        if ($ecpu -lt 1) {
            [System.Windows.MessageBox]::Show("vCPU must be at least 1.", "Validation", "OK", "Warning") | Out-Null
            return
        }
        if ($eram -le 0) {
            [System.Windows.MessageBox]::Show("RAM (GB) must be greater than 0.", "Validation", "OK", "Warning") | Out-Null
            return
        }
        if ($edisk -lt $curDiskGB) {
            [System.Windows.MessageBox]::Show("Disk size cannot be reduced ($curDiskGB GB -> $edisk GB). Disk can only be increased.", "Validation", "OK", "Warning") | Out-Null
            return
        }
        $ep = @{
            Name       = $vmName
            NewName    = $newN
            CpuCount   = $ecpu
            MemoryGB   = $eram
            DiskSizeGB = $edisk
            Username   = $eTxtUser.Text.Trim()
            Password   = $eTxtPass.Text
        }
        if ($eChkStatic.IsChecked -eq $true) {
            $ep.UseStaticIP = $true
            $ep.StaticIP    = $eTxtIp.Text.Trim()
            $ep.Gateway     = $eTxtGw.Text.Trim()
            $ep.DnsServers  = $eTxtDns.Text.Trim()
        }
        $script:editPayload = $ep
        $eWin.DialogResult = $true
        $eWin.Close()
    })

    $saved = $eWin.ShowDialog()
    if ($saved -eq $true -and $script:editPayload) {
        Start-BackgroundTask -ScriptBlock $vmActionWorker -JobArgs @{
            Action       = "Edit"
            Name         = $vmName
            EditScript   = $editVmScript
            EditParams   = $script:editPayload
            RemoveScript = $removeVmScript
        }
    }
})

$btnDelete.Add_Click({
    $sel = $gridVMs.SelectedItem
    if (-not $sel -or $script:sync.Busy) { return }
    $ans = [System.Windows.MessageBox]::Show("Delete VM '$($sel.Name)' and its disk files?", "Confirm Delete", "YesNo", "Warning")
    if ($ans -ne "Yes") { return }
    Start-BackgroundTask -ScriptBlock $vmActionWorker -JobArgs @{
        Action       = "Delete"
        Name         = $sel.Name
        RemoveScript = $removeVmScript
    }
})

# Helper: open VM folder in Explorer
function Open-SelectedVmFolder {
    $sel = $gridVMs.SelectedItem
    if (-not $sel) { return }
    try {
        $vmObj = Get-VM -Name $sel.Name -ErrorAction Stop
        $hdd = $vmObj | Get-VMHardDiskDrive -ErrorAction SilentlyContinue | Select-Object -First 1
        $folder = if ($hdd -and $hdd.Path) { Split-Path -Path $hdd.Path -Parent } elseif ($vmObj.Path) { $vmObj.Path } else { "C:\HyperV\VMs\$($sel.Name)" }
        if (Test-Path $folder) {
            Start-Process "explorer.exe" -ArgumentList $folder
            if (-not $script:sync.Busy) { Set-Status "Opened folder: $folder" }
        } else {
            [System.Windows.MessageBox]::Show("Folder not found:`n$folder", "Locate VM Folder", "OK", "Warning") | Out-Null
        }
    } catch {
        [System.Windows.MessageBox]::Show("Failed to locate VM folder: $($_.Exception.Message)", "Error", "OK", "Error") | Out-Null
    }
}

# Helper: show classic VM Properties dialog
function Show-SelectedVmProperties {
    $sel = $gridVMs.SelectedItem
    if (-not $sel) { return }
    try {
        $vmObj = Get-VM -Name $sel.Name -ErrorAction Stop
    } catch {
        [System.Windows.MessageBox]::Show("Failed to read VM properties: $($_.Exception.Message)", "Error", "OK", "Error") | Out-Null
        return
    }
    $hdd = $vmObj | Get-VMHardDiskDrive -ErrorAction SilentlyContinue | Select-Object -First 1
    $dvd = $vmObj | Get-VMDvdDrive -ErrorAction SilentlyContinue | Select-Object -First 1
    $nic = $vmObj | Get-VMNetworkAdapter -ErrorAction SilentlyContinue | Select-Object -First 1

    $vmFolder = if ($hdd -and $hdd.Path) { Split-Path -Path $hdd.Path -Parent } elseif ($vmObj.Path) { $vmObj.Path } else { "-" }
    $vhdPath  = if ($hdd -and $hdd.Path) { $hdd.Path } else { "-" }
    $parentPath = "-"
    $virtSizeGB = "-"
    $actualMB = "-"
    if ($hdd -and $hdd.Path -and (Test-Path $hdd.Path)) {
        try {
            $vh = Get-VHD -Path $hdd.Path -ErrorAction Stop
            $parentPath = if ($vh.ParentPath) { $vh.ParentPath } else { "(Standalone)" }
            $virtSizeGB = "$([math]::Round($vh.Size / 1GB, 1)) GB"
            $actualMB   = "$([math]::Round($vh.FileSize / 1MB, 1)) MB"
        } catch {}
    }
    $macFmt = if ($nic -and $nic.MacAddress) { ($nic.MacAddress -replace '(.{2})(?=.)', '$1:').ToUpper() } else { "-" }
    $swName = if ($nic -and $nic.SwitchName) { $nic.SwitchName } else { "-" }
    $dvdPath = if ($dvd -and $dvd.Path) { $dvd.Path } else { "(None)" }
    $memInfo = "Startup $([math]::Round($vmObj.MemoryStartup/1MB)) MB / Min $([math]::Round($vmObj.MemoryMinimum/1MB)) MB / Max $([math]::Round($vmObj.MemoryMaximum/1MB)) MB"

    [xml]$propXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Properties - $($vmObj.Name)"
        Height="430" Width="540"
        WindowStartupLocation="CenterOwner"
        ResizeMode="NoResize"
        Background="#F0F0F0"
        Foreground="#111111"
        FontFamily="Segoe UI"
        FontSize="12">
    <Grid Margin="12">
        <Grid.RowDefinitions>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <Border Grid.Row="0" Background="#FFFFFF" BorderBrush="#C8C8C8" BorderThickness="1" Padding="10">
            <ScrollViewer VerticalScrollBarVisibility="Auto">
                <TextBox x:Name="PTxtInfo" IsReadOnly="True" BorderThickness="0" Background="Transparent" FontFamily="Consolas" FontSize="11.5" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"/>
            </ScrollViewer>
        </Border>
        <StackPanel Grid.Row="1" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,10,0,0">
            <Button x:Name="PBtnOpenDir" Content="Open Folder" Padding="10,4" Margin="0,0,6,0" Background="#E1E1E1" BorderBrush="#ADADAD" BorderThickness="1"/>
            <Button x:Name="PBtnCopyIp" Content="Copy IP" Padding="10,4" Margin="0,0,6,0" Background="#E1E1E1" BorderBrush="#ADADAD" BorderThickness="1"/>
            <Button x:Name="PBtnClose" Content="Close" Width="75" Padding="10,4" Background="#E1E1E1" BorderBrush="#ADADAD" BorderThickness="1"/>
        </StackPanel>
    </Grid>
</Window>
"@
    $pReader = New-Object System.Xml.XmlNodeReader $propXaml
    $pWin = [Windows.Markup.XamlReader]::Load($pReader)
    $pWin.Owner = $window
    $pTxt = $pWin.FindName("PTxtInfo")
    $pBtnDir = $pWin.FindName("PBtnOpenDir")
    $pBtnIp = $pWin.FindName("PBtnCopyIp")
    $pBtnClose = $pWin.FindName("PBtnClose")

    $pTxt.Text = @"
VM Name       : $($vmObj.Name)
VM ID         : $($vmObj.Id)
State         : $($vmObj.State)
Generation    : Gen $($vmObj.Generation)
Created       : $($vmObj.CreationTime)
Uptime        : $($vmObj.Uptime)

CPU           : $($vmObj.ProcessorCount) vCPU
Memory (Live) : $([math]::Round($vmObj.MemoryAssigned/1MB)) MB
Memory Config : $memInfo

IP Address    : $($sel.IPAddress)
MAC Address   : $macFmt
Virtual Switch: $swName

VM Folder     : $vmFolder
VHDX Path     : $vhdPath
Parent Disk   : $parentPath
Virtual Size  : $virtSizeGB
Actual Size   : $actualMB
DVD / ISO     : $dvdPath
"@
    $pBtnDir.Add_Click({ if (Test-Path $vmFolder) { Start-Process "explorer.exe" -ArgumentList $vmFolder } })
    $pBtnIp.Add_Click({
        $cleanIp = ($sel.IPAddress -replace '\s*\(cfg\)', '').Trim()
        if ($cleanIp -and $cleanIp -ne "-") {
            try { [System.Windows.Clipboard]::SetText($cleanIp) } catch {}
        }
    })
    $pBtnClose.Add_Click({ $pWin.Close() })
    [void]$pWin.ShowDialog()
}

# Context menu & double-click wiring
$vmContextMenu.Add_Opened({
    $hasSel = ($gridVMs.SelectedItem -ne $null)
    $free = (-not $script:sync.Busy)
    $mnuConnect.IsEnabled    = $hasSel
    $mnuStart.IsEnabled      = ($hasSel -and $free)
    $mnuStop.IsEnabled       = ($hasSel -and $free)
    $mnuForceOff.IsEnabled   = ($hasSel -and $free)
    $mnuEdit.IsEnabled       = ($hasSel -and $free)
    $mnuProperties.IsEnabled = $hasSel
    $mnuLocate.IsEnabled     = $hasSel
    $mnuCopyIp.IsEnabled     = ($hasSel -and $gridVMs.SelectedItem.IPAddress -ne "-")
    $mnuDelete.IsEnabled     = ($hasSel -and $free)
})
$mnuConnect.Add_Click({ $btnConnect.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
$mnuStart.Add_Click({ $btnStart.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
$mnuStop.Add_Click({ $btnStop.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
$mnuForceOff.Add_Click({ $btnForceOff.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
$mnuEdit.Add_Click({ $btnEdit.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
$mnuProperties.Add_Click({ Show-SelectedVmProperties })
$mnuLocate.Add_Click({ Open-SelectedVmFolder })
$mnuCopyIp.Add_Click({
    $sel = $gridVMs.SelectedItem
    if ($sel -and $sel.IPAddress -and $sel.IPAddress -ne "-") {
        $cleanIp = ($sel.IPAddress -replace '\s*\(cfg\)', '').Trim()
        try {
            [System.Windows.Clipboard]::SetText($cleanIp)
            if (-not $script:sync.Busy) { Set-Status "Copied IP '$cleanIp' to clipboard." }
        } catch {}
    }
})
$mnuDelete.Add_Click({ $btnDelete.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })

$gridVMs.Add_MouseDoubleClick({
    if ($gridVMs.SelectedItem) {
        $btnConnect.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    }
})

$window.Add_Loaded({
    Update-TemplateStatus
    Start-AsyncRefresh
})
$window.Dispatcher.Add_UnhandledException({
    param($s, $e)
    $errMsg = $e.Exception.ToString()
    try {
        Add-Content -Path "C:\HyperV\Scripts\quickdeploy-error.log" -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $errMsg`r`n"
    } catch {}
    [System.Windows.MessageBox]::Show($e.Exception.Message, "Hyper-V QuickDeploy Error", "OK", "Error") | Out-Null
    $e.Handled = $true
})
$window.Add_Closed({
    if ($script:timer) { $script:timer.Stop() }
    try {
        if ($script:activePS) { $script:activePS.Stop(); $script:activePS.Dispose() }
        if ($script:activeRunspace) { $script:activeRunspace.Close(); $script:activeRunspace.Dispose() }
    } catch {}
    try {
        if ($script:appMutex) {
            $script:appMutex.ReleaseMutex()
            $script:appMutex.Dispose()
        }
    } catch {}
})
[void]$window.ShowDialog()
