# Hyprland + Quickshell dotfiles

Sade, köşeli ve koyu/açık temalı bir Hyprland masaüstü. Üst bar ve paneller Quickshell ile yazıldı.

![Ekran görüntüsü](on.png)

## Özellikler

- Quickshell bar: saat, takvim, ses, medya, güç, ekran ayarları, bildirimler, pano geçmişi, uygulama başlatıcı, duvar kağıdı seçici
- Koyu / açık tema geçişi (duvar kağıdı, Alacritty, Kitty)
- hyprlock ile kilit ekranı, hypridle ile 5 dk'da kilit ve 15 dk'da uyku

## Kurulum

| Dağıtım | Hyprland kaynağı |
| --- | --- |
| Arch tabanlı | Resmi depo |
| Fedora | `nett00n/hyprland` COPR (üçüncü taraf) |
| Debian 13+ | Trixie'de `trixie-backports` |

```sh
git clone --depth 1 https://github.com/yontha/hypr-dot.git
cd hypr-dot
bash install.sh
```

Betik paketleri kurar (Arch ve Fedora'da sistemi de günceller), Quickshell'in en son sürümünü derler, eski `hypr`, `quickshell` ve `kitty` ayarlarını yedekleyip yenilerini kopyalar. Fedora ve Debian'da `awww` da derlenir ve yazı tipi indirilir.

> Fedora ve Debian kurulumu henüz gerçek sistemde denenmedi.

Qt güncellendikten sonra Quickshell açılmazsa `bash install.sh` komutunu tekrar çalıştır. `yazi` yalnızca Arch'ta otomatik kurulur.

## Duvar kağıtları

Görseller `wallpapers/` klasöründe. Çoğu **1366x768**; `3.png` (1675x939) ve `16.png` (1920x1080) farklı. Daha yüksek çözünürlüklü ekranlarda büyütüldükleri için bulanık görünebilirler.

Kurulumda `~/wallpapers/` içine kopyalanırlar. Koyu tema `36.png`, açık tema `3.png` ile başlar; değiştirmek için `~/wallpapers/dark.png` veya `light.png` dosyasının üzerine yaz.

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
kitty/        kitty.conf, koyu ve açık tema
wallpapers/   duvar kağıtları
install.sh    kurulum betiği
```
