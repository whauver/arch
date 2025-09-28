# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

This repository contains an Arch Linux installation script (`ArchCustomInstall.sh`) designed to automate the installation and configuration of Arch Linux systems. The script provides a comprehensive, interactive installation experience with support for various configurations including UEFI/BIOS boot modes, disk encryption, different filesystems, and desktop environments.

## Script Architecture

The installation script follows a modular approach with two main phases:

1. **Host Environment Phase**: Runs in the Arch Linux live environment
   - System detection and validation
   - Disk partitioning and formatting
   - Base system installation via `pacstrap`
   - Variable passing to chroot environment

2. **Chroot Environment Phase**: Runs inside the new system
   - System configuration (timezone, locale, networking)
   - Bootloader installation and configuration
   - User account creation
   - Desktop environment installation
   - Additional package installation

## Key Features

- **Boot Mode Detection**: Automatically detects UEFI vs BIOS/Legacy boot
- **Disk Encryption**: Optional LUKS full-disk encryption
- **Filesystem Support**: ext4, btrfs (with subvolumes), and xfs
- **Swap Configuration**: Partition-based, file-based, or no swap options
- **Desktop Environments**: GNOME, KDE Plasma, XFCE, i3, Sway, or minimal install
- **Mirror Optimization**: Country-based mirror selection using reflector
- **Comprehensive Error Handling**: Color-coded output and validation checks

## Script Structure

- **Lines 1-90**: Environment setup, system checks, and utility functions
- **Lines 91-177**: Interactive disk and configuration selection
- **Lines 178-307**: Partitioning, formatting, and mounting
- **Lines 308-341**: Base system installation and variable preparation
- **Lines 342-586**: Chroot configuration script (embedded heredoc)
- **Lines 587-635**: Cleanup and finalization

## Development Guidelines

### Testing and Validation

- **Always test in a virtual machine first** - The script performs destructive disk operations
- Use VirtualBox, VMware, or KVM/QEMU for testing
- Test different configurations: UEFI/BIOS, encryption on/off, various filesystems
- Verify all interactive prompts work correctly

### Modifying the Script

- **Maintain the two-phase architecture** - Keep host and chroot phases separate
- **Preserve variable passing mechanism** - Variables are passed via `/install_vars.sh`
- **Follow existing error handling patterns** - Use the color-coded print functions
- **Test partition detection logic** - Handle both traditional (`/dev/sda1`) and NVMe (`/dev/nvme0n1p1`) naming

### Common Operations

**Testing the script in a VM:**
```bash
# Download to live environment
curl -L [script-url] -o install.sh
chmod +x install.sh
sudo ./install.sh
```

**Checking script syntax:**
```bash
bash -n ArchCustomInstall.sh
```

**Running shellcheck (if available):**
```bash
shellcheck ArchCustomInstall.sh
```

## Important Notes

- The script requires root privileges and internet connectivity
- All data on the target disk will be destroyed during installation
- Encryption passphrases and user passwords are set interactively
- The script automatically enables essential services (NetworkManager, bluetooth, cups)
- Multilib repository is enabled automatically when gaming packages are selected

## Safety Considerations

- Always backup important data before running the script
- Verify the target disk selection carefully - the script shows current partition layout
- The confirmation prompt requires typing "DESTROY" to proceed with installation
- Consider the implications of full-disk encryption on recovery procedures