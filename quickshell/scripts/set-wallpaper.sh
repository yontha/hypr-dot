#!/bin/sh
wp="$1"
[ -f "$wp" ] || exit 1
mkdir -p "$HOME/.cache" "$HOME/.config/hypr"
printf "%s\n" "$wp" > "$HOME/.cache/current-wallpaper"
ln -sf "$wp" "$HOME/.config/hypr/lock-wallpaper.png"
exec awww img "$wp" \
    --transition-type grow \
    --transition-pos 0.5,0.5 \
    --transition-duration 0.7 \
    --transition-fps 60
