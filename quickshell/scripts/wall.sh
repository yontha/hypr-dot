#!/bin/sh
for i in $(seq 1 50); do awww query >/dev/null 2>&1 && break; sleep 0.1; done
img=$(cat "$HOME/.cache/current-wallpaper" 2>/dev/null)
[ -f "$img" ] || img=$(awww query 2>/dev/null | grep -o 'image: [^ ,]*' | head -1 | sed 's/^image: //')
[ -f "$img" ] || img="$HOME/wallpapers/dark.png"
[ -n "$img" ] && awww img "$img" --transition-type none
