#!/bin/bash
# Stage 1 — runs INSIDE the chroot. Installs the whole system.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 LC_ALL=C.UTF-8

echo glassdesk > /etc/hostname
cat > /etc/hosts <<'EOF'
127.0.0.1 localhost
127.0.1.1 glassdesk
::1       localhost ip6-localhost ip6-loopback
EOF

cat > /etc/apt/sources.list <<'EOF'
deb http://archive.ubuntu.com/ubuntu noble main restricted universe multiverse
deb http://archive.ubuntu.com/ubuntu noble-updates main restricted universe multiverse
deb http://security.ubuntu.com/ubuntu noble-security main restricted universe multiverse
EOF

# Lean system: no recommends, no snaps, keep our config files on conflicts
cat > /etc/apt/apt.conf.d/99glassdesk <<'EOF'
APT::Install-Recommends "false";
APT::Install-Suggests "false";
Dpkg::Options { "--force-confdef"; "--force-confold"; };
EOF
cat > /etc/apt/preferences.d/no-snap <<'EOF'
Package: snapd
Pin: release a=*
Pin-Priority: -10
EOF

# Do not start services inside the chroot
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
chmod +x /usr/sbin/policy-rc.d

apt-get update -q

# ---- Core system ------------------------------------------------------------
apt-get install -y -q \
  systemd-sysv dbus dbus-x11 sudo locales tzdata keyboard-configuration console-setup \
  linux-generic casper discover laptop-detect os-prober \
  network-manager systemd-resolved wpasupplicant iputils-ping \
  ca-certificates curl wget gpg nano less bash-completion

# ---- Graphics + desktop (XFCE, minimal) -------------------------------------
apt-get install -y -q \
  xserver-xorg xserver-xorg-video-all xserver-xorg-input-all x11-xserver-utils xinit \
  lightdm lightdm-gtk-greeter \
  xfce4-session xfwm4 xfce4-panel xfdesktop4 xfce4-settings xfconf \
  thunar thunar-volman gvfs gvfs-backends udisks2 \
  xfce4-terminal xfce4-notifyd xfce4-pulseaudio-plugin xfce4-xkb-plugin \
  xfce4-power-manager xfce4-power-manager-plugins upower \
  pipewire pipewire-pulse wireplumber pavucontrol network-manager-gnome \
  xfce4-screenshooter mousepad ristretto \
  xdg-user-dirs xdg-utils libnotify-bin at-spi2-core \
  picom plank rofi \
  fonts-inter fonts-noto-core fonts-noto-color-emoji fonts-dejavu-core \
  librsvg2-bin librsvg2-common adwaita-icon-theme hicolor-icon-theme \
  zram-tools \
  linux-firmware \
  language-pack-uk language-pack-ru

# ---- Installer + bootloader for the installed system ------------------------
apt-get install -y -q \
  calamares rsync squashfs-tools dosfstools mtools e2fsprogs btrfs-progs xfsprogs ntfs-3g cryptsetup \
  grub-pc-bin grub-efi-amd64-bin grub-efi-amd64-signed shim-signed grub2-common efibootmgr

# ---- Nice-to-have (skipped quietly if missing in the archive) ---------------
for p in xfce4-appmenu-plugin appmenu-gtk3-module appmenu-gtk2-module \
         policykit-1-gnome file-roller blueman gnome-keyring; do
  apt-get install -y -q "$p" || echo "!! optional package $p not available, skipped"
done

# ---- Firefox as a real .deb (Mozilla repo, not snap) ------------------------
install -d -m 0755 /etc/apt/keyrings
wget -qO /etc/apt/keyrings/packages.mozilla.org.asc https://packages.mozilla.org/apt/repo-signing-key.gpg
echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" \
  > /etc/apt/sources.list.d/mozilla.list
cat > /etc/apt/preferences.d/mozilla <<'EOF'
Package: *
Pin: origin packages.mozilla.org
Pin-Priority: 1000
EOF
apt-get update -q
apt-get install -y -q firefox firefox-l10n-uk || echo "!! firefox-l10n-uk skipped"

# ---- Themes: WhiteSur (GPL) — windows, icons, cursors, system-wide ----------
apt-get install -y -q git sassc libglib2.0-dev-bin gtk2-engines-murrine gtk2-engines-pixbuf
# WhiteSur resolves $SUDO_USER via getent; the host's "runner" user does not exist in the chroot
unset SUDO_USER SUDO_UID SUDO_GID SUDO_COMMAND
export HOME=/root USER=root LOGNAME=root
set -x
rm -rf /tmp/ws && mkdir -p /tmp/ws
git clone --depth=1 https://github.com/vinceliuice/WhiteSur-gtk-theme.git  /tmp/ws/gtk
git clone --depth=1 https://github.com/vinceliuice/WhiteSur-icon-theme.git /tmp/ws/icons
git clone --depth=1 https://github.com/vinceliuice/WhiteSur-cursors.git    /tmp/ws/cursors
# GTK/xfwm4/plank themes: use the prebuilt release archives (their installer
# pulls GNOME bits and dies silently in a chroot)
for t in WhiteSur-Dark WhiteSur-Light; do
  tar -xJf /tmp/ws/gtk/release/$t.tar.xz -C /usr/share/themes
done
( cd /tmp/ws/icons && bash ./install.sh -d /usr/share/icons ) </dev/null \
  || echo "!! icon installer returned non-zero, checking result"
ls -d /usr/share/icons/WhiteSur* || { echo "!! WhiteSur icons missing"; exit 1; }
rm -rf /usr/share/icons/WhiteSur-cursors
cp -r /tmp/ws/cursors/dist /usr/share/icons/WhiteSur-cursors
set +x
ls /usr/share/themes
ls /usr/share/themes | grep -q '^WhiteSur-Dark$' || { echo "!! WhiteSur GTK theme missing"; exit 1; }

# ---- Language, time, keyboard ----------------------------------------------
[ -f /etc/locale.gen ] && sed -i -E 's/^# *(en_US|uk_UA|ru_RU)\.UTF-8 UTF-8/\1.UTF-8 UTF-8/' /etc/locale.gen || true
locale-gen en_US.UTF-8 uk_UA.UTF-8 ru_RU.UTF-8
update-locale LANG=uk_UA.UTF-8
ln -sf /usr/share/zoneinfo/Europe/Kyiv /etc/localtime
echo Europe/Kyiv > /etc/timezone
cat > /etc/default/keyboard <<'EOF'
XKBMODEL="pc105"
XKBLAYOUT="us,ua,ru"
XKBVARIANT=""
XKBOPTIONS="grp:alt_shift_toggle"
BACKSPACE="guess"
EOF

echo "Stage 1 OK"
