#!/bin/sh
ram_pct=$(awk '/MemTotal:/ {t=$2} /MemAvailable:/ {a=$2} END {if (t>0) printf "%.0f", (t-a)*100/t; else print 0}' /proc/meminfo)

read -r _ u1 n1 s1 i1 w1 q1 sq1 _ < /proc/stat
sleep 0.3
read -r _ u2 n2 s2 i2 w2 q2 sq2 _ < /proc/stat
tot1=$((u1+n1+s1+i1+w1+q1+sq1))
tot2=$((u2+n2+s2+i2+w2+q2+sq2))
idle1=$((i1+w1))
idle2=$((i2+w2))
dt=$((tot2 - tot1))
di=$((idle2 - idle1))
if [ "$dt" -gt 0 ]; then
    cpu_pct=$(( (dt - di) * 100 / dt ))
else
    cpu_pct=0
fi

temp=0
for z in /sys/class/thermal/thermal_zone*/temp; do
    [ -r "$z" ] || continue
    v=$(cat "$z" 2>/dev/null)
    if [ -n "$v" ] && [ "$v" -gt 0 ] 2>/dev/null; then
        c=$((v / 1000))
        [ "$c" -gt "$temp" ] && temp="$c"
    fi
done
printf "%s %s %s\n" "$ram_pct" "$cpu_pct" "$temp"
