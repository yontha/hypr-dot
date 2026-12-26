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
sudo systemctl enable --now NetworkManager
if pacman -Qq power-profiles-daemon >/dev/null 2>&1; then
    sudo systemctl enable --now power-profiles-daemon
fi

echo "==> Eski ayarlar yedekleniyor"
for d in hypr quickshell; do
    if [ -d "$config/$d" ]; then
        cp -a "$config/$d" "$config/$d.bak-$stamp"
        echo "    $config/$d.bak-$stamp"
    fi
done

echo "==> Ayarlar kopyalanıyor"
mkdir -p "$config/hypr" "$config/quickshell"
cp -r "$repo/hypr/." "$config/hypr/"
cp -r "$repo/quickshell/." "$config/quickshell/"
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
