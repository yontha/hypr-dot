#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
config="${XDG_CONFIG_HOME:-$HOME/.config}"
stamp="$(date +%Y%m%d-%H%M%S)"

[ "$(id -u)" -ne 0 ] || { echo "sudo ile değil, normal kullanıcıyla çalıştır."; exit 1; }
command -v pacman >/dev/null || { echo "Bu betik sadece Arch tabanlı sistemlerde çalışır."; exit 1; }
[ -d "$repo/wallpapers" ] || { echo "wallpapers klasörü bulunamadı."; exit 1; }

pkgs=(hyprland hyprlock hypridle hyprsunset hyprpicker hyprpolkitagent
    quickshell awww foot alacritty kitty dolphin breeze plasma-integration
    grim slurp wl-clipboard cliphist libnotify brightnessctl playerctl
    pipewire pipewire-pulse wireplumber libpulse upower
    networkmanager network-manager-applet python ttf-jetbrains-mono-nerd
    btop pulsemixer yazi)
# tlp kuruluysa power-profiles-daemon ile çakışır
pacman -Qq tlp >/dev/null 2>&1 || pkgs+=(power-profiles-daemon)

echo "==> Paketler kuruluyor"
sudo pacman -Syu --needed "${pkgs[@]}"
# başka bir ağ yöneticisi çalışıyorsa bağlantını bozmamak için dokunma
if systemctl is-active --quiet systemd-networkd || systemctl is-active --quiet iwd; then
    echo "    Başka bir ağ servisi çalışıyor, NetworkManager etkinleştirilmedi."
else
    sudo systemctl enable --now NetworkManager
fi
if pacman -Qq power-profiles-daemon >/dev/null 2>&1; then
    sudo systemctl enable --now power-profiles-daemon
fi

echo "==> Eski ayarlar yedekleniyor"
for d in hypr quickshell kitty; do
    if [ -d "$config/$d" ]; then
        cp -a "$config/$d" "$config/$d.bak-$stamp"
        echo "    $config/$d.bak-$stamp"
    fi
done

echo "==> Ayarlar kopyalanıyor"
mkdir -p "$config/hypr" "$config/quickshell" "$config/kitty"
cp -R "$repo/hypr/." "$config/hypr/"
cp -R "$repo/quickshell/." "$config/quickshell/"
cp -R "$repo/kitty/." "$config/kitty/"
ln -sfn "$config/kitty/theme-dark.conf" "$config/kitty/current-theme.conf"
chmod +x "$config/quickshell/scripts/"*.sh

echo "==> Duvar kağıtları kopyalanıyor"
walls="$HOME/wallpapers"
dark_dir="$HOME/.config/wallpapers/wallpapers-dark"
light_dir="$HOME/.config/wallpapers/wallpapers-light"
mkdir -p "$walls" "$dark_dir" "$light_dir"
for f in "$repo/wallpapers/"*.png; do
    name="$(basename "$f")"
    [ -e "$walls/$name" ] || cp "$f" "$walls/$name"
    case "$name" in
        3.png|7.png|9.png|13.png|15.png|16.png|31.png) dest="$light_dir" ;;
        *) dest="$dark_dir" ;;
    esac
    [ -e "$dest/$name" ] || ln "$walls/$name" "$dest/$name" 2>/dev/null || cp "$f" "$dest/$name"
done
[ -e "$walls/dark.png" ] || cp "$repo/wallpapers/36.png" "$walls/dark.png"
[ -e "$walls/light.png" ] || cp "$repo/wallpapers/3.png" "$walls/light.png"

echo "==> Bitti. Oturumu kapatıp Hyprland ile giriş yap."
