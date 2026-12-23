#!/usr/bin/env python3
# tests/hardware/desktop/settings_portal.py
#
# The part of a desktop that publishes its appearance: owns
# org.freedesktop.portal.Desktop on the session bus and answers the settings
# portal's Read for org.freedesktop.appearance color-scheme, as GNOME and KDE
# Plasma do. Each SIGUSR1 takes the next value and announces it, as the user's
# click in the desktop's settings does.
#
# Usage: settings_portal.py --ready-file F --values 1,2,0 [--timeout S]
# Writes F once the name is owned. Exit 0 on timeout or SIGTERM; 2 = no
# environment (no PyGObject or no session bus).

import argparse
import signal
import sys

try:
    from gi.repository import Gio, GLib
except ImportError:
    print("ENVIRONMENT: python3-gi (PyGObject) is required", file=sys.stderr)
    sys.exit(2)

NAME = "org.freedesktop.portal.Desktop"
PATH = "/org/freedesktop/portal/desktop"
INTERFACE = "org.freedesktop.portal.Settings"
SETTING = ("org.freedesktop.appearance", "color-scheme")
PORTAL_XML = """
<node>
  <interface name="org.freedesktop.portal.Settings">
    <method name="Read">
      <arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/>
    </method>
    <signal name="SettingChanged"><arg type="s"/><arg type="s"/><arg type="v"/></signal>
  </interface>
</node>
"""


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--ready-file", required=True)
    parser.add_argument("--values", required=True)
    parser.add_argument("--timeout", type=float, default=120.0)
    args = parser.parse_args()
    values = [int(value) for value in args.values.split(",")]

    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    except GLib.Error as err:
        print(f"ENVIRONMENT: no session bus ({err.message})", file=sys.stderr)
        sys.exit(2)
    loop = GLib.MainLoop()

    def on_call(conn, sender, path, iface, method, params, invocation):
        if params.unpack() != SETTING:
            invocation.return_dbus_error(
                "org.freedesktop.portal.Error.NotFound", "Requested setting not found"
            )
            return
        # Read wraps the value twice, as the real portal does.
        value = GLib.Variant("v", GLib.Variant("u", values[0]))
        invocation.return_value(GLib.Variant("(v)", (value,)))

    def change():
        values.append(values.pop(0))
        parameters = GLib.Variant("(ssv)", (*SETTING, GLib.Variant("u", values[0])))
        bus.emit_signal(None, PATH, INTERFACE, "SettingChanged", parameters)
        return True

    node = Gio.DBusNodeInfo.new_for_xml(PORTAL_XML)
    bus.register_object(PATH, node.interfaces[0], on_call, None, None)

    def on_acquired(*_):
        with open(args.ready_file, "w", encoding="utf-8") as handle:
            handle.write("ready\n")

    Gio.bus_own_name_on_connection(
        bus, NAME, Gio.BusNameOwnerFlags.NONE, on_acquired, lambda *_: loop.quit()
    )
    GLib.timeout_add(int(args.timeout * 1000), lambda: loop.quit() or False)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, lambda: loop.quit() or False)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, change)
    loop.run()
    sys.exit(0)


if __name__ == "__main__":
    main()
