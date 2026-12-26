-- Qt (Dolphin vb.) uygulamalarının ~/.config/kdeglobals içindeki koyu temayı kullanması için
hl.env("QT_QPA_PLATFORMTHEME", "kde")

hl.config({
    input = {
        kb_layout = "tr",
        follow_mouse = 1,
        touchpad = {
            natural_scroll = false,
            disable_while_typing = true
        }
    },

    dwindle = {
        preserve_split = true,
        force_split = 2, -- 2: yeni pencereyi hep sağa veya alta açar
    },
    
    general = {
        gaps_in = 6,
        gaps_out = 10,
        border_size = 1,
        ["col.active_border"] = "rgba(888888ff)",
        ["col.inactive_border"] = "rgba(333333aa)",
        layout = "dwindle"
    },
    decoration = {
        rounding = 0,
        active_opacity = 0.94,
        inactive_opacity = 0.94,
        blur = {
            enabled = true,
            size = 4,
            passes = 2
        }
    }
})

hl.monitor({
    output = "",
    mode = "preferred",
    position = "auto",
    scale = 1
})

hl.on("hyprland.start", function()
    hl.exec_cmd("awww-daemon")
    hl.exec_cmd("quickshell")
    hl.exec_cmd("foot --server")
    hl.exec_cmd([[sh -c '"$HOME/.config/quickshell/scripts/hypr-style.sh"']])
    -- Şifre isteyen grafik uygulamalar (Dolphin disk bağlama vb.) için polkit ajanı
    hl.exec_cmd([[sh -c 'for p in /usr/lib/hyprpolkitagent/hyprpolkitagent /usr/libexec/hyprpolkitagent /usr/libexec/hyprpolkitagent/hyprpolkitagent; do [ -x "$p" ] && exec "$p"; done; systemctl --user start hyprpolkitagent']])
    -- Boşta kalınca kilitle / uyut (ayarlar ~/.config/hypr/hypridle.conf içinde)
    hl.exec_cmd("hypridle")
    -- nm-applet tray'e Quickshell hazır olduktan sonra kaydolmalı, o yüzden kısa bekleme
    hl.exec_cmd("sh -c 'sleep 2; nm-applet --indicator'")
    -- awww-daemon hazır olana kadar bekle, sonra ~/wallpapers/dark.png'yi koy
    -- (yoksa wallpapers-dark klasöründen rastgele birini seç)
    hl.exec_cmd([[sh -c 'for i in $(seq 1 50); do awww query >/dev/null 2>&1 && break; sleep 0.1; done; img=$(cat "$HOME/.cache/current-wallpaper" 2>/dev/null); [ -f "$img" ] || img="$HOME/wallpapers/dark.png"; [ -f "$img" ] || img=$(find "$HOME/.config/wallpapers/wallpapers-dark" -type f 2>/dev/null | shuf -n 1); [ -n "$img" ] && awww img "$img"']])
    -- Pano geçmişi (cliphist) - Wayland soketi hazır olunca başlat
    hl.exec_cmd([[sh -c 'mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/cliphist"; for i in $(seq 1 50); do [ -n "$WAYLAND_DISPLAY" ] && [ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/$WAYLAND_DISPLAY" ] && break; sleep 0.1; done; pgrep -fx "wl-paste --type text --watch cliphist store" >/dev/null || exec wl-paste --type text --watch cliphist store']])
    hl.exec_cmd([[sh -c 'mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/cliphist"; for i in $(seq 1 50); do [ -n "$WAYLAND_DISPLAY" ] && [ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/$WAYLAND_DISPLAY" ] && break; sleep 0.1; done; pgrep -fx "wl-paste --type image --watch cliphist store" >/dev/null || exec wl-paste --type image --watch cliphist store']])
end)

hl.window_rule({
    match = { class = "^(tui-float)$" },
    float = true,
    size = { 750, 480 },
    center = true
})

-- Tarayıcı, video, oyun ve görüntüleyici pencereleri saydam olmasın
-- (genel active/inactive_opacity ayarı renkleri soluklaştırıyor)
hl.window_rule({
    match = { class = "^(firefox|firefox-esr|zen|librewolf|chromium|brave-browser|google-chrome|vivaldi.*|mpv|vlc|org\\.kde\\.gwenview|com\\.obsproject\\.Studio|steam.*|discord|vesktop)$" },
    opaque = true
})
hl.window_rule({ match = { content = "video" }, opaque = true })
hl.window_rule({ match = { content = "game" }, opaque = true })

local mod = "SUPER"
hl.bind(mod .. " + R", hl.dsp.exec_cmd("foot"))
hl.bind(mod .. " + E", hl.dsp.exec_cmd("dolphin"))
hl.bind(mod .. " + T", hl.dsp.exec_cmd("alacritty"))
hl.bind(mod .. " + Y", hl.dsp.exec_cmd("kitty"))
hl.bind(mod .. " + W", hl.dsp.exec_cmd("quickshell ipc call bar togglePanel wallpaper"))
hl.bind(mod .. " + B", hl.dsp.exec_cmd("quickshell ipc call bar toggleBar"))
hl.bind(mod .. " + Q", hl.dsp.window.close())
hl.bind(mod .. " + M", hl.dsp.exit())
hl.bind(mod .. " + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mod .. " + slash", hl.dsp.exec_cmd("quickshell ipc call bar setMode command"))
-- ================= EKRAN YAKINLAŞTIRMA (CURSOR ZOOM) =================
local function set_zoom(factor)
    local clamped = math.max(1.0, math.min(4.0, factor))
    hl.config({ cursor = { zoom_factor = clamped } })
end

-- Super + Fare Tekerleği ile yakınlaştır / uzaklaştır, Super + 0 ile sıfırla
hl.bind(mod .. " + mouse_down", function()
    local current = hl.get_config("cursor.zoom_factor") or 1.0
    set_zoom(current + 0.5)
end)
hl.bind(mod .. " + mouse_up", function()
    local current = hl.get_config("cursor.zoom_factor") or 1.0
    set_zoom(current - 0.5)
end)
hl.bind(mod .. " + 0", function()
    set_zoom(1.0)
end)

-- ================= BOŞLUKLARI AÇ / KAPAT (GAPS TOGGLE) =================
local gaps_enabled = true
hl.bind(mod .. " + G", function()
    gaps_enabled = not gaps_enabled
    if gaps_enabled then
        hl.config({ general = { gaps_in = 6, gaps_out = 10, border_size = 1 } })
    else
        hl.config({ general = { gaps_in = 0, gaps_out = 0, border_size = 0 } })
    end
end)

-- Scratchpad (i3 tarzı pencere gizle / göster)
hl.bind(mod .. " + H", hl.dsp.window.move({ workspace = "special:magic", follow = false }))
hl.bind(mod .. " + SHIFT + H", hl.dsp.workspace.toggle_special("magic"))

for i = 1, 9 do
    hl.bind(mod .. " + " .. i, hl.dsp.focus({ workspace = i }))
    hl.bind(mod .. " + SHIFT + " .. i, hl.dsp.window.move({ workspace = i }))
end
hl.bind(mod .. " + D", hl.dsp.exec_cmd("quickshell ipc call bar togglePanel launcher"))
hl.bind(mod .. " + C", hl.dsp.exec_cmd("quickshell ipc call bar toggleClipboard"))

-- Ekranı kilitle
hl.bind(mod .. " + L", hl.dsp.exec_cmd("pidof hyprlock || hyprlock"))

-- Touchpad: 3 parmakla sağa/sola kaydırarak masaüstü değiştir
hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

-- Pencere Yönetimi
hl.bind("SUPER + F", hl.dsp.window.fullscreen({ mode = "fullscreen" }))

-- Pencereyi yüzer yap / geri al (i3: Mod+Shift+Space)
hl.bind(mod .. " + SHIFT + space", hl.dsp.window.float({ action = "toggle" }))

-- Fare ile pencere: Super + Sol Tık sürükle = taşı, Super + Sağ Tık sürükle = boyutlandır
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Super + Yön Tuşları: Pencerenin Yerini Değiştirme
hl.bind("SUPER + Left", hl.dsp.window.move({ direction = "l" }))
hl.bind("SUPER + Right", hl.dsp.window.move({ direction = "r" }))
hl.bind("SUPER + Up", hl.dsp.window.move({ direction = "u" }))
hl.bind("SUPER + Down", hl.dsp.window.move({ direction = "d" }))

-- Super + Shift + Yön Tuşları: Pencereler Arası Odak Değiştirme
hl.bind("SUPER + SHIFT + Left", hl.dsp.focus({ direction = "l" }))
hl.bind("SUPER + SHIFT + Right", hl.dsp.focus({ direction = "r" }))
hl.bind("SUPER + SHIFT + Up", hl.dsp.focus({ direction = "u" }))
hl.bind("SUPER + SHIFT + Down", hl.dsp.focus({ direction = "d" }))

-- Ekran Görüntüsü (grim + slurp + wl-clipboard)
-- Print: tüm ekran, ~/Pictures/Screenshots içine kaydeder
-- (hepsi bittiğinde bildirim gösterir; alan seçimi iptal edilirse hiçbir şey yapmaz. notify-send: libnotify paketi)
hl.bind("Print", hl.dsp.exec_cmd([[sh -c 'd="$HOME/Pictures/Screenshots"; mkdir -p "$d"; f="$d/$(date +%Y%m%d-%H%M%S).png"; grim "$f" && notify-send -a Ekran "Ekran görüntüsü kaydedildi" "$f"']]))
-- Shift + Print: seçtiğin alanı dosyaya kaydeder
hl.bind("SHIFT + Print", hl.dsp.exec_cmd([[sh -c 'd="$HOME/Pictures/Screenshots"; mkdir -p "$d"; g=$(slurp) || exit; f="$d/$(date +%Y%m%d-%H%M%S).png"; grim -g "$g" "$f" && notify-send -a Ekran "Alan görüntüsü kaydedildi" "$f"']]))
-- Super + Shift + S: seçtiğin alanı panoya kopyalar
hl.bind(mod .. " + SHIFT + S", hl.dsp.exec_cmd([[sh -c 'g=$(slurp) || exit; grim -g "$g" - | wl-copy && notify-send -a Ekran "Panoya kopyalandı"']]))

-- HP Laptop Fn / Medya / Parlaklık Tuşları (F2-F8)
-- Parlaklık tuşları: ayarı yapar ve yeni yüzdeyi Quickshell'e OSD olarak gönderir
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd([[sh -c 'p=$(brightnessctl -m -n2 set 5%- | cut -d, -f4); quickshell ipc call bar osd brightness "$p"']]), { ["repeat"] = true, locked = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd([[sh -c 'p=$(brightnessctl -m set 5%+ | cut -d, -f4); quickshell ipc call bar osd brightness "$p"']]), { ["repeat"] = true, locked = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"), { ["repeat"] = true, locked = true })
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"), { ["repeat"] = true, locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })

-- Birden fazla ekran kartın varsa: "ls -l /dev/dri/by-path" ile kendi kartını bul ve satırı aç
-- hl.exec_cmd("systemctl --user set-environment AQ_DRM_DEVICES=/dev/dri/by-path/pci-0000:00:01.0-card")
