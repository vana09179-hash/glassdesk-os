#!/usr/bin/env bash
# ============================================================================
#  GlassDesk — лёгкая macOS-подобная оболочка для Ubuntu (XFCE + picom + Plank)
#  Жидкое стекло (blur), док с зумом, Launchpad, Spotlight, верхняя панель,
#  свои обои. Цель: ~450–600 МБ ОЗУ на чистом рабочем столе.
#
#  Запуск (от обычного пользователя, НЕ от root):
#     chmod +x install.sh && ./install.sh
# ============================================================================
set -euo pipefail

GD_HOME="$HOME/.local/share/glassdesk"
BIN="$HOME/.local/bin"
SRC="$HOME/.cache/glassdesk-src"
CONF="$HOME/.config"

say()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*"; }

if [[ $EUID -eq 0 ]]; then
  echo "Запусти от обычного пользователя (sudo спросится сам)."; exit 1
fi
if ! command -v apt-get >/dev/null; then
  echo "Нужна Ubuntu / Debian-based система."; exit 1
fi

mkdir -p "$GD_HOME" "$BIN" "$SRC" "$CONF"

# ---------------------------------------------------------------------------
say "1/8  Пакеты (минимальный XFCE без мусора)"
# ---------------------------------------------------------------------------
sudo apt-get update
PKGS=(
  xfce4-session xfwm4 xfce4-panel xfdesktop4 xfce4-settings xfconf
  thunar thunar-volman gvfs xfce4-terminal xfce4-notifyd
  xfce4-pulseaudio-plugin pavucontrol xfce4-power-manager xfce4-power-manager-plugins
  network-manager-gnome xfce4-screenshooter mousepad ristretto
  picom plank rofi
  fonts-inter fonts-noto-color-emoji
  librsvg2-bin git sassc libglib2.0-dev-bin gtk2-engines-murrine gtk2-engines-pixbuf
  dbus-x11 xdg-user-dirs x11-xserver-utils
  zram-tools
)
sudo apt-get install -y --no-install-recommends "${PKGS[@]}"

# Глобальное меню (как у мака: меню приложения в верхней панели) — опционально
HAVE_APPMENU=0
if apt-cache show xfce4-appmenu-plugin >/dev/null 2>&1; then
  sudo apt-get install -y --no-install-recommends xfce4-appmenu-plugin appmenu-gtk3-module appmenu-gtk2-module \
    && HAVE_APPMENU=1 || warn "Глобальное меню не встало — пропускаю"
fi
echo "$HAVE_APPMENU" > "$GD_HOME/have_appmenu"

# Экран входа: если менеджера входа нет вообще (Ubuntu Server) — ставим лёгкий LightDM
if [[ ! -f /etc/X11/default-display-manager ]]; then
  say "Менеджер входа не найден — ставлю LightDM"
  sudo apt-get install -y --no-install-recommends lightdm lightdm-gtk-greeter xserver-xorg xinit
  NEW_LIGHTDM=1
else
  NEW_LIGHTDM=0
fi

# ---------------------------------------------------------------------------
say "2/8  Экономия памяти: zram (сжатый своп в ОЗУ)"
# ---------------------------------------------------------------------------
sudo tee /etc/default/zramswap >/dev/null <<'EOF'
ALGO=zstd
PERCENT=50
PRIORITY=100
EOF
echo 'vm.swappiness=100' | sudo tee /etc/sysctl.d/99-glassdesk.conf >/dev/null
sudo sysctl -p /etc/sysctl.d/99-glassdesk.conf >/dev/null || true
sudo systemctl enable --now zramswap.service >/dev/null 2>&1 || true

# ---------------------------------------------------------------------------
say "3/8  Темы: окна, иконки, курсоры (WhiteSur, open-source GPL)"
# ---------------------------------------------------------------------------
clone() { # url dir
  if [[ -d "$SRC/$2/.git" ]]; then git -C "$SRC/$2" pull -q --ff-only || true
  else git clone -q --depth=1 "$1" "$SRC/$2"; fi
}
clone https://github.com/vinceliuice/WhiteSur-gtk-theme.git   gtk
clone https://github.com/vinceliuice/WhiteSur-icon-theme.git  icons
clone https://github.com/vinceliuice/WhiteSur-cursors.git     cursors
( cd "$SRC/gtk"     && ./install.sh -o normal ) || warn "GTK-тема: ошибка установки"
( cd "$SRC/icons"   && ./install.sh )           || warn "Иконки: ошибка установки"
( cd "$SRC/cursors" && ./install.sh )           || warn "Курсоры: ошибка установки"

# ---------------------------------------------------------------------------
say "4/8  Свои обои (генерируются, не чужие картинки)"
# ---------------------------------------------------------------------------
mkdir -p "$GD_HOME/wallpapers"
make_wall() { # name bg c1 c2 c3 c4
cat > "$GD_HOME/wallpapers/$1.svg" <<EOF
<svg xmlns="http://www.w3.org/2000/svg" width="2560" height="1440" viewBox="0 0 2560 1440">
  <defs>
    <filter id="b" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="170"/></filter>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="$2"/><stop offset="1" stop-color="$2" stop-opacity=".85"/>
    </linearGradient>
  </defs>
  <rect width="2560" height="1440" fill="url(#bg)"/>
  <g filter="url(#b)">
    <ellipse cx="520"  cy="1180" rx="760" ry="420" fill="$3"/>
    <ellipse cx="1500" cy="980"  rx="900" ry="360" fill="$4" transform="rotate(-14 1500 980)"/>
    <ellipse cx="2180" cy="420"  rx="560" ry="520" fill="$5"/>
    <ellipse cx="1020" cy="260"  rx="620" ry="260" fill="$6" opacity=".8"/>
  </g>
</svg>
EOF
rsvg-convert "$GD_HOME/wallpapers/$1.svg" -o "$GD_HOME/wallpapers/$1.png"
}
make_wall dark  "#0b0d1f" "#1f4bff" "#7a2cff" "#ff4f7b" "#0fb5ff"
make_wall light "#e9eefc" "#6ea8ff" "#c39bff" "#ffb38a" "#8fe3ff"

# ---------------------------------------------------------------------------
say "5/8  Жидкое стекло: picom (blur dual_kawase, скругления, тени)"
# ---------------------------------------------------------------------------
mkdir -p "$CONF/picom"
cat > "$CONF/picom/picom.conf" <<'EOF'
# GlassDesk — compositor. Размывает только полупрозрачные окна (док, панель,
# меню, Spotlight, Launchpad, терминал), обычные окна ничего не стоят.
backend = "glx";
vsync = true;
use-damage = true;
glx-no-stencil = true;
unredir-if-possible = true;      # полноэкранные игры/видео — без композитинга

shadow = true;
shadow-radius = 24;
shadow-opacity = 0.32;
shadow-offset-x = -20;
shadow-offset-y = -14;
shadow-exclude = [
  "window_type = 'dock'",
  "window_type = 'desktop'",
  "class_g = 'Rofi'",
  "_GTK_FRAME_EXTENTS@:c"
];

fading = true;
fade-in-step = 0.07;
fade-out-step = 0.07;
fade-delta = 8;

corner-radius = 12;
rounded-corners-exclude = [
  "window_type = 'dock'",
  "window_type = 'desktop'",
  "class_g = 'Rofi'",
  "class_g = 'Xfce4-panel'"
];

blur: { method = "dual_kawase"; strength = 7; };
blur-background = true;
blur-background-frame = true;
blur-background-fixed = false;
blur-background-exclude = [
  "window_type = 'desktop'",
  "_GTK_FRAME_EXTENTS@:c"
];

opacity-rule = [
  "90:class_g = 'Xfce4-terminal' && focused",
  "82:class_g = 'Xfce4-terminal' && !focused"
];

wintypes: {
  tooltip       = { fade = true; shadow = false; opacity = 0.92; };
  popup_menu    = { opacity = 0.90; };
  dropdown_menu = { opacity = 0.90; };
  dnd           = { shadow = false; };
};
EOF

cat > "$BIN/glassdesk-compositor" <<'EOF'
#!/usr/bin/env bash
# glx (стекло) -> если видеодрайвер не тянет, xrender (без размытия, но работает)
pkill -x picom 2>/dev/null; sleep 0.3
picom --config "$HOME/.config/picom/picom.conf" -b 2>/dev/null \
  || picom --config "$HOME/.config/picom/picom.conf" --backend xrender -b
EOF

# ---------------------------------------------------------------------------
say "6/8  Док (Plank + стеклянная тема) и иконка «яблока»-логотипа"
# ---------------------------------------------------------------------------
mkdir -p "$HOME/.local/share/plank/themes/LiquidGlass"
cat > "$HOME/.local/share/plank/themes/LiquidGlass/dock.theme" <<'EOF'
[PlankTheme]
TopRoundness=16
BottomRoundness=16
LineWidth=1
OuterStrokeColor=255;;255;;255;;70
FillStartColor=255;;255;;255;;60
FillEndColor=255;;255;;255;;28
InnerStrokeColor=255;;255;;255;;110

[PlankDockTheme]
HorizPadding=1.2
TopPadding=1.4
BottomPadding=1.4
ItemPadding=2.2
IndicatorSize=3
IconShadowSize=1
UrgentBounceHeight=1.6667
LaunchBounceHeight=0.625
FadeOpacity=1
ClickTime=300
UrgentBounceTime=600
LaunchBounceTime=600
ActiveTime=300
SlideTime=300
FadeTime=250
HideTime=150
GlowSize=30
GlowTime=10000
GlowPulseTime=2000
UrgentHueShift=150
ItemMoveTime=450
CascadeHide=true
EOF

# Свой логотип для «меню системы» (не Apple — свой знак)
mkdir -p "$HOME/.local/share/icons/hicolor/scalable/apps"
cat > "$HOME/.local/share/icons/hicolor/scalable/apps/glassdesk-logo.svg" <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
  <defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#fff"/><stop offset="1" stop-color="#d6dcff"/></linearGradient></defs>
  <path fill="url(#g)" d="M32 4c11 9 22 17 22 30a22 22 0 0 1-44 0C10 21 21 13 32 4z"/>
  <circle cx="25" cy="30" r="6" fill="#fff" opacity=".55"/>
</svg>
EOF
cat > "$HOME/.local/share/icons/hicolor/scalable/apps/glassdesk-launchpad.svg" <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
  <defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0" stop-color="#6b7bff"/><stop offset="1" stop-color="#b04dff"/></linearGradient></defs>
  <rect x="4" y="4" width="56" height="56" rx="14" fill="url(#g)"/>
  <g fill="#fff" opacity=".92">
    <rect x="14" y="14" width="10" height="10" rx="3"/><rect x="27" y="14" width="10" height="10" rx="3"/><rect x="40" y="14" width="10" height="10" rx="3"/>
    <rect x="14" y="27" width="10" height="10" rx="3"/><rect x="27" y="27" width="10" height="10" rx="3"/><rect x="40" y="27" width="10" height="10" rx="3"/>
    <rect x="14" y="40" width="10" height="10" rx="3"/><rect x="27" y="40" width="10" height="10" rx="3"/><rect x="40" y="40" width="10" height="10" rx="3"/>
  </g>
</svg>
EOF
gtk-update-icon-cache -q "$HOME/.local/share/icons/hicolor" 2>/dev/null || true

# ---------------------------------------------------------------------------
say "7/8  Launchpad и Spotlight (rofi + стекло)"
# ---------------------------------------------------------------------------
mkdir -p "$CONF/rofi"
cat > "$CONF/rofi/spotlight.rasi" <<'EOF'
configuration {
  show-icons: true;
  drun-display-format: "{name}";
  display-drun: "";
  modi: "drun,run,filebrowser";
}
* {
  font: "Inter 13";
  glass: #1c1c1eaa;
  fg: #f5f5f7;
  dim: #ffffff70;
  accent: #0a84ffd0;
  background-color: transparent;
  text-color: @fg;
}
window {
  location: north;
  anchor: north;
  y-offset: 22%;
  width: 680px;
  border: 1px;
  border-color: #ffffff38;
  border-radius: 18px;
  background-color: @glass;
  padding: 10px;
}
mainbox  { spacing: 6px; children: [ inputbar, listview ]; }
inputbar { padding: 8px 12px; spacing: 12px; children: [ prompt, entry ]; }
prompt   { str: "⌕"; font: "Inter 20"; text-color: @dim; }
entry    { placeholder: "Пошук"; placeholder-color: @dim; font: "Inter 19"; vertical-align: 0.5; }
listview { lines: 8; columns: 1; scrollbar: false; fixed-height: false; spacing: 2px; }
element  { padding: 7px 12px; border-radius: 10px; spacing: 12px; }
element selected { background-color: @accent; }
element-icon { size: 28px; }
element-text { vertical-align: 0.5; text-color: inherit; }
EOF

cat > "$CONF/rofi/launchpad.rasi" <<'EOF'
configuration {
  show-icons: true;
  drun-display-format: "{name}";
  display-drun: "";
}
* {
  font: "Inter 11";
  background-color: transparent;
  text-color: #ffffff;
}
window {
  fullscreen: true;
  background-color: #0000005a;
  padding: 5% 11%;
}
mainbox  { spacing: 44px; children: [ inputbar, listview ]; }
inputbar {
  margin: 0 36%;
  padding: 7px 14px;
  border: 1px;
  border-color: #ffffff40;
  border-radius: 10px;
  background-color: #ffffff22;
  children: [ entry ];
}
entry    { placeholder: "Пошук"; placeholder-color: #ffffffa0; horizontal-align: 0.5; }
listview { columns: 7; lines: 5; spacing: 26px; fixed-columns: true; scrollbar: false; flow: horizontal; }
element  { orientation: vertical; padding: 14px 8px; border-radius: 20px; spacing: 10px; }
element selected { background-color: #ffffff24; }
element-icon { size: 84px; horizontal-align: 0.5; }
element-text { horizontal-align: 0.5; text-color: inherit; }
EOF

cat > "$BIN/glassdesk-spotlight" <<'EOF'
#!/usr/bin/env bash
pkill -x rofi && exit 0
exec rofi -show drun -theme "$HOME/.config/rofi/spotlight.rasi"
EOF
cat > "$BIN/glassdesk-launchpad" <<'EOF'
#!/usr/bin/env bash
pkill -x rofi && exit 0
exec rofi -show drun -theme "$HOME/.config/rofi/launchpad.rasi"
EOF

mkdir -p "$HOME/.local/share/applications"
cat > "$HOME/.local/share/applications/glassdesk-launchpad.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Launchpad
Comment=Усі програми
Icon=glassdesk-launchpad
Exec=$BIN/glassdesk-launchpad
NoDisplay=true
EOF

# ---------------------------------------------------------------------------
say "8/8  Скрипты применения настроек и переключения темы"
# ---------------------------------------------------------------------------
cat > "$BIN/glassdesk-theme" <<'EOF'
#!/usr/bin/env bash
# glassdesk-theme dark|light — переключить тёмную/светлую тему целиком
MODE="${1:-dark}"; GD="$HOME/.local/share/glassdesk"
case "$MODE" in
  dark)  GTK=WhiteSur-Dark;  ICO=WhiteSur-dark;  WALL="$GD/wallpapers/dark.png";;
  light) GTK=WhiteSur-Light; ICO=WhiteSur-light; WALL="$GD/wallpapers/light.png";;
  *) echo "usage: glassdesk-theme dark|light"; exit 1;;
esac
set_x() { xfconf-query -c "$1" -p "$2" -s "$4" 2>/dev/null || xfconf-query -c "$1" -p "$2" -n -t "$3" -s "$4"; }
set_x xsettings /Net/ThemeName     string "$GTK"
set_x xsettings /Net/IconThemeName string "$ICO"
set_x xfwm4     /general/theme     string "$GTK"
# обои на все мониторы/рабочие столы
for p in $(xfconf-query -c xfce4-desktop -l 2>/dev/null | grep -E 'last-image$'); do
  xfconf-query -c xfce4-desktop -p "$p" -s "$WALL"
done
for m in $(xrandr --listactivemonitors 2>/dev/null | awk 'NR>1{print $NF}'); do
  for ws in 0 1 2 3; do
    set_x xfce4-desktop "/backdrop/screen0/monitor$m/workspace$ws/last-image" string "$WALL"
    set_x xfce4-desktop "/backdrop/screen0/monitor$m/workspace$ws/image-style" int 5
  done
done
echo "$MODE" > "$GD/mode"
EOF

cat > "$BIN/glassdesk-apply" <<'APPLY'
#!/usr/bin/env bash
# Применяет все настройки GlassDesk в текущей XFCE-сессии. Можно запускать повторно.
set -u
GD="$HOME/.local/share/glassdesk"; BIN="$HOME/.local/bin"
set_x() { xfconf-query -c "$1" -p "$2" -s "$4" 2>/dev/null || xfconf-query -c "$1" -p "$2" -n -t "$3" -s "$4"; }

# --- Внешний вид
set_x xsettings /Gtk/FontName            string "Inter 10"
set_x xsettings /Gtk/MonospaceFontName   string "Monospace 10"
set_x xsettings /Gtk/CursorThemeName     string "WhiteSur-cursors"
set_x xsettings /Gtk/CursorThemeSize     int    24
set_x xsettings /Gtk/DecorationLayout    string "close,minimize,maximize:"
set_x xsettings /Xft/Antialias           int    1
set_x xsettings /Xft/HintStyle           string "hintslight"
set_x xsettings /Xft/RGBA                string "rgb"

# --- Окна: кнопки слева, заголовок по центру, свой композитинг выключаем (работает picom)
set_x xfwm4 /general/button_layout   string "CHM|"
set_x xfwm4 /general/title_alignment string "center"
set_x xfwm4 /general/title_font      string "Inter Semi-Bold 10"
set_x xfwm4 /general/use_compositing bool   false
set_x xfwm4 /general/workspace_count int    4

# --- Рабочий стол без иконок, как у мака
set_x xfce4-desktop /desktop-icons/style int 0

# --- Тема + обои
"$BIN/glassdesk-theme" "$(cat "$GD/mode" 2>/dev/null || echo dark)"

# --- Горячие клавиши
K=/commands/custom
set_x xfce4-keyboard-shortcuts "$K/<Super>space"    string "$BIN/glassdesk-spotlight"
set_x xfce4-keyboard-shortcuts "$K/<Alt>space"      string "$BIN/glassdesk-spotlight"
set_x xfce4-keyboard-shortcuts "$K/<Super>a"        string "$BIN/glassdesk-launchpad"
set_x xfce4-keyboard-shortcuts "$K/F4"              string "$BIN/glassdesk-launchpad"
set_x xfce4-keyboard-shortcuts "$K/<Super>e"        string "thunar"
set_x xfce4-keyboard-shortcuts "$K/<Super>t"        string "xfce4-terminal"
set_x xfce4-keyboard-shortcuts "$K/<Shift><Super>3" string "xfce4-screenshooter -f"
set_x xfce4-keyboard-shortcuts "$K/<Shift><Super>4" string "xfce4-screenshooter -r"
set_x xfce4-keyboard-shortcuts "/xfwm4/custom/<Super>q" string "close_window_key"
set_x xfce4-keyboard-shortcuts "/xfwm4/custom/<Super>m" string "hide_window_key"
set_x xfce4-keyboard-shortcuts "/xfwm4/custom/<Super>Tab" string "cycle_windows_key"

# --- Глобальное меню (если поставилось)
if [[ "$(cat "$GD/have_appmenu" 2>/dev/null)" == 1 ]]; then
  set_x xsettings /Gtk/ShellShowsMenubar bool true
  set_x xsettings /Gtk/ShellShowsAppmenu bool true
  set_x xsettings /Gtk/Modules string "appmenu-gtk-module"
fi

# --- Верхняя панель (стеклянная, 28px)
"$BIN/glassdesk-panel"

# --- Док
P=net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/
mkdir -p "$HOME/.config/plank/dock1/launchers"
L="$HOME/.config/plank/dock1/launchers"; rm -f "$L"/*.dockitem
item() { # name desktop-file-path
  [[ -f "$2" ]] && printf '[PlankDockItemPreferences]\nLauncher=file://%s\n' "$2" > "$L/$1.dockitem" && ITEMS+=("'$1.dockitem'")
}
ITEMS=()
item launchpad "$HOME/.local/share/applications/glassdesk-launchpad.desktop"
item files     /usr/share/applications/thunar.desktop
for b in /var/lib/snapd/desktop/applications/firefox_firefox.desktop /usr/share/applications/firefox.desktop \
         /usr/share/applications/google-chrome.desktop /usr/share/applications/chromium.desktop; do
  [[ -f "$b" ]] && { item browser "$b"; break; }
done
item terminal  /usr/share/applications/xfce4-terminal.desktop
item editor    /usr/share/applications/org.xfce.mousepad.desktop
item settings  /usr/share/applications/xfce-settings-manager.desktop
ARR="[$(IFS=,; echo "${ITEMS[*]}")]"
gsettings set $P dock-items "$ARR"            2>/dev/null
gsettings set $P theme 'LiquidGlass'          2>/dev/null
gsettings set $P icon-size 48                 2>/dev/null
gsettings set $P zoom-enabled true            2>/dev/null
gsettings set $P zoom-percent 160             2>/dev/null
gsettings set $P hide-mode 'window-dodge'     2>/dev/null
gsettings set $P position 'bottom'            2>/dev/null
gsettings set $P alignment 'center'           2>/dev/null
gsettings set $P show-dock-item false         2>/dev/null
pkill -x plank; (sleep 1; plank >/dev/null 2>&1 &)

# --- Композитор
"$BIN/glassdesk-compositor"
echo "GlassDesk применён."
APPLY

cat > "$BIN/glassdesk-panel" <<'PANEL'
#!/usr/bin/env bash
# Пересобирает верхнюю панель: [логотип-меню][меню приложения] ...... [трей][звук][батарея][часы]
GD="$HOME/.local/share/glassdesk"
XML="$HOME/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml"
mkdir -p "$(dirname "$XML")"
APPMENU=""; IDS='<value type="int" value="1"/>'
if [[ "$(cat "$GD/have_appmenu" 2>/dev/null)" == 1 ]]; then
  APPMENU='<property name="plugin-2" type="string" value="appmenu"><property name="bold-application-name" type="bool" value="true"/><property name="compact-mode" type="bool" value="false"/></property>'
  IDS="$IDS"'<value type="int" value="2"/>'
fi
IDS="$IDS"'<value type="int" value="3"/><value type="int" value="4"/><value type="int" value="5"/><value type="int" value="6"/><value type="int" value="7"/>'

# xfconfd держит конфиг в памяти — останавливаем панель и демон, пишем, запускаем
xfce4-panel --quit 2>/dev/null; pkill -x xfconfd 2>/dev/null; sleep 0.5
cat > "$XML" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-panel" version="1.0">
  <property name="configver" type="int" value="2"/>
  <property name="panels" type="array">
    <value type="int" value="1"/>
    <property name="dark-mode" type="bool" value="true"/>
    <property name="panel-1" type="empty">
      <property name="position" type="string" value="p=6;x=0;y=0"/>
      <property name="length" type="uint" value="100"/>
      <property name="position-locked" type="bool" value="true"/>
      <property name="size" type="uint" value="28"/>
      <property name="icon-size" type="uint" value="16"/>
      <property name="enter-opacity" type="uint" value="100"/>
      <property name="leave-opacity" type="uint" value="100"/>
      <property name="background-style" type="uint" value="1"/>
      <property name="background-rgba" type="array">
        <value type="double" value="0.08"/><value type="double" value="0.08"/>
        <value type="double" value="0.10"/><value type="double" value="0.38"/>
      </property>
      <property name="plugin-ids" type="array">$IDS</property>
    </property>
  </property>
  <property name="plugins" type="empty">
    <property name="plugin-1" type="string" value="applicationsmenu">
      <property name="button-icon" type="string" value="glassdesk-logo"/>
      <property name="show-button-title" type="bool" value="false"/>
      <property name="show-generic-names" type="bool" value="false"/>
    </property>
    $APPMENU
    <property name="plugin-3" type="string" value="separator">
      <property name="expand" type="bool" value="true"/>
      <property name="style" type="uint" value="0"/>
    </property>
    <property name="plugin-4" type="string" value="systray">
      <property name="square-icons" type="bool" value="true"/>
      <property name="icon-size" type="uint" value="16"/>
    </property>
    <property name="plugin-5" type="string" value="pulseaudio">
      <property name="enable-keyboard-shortcuts" type="bool" value="true"/>
    </property>
    <property name="plugin-6" type="string" value="power-manager-plugin"/>
    <property name="plugin-7" type="string" value="clock">
      <property name="mode" type="uint" value="2"/>
      <property name="digital-layout" type="uint" value="3"/>
      <property name="digital-time-format" type="string" value="%a %-d %b   %H:%M"/>
      <property name="digital-format" type="string" value="%a %-d %b   %H:%M"/>
      <property name="digital-time-font" type="string" value="Inter Semi-Bold 10"/>
    </property>
  </property>
</channel>
EOF
(xfce4-panel >/dev/null 2>&1 &)
PANEL

chmod +x "$BIN"/glassdesk-*

# --- Автозапуск при входе
mkdir -p "$CONF/autostart"
cat > "$CONF/autostart/glassdesk-compositor.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=GlassDesk compositor
Exec=$BIN/glassdesk-compositor
OnlyShowIn=XFCE;
X-GNOME-Autostart-enabled=true
EOF
cat > "$CONF/autostart/glassdesk-dock.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=GlassDesk dock
Exec=sh -c "sleep 2; plank"
OnlyShowIn=XFCE;
EOF
# Одноразовая настройка при первом входе в XFCE
cat > "$CONF/autostart/glassdesk-firstrun.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=GlassDesk first run
Exec=sh -c "sleep 4; $BIN/glassdesk-apply && rm -f $CONF/autostart/glassdesk-firstrun.desktop"
OnlyShowIn=XFCE;
EOF
# Убираем «тяжёлое» из автозапуска XFCE (не нужно на десктопе-маке)
for f in xscreensaver light-locker print-applet blueman update-notifier; do
  [[ -f /etc/xdg/autostart/$f.desktop ]] && printf '[Desktop Entry]\nHidden=true\n' > "$CONF/autostart/$f.desktop"
done

# Экран входа LightDM в том же стиле
if [[ $NEW_LIGHTDM == 1 ]] || [[ -d /etc/lightdm ]]; then
  sudo mkdir -p /usr/share/backgrounds/glassdesk
  sudo cp "$GD_HOME/wallpapers/dark.png" /usr/share/backgrounds/glassdesk/dark.png
  sudo cp -r "$HOME/.themes/WhiteSur-Dark" /usr/share/themes/ 2>/dev/null || true
  sudo tee /etc/lightdm/lightdm-gtk-greeter.conf >/dev/null <<'EOF'
[greeter]
background=/usr/share/backgrounds/glassdesk/dark.png
theme-name=WhiteSur-Dark
font-name=Inter 11
indicators=~spacer;~clock;~spacer;~session;~power
clock-format=%A, %-d %B  %H:%M
EOF
fi

# Если уже сидим в XFCE — применяем сразу
if [[ "${XDG_CURRENT_DESKTOP:-}" == *XFCE* ]]; then
  "$BIN/glassdesk-apply"
  rm -f "$CONF/autostart/glassdesk-firstrun.desktop"
fi

say "Готово!"
cat <<EOF

  1. Выйди из системы.
  2. На экране входа выбери сессию «Xfce Session» (шестерёнка / значок сессии).
  3. Войди — всё настроится само за пару секунд.

  Super+Space  — Spotlight          Super+A / F4 — Launchpad
  Super+Q      — закрыть окно       Shift+Super+3/4 — скриншот
  glassdesk-theme light|dark        — светлая / тёмная тема
  glassdesk-apply                   — переприменить всё, если что-то слетело
EOF
