#!/bin/bash
# Omarchy-style weather for waybar (single Open-Meteo source shared with weather-popup.py).
#   weather.sh           -> waybar JSON: icon + temperature, status line as tooltip
#   weather.sh --notify  -> the Omarchy weather notice via notify-send
#   weather.sh --refresh -> force-refresh cache, sync bar, and notify via notify-send
#   weather.sh --cache   -> prints the shared cache JSON (refreshing & syncing bar if stale)

LOCATION="Barcelona"   # empty = auto-detect from IP; or pin it, e.g. "Barcelona"

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}"
CACHE="$CACHE_DIR/waybar-weather.json"
LOC_CACHE="$CACHE_DIR/waybar-weather-location.json"
USER_AGENT="waybar-weather/1.0"  # Open-Meteo answers curl's default UA with 403
CACHE_TTL=900                    # matches waybar interval (15 min)
SYNC_TTL=5                       # reuse just-fetched cache when synced via RTMIN+8
IP_LOC_TTL=3600

notify() { notify-send -u low "$@"; }

fail() {
  case ${1:-} in
    --notify)  notify "Weather unavailable"; exit 0 ;;
    --refresh) notify "Weather update failed"; exit 0 ;;
    --cache)   exit 1 ;;
    *)         echo '{"text":"","tooltip":"Weather unavailable"}'; exit 0 ;;
  esac
}

cache_valid() {
  local max_age=$1
  [[ -r $CACHE ]] || return 1
  local now mtime
  now=$(date +%s)
  mtime=$(stat -c %Y "$CACHE" 2>/dev/null || echo 0)
  (( now - mtime < max_age )) || return 1
  jq -e --arg loc "$LOCATION" '
    .source == "open-meteo"
    and .location_query == $loc
    and (.place | type == "string" and length > 0)
    and (.status | type == "string" and length > 0)
    and (.current.icon | type == "string" and length > 0)
    and (.current.temp | type == "string" and length > 0)
  ' "$CACHE" >/dev/null 2>&1
}

resolve_location() {
  local loc_json=""
  if [[ -r $LOC_CACHE ]]; then
    local now mtime
    now=$(date +%s)
    mtime=$(stat -c %Y "$LOC_CACHE" 2>/dev/null || echo 0)
    if [[ -n $LOCATION ]] || (( now - mtime < IP_LOC_TTL )); then
      loc_json=$(jq -ce --arg q "$LOCATION" '
        select(.query == $q and (.lat | type == "string" and length > 0)
               and (.lon | type == "string" and length > 0)
               and (.place | type == "string" and length > 0))
      ' "$LOC_CACHE" 2>/dev/null || true)
    fi
  fi

  if [[ -z $loc_json ]]; then
    local loc_raw
    if [[ -n $LOCATION ]]; then
      local query
      query=$(jq -rn --arg l "$LOCATION" '$l | @uri')
      loc_raw=$(curl -fsS --max-time 6 -A "$USER_AGENT" \
        "https://geocoding-api.open-meteo.com/v1/search?name=${query}&count=1" 2>/dev/null) || return 1
      loc_json=$(jq -ce --arg q "$LOCATION" --arg place "${LOCATION^}" '
        .results[0]
        | select(.latitude != null and .longitude != null)
        | {query: $q, lat: (.latitude | tostring), lon: (.longitude | tostring), place: $place}
      ' <<< "$loc_raw" 2>/dev/null) || return 1
    else
      loc_raw=$(curl -fsS --max-time 6 -A "$USER_AGENT" "https://get.geojs.io/v1/ip/geo.json" 2>/dev/null) \
        || loc_raw=$(curl -fsS --max-time 6 -A "$USER_AGENT" "https://ipwho.is/" 2>/dev/null) \
        || return 1
      loc_json=$(jq -ce '
        select(.latitude != null and .longitude != null and (.city // "" | length > 0))
        | {query: "", lat: (.latitude | tostring), lon: (.longitude | tostring), place: .city}
      ' <<< "$loc_raw" 2>/dev/null) || return 1
    fi
    mkdir -p "$CACHE_DIR"
    printf '%s\n' "$loc_json" > "${LOC_CACHE}.tmp.$$" && mv -f "${LOC_CACHE}.tmp.$$" "$LOC_CACHE"
  fi

  IFS=$'\t' read -r lat lon place < <(jq -er '[.lat, .lon, .place] | @tsv' <<< "$loc_json") || return 1
  place=${place^}
}

fetch_weather() {
  local lat lon place raw parsed url
  resolve_location || return 1
  url="https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lon}&daily=weather_code,temperature_2m_max,temperature_2m_min&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,wind_direction_10m,weather_code,is_day&forecast_days=4&timezone=auto"
  raw=$(curl -fsS --max-time 6 -A "$USER_AGENT" "$url" 2>/dev/null) || return 1

  parsed=$(jq -ce --arg loc "$LOCATION" --arg place "$place" '
    def icon($code; $night):
      if $code == 0 then (if $night then "" else "" end)
      elif $code == 1 or $code == 2 then (if $night then "" else "" end)
      elif $code == 3 then ""
      elif $code == 45 or $code == 48 then (if $night then "" else "" end)
      elif ($code == 51 or $code == 53 or $code == 55 or $code == 56 or $code == 57
            or $code == 61 or $code == 63 or $code == 65 or $code == 66 or $code == 67
            or $code == 80 or $code == 81 or $code == 82) then ""
      elif ($code == 71 or $code == 73 or $code == 75 or $code == 77
            or $code == 85 or $code == 86) then ""
      elif ($code == 95 or $code == 96 or $code == 99) then ""
      else ""
      end;
    def rnd: (round + 0) | tostring;
    def compass($deg):
      ["N","NNE","NE","ENE","E","ESE","SE","SSE","S","SSW","SW","WSW","W","WNW","NW","NNW"][
        (((($deg + 11.25) / 22.5 | floor) % 16) + 16) % 16
      ];

    .current as $c
    | .daily as $d
    | select(
        $c.temperature_2m != null
        and $c.apparent_temperature != null
        and $c.relative_humidity_2m != null
        and $c.wind_speed_10m != null
        and $c.wind_direction_10m != null
        and $c.weather_code != null
        and $c.is_day != null
      )
    | ($c.temperature_2m | rnd) as $temp
    | ($c.apparent_temperature | rnd) as $feels
    | ($c.wind_speed_10m | rnd) as $wind_speed
    | compass($c.wind_direction_10m) as $wind_dir
    | ($c.relative_humidity_2m | rnd) as $humid
    | icon($c.weather_code; $c.is_day == 0) as $cur_icon
    | {
        source: "open-meteo",
        location_query: $loc,
        place: $place,
        status: "\($place)  ·  Temp \($temp)°C  ·  Wind \($wind_dir) \($wind_speed)km/h",
        current: {
          weather_code: $c.weather_code,
          is_day: $c.is_day,
          icon: $cur_icon,
          temp: $temp,
          feels: "\($feels)°C",
          wind: "\($wind_speed) km/h",
          wind_speed: $wind_speed,
          wind_dir: $wind_dir,
          humid: "\($humid)%"
        },
        days: [
          range(0; ($d.time // [] | length)) as $i
          | select(
              $d.time[$i] != null
              and $d.weather_code[$i] != null
              and $d.temperature_2m_max[$i] != null
              and $d.temperature_2m_min[$i] != null
            )
          | {
              date: $d.time[$i],
              icon: icon($d.weather_code[$i]; false),
              max: ($d.temperature_2m_max[$i] | rnd),
              min: ($d.temperature_2m_min[$i] | rnd)
            }
        ]
      }
  ' <<< "$raw" 2>/dev/null) || return 1

  mkdir -p "$CACHE_DIR"
  printf '%s\n' "$parsed" > "${CACHE}.tmp.$$" && mv -f "${CACHE}.tmp.$$" "$CACHE"
}

mode=${1:-}
case $mode in
  --cache)
    if ! cache_valid "$CACHE_TTL"; then
      fetch_weather || fail "$mode"
      pkill -RTMIN+8 waybar 2>/dev/null || true
    fi
    cat "$CACHE"
    ;;
  --notify)
    if ! cache_valid "$CACHE_TTL"; then
      fetch_weather || fail "$mode"
      pkill -RTMIN+8 waybar 2>/dev/null || true
    fi
    notify "$(jq -r '.status' "$CACHE")"
    ;;
  --refresh)
    fetch_weather || fail "$mode"
    pkill -RTMIN+8 waybar 2>/dev/null || true
    notify "Weather updated" "$(jq -r '.status' "$CACHE")"
    ;;
  *)
    if ! cache_valid "$SYNC_TTL"; then
      fetch_weather || fail "$mode"
    fi
    jq -c '{text: "\(.current.icon) \(.current.temp)°C", tooltip: .status}' "$CACHE"
    ;;
esac
