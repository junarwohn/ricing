#!/usr/bin/python
"""Repair only this user's KakaoTalk XEmbed tray menu position.

Observe tray method calls on a separate D-Bus connection. Forward only calls
to xembedsniproxy icons owned by Wine in the dedicated KakaoTalk prefix.
No application data or other D-Bus traffic is recorded.
"""
import json
import os
import re
import subprocess
import time
from pathlib import Path

import dbus
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

PREFIX = Path.home() / ".local/share/kakaotalk"
HELPER = Path(__file__).with_name("tray-menu-position.exe")
DBusGMainLoop(set_as_default=True)
control = dbus.SessionBus(private=True)
monitor = dbus.SessionBus(private=True)
cache = {}
children = []
last_click = 0.0


def is_kakao_tray(destination):
    now = time.monotonic()
    if destination in cache and now - cache[destination][0] < 10:
        return cache[destination][1]
    matches = False
    try:
        peer = dbus.Interface(control.get_object(destination, "/StatusNotifierItem"),
                              "org.freedesktop.DBus.Properties")
        window = int(peer.Get("org.kde.StatusNotifierItem", "WindowId", timeout=2))
        prop = subprocess.run(
            ["/usr/bin/xprop", "-id", str(window), "WM_CLASS", "_NET_WM_PID"],
            capture_output=True, text=True, timeout=2, check=True).stdout
        if '"explorer.exe"' in prop:
            pid_line = next(line for line in prop.splitlines()
                            if line.startswith("_NET_WM_PID(CARDINAL) = "))
            pid = int(pid_line.rsplit("=", 1)[1])
            environ = Path(f"/proc/{pid}/environ").read_bytes().split(b"\0")
            matches = os.fsencode(f"WINEPREFIX={PREFIX}") in environ
    except (dbus.DBusException, OSError, ValueError, StopIteration,
            subprocess.SubprocessError):
        pass
    cache[destination] = (now, matches)
    return matches


def hyprland_work_area():
    """Use layer-shell reservations when XWayland has no EWMH work area."""
    reply = subprocess.run(["/usr/bin/hyprctl", "-j", "monitors"],
                           capture_output=True, text=True, timeout=2, check=True)
    outputs = [output for output in json.loads(reply.stdout)
               if not output["disabled"] and output["mirrorOf"] == "none"]
    if len(outputs) != 1:
        raise ValueError("Hyprland work-area conversion requires one active output")
    output = outputs[0]
    width, height = output["width"], output["height"]
    if output["transform"] % 2:
        width, height = height, width
    scale = output["scale"]
    if scale <= 0:
        raise ValueError("Invalid Hyprland output scale")
    width, height = round(width / scale), round(height / scale)
    left, top, right, bottom = output["reserved"]
    return [width, height, left, top, width - right, height - bottom]


def logical_work_area():
    """Pass logical screen dimensions and work-area bounds to the Wine helper."""
    properties = subprocess.run(
        ["/usr/bin/xprop", "-root", "_NET_DESKTOP_GEOMETRY", "_NET_WORKAREA",
         "_NET_CURRENT_DESKTOP"], capture_output=True, text=True, timeout=2,
        check=True).stdout
    values = {}
    for line in properties.splitlines():
        if " = " in line:
            key, value = line.split(" = ", 1)
            values[key.split("(", 1)[0]] = [int(n) for n in re.findall(r"-?\d+", value)]
    ewmh_work_area = {"_NET_DESKTOP_GEOMETRY", "_NET_WORKAREA"} <= values.keys()
    if not ewmh_work_area and os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return hyprland_work_area(), True
    logical_width, logical_height = values["_NET_DESKTOP_GEOMETRY"][:2]
    desktop = values.get("_NET_CURRENT_DESKTOP", [0])[0]
    x, y, w, h = values["_NET_WORKAREA"][desktop * 4:desktop * 4 + 4]
    return [logical_width, logical_height, x, y, x + w, y + h], False


def forward(destination, anchor):
    global last_click
    if not is_kakao_tray(destination):
        return GLib.SOURCE_REMOVE
    now = time.monotonic()
    if now - last_click < 0.25:
        return GLib.SOURCE_REMOVE
    last_click = now
    env = os.environ.copy()
    env.update(WINEPREFIX=str(PREFIX), WINEDEBUG="-all")
    try:
        area, logical_anchor = logical_work_area()
    except (KeyError, ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"Cannot determine menu work area: {error}", flush=True)
        return GLib.SOURCE_REMOVE
    mode = "--context-menu-logical" if logical_anchor else "--context-menu"
    arguments = [str(HELPER), mode, *map(str, anchor), *map(str, area)]
    children.append(subprocess.Popen(arguments, env=env,
                                      stdin=subprocess.DEVNULL,
                                      stdout=None))
    print(f"Positioning KakaoTalk menu for {anchor}; logical geometry={area}", flush=True)
    return GLib.SOURCE_REMOVE


def receive(connection, message):
    if (message.get_type() == dbus.lowlevel.MESSAGE_TYPE_METHOD_CALL
            and message.get_interface() == "org.kde.StatusNotifierItem"
            and message.get_path() == "/StatusNotifierItem"
            and message.get_member() == "ContextMenu"):
        arguments = message.get_args_list()
        if len(arguments) == 2:
            GLib.idle_add(forward, message.get_destination(), tuple(map(int, arguments)))
    return dbus.lowlevel.HANDLER_RESULT_HANDLED


def reap():
    for child in children[:]:
        status = child.poll()
        if status is not None:
            children.remove(child)
            if status:
                print(f"Tray helper failed: {status}", flush=True)
    return GLib.SOURCE_CONTINUE


monitor.add_message_filter(receive)
rules = [
        "type='method_call',interface='org.kde.StatusNotifierItem',"
        f"path='/StatusNotifierItem',member='{member}'"
        for member in ("ContextMenu",)]
monitor.call_blocking("org.freedesktop.DBus", "/org/freedesktop/DBus",
                      "org.freedesktop.DBus.Monitoring", "BecomeMonitor", "asu",
                      (dbus.Array(rules, signature="s"), dbus.UInt32(0)))
GLib.timeout_add_seconds(2, reap)
print("KakaoTalk tray forwarding ready", flush=True)
GLib.MainLoop().run()
