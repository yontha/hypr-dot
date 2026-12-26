#!/bin/sh
mode="${1:-dark}"
state_file="$HOME/.cache/quickshell-theme"
alacritty_theme="$HOME/.config/alacritty/current-theme.toml"
alacritty_cfg="$HOME/.config/alacritty/alacritty.toml"
kitty_link="$HOME/.config/kitty/current-theme.conf"
lock_link="$HOME/.config/hypr/lock-wallpaper.png"

mkdir -p "$HOME/.cache" "$HOME/.config/alacritty" "$HOME/.config/kitty" "$HOME/.config/hypr"

if [ "$mode" = "light" ]; then
    alacritty_target="$HOME/.config/alacritty/theme-light.toml"
    kitty_target="$HOME/.config/kitty/theme-light.conf"
    wp="$HOME/wallpapers/light.png"
else
    mode="dark"
    alacritty_target="$HOME/.config/alacritty/theme-dark.toml"
    kitty_target="$HOME/.config/kitty/theme-dark.conf"
    wp="$HOME/wallpapers/dark.png"
fi

printf "%s\n" "$mode" > "$state_file"

# Alacritty: dosyayi dogrudan guncelle + touch ile canli yenileme tetikle
if [ -f "$alacritty_target" ]; then
    [ -L "$alacritty_theme" ] && rm -f "$alacritty_theme"
    cat "$alacritty_target" > "$alacritty_theme"
    [ -f "$alacritty_cfg" ] && touch "$alacritty_cfg"
fi

# Kitty: symlink degistir + SIGUSR1 ile canli yenile
prev_kitty=$(readlink -f "$kitty_link" 2>/dev/null)
if [ -f "$kitty_target" ] && [ "$prev_kitty" != "$kitty_target" ]; then
    ln -sf "$kitty_target" "$kitty_link"
    pkill -USR1 -x kitty 2>/dev/null || true
fi

[ -f "$wp" ] && ln -sf "$wp" "$lock_link"
