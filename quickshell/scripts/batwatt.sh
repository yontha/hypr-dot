#!/bin/sh
for b in /sys/class/power_supply/BAT*; do
    [ -d "$b" ] || continue
    if [ -r "$b/power_now" ]; then
        LC_ALL=C awk '{printf "%.1fW\n", $1/1000000}' "$b/power_now"
    elif [ -r "$b/current_now" ] && [ -r "$b/voltage_now" ]; then
        LC_ALL=C awk 'NR==1{c=$1} NR==2{printf "%.1fW\n", (c*$1)/1000000000000}' "$b/current_now" "$b/voltage_now"
    fi
    break
done
