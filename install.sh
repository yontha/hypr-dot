#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
config="${XDG_CONFIG_HOME:-$HOME/.config}"
stamp="$(date +%Y%m%d-%H%M%S)"

[ "$(id -u)" -ne 0 ] || { echo "sudo ile değil, normal kullanıcıyla çalıştır."; exit 1; }
[ -d "$repo/wallpapers" ] || { echo "wallpapers klasörü bulunamadı."; exit 1; }

# shellcheck disable=SC1090,SC1091
. "${OS_RELEASE:-/etc/os-release}"
case " ${ID:-} ${ID_LIKE:-} " in
    *" arch "*) distro=arch ;;
    *" fedora "*) [ "$ID" = fedora ] && distro=fedora || distro="" ;;
    *) [ "${ID:-}" = debian ] && distro=debian || distro="" ;;
esac
[ -n "$distro" ] || { echo "Desteklenen sistemler: Arch tabanlı, Fedora, Debian 13+."; exit 1; }

build="${XDG_CACHE_HOME:-$HOME/.cache}/hypr-dot-build"

# depodaki en yeni vX.Y.Z etiketini indirir
fetch_latest() {
    local url="$1" dir="$2" tag
    tag="$(git ls-remote --tags --refs --sort=-v:refname "$url" | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+$' | sed -n 1p)"
    [ -n "$tag" ] || { echo "Sürüm bulunamadı: $url"; exit 1; }
    echo "    $url $tag"
    rm -rf "$dir"
    git clone --depth 1 --branch "$tag" "$url" "$dir"
}

install_arch() {
    local pkgs=(hyprland hyprlock hypridle hyprsunset hyprpicker hyprpolkitagent
        awww foot alacritty kitty dolphin breeze plasma-integration
        grim slurp wl-clipboard cliphist libnotify brightnessctl playerctl
        pipewire pipewire-pulse wireplumber libpulse upower
        networkmanager network-manager-applet python ttf-jetbrains-mono-nerd
        btop pulsemixer yazi
        git cmake ninja gcc pkgconf qt6-base qt6-declarative qt6-shadertools
        qt6-svg qt6-wayland spirv-tools cli11 wayland wayland-protocols libdrm jemalloc)
    # tlp kuruluysa power-profiles-daemon ile çakışır
    pacman -Qq tlp >/dev/null 2>&1 || pkgs+=(power-profiles-daemon)
    sudo pacman -Syu --needed "${pkgs[@]}"
}

install_fedora() {
    sudo dnf upgrade --refresh
    sudo dnf install dnf-plugins-core
    # Fedora deposunda güncel Hyprland yok: üçüncü taraf COPR deposu
    sudo dnf copr enable nett00n/hyprland
    sudo dnf install hyprland hyprlock hypridle hyprsunset hyprpicker hyprpolkitagent cliphist \
        git cmake ninja-build gcc-c++ pkgconf-pkg-config \
        qt6-qtbase-devel qt6-qtbase-private-devel qt6-qtdeclarative-devel \
        qt6-qtdeclarative-private-devel qt6-qtshadertools-devel qt6-qtsvg-devel \
        qt6-qtwayland-devel spirv-tools cli11-devel wayland-devel wayland-protocols-devel \
        libdrm-devel jemalloc-devel pipewire-devel \
        cargo lz4-devel dav1d-devel libxkbcommon-devel curl xz
    sudo dnf install --skip-unavailable foot alacritty kitty dolphin plasma-breeze \
        plasma-integration grim slurp wl-clipboard libnotify brightnessctl playerctl \
        pipewire pipewire-pulseaudio wireplumber pulseaudio-utils upower \
        NetworkManager network-manager-applet python3 btop pulsemixer
    # Fedora'da powerprofilesctl genelde tuned-ppd ile gelir
    command -v powerprofilesctl >/dev/null || sudo dnf install --skip-unavailable tuned-ppd
}

install_debian() {
    local bpo=() p avail=() missing=()
    sudo apt-get update
    case "${VERSION_CODENAME:-}" in
        bookworm|bullseye|buster) echo "Debian 13 veya üzeri gerekiyor."; exit 1 ;;
        trixie)
            echo "deb http://deb.debian.org/debian trixie-backports main" |
                sudo tee /etc/apt/sources.list.d/hypr-dot-backports.list >/dev/null
            sudo apt-get update
            bpo=(-t trixie-backports) ;;
    esac
    sudo apt-get install "${bpo[@]}" hyprland hyprlock hypridle hyprsunset hyprpicker hyprpolkitagent
    sudo apt-get install git cmake ninja-build g++ pkgconf \
        qt6-base-dev qt6-base-private-dev qt6-declarative-dev qt6-declarative-private-dev \
        qt6-shadertools-dev qt6-svg-dev qt6-wayland qt6-wayland-dev qt6-wayland-private-dev \
        qml6-module-qtquick qml6-module-qtquick-window qml6-module-qtqml-workerscript \
        spirv-tools libcli11-dev libwayland-dev wayland-protocols libdrm-dev libjemalloc-dev \
        libpipewire-0.3-dev rustup liblz4-dev libdav1d-dev libxkbcommon-dev curl xz-utils
    local want=(foot alacritty kitty dolphin breeze plasma-integration grim slurp
        wl-clipboard cliphist libnotify-bin brightnessctl playerctl pipewire pipewire-pulse
        wireplumber pulseaudio-utils upower network-manager python3 btop pulsemixer)
    if apt-cache show network-manager-applet >/dev/null 2>&1; then
        want+=(network-manager-applet)
    else
        want+=(network-manager-gnome)
    fi
    dpkg -s tlp >/dev/null 2>&1 || want+=(power-profiles-daemon)
    for p in "${want[@]}"; do
        if apt-cache show "$p" >/dev/null 2>&1; then avail+=("$p"); else missing+=("$p"); fi
    done
    sudo apt-get install "${avail[@]}"
    [ "${#missing[@]}" -eq 0 ] || echo "    Depoda bulunamadı: ${missing[*]}"
}

build_quickshell() {
    fetch_latest https://github.com/quickshell-mirror/quickshell "$build/quickshell"
    cmake -GNinja -S "$build/quickshell" -B "$build/quickshell/build" \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr/local \
        -DDISTRIBUTOR="hypr-dot ($distro)" -DCRASH_HANDLER=OFF -DSCREENCOPY=OFF \
        -DSERVICE_PAM=OFF -DSERVICE_POLKIT=OFF -DX11=OFF -DI3=OFF
    cmake --build "$build/quickshell/build"
    sudo cmake --install "$build/quickshell/build"
}

build_awww() {
    local cargo=(cargo)
    if [ "$distro" = debian ]; then
        # Debian'ın rustc sürümü eski kalabiliyor
        rustup toolchain install stable --profile minimal
        cargo=(rustup run stable cargo)
    fi
    fetch_latest https://codeberg.org/LGFae/awww.git "$build/awww"
    (cd "$build/awww" && "${cargo[@]}" build --release)
    sudo install -Dm755 "$build/awww/target/release/awww" /usr/local/bin/awww
    sudo install -Dm755 "$build/awww/target/release/awww-daemon" /usr/local/bin/awww-daemon
}

install_font() {
    local dir="$HOME/.local/share/fonts/JetBrainsMonoNerd"
    mkdir -p "$dir" "$build"
    curl -fL -o "$build/font.tar.xz" \
        https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.tar.xz
    tar -xJf "$build/font.tar.xz" -C "$dir"
    fc-cache -f
}

echo "==> Paketler kuruluyor ($distro)"
"install_$distro"
mkdir -p "$build"
echo "==> Quickshell derleniyor (birkaç dakika sürebilir)"
build_quickshell
if [ "$distro" != arch ]; then
    echo "==> awww derleniyor"
    build_awww
    echo "==> Yazı tipi kuruluyor"
    install_font
fi

# başka bir ağ yöneticisi çalışıyorsa bağlantını bozmamak için dokunma
if systemctl is-active --quiet systemd-networkd || systemctl is-active --quiet iwd; then
    echo "    Başka bir ağ servisi çalışıyor, NetworkManager etkinleştirilmedi."
else
    sudo systemctl enable --now NetworkManager
fi
if systemctl cat power-profiles-daemon >/dev/null 2>&1; then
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
