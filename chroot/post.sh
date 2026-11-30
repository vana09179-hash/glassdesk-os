#!/bin/bash
# Stage 3 — runs INSIDE the chroot after overlay/ was copied in.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 LC_ALL=C.UTF-8
VER="${1:-1.0}"

chmod 0755 /usr/local/bin/glassdesk-*
chmod 0644 /etc/sudoers.d/* 2>/dev/null || true

# ---- Wallpapers (own art, SVG -> PNG) ---------------------------------------
for w in dark light; do
  rsvg-convert /usr/share/glassdesk/wallpapers/$w.svg -o /usr/share/glassdesk/wallpapers/$w.png
done
# Make our wallpaper the XFCE default too (in case first-run is skipped)
for f in /usr/share/backgrounds/xfce/xfce-shapes.svg /usr/share/backgrounds/xfce/xfce-verticals.png; do
  [ -e "$f" ] && ln -sf /usr/share/glassdesk/wallpapers/dark.png "$f" || true
done

gtk-update-icon-cache -q -f /usr/share/icons/hicolor || true
echo "browser launchers:"; ls /usr/share/applications | grep -i -E 'firefox|browser' || echo "  (none found!)"

# ---- Global menu only if the plugin really got installed --------------------
XDIR=/etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml
if ! dpkg -s xfce4-appmenu-plugin >/dev/null 2>&1; then
  sed -i '/GD-APPMENU/d' "$XDIR/xfce4-panel.xml" "$XDIR/xsettings.xml"
  echo "global menu plugin not available -> removed from panel"
fi

# ---- Live session user (casper) ---------------------------------------------
cat > /etc/casper.conf <<'EOF'
export USERNAME="glass"
export USERFULLNAME="GlassDesk Live"
export HOST="glassdesk"
export BUILD_SYSTEM="Ubuntu"
export FLAVOUR="GlassDesk"
EOF

# ---- Installer branding (copy the stock one, rename) ------------------------
B=/etc/calamares/branding/glassdesk
if [ -d /usr/share/calamares/branding/default ]; then
  rm -rf "$B"; mkdir -p "$(dirname "$B")"; cp -r /usr/share/calamares/branding/default "$B"
  sed -i -E \
    -e 's/^componentName:.*/componentName:  glassdesk/' \
    -e 's/^(\s*(productName|shortProductName|bootloaderEntryName):\s*).*/\1GlassDesk/' \
    -e 's/^(\s*(version|shortVersion):\s*).*/\1'"$VER"'/' \
    -e 's/^(\s*(versionedName|shortVersionedName):\s*).*/\1GlassDesk '"$VER"'/' \
    "$B/branding.desc"
else
  sed -i 's/^branding:.*/branding: default/' /etc/calamares/settings.conf
fi

# ---- OS identity -------------------------------------------------------------
cat > /etc/lsb-release <<EOF
DISTRIB_ID=GlassDesk
DISTRIB_RELEASE=$VER
DISTRIB_CODENAME=noble
DISTRIB_DESCRIPTION="GlassDesk $VER"
EOF
sed -i -E 's/^PRETTY_NAME=.*/PRETTY_NAME="GlassDesk '"$VER"' (Ubuntu 24.04 base)"/' /usr/lib/os-release

# ---- Services ----------------------------------------------------------------
systemctl enable NetworkManager zramswap lightdm 2>/dev/null || true
systemctl set-default graphical.target

# ---- Cleanup to keep the ISO small ------------------------------------------
apt-get -y purge git sassc libglib2.0-dev-bin || true
apt-get -y autoremove --purge
apt-get clean
rm -rf /var/lib/apt/lists/* /var/cache/apt/*.bin /root/.cache /var/tmp/* /tmp/ws
find /var/log -type f -exec truncate -s 0 {} +
rm -f /usr/sbin/policy-rc.d
: > /etc/machine-id
rm -f /var/lib/dbus/machine-id
ln -sf ../run/systemd/resolve/stub-resolv.conf /etc/resolv.conf

update-initramfs -u -k all
echo "Stage 3 OK"
