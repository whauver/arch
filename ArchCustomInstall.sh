#!/bin/bash

# Arch Linux Installation Script v2
# Run this script from the Arch Linux live environment
# Download: curl -L https://raw.githubusercontent.com/[user]/arch-install/main/install.sh -o install.sh

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

print_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_step() {
    echo -e "${BLUE}[STEP]${NC} $1"
}

# ASCII Art Banner
echo -e "${BLUE}"
cat << "EOF"
    ___             __       __    _                 
   /   |  __________/ /_     / /   (_)___  __  ___  __
  / /| | / ___/ ___/ __ \   / /   / / __ \/ / / / |/_/
 / ___ |/ /  / /__/ / / /  / /___/ / / / / /_/ />  <  
/_/  |_/_/   \___/_/ /_/  /_____/_/_/ /_/\__,_/_/|_|  
                                                      
         Installation Script v2.0
EOF
echo -e "${NC}"

# Check if running as root
if [[ $EUID -ne 0 ]]; then
   print_error "This script must be run as root"
   exit 1
fi

# Check internet connection
print_step "Checking internet connection..."
if ! ping -c 1 google.com &> /dev/null; then
    print_error "No internet connection. Please configure network first."
    exit 1
fi

print_info "Internet connection verified"

# Check if running in UEFI mode
if [[ ! -d /sys/firmware/efi/efivars ]]; then
    print_warning "System not booted in UEFI mode. BIOS/Legacy installation will be used."
    UEFI_MODE=false
else
    print_info "System booted in UEFI mode"
    UEFI_MODE=true
fi

# Update system clock
print_step "Updating system clock..."
timedatectl set-ntp true
sleep 2

# Display system information
print_step "System Information:"
echo "CPU: $(lscpu | grep 'Model name' | sed 's/Model name:[[:space:]]*//')"
echo "Memory: $(free -h | awk 'NR==2{printf "%.1f GB", $2/1024/1024/1024}')"
echo "Storage devices:"
lsblk -d -o NAME,SIZE,TYPE,MODEL | grep disk

echo ""
print_step "Available disks for installation:"
lsblk -d -o NAME,SIZE,TYPE | grep disk | nl -v 0

# Disk selection with improved interface
echo ""
DISKS=($(lsblk -d -o NAME --noheadings | grep -E '^(sd|nvme|vd|hd)'))
if [[ ${#DISKS[@]} -eq 0 ]]; then
    print_error "No suitable disks found"
    exit 1
fi

echo "Select disk by number:"
for i in "${!DISKS[@]}"; do
    SIZE=$(lsblk -d -o SIZE --noheadings /dev/${DISKS[$i]})
    echo "$i) ${DISKS[$i]} ($SIZE)"
done

while true; do
    read -p "Enter disk number: " DISK_NUM
    if [[ "$DISK_NUM" =~ ^[0-9]+$ ]] && [[ "$DISK_NUM" -lt "${#DISKS[@]}" ]]; then
        DISK="/dev/${DISKS[$DISK_NUM]}"
        break
    else
        print_error "Invalid selection. Please try again."
    fi
done

print_info "Selected disk: $DISK"

# Show current disk layout
print_step "Current partition layout on $DISK:"
lsblk "$DISK"

print_warning "WARNING: All data on $DISK will be destroyed!"
echo "Type 'DESTROY' to confirm:"
read -p "> " CONFIRM
if [[ "$CONFIRM" != "DESTROY" ]]; then
    print_info "Installation cancelled"
    exit 0
fi

# Encryption option
echo ""
print_step "Disk Encryption"
echo "1) No encryption (faster, less secure) [default]"
echo "2) Full disk encryption with LUKS (recommended for laptops)"
read -p "Choose option [1-2]: " ENCRYPT_CHOICE

ENCRYPT=false
if [[ "$ENCRYPT_CHOICE" == "2" ]]; then
    ENCRYPT=true
    print_info "Full disk encryption will be configured"
else
    print_info "No encryption will be used"
fi

# Filesystem selection
echo ""
print_step "Filesystem Selection"
echo "1) ext4 (stable, default)"
echo "2) btrfs (modern, snapshots)"
echo "3) xfs (high performance)"
read -p "Choose filesystem [1-3] (default: 1): " FS_CHOICE

case $FS_CHOICE in
    2) FILESYSTEM="btrfs" ;;
    3) FILESYSTEM="xfs" ;;
    *) FILESYSTEM="ext4" ;;
esac

print_info "Selected filesystem: $FILESYSTEM"

# Swap configuration
echo ""
print_step "Swap Configuration"
TOTAL_RAM=$(free -g | awk 'NR==2{print $2}')
RECOMMENDED_SWAP=$((TOTAL_RAM < 8 ? TOTAL_RAM * 2 : TOTAL_RAM))

echo "1) Swap partition (${RECOMMENDED_SWAP}GB recommended)"
echo "2) Swap file (flexible size)"
echo "3) No swap [default]"
read -p "Choose swap option [1-3] (default: 3): " SWAP_CHOICE

case $SWAP_CHOICE in
    1)
        read -p "Enter swap size in GB [$RECOMMENDED_SWAP]: " SWAP_SIZE
        SWAP_SIZE=${SWAP_SIZE:-$RECOMMENDED_SWAP}
        SWAP_TYPE="partition"
        ;;
    2)
        read -p "Enter swap file size in GB [$RECOMMENDED_SWAP]: " SWAP_SIZE
        SWAP_SIZE=${SWAP_SIZE:-$RECOMMENDED_SWAP}
        SWAP_TYPE="file"
        ;;
    *)
        SWAP_TYPE="none"
        ;;
esac

# Partitioning
print_step "Creating partitions..."

# Wipe disk
wipefs -a "$DISK"

if $UEFI_MODE; then
    # Create GPT partition table
    parted -s "$DISK" mklabel gpt
    parted -s "$DISK" mkpart primary fat32 1MiB 513MiB
    parted -s "$DISK" set 1 esp on
    
    if [[ "$SWAP_TYPE" == "partition" ]]; then
        parted -s "$DISK" mkpart primary linux-swap 513MiB $((513 + SWAP_SIZE * 1024))MiB
        parted -s "$DISK" mkpart primary ext4 $((513 + SWAP_SIZE * 1024))MiB 100%
    else
        parted -s "$DISK" mkpart primary ext4 513MiB 100%
    fi
    
    # Determine partition names
    if [[ "$DISK" == *"nvme"* ]] || [[ "$DISK" == *"mmcblk"* ]]; then
        EFI_PART="${DISK}p1"
        if [[ "$SWAP_TYPE" == "partition" ]]; then
            SWAP_PART="${DISK}p2"
            ROOT_PART="${DISK}p3"
        else
            ROOT_PART="${DISK}p2"
        fi
    else
        EFI_PART="${DISK}1"
        if [[ "$SWAP_TYPE" == "partition" ]]; then
            SWAP_PART="${DISK}2"
            ROOT_PART="${DISK}3"
        else
            ROOT_PART="${DISK}2"
        fi
    fi
else
    # Create MBR partition table for BIOS
    parted -s "$DISK" mklabel msdos
    
    if [[ "$SWAP_TYPE" == "partition" ]]; then
        parted -s "$DISK" mkpart primary linux-swap 1MiB $((1 + SWAP_SIZE * 1024))MiB
        parted -s "$DISK" mkpart primary ext4 $((1 + SWAP_SIZE * 1024))MiB 100%
        parted -s "$DISK" set 2 boot on
    else
        parted -s "$DISK" mkpart primary ext4 1MiB 100%
        parted -s "$DISK" set 1 boot on
    fi
    
    if [[ "$DISK" == *"nvme"* ]] || [[ "$DISK" == *"mmcblk"* ]]; then
        if [[ "$SWAP_TYPE" == "partition" ]]; then
            SWAP_PART="${DISK}p1"
            ROOT_PART="${DISK}p2"
        else
            ROOT_PART="${DISK}p1"
        fi
    else
        if [[ "$SWAP_TYPE" == "partition" ]]; then
            SWAP_PART="${DISK}1"
            ROOT_PART="${DISK}2"
        else
            ROOT_PART="${DISK}1"
        fi
    fi
fi

# Wait for partitions to be recognized
sleep 2
partprobe "$DISK"

# Encryption setup
if $ENCRYPT; then
    print_step "Setting up disk encryption..."
    echo "Enter encryption passphrase:"
    cryptsetup luksFormat "$ROOT_PART"
    echo "Enter passphrase again to unlock:"
    cryptsetup open "$ROOT_PART" cryptroot
    ROOT_PART="/dev/mapper/cryptroot"
fi

# Format partitions
print_step "Formatting partitions..."

if $UEFI_MODE; then
    mkfs.fat -F32 "$EFI_PART"
fi

if [[ "$SWAP_TYPE" == "partition" ]]; then
    mkswap "$SWAP_PART"
    swapon "$SWAP_PART"
fi

case $FILESYSTEM in
    "btrfs")
        mkfs.btrfs -f "$ROOT_PART"
        mount "$ROOT_PART" /mnt
        btrfs subvolume create /mnt/@
        btrfs subvolume create /mnt/@home
        btrfs subvolume create /mnt/@var
        umount /mnt
        mount -o subvol=@ "$ROOT_PART" /mnt
        mkdir -p /mnt/home /mnt/var
        mount -o subvol=@home "$ROOT_PART" /mnt/home
        mount -o subvol=@var "$ROOT_PART" /mnt/var
        ;;
    "xfs")
        mkfs.xfs -f "$ROOT_PART"
        mount "$ROOT_PART" /mnt
        ;;
    *)
        mkfs.ext4 -F "$ROOT_PART"
        mount "$ROOT_PART" /mnt
        ;;
esac

if $UEFI_MODE; then
    mkdir -p /mnt/boot
    mount "$EFI_PART" /mnt/boot
fi

# Create swap file if needed
if [[ "$SWAP_TYPE" == "file" ]]; then
    print_step "Creating swap file..."
    dd if=/dev/zero of=/mnt/swapfile bs=1G count="$SWAP_SIZE" status=progress
    chmod 600 /mnt/swapfile
    mkswap /mnt/swapfile
    swapon /mnt/swapfile
fi


# Install base system
print_step "Installing base system..."
if [[ "$FILESYSTEM" == "btrfs" ]]; then
    pacstrap /mnt base base-devel linux linux-firmware btrfs-progs
else
    pacstrap /mnt base base-devel linux linux-firmware
fi

# Generate fstab
print_step "Generating fstab..."
genfstab -U /mnt >> /mnt/etc/fstab

# Pass variables to chroot environment
cat > /mnt/install_vars.sh << EOF
UEFI_MODE=$UEFI_MODE
ENCRYPT=$ENCRYPT
ROOT_PART_ORIG="$([[ $ENCRYPT == true ]] && echo "$([[ "$DISK" == *"nvme"* ]] && echo "${DISK}p$([[ $UEFI_MODE == true ]] && echo "2" || echo "1")" || echo "${DISK}$([[ $UEFI_MODE == true ]] && echo "2" || echo "1")")" || echo "$ROOT_PART")"
DISK="$DISK"
FILESYSTEM="$FILESYSTEM"
SWAP_TYPE="$SWAP_TYPE"
EOF

# Chroot configuration script
cat > /mnt/setup.sh << 'EOFCHROOT'
#!/bin/bash

set -e

# Load variables
source /install_vars.sh

GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

print_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_step() {
    echo -e "${BLUE}[STEP]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

# Timezone
print_step "Setting timezone..."
echo "Common timezones:"
echo "  America/New_York    America/Chicago    America/Denver    America/Los_Angeles"
echo "  Europe/London       Europe/Paris       Europe/Berlin     Europe/Rome"
echo "  Asia/Tokyo          Asia/Shanghai      Asia/Kolkata      Australia/Sydney"
read -p "Enter timezone (default: America/New_York): " TIMEZONE
TIMEZONE=${TIMEZONE:-America/New_York}
ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
hwclock --systohc

# Localization
print_step "Setting localization..."
echo "en_US.UTF-8 UTF-8" >> /etc/locale.gen
read -p "Add additional locale (e.g., de_DE.UTF-8, fr_FR.UTF-8) or press Enter to skip: " EXTRA_LOCALE
if [[ -n "$EXTRA_LOCALE" ]]; then
    echo "$EXTRA_LOCALE UTF-8" >> /etc/locale.gen
fi
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf

# Keyboard layout
read -p "Set console keyboard layout (e.g., us, de, fr) (default: us): " KEYMAP
if [[ -n "$KEYMAP" ]]; then
    echo "KEYMAP=$KEYMAP" > /etc/vconsole.conf
fi

# Network configuration
print_step "Configuring network..."
while true; do
    read -p "Enter hostname (default: vmw-arch): " HOSTNAME
    HOSTNAME=${HOSTNAME:-vmw-arch}
    if [[ "$HOSTNAME" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]*[a-zA-Z0-9]$ ]] || [[ "$HOSTNAME" =~ ^[a-zA-Z0-9]$ ]]; then
        break
    else
        print_warning "Invalid hostname. Use letters, numbers, and hyphens only."
    fi
done

echo "$HOSTNAME" > /etc/hostname

cat > /etc/hosts << EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   $HOSTNAME.localdomain $HOSTNAME
EOF

# Root password
print_step "Setting root password..."
while ! passwd; do
    print_warning "Password setting failed. Please try again."
done

# Install essential packages
print_step "Installing essential packages..."
PACKAGES="grub networkmanager network-manager-applet wireless_tools wpa_supplicant dialog os-prober mtools dosfstools linux-headers bluez bluez-utils cups xdg-utils xdg-user-dirs git vim nano wget curl htop"

if $UEFI_MODE; then
    PACKAGES="$PACKAGES efibootmgr"
fi

if $ENCRYPT; then
    PACKAGES="$PACKAGES cryptsetup"
fi

if [[ "$FILESYSTEM" == "btrfs" ]]; then
    PACKAGES="$PACKAGES btrfs-progs"
fi

pacman -S --noconfirm $PACKAGES

# Configure mkinitcpio for encryption
if $ENCRYPT; then
    print_step "Configuring initramfs for encryption..."
    sed -i 's/HOOKS=(base udev autodetect modconf block filesystems keyboard fsck)/HOOKS=(base udev autodetect keyboard keymap consolefont modconf block encrypt filesystems fsck)/' /etc/mkinitcpio.conf
    mkinitcpio -p linux
fi

# Enable services
print_step "Enabling services..."
systemctl enable NetworkManager
systemctl enable bluetooth
systemctl enable cups

# Install bootloader
print_step "Installing bootloader..."
if $UEFI_MODE; then
    grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB
else
    grub-install --target=i386-pc "$DISK"
fi

# Configure GRUB for encryption
if $ENCRYPT; then
    UUID=$(blkid -s UUID -o value "$ROOT_PART_ORIG")
    sed -i "s/GRUB_CMDLINE_LINUX=\"\"/GRUB_CMDLINE_LINUX=\"cryptdevice=UUID=$UUID:cryptroot root=\/dev\/mapper\/cryptroot\"/" /etc/default/grub
fi

grub-mkconfig -o /boot/grub/grub.cfg

# Create user
print_step "Creating user account..."
while true; do
    read -p "Enter username (default: bill): " USERNAME
    USERNAME=${USERNAME:-bill}
    if [[ "$USERNAME" =~ ^[a-z][a-z0-9_-]*$ ]]; then
        break
    else
        print_warning "Invalid username. Use lowercase letters, numbers, underscore, and hyphen only."
    fi
done

useradd -m -G wheel,storage,power,audio,video -s /bin/bash "$USERNAME"
while ! passwd "$USERNAME"; do
    print_warning "Password setting failed. Please try again."
done

# Configure sudo
print_step "Configuring sudo..."
sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers

# Desktop environment
print_step "Desktop Environment Installation"
echo "1) None (minimal install)"
echo "2) GNOME (modern, user-friendly) [default]"
echo "3) KDE Plasma (feature-rich, customizable)"
echo "4) XFCE (lightweight, traditional)"
echo "5) Cinnamon (traditional, elegant)"
echo "6) i3 (tiling window manager)"
echo "7) Sway (Wayland tiling window manager)"
read -p "Choose desktop environment [1-7] (default: 2): " DE_CHOICE

case $DE_CHOICE in
    1)
        print_info "Minimal installation selected"
        ;;
    3)
        print_info "Installing KDE Plasma..."
        pacman -S --noconfirm xorg plasma plasma-wayland-session kde-applications sddm
        systemctl enable sddm
        ;;
    4)
        print_info "Installing XFCE..."
        pacman -S --noconfirm xorg xfce4 xfce4-goodies lightdm lightdm-gtk-greeter
        systemctl enable lightdm
        ;;
    5)
        print_info "Installing Cinnamon..."
        pacman -S --noconfirm xorg cinnamon lightdm lightdm-gtk-greeter
        systemctl enable lightdm
        ;;
    6)
        print_info "Installing i3..."
        pacman -S --noconfirm xorg i3-wm i3status i3lock dmenu lightdm lightdm-gtk-greeter alacritty
        systemctl enable lightdm
        ;;
    7)
        print_info "Installing Sway..."
        pacman -S --noconfirm sway swaylock swayidle waybar dmenu alacritty
        ;;
    *)
        print_info "Installing GNOME..."
        pacman -S --noconfirm xorg gnome gnome-extra gdm
        systemctl enable gdm
        ;;
esac

# Additional packages
print_step "Installing additional packages..."
echo "Select additional packages to install:"
echo "1) Development tools (gcc, make, cmake, etc.)"
echo "2) Media packages (vlc, gimp, etc.)"
echo "3) Office suite (libreoffice)"
echo "4) Gaming packages (lutris)"
echo "5) All of the above"
echo "6) None"
read -p "Choose option [1-6]: " EXTRA_CHOICE

case $EXTRA_CHOICE in
    1|5)
        pacman -S --noconfirm gcc cmake make python python-pip nodejs npm
        ;;
esac

case $EXTRA_CHOICE in
    2|5)
        pacman -S --noconfirm vlc gimp firefox thunderbird
        ;;
esac

case $EXTRA_CHOICE in
    3|5)
        pacman -S --noconfirm libreoffice-fresh
        ;;
esac

case $EXTRA_CHOICE in
    4|5)
        pacman -S --noconfirm lutris wine
        ;;
esac

# Configure swap file in fstab if needed
if [[ "$SWAP_TYPE" == "file" ]]; then
    echo "/swapfile none swap defaults 0 0" >> /etc/fstab
fi

# Enable multilib for 32-bit support
if [[ "$EXTRA_CHOICE" == "4" || "$EXTRA_CHOICE" == "5" ]]; then
    sed -i '/\[multilib\]/,/Include/s/^#//' /etc/pacman.conf
    pacman -Sy
fi

# Final system info
print_step "Installation Summary"
echo "Hostname: $HOSTNAME"
echo "User: $USERNAME"
echo "Filesystem: $FILESYSTEM"
echo "Encryption: $($ENCRYPT && echo "Yes" || echo "No")"
echo "Swap: $SWAP_TYPE"
echo "Boot mode: $($UEFI_MODE && echo "UEFI" || echo "BIOS")"

print_info "Base system configuration complete!"

# Cleanup
rm /install_vars.sh

EOFCHROOT

# Make chroot script executable
chmod +x /mnt/setup.sh

# Execute chroot configuration
print_step "Entering chroot environment for system configuration..."
arch-chroot /mnt ./setup.sh

# Cleanup
rm /mnt/setup.sh

# Final steps
print_step "Finalizing installation..."

# Unmount and reboot
print_info "Installation complete!"
print_warning "System will unmount partitions. Remove installation media before rebooting."

echo ""
echo "Installation completed successfully!"
echo "Your new Arch Linux system is ready to use."
echo ""
print_step "Next steps:"
echo "1. Remove the installation media"
echo "2. Reboot with: reboot"
echo "3. Login with your user account"
if $ENCRYPT; then
    echo "4. Enter your encryption passphrase at boot"
fi

read -p "Press Enter to unmount filesystems (or Ctrl+C to stay in live environment)..."

if mountpoint -q /mnt/boot; then
    umount /mnt/boot
fi

if mountpoint -q /mnt/home; then
    umount /mnt/home
fi

if mountpoint -q /mnt/var; then
    umount /mnt/var
fi

umount /mnt
swapoff -a

print_info "Filesystems unmounted. You can now reboot."
print_info "Run 'reboot' when ready."