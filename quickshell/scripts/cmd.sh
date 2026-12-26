#!/usr/bin/env bash
MODE="$1"
ARG=$(echo "$2" | xargs)

if [ "$MODE" = "launcher" ]; then
    [ -n "$ARG" ] && nohup $ARG >/dev/null 2>&1 &
    exit 0
fi

CMD=$(echo "$ARG" | tr '[:upper:]' '[:lower:]')
case "$CMD" in
    load|btop)
        kitty --class tui-float -e btop &
        ;;
    wifi|net)
        kitty --class tui-float -e nmtui &
        ;;
    vol|audio)
        kitty --class tui-float -e pulsemixer &
        ;;
    files|yazi)
        kitty --class tui-float -e yazi &
        ;;
    dark)
        IMG=$(find ~/.config/wallpapers/wallpapers-dark -type f | shuf -n 1)
        [ -n "$IMG" ] && awww img "$IMG" --transition-type none
        ;;
    light)
        IMG=$(find ~/.config/wallpapers/wallpapers-light -type f | shuf -n 1)
        [ -n "$IMG" ] && awww img "$IMG" --transition-type none
        ;;
esac
