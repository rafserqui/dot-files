#!/bin/bash
# Omarchy-style weather for waybar (ported from omacom/omarchy omarchy-weather-{status,icon}).
#   weather.sh           -> waybar JSON: icon + temperature, status line as tooltip
#   weather.sh --notify  -> the Omarchy weather notice via notify-send

LOCATION="Barcelona"   # empty = auto-detect from IP (wttr.in); or pin it, e.g. "Barcelona"

notify() { notify-send -u low "$1"; }

fail() {
  if [[ ${1:-} == --notify ]]; then
    notify "Weather unavailable"
  else
    echo '{"text":"","tooltip":"Weather unavailable"}'
  fi
  exit 0
}

CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/waybar-weather.json"   # read by weather-popup.py

query=$(jq -rn --arg l "$LOCATION" '$l | @uri')
raw=$(curl -fsS --max-time 4 "https://wttr.in/${query}?format=j1" 2>/dev/null) || fail "$@"
data=$(jq -er '
  [ .current_condition[0].weatherCode,
    .current_condition[0].temp_C,
    .current_condition[0].windspeedKmph,
    .current_condition[0].winddir16Point,
    .nearest_area[0].areaName[0].value,
    .weather[0].astronomy[0].sunrise,
    .weather[0].astronomy[0].sunset ]
  | select(all(. != null and . != "")) | @tsv' <<< "$raw" 2>/dev/null) || fail "$@"

IFS=$'\t' read -r weather_code temp wind dir place sunrise sunset <<< "$data"
[[ $weather_code =~ ^[0-9]+$ ]] || fail "$@"
[[ -n $LOCATION ]] && place=$LOCATION
place=${place^}

# Cache the full report (plus the display name) for the forecast panel.
mkdir -p "${CACHE%/*}"
jq --arg place "$place" '. + {place: $place}' <<< "$raw" > "$CACHE.tmp" 2>/dev/null && mv -f "$CACHE.tmp" "$CACHE"

now_epoch=$(date +%s)
sunrise_epoch=$(date -d "today $sunrise" +%s 2>/dev/null || echo 0)
sunset_epoch=$(date -d "today $sunset" +%s 2>/dev/null || echo 0)
if (( sunrise_epoch > 0 && sunset_epoch > 0 && (now_epoch < sunrise_epoch || now_epoch >= sunset_epoch) )); then
  night=true
else
  night=false
fi

case $weather_code in
  113) [[ $night == "true" ]] && icon="" || icon="" ;;
  116) [[ $night == "true" ]] && icon="" || icon="" ;;
  119|122) icon="" ;;
  143|248|260) icon="" ;;
  176|263|353) [[ $night == "true" ]] && icon="" || icon="" ;;
  179|227|230|323|326|368) [[ $night == "true" ]] && icon="" || icon="" ;;
  182|185|281|284|311|314|317|320|350|362|365|374|377) icon="" ;;
  200|386|389|392|395) icon="" ;;
  266|293|296|299|302|305|308|356|359) icon="" ;;
  329|332|335|338|371) icon="" ;;
  *) icon="" ;;
esac

status="$place  ·  Temp ${temp}°C  ·  Wind $dir ${wind}km/h"

if [[ ${1:-} == --notify ]]; then
  notify "$status"
else
  jq -cn --arg text "$icon ${temp}°C" --arg tooltip "$status" '{$text, $tooltip}'
fi
