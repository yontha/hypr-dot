# Hyprland + Quickshell dotfiles

Sade, köşeli ve koyu/açık temalı bir Hyprland masaüstü. Üst bar ve paneller Quickshell ile yazıldı.

## Özellikler

- Quickshell bar: saat, takvim, ses, medya, güç, ekran ayarları, bildirimler, pano geçmişi, uygulama başlatıcı, duvar kağıdı seçici
- Koyu / açık tema geçişi (duvar kağıdı, Alacritty, Kitty)
- hyprlock ile kilit ekranı, hypridle ile 5 dk'da kilit ve 15 dk'da uyku

## Gereksinimler

Arch tabanlı bir dağıtım ve Lua config destekleyen Hyprland (0.55+).

```sh
sudo pacman -S --needed hyprland hyprlock hypridle hyprsunset hyprpicker hyprpolkitagent \
  quickshell awww foot alacritty kitty dolphin breeze plasma-integration \
  grim slurp wl-clipboard cliphist libnotify brightnessctl playerctl \
  pipewire pipewire-pulse wireplumber libpulse power-profiles-daemon upower \
  networkmanager network-manager-applet python ttf-jetbrains-mono-nerd \
  btop pulsemixer yazi

sudo systemctl enable --now NetworkManager power-profiles-daemon
```

## Kurulum

> Mevcut ayarlarının üzerine yazılır, önce yedek al.

```sh
git clone https://github.com/yontha/hypr-dot.git
cd hypr-dot

cp -r ~/.config/hypr ~/.config/hypr.bak 2>/dev/null
cp -r ~/.config/quickshell ~/.config/quickshell.bak 2>/dev/null

mkdir -p ~/.config/hypr ~/.config/quickshell ~/wallpapers
cp -r hypr/. ~/.config/hypr/
cp -r quickshell/. ~/.config/quickshell/
chmod +x ~/.config/quickshell/scripts/*.sh
```

Ardından Hyprland oturumunu yeniden başlat.

## Duvar kağıtları

Repoda görsel yok, kendi görsellerini ekle:

| Yol | Kullanım |
| --- | --- |
| `~/wallpapers/dark.png` | Koyu tema |
| `~/wallpapers/light.png` | Açık tema |
| `~/wallpapers/` | Seçicide listelenen görseller |
| `~/.config/wallpapers/wallpapers-dark/` | `dark` komutu (rastgele) |
| `~/.config/wallpapers/wallpapers-light/` | `light` komutu (rastgele) |

## Kendine göre ayarla

- **Klavye:** `hyprland.lua` içinde `kb_layout = "tr"`.
- **Ekran kartı:** Birden fazla kartın varsa `hyprland.lua` sonundaki `AQ_DRM_DEVICES` satırını düzenle.
- **Monitör:** Varsayılan `preferred`, `auto`, ölçek `1`.

## Kısayollar

| Tuş | İşlev |
| --- | --- |
| `Super + R / T / Y` | foot / Alacritty / Kitty |
| `Super + E` | Dolphin |
| `Super + D` | Uygulama başlatıcı |
| `Super + W` | Duvar kağıdı seçici |
| `Super + C` | Pano geçmişi |
| `Super + B` | Barı gizle / göster |
| `Super + /` | Komut satırı (`btop`, `wifi`, `vol`, `files`, `dark`, `light`) |
| `Super + Q` | Pencereyi kapat |
| `Super + M` | Hyprland'den çık |
| `Super + F` | Tam ekran |
| `Super + V` | Yüzen pencere |
| `Super + L` | Ekranı kilitle |
| `Super + G` | Boşlukları aç / kapat |
| `Super + H` / `Super + Shift + H` | Pencereyi gizle / gizlenenleri göster |
| `Super + 1-9` | Çalışma alanı (`Shift` ile pencereyi taşı) |
| `Super + Yön` | Pencereyi taşı (`Shift` ile odak değiştir) |
| `Super + Fare tekeri` / `Super + 0` | Yakınlaştır / sıfırla |
| `Print` / `Shift + Print` | Tam ekran / alan görüntüsü |
| `Super + Shift + S` | Alanı panoya kopyala |

## Yapı

```
hypr/         hyprland.lua, hypridle.conf, hyprlock.conf
quickshell/   shell.qml, scripts/
```
