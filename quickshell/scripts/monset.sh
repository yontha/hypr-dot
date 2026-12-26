#!/bin/sh
# kullanim: monset.sh AD MOD KONUM OLCEK [YANSITILAN_AD]
# Sirayla: hyprctl keyword -> hyprctl eval (lua) -> hyprctl dispatch (lua)
# Sonuc /tmp/quickshell-monitor.log dosyasina yazilir.
name="$1"; mode="$2"; pos="$3"; scale="$4"; mirror="$5"
log=/tmp/quickshell-monitor.log

kw="$name,$mode,$pos,$scale"
[ -n "$mirror" ] && kw="$kw,mirror,$mirror"

lua="hl.monitor({ output = \"$name\", mode = \"$mode\", position = \"$pos\", scale = $scale"
[ -n "$mirror" ] && lua="$lua, mirror = \"$mirror\""
lua="$lua })"

out=$(hyprctl keyword monitor "$kw" 2>&1)
echo "keyword  | $kw | $out" >> "$log"
[ "$out" = "ok" ] && exit 0

out=$(hyprctl eval "$lua" 2>&1)
echo "eval     | $lua | $out" >> "$log"
{ [ "$out" = "ok" ] || [ -z "$out" ]; } && exit 0

out=$(hyprctl dispatch "$lua" 2>&1)
echo "dispatch | $lua | $out" >> "$log"
[ "$out" = "ok" ] && exit 0

echo "HEPSI BASARISIZ" >> "$log"
exit 1
