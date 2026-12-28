# Hyper-V QuickDeploy

[![Platform](https://img.shields.io/badge/Platform-Windows%20Server%20%2F%20Windows%2011-0078D6?logo=windows)](https://github.com)
[![Hyper-V](https://img.shields.io/badge/Hypervisor-Hyper--V%20Gen%202-blue)](#requirements)
[![PowerShell](https://img.shields.io/badge/Built%20With-PowerShell%20WPF-5391FE?logo=powershell)](#quick-start)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

**Hyper-V QuickDeploy** is a lightweight, classic Windows GUI and PowerShell automation toolkit for **rapid Hyper-V virtual machine deployment** using **Differencing Disks (VHDX)**, **Cloud-Init (`cidata`)**, **Flatcar Config-2**, and **Windows Sysprep Unattend (`Panther\unattend.xml`)**.

Deploy **Ubuntu Server / Minimal (20.04–26.04 LTS)**, **Debian (11/12/13)**, **Flatcar Container Linux**, **Windows 10 Pro**, and **Windows 11 Pro** in seconds — without reinstalling from an ISO every time.

> Ideal for **homelab**, **mini servers**, **DevOps testing**, **Windows Server 2025**, and **local Hyper-V labs**.

---

## Features

- **Classic Hyper-V-Style WPF GUI** — clean, lightweight native Windows interface (no Electron bloat, no external frameworks).
- **Full Async Background Operations** — download, convert, create, start, shut down, turn off, edit, delete, and refresh never freeze the UI.
- **Live Download Progress** — shows exact percentage (`%`), downloaded MB, total MB, and remaining MB when fetching cloud images.
- **Instant Differencing Disk Cloning** — child VMs only store delta changes, saving massive SSD storage and launching in seconds.
- **Automated Provisioning**
  - **Ubuntu & Debian:** automatic `cloud-init` seed ISO (`cidata`) for hostname, username, password, SSH password auth, and Static IP / Gateway / DNS.
  - **Flatcar Container Linux:** native Hyper-V VHDX zip extraction + `config-2` ISO with `systemd-networkd` static IP (`DHCP=no`) and user password unit.
  - **Windows 10 Pro & Windows 11 Pro:** Golden Template builder GUI (Gen 2, `MicrosoftWindows` Secure Boot, **vTPM** for Windows 11) + automatic `Windows\Panther\unattend.xml` and `quickdeploy-net.ps1` injection into the child differencing disk.
- **Edit Virtual Machine** — rename VM, change vCPU, RAM, grow disk size (with pre-validation), and update user/password/Static IP.
- **Template Manager** — view all 14 OS templates, disk size, status, number of VMs depending on each template, download/build ISO, finalize builder VM, or delete templates safely.
- **Context Menu & Properties Dialog** — right-click any VM for Connect, Start, Shut Down, Turn Off, Edit, Properties (full Hyper-V & VHDX metadata), Open VM Folder (Locate), Copy IP Address, and Delete. Double-click connects immediately.
- **Smart IP Detection (3-Tier Fallback)** — Hyper-V KVP → Windows ARP table (MAC match) → `cloud-init` / `config-2` / `quickdeploy-net.ps1` static IP config.
- **Single-Instance Guard** — opening the shortcut again restores and focuses the existing window instead of spawning duplicates.

---

## Supported OS Images (`Templates/images.json`)

| OS | Variant | Provisioning | Default User | Notes |
|---|---|---|---|---|
| **Ubuntu 26.04 LTS** | Server & Minimal (CLI) | `cloud-init` (`cidata`) | `ubuntu` | Auto-download qcow2 → VHDX |
| **Ubuntu 24.04 LTS** | Server & Minimal (CLI) | `cloud-init` (`cidata`) | `ubuntu` | Auto-download qcow2 → VHDX |
| **Ubuntu 22.04 LTS** | Server & Minimal (CLI) | `cloud-init` (`cidata`) | `ubuntu` | Auto-download qcow2 → VHDX |
| **Ubuntu 20.04 LTS** | Server & Minimal (CLI) | `cloud-init` (`cidata`) | `ubuntu` | Auto-download qcow2 → VHDX |
| **Debian 13 (Trixie)** | Generic (CLI) | `cloud-init` (`cidata`) | `debian` | Includes Hyper-V kernel drivers |
| **Debian 12 (Bookworm)** | Generic (CLI) | `cloud-init` (`cidata`) | `debian` | Includes Hyper-V kernel drivers |
| **Debian 11 (Bullseye)** | Generic (CLI) | `cloud-init` (`cidata`) | `debian` | Includes Hyper-V kernel drivers |
| **Flatcar Container Linux** | Stable (CLI) | `config-2` (`user_data`) | `core` | Native Hyper-V `.vhdx.zip` |
| **Windows 11 Pro** | Golden Template | `unattend.xml` + `quickdeploy-net.ps1` | `admin` | Gen 2 + vTPM, 60 GB min disk |
| **Windows 10 Pro** | Golden Template | `unattend.xml` + `quickdeploy-net.ps1` | `admin` | Gen 2, 40 GB default disk |

---

## Requirements

- **Windows 10/11 Pro/Enterprise** or **Windows Server 2019/2022/2025** with **Hyper-V** enabled (`Hyper-V`, `Hyper-V-Tools`, `Hyper-V-PowerShell`).
- **Administrator privileges** (required for Hyper-V and `Mount-VHD`).
- **Hardware virtualization** enabled in BIOS (`Intel VT-x` / `AMD SVM`).
- An existing **Hyper-V Virtual Switch** (auto-detects the first External switch for LAN DHCP/Static IP).

---

## Quick Start

1. Clone this repository:
   ```powershell
   git clone https://github.com/Kyrozyn/Hyper-V-QuickDeploy.git
   cd Hyper-V-QuickDeploy
   ```
2. Run the installer in **Administrator PowerShell**:
   ```powershell
   .\Install.ps1
   ```
   This copies the scripts to `C:\HyperV\Scripts`, installs `images.json` to `C:\HyperV\Templates`, downloads portable `qemu-img.exe` (for qcow2 → VHDX conversion), and creates the **Hyper-V QuickDeploy** Desktop shortcut.
3. Launch **Hyper-V QuickDeploy** from your Desktop.

---

## Creating Windows 10 / 11 Pro Golden Templates

Microsoft does not publish direct static `.vhdx` links for Windows 10/11 Pro, so you build each template **once** from an official ISO:

1. Select **Windows 11 Pro** or **Windows 10 Pro** in the **OS Image** dropdown and click **`Build ISO...`**.
2. Choose your official `.iso` file. QuickDeploy automatically creates a Gen 2 builder VM (with **vTPM** enabled for Windows 11 and **60 GB** disk minimum) and opens the console.
3. Install Windows Pro. At the first **OOBE screen** (country/region), press **`Ctrl + Shift + F3`** to enter **Audit Mode** *(avoids leaving behind a leftover builder user account)*.
4. Inside Windows, open CMD (Admin) and run:
   ```cmd
   C:\Windows\System32\Sysprep\sysprep.exe /generalize /oobe /shutdown
   ```
5. After the builder VM powers off, click **`Finalize`** in QuickDeploy. The template `.vhdx` is locked **Read-Only** and ready for instant deployment!

---

## CLI Usage

All core PowerShell scripts can also be used directly without the GUI:

```powershell
# Create an Ubuntu 24.04 LTS VM (DHCP)
C:\HyperV\Scripts\New-UbuntuVM.ps1 -Name web01 -ImageKey ubuntu-24.04-server

# Create a Debian 13 VM with Static IP
C:\HyperV\Scripts\New-UbuntuVM.ps1 -Name db01 -ImageKey debian-13-generic -CpuCount 2 -MemoryGB 4 -DiskSizeGB 30 -Username debian -Password "StrongPassword" -StaticIP "192.168.1.50/24" -Gateway "192.168.1.1"

# Create a Flatcar Container Linux VM
C:\HyperV\Scripts\New-UbuntuVM.ps1 -Name docker01 -ImageKey flatcar-stable -Username core -Password "StrongPassword"

# List VMs
C:\HyperV\Scripts\List-UbuntuVMs.ps1

# Edit a VM (must be Off)
C:\HyperV\Scripts\Edit-UbuntuVM.ps1 -Name web01 -CpuCount 4 -MemoryGB 4 -DiskSizeGB 40

# Delete a VM and its differencing disk
C:\HyperV\Scripts\Remove-UbuntuVM.ps1 -Name web01

# Pre-download a template
C:\HyperV\Scripts\Get-UbuntuTemplate.ps1 -ImageKey ubuntu-26.04-minimal
```

---

## Repository Structure

```text
Hyper-V-QuickDeploy/
├── Install.ps1                      # One-click installer & shortcut creator
├── Templates/
│   └── images.json                  # OS cloud image & Windows template catalog
├── Scripts/
│   ├── Ubuntu-VM-Manager.ps1        # Main WPF GUI (Hyper-V QuickDeploy)
│   ├── Launch-UbuntuVMManager.vbs   # Silent launcher (no console window)
│   ├── New-UbuntuVM.ps1             # Provision Linux & Windows VMs
│   ├── Edit-UbuntuVM.ps1            # Edit VM specs, rename, resize, seed.iso
│   ├── Remove-UbuntuVM.ps1          # Remove VM & differencing disk folder
│   ├── List-UbuntuVMs.ps1           # Quick CLI VM status table
│   ├── Get-UbuntuTemplate.ps1       # Download & convert cloud images to VHDX
│   └── New-WindowsTemplate.ps1      # Helper to build Windows 10/11 Pro templates
├── .gitignore
├── LICENSE
└── README.md
```

---

## Keywords / Topics

`hyper-v`, `powershell`, `wpf`, `cloud-init`, `vhdx`, `differencing-disk`, `ubuntu`, `debian`, `flatcar`, `windows-server`, `windows-11`, `windows-10`, `sysprep`, `unattend`, `homelab`, `virtualization`, `vm-provisioning`, `automation`

---

## License

MIT License — see [LICENSE](LICENSE).
