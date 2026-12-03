#!/usr/bin/python3
"""Omarchy-style weather panel for waybar on sway.

Clicking the weather pill runs this; running it again (or clicking anywhere
outside the panel, or pressing Esc) closes it. Layout and icons follow
omacom/omarchy shell/plugins/panels/weather: hero icon + temperature, the
place with Feels/Wind/Humid, then the next three days from Open-Meteo.

The place comes from weather.sh's cache, so LOCATION in weather.sh drives both.
"""
import json
import os
import signal
import subprocess
import threading
import time
import urllib.request
from datetime import date, datetime
from pathlib import Path

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("Gtk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import Gdk, GLib, Gtk, GtkLayerShell  # noqa: E402

HERE = Path(__file__).resolve().parent
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
WTTR_CACHE = CACHE_DIR / "waybar-weather.json"            # written by weather.sh
FORECAST_CACHE = CACHE_DIR / "waybar-weather-forecast.json"
PIDFILE = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp") / "waybar-weather-popup.pid"
USER_AGENT = "waybar-weather/1.0"  # Open-Meteo answers curl/urllib's default UA with 403
FORECAST_MAX_AGE = 10 * 60
WTTR_MAX_AGE = 60 * 60

CSS = b"""
window { background-color: transparent; }
* { font-family: "JetBrainsMono Nerd Font", "Symbols Nerd Font", monospace; }
.card {
    background-color: rgba(35, 33, 54, 0.97);
    border: 1px solid rgba(86, 82, 110, 0.58);
    border-radius: 12px;
    box-shadow: 0 4px 10px rgba(0, 0, 0, 0.35);
    color: #e0def4;
    margin: 4px 10px 12px 10px;
    padding: 18px 20px 16px 20px;
}
.hero-icon { color: #c4a7e7; font-size: 64px; }
.hero-temp { font-size: 56px; font-weight: 700; }
.hero-unit { font-size: 22px; color: #e0def4; }
.place { color: #908caa; font-size: 13px; letter-spacing: 1px; font-weight: 700; }
.stat-label { color: #6e6a86; font-size: 11px; letter-spacing: 1px; font-weight: 700; }
.stat-value { font-size: 17px; font-weight: 700; }
.divider { background-color: rgba(224, 222, 244, 0.12); min-height: 1px; }
.day-icon { color: #c4a7e7; font-size: 28px; }
.day-name { color: #908caa; font-size: 10px; letter-spacing: 1px; font-weight: 700; }
.day-max { font-size: 13px; font-weight: 700; }
.day-min { color: #6e6a86; font-size: 13px; font-weight: 700; }
.status { color: #6e6a86; font-style: italic; font-size: 12px; }
"""


# ---- Icons: omarchy Model.js iconForCode / iconForOpenMeteoCode -------------

def icon_for_wttr(code, night=False):
    c = int(code or 0)
    if c == 113:
        return "" if night else ""
    if c == 116:
        return "" if night else ""
    if c in (119, 122):
        return ""
    if c in (143, 248, 260):
        return "" if night else ""
    if c in (176, 263, 353):
        return "" if night else ""
    if c in (179, 227, 230, 323, 326, 368):
        return "" if night else ""
    if c in (182, 185, 281, 284, 311, 314, 317, 320, 350, 362, 365, 374, 377):
        return ""
    if c in (200, 386, 389, 392, 395):
        return ""
    if c in (266, 293, 296, 299, 302, 305, 308, 356, 359):
        return ""
    if c in (329, 332, 335, 338, 371):
        return ""
    return ""


def icon_for_open_meteo(code, night=False):
    c = int(code or 0)
    if c == 0:
        return icon_for_wttr(113, night)
    if c in (1, 2):
        return icon_for_wttr(116, night)
    if c == 3:
        return icon_for_wttr(119, night)
    if c in (45, 48):
        return icon_for_wttr(143, night)
    if c in (51, 53, 55, 56, 57, 61):
        return icon_for_wttr(266, night)
    if c in (63, 65, 66, 67, 80, 81, 82):
        return icon_for_wttr(308, night)
    if c in (71, 73, 75, 77, 85, 86):
        return icon_for_wttr(338, night)
    if c in (95, 96, 99):
        return icon_for_wttr(389, night)
    return icon_for_wttr(119, night)


# ---- Data ------------------------------------------------------------------

def is_fresh(path, max_age):
    try:
        return time.time() - path.stat().st_mtime < max_age
    except OSError:
        return False


def load_wttr():
    """weather.sh's cached wttr.in report, refreshed first if missing or old."""
    if not is_fresh(WTTR_CACHE, WTTR_MAX_AGE):
        subprocess.run([str(HERE / "weather.sh")], capture_output=True, timeout=15)
    return json.loads(WTTR_CACHE.read_text())


def fetch_open_meteo(lat, lon):
    try:
        cached = json.loads(FORECAST_CACHE.read_text())
        if is_fresh(FORECAST_CACHE, FORECAST_MAX_AGE) and cached.get("_query") == [lat, lon]:
            return cached
    except (OSError, ValueError):
        pass
    url = (
        "https://api.open-meteo.com/v1/forecast"
        f"?latitude={lat}&longitude={lon}"
        "&daily=weather_code,temperature_2m_max,temperature_2m_min"
        "&current=temperature_2m,apparent_temperature,relative_humidity_2m,"
        "wind_speed_10m,weather_code,is_day"
        "&forecast_days=4&timezone=auto"
    )
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=6) as resp:
        data = json.load(resp)
    data["_query"] = [lat, lon]
    FORECAST_CACHE.write_text(json.dumps(data))
    return data


def rnd(value):
    return str(round(float(value)))


def day_name(iso):
    return datetime.strptime(iso[:10], "%Y-%m-%d").strftime("%A").upper()


def build_model():
    """Everything the panel shows, from Open-Meteo, or wttr.in if that fails."""
    wttr = load_wttr()
    area = wttr["nearest_area"][0]
    place = wttr.get("place") or area["areaName"][0]["value"]
    today = date.today().isoformat()
    try:
        om = fetch_open_meteo(area["latitude"], area["longitude"])
        cur, daily = om["current"], om["daily"]
        days = [
            {
                "name": day_name(d),
                "icon": icon_for_open_meteo(daily["weather_code"][i]),
                "max": rnd(daily["temperature_2m_max"][i]),
                "min": rnd(daily["temperature_2m_min"][i]),
            }
            for i, d in enumerate(daily["time"])
            if d > today
        ][:3]
        return {
            "place": place,
            "icon": icon_for_open_meteo(cur["weather_code"], int(cur["is_day"]) == 0),
            "temp": rnd(cur["temperature_2m"]),
            "feels": rnd(cur["apparent_temperature"]) + "°C",
            "wind": rnd(cur["wind_speed_10m"]) + " km/h",
            "humid": rnd(cur["relative_humidity_2m"]) + "%",
            "days": days,
        }
    except Exception:
        cur = wttr["current_condition"][0]
        days = []
        for d in wttr.get("weather", []):
            if d["date"] <= today:
                continue
            noon = min(d["hourly"], key=lambda h: abs(int(h["time"]) - 1200))
            days.append({
                "name": day_name(d["date"]),
                "icon": icon_for_wttr(noon["weatherCode"]),
                "max": d["maxtempC"],
                "min": d["mintempC"],
            })
        return {
            "place": place,
            "icon": icon_for_wttr(cur["weatherCode"]),
            "temp": cur["temp_C"],
            "feels": cur["FeelsLikeC"] + "°C",
            "wind": cur["windspeedKmph"] + " km/h",
            "humid": cur["humidity"] + "%",
            "days": days[:3],
        }


# ---- UI --------------------------------------------------------------------

def label(text, css_class, **props):
    widget = Gtk.Label(label=text, **props)
    widget.get_style_context().add_class(css_class)
    return widget


def stat(name, value):
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=5)
    box.pack_start(label(name, "stat-label", xalign=0), False, False, 0)
    box.pack_start(label(value, "stat-value", xalign=0), False, False, 0)
    return box


def render(card, model, error=None):
    for child in card.get_children():
        child.destroy()

    if model is None:
        text = "Weather unavailable" if error else "Fetching weather…"
        card.pack_start(label(text, "status", xalign=0), False, False, 0)
        card.show_all()
        return False

    hero = Gtk.Box(spacing=16)
    left = Gtk.Box(spacing=16)
    left.pack_start(label(model["icon"], "hero-icon"), False, False, 0)
    temp = Gtk.Box(spacing=2)
    temp.pack_start(label(model["temp"], "hero-temp"), False, False, 0)
    temp.pack_start(label("°C", "hero-unit", valign=Gtk.Align.START, margin_top=12), False, False, 0)
    left.pack_start(temp, False, False, 0)
    hero.pack_start(left, False, False, 0)

    right = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12, valign=Gtk.Align.CENTER)
    right.pack_start(label("  " + model["place"].upper(), "place", xalign=0), False, False, 0)
    stats = Gtk.Box(spacing=30)
    stats.pack_start(stat("FEELS", model["feels"]), False, False, 0)
    stats.pack_start(stat("WIND", model["wind"]), False, False, 0)
    stats.pack_start(stat("HUMID", model["humid"]), False, False, 0)
    right.pack_start(stats, False, False, 0)
    hero.pack_end(right, False, False, 0)
    card.pack_start(hero, False, False, 0)

    if model["days"]:
        divider = Gtk.Box()
        divider.get_style_context().add_class("divider")
        card.pack_start(divider, False, False, 0)

        row = Gtk.Box(spacing=40, halign=Gtk.Align.CENTER)
        for day in model["days"]:
            cell = Gtk.Box(spacing=10)
            cell.pack_start(label(day["icon"], "day-icon", valign=Gtk.Align.CENTER), False, False, 0)
            col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2, valign=Gtk.Align.CENTER)
            col.pack_start(label(day["name"], "day-name", xalign=0), False, False, 0)
            temps = Gtk.Box(spacing=6)
            temps.pack_start(label(day["max"] + "°", "day-max"), False, False, 0)
            temps.pack_start(label(day["min"] + "°", "day-min"), False, False, 0)
            col.pack_start(temps, False, False, 0)
            cell.pack_start(col, False, False, 0)
            row.pack_start(cell, False, False, 0)
        card.pack_start(row, False, False, 0)

    card.show_all()
    return False


def layer_window(layer, namespace):
    win = Gtk.Window()
    GtkLayerShell.init_for_window(win)
    GtkLayerShell.set_layer(win, layer)
    GtkLayerShell.set_namespace(win, namespace)
    visual = win.get_screen().get_rgba_visual()
    if visual:
        win.set_visual(visual)
    win.set_app_paintable(True)
    return win


def main():
    # A second click toggles: close the open panel instead of opening another.
    try:
        pid = int(PIDFILE.read_text())
        if "weather-popup" in Path(f"/proc/{pid}/cmdline").read_text(errors="replace"):
            os.kill(pid, signal.SIGTERM)
            return
    except (OSError, ValueError):
        pass
    PIDFILE.write_text(str(os.getpid()))

    provider = Gtk.CssProvider()
    provider.load_from_data(CSS)
    Gtk.StyleContext.add_provider_for_screen(
        Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
    )

    # Invisible full-screen layer under the panel: any click outside closes it.
    backdrop = layer_window(GtkLayerShell.Layer.TOP, "weather-backdrop")
    for edge in (GtkLayerShell.Edge.TOP, GtkLayerShell.Edge.BOTTOM,
                 GtkLayerShell.Edge.LEFT, GtkLayerShell.Edge.RIGHT):
        GtkLayerShell.set_anchor(backdrop, edge, True)
    GtkLayerShell.set_exclusive_zone(backdrop, -1)
    backdrop.add_events(Gdk.EventMask.BUTTON_PRESS_MASK)
    backdrop.connect("button-press-event", lambda *_: Gtk.main_quit())

    # The panel: top-left, just under the bar (exclusive zone 0 keeps it below it).
    panel = layer_window(GtkLayerShell.Layer.OVERLAY, "weather-panel")
    GtkLayerShell.set_anchor(panel, GtkLayerShell.Edge.TOP, True)
    GtkLayerShell.set_anchor(panel, GtkLayerShell.Edge.LEFT, True)
    GtkLayerShell.set_keyboard_mode(panel, GtkLayerShell.KeyboardMode.EXCLUSIVE)
    panel.connect(
        "key-press-event",
        lambda _w, ev: ev.keyval in (Gdk.KEY_Escape, Gdk.KEY_q) and Gtk.main_quit(),
    )

    card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
    card.get_style_context().add_class("card")
    card.set_size_request(480, -1)
    panel.add(card)
    render(card, None)

    for win in (backdrop, panel):
        win.connect("destroy", Gtk.main_quit)
        win.show_all()

    def worker():
        try:
            model, error = build_model(), None
        except Exception as exc:  # no network, no cache
            model, error = None, exc
        GLib.idle_add(render, card, model, error)

    threading.Thread(target=worker, daemon=True).start()

    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, Gtk.main_quit)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, Gtk.main_quit)
    try:
        Gtk.main()
    finally:
        try:
            if PIDFILE.read_text() == str(os.getpid()):
                PIDFILE.unlink()
        except OSError:
            pass


if __name__ == "__main__":
    main()
