#!/bin/sh
dir="$HOME/wallpapers"
[ -d "$dir" ] || exit 0
find -L "$dir" -maxdepth 2 -type f -not -path '*/.*' -not -name dark.png -not -name light.png \
\( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' -o -iname '*.gif' -o -iname '*.bmp' \) \
-printf '%T@ %p\n' 2>/dev/null | sort -rn | cut -d' ' -f2-
