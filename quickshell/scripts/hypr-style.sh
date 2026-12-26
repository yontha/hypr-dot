#!/bin/sh
# Quickshell OutQuint egrisi ile uyumlu Hyprland animasyon ve kenarlik ayarlari
hyprctl keyword animations:enabled true
hyprctl keyword bezier "outquint, 0.22, 1, 0.36, 1"
hyprctl keyword animation "windowsIn, 1, 3, outquint, slide"
hyprctl keyword animation "windowsOut, 1, 2.5, outquint, popin 94%"
hyprctl keyword animation "windowsMove, 1, 3, outquint"
hyprctl keyword animation "workspaces, 1, 3, outquint, slide"
hyprctl keyword animation "fade, 1, 2.5, outquint"
hyprctl keyword animation "border, 1, 2, outquint"

mode=$(cat "$HOME/.cache/quickshell-theme" 2>/dev/null || echo "dark")
"$HOME/.config/quickshell/scripts/theme.sh" "$mode"
