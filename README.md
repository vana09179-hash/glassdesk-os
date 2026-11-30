# GlassDesk OS

A lightweight macOS-style operating system based on Ubuntu 24.04 LTS.
Liquid glass with blur, a dock with magnification, Launchpad, Spotlight, a top bar with a
global menu, window buttons on the left, its own wallpapers. Uses about 450–600 MB of RAM
on an empty desktop.

## Getting the ISO

The ISO is built automatically on GitHub servers:

1. **Actions** tab → **Build GlassDesk ISO** → **Run workflow**.
2. Wait about 40–60 minutes.
3. Open the finished run → **Artifacts** → `GlassDesk-ISO` → download the zip, the `.iso` is inside.

A tag like `v1.0` also builds the ISO and attaches it to **Releases**.

## Installing

1. Write the ISO to a USB stick with **Rufus** (GPT/UEFI) or **balenaEtcher**.
2. In the BIOS, **turn off Secure Boot** (the live USB is not signed yet; the installed
   system boots with signed shim, so Secure Boot can be turned back on after installing).
3. Boot from the USB → **GlassDesk - Try or Install**.
4. The live system starts. In the dock, click **Встановити GlassDesk** ("Install GlassDesk") → follow the installer.

## What it's made of

| Like on a Mac      | Made with                                                |
|--------------------|----------------------------------------------------------|
| Liquid Glass       | picom: `dual_kawase` blur, 12px rounded corners, shadows |
| Dock               | Plank + its own `LiquidGlass` theme, 160% zoom           |
| Launchpad          | rofi, full-screen grid (Super+A, F4)                      |
| Spotlight          | rofi, centered window (Super+Space)                       |
| Menu bar           | xfce4-panel 28px, translucent, global menu               |
| Windows/icons      | WhiteSur (GPL)                                            |
| Wallpapers         | its own, `overlay/usr/share/glassdesk/wallpapers`         |
| Installer          | Calamares                                                 |
| Memory             | XFCE, no snaps, zram (zstd), no recommends               |

Keyboard layouts: us / ua / ru, switch with **Alt+Shift**. Default language: Ukrainian.

## Project layout

```
build.sh                     — builds the ISO (debootstrap → squashfs → grub-mkrescue)
chroot/setup.sh              — packages and themes inside the system
chroot/post.sh               — finishing setup and cleanup
overlay/                     — GlassDesk files copied over the system root
iso/grub.cfg                 — boot menu
.github/workflows/           — ISO build on GitHub
extras/install-on-ubuntu.sh  — alternative: theme an already installed Ubuntu
```

## Commands inside the system

- `glassdesk-theme light` / `glassdesk-theme dark` — switch the theme
- `glassdesk-compositor` — restart the glass effect

## Known limitations

- No blur in VirtualBox/VMware (no real 3D): everything works, just without the glass.
- The live USB needs Secure Boot turned off.
