#!/bin/sh
sleep 0.28
if ! command -v hyprpicker >/dev/null 2>&1; then
    notify-send "Renk damlalığı" "hyprpicker kurulu değil (sudo pacman -S hyprpicker)"
    exit 1
fi
c=$(hyprpicker -a -f hex 2>/dev/null | tail -n1 | tr -d '[:space:]')
if [ -n "$c" ]; then
    command -v wl-copy >/dev/null 2>&1 && printf "%s" "$c" | wl-copy
    notify-send "Renk kopyalandı" "$c"
fi
