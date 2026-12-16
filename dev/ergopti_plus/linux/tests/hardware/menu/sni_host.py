#!/usr/bin/env python3
# static/ergopti_plus/linux/tests/hardware/menu/sni_host.py
#
# A minimal StatusNotifierWatcher + host: the part of a desktop panel that
# decides whether a tray icon exists.
#
# KDE Plasma, GNOME's AppIndicator extension, waybar, xfce4-panel's SNI plugin
# and every other modern Linux tray do the same three things: own
# org.kde.StatusNotifierWatcher on the session bus, accept
# RegisterStatusNotifierItem from applications, then read the item's
# properties and its com.canonical.dbusmenu menu. This script does exactly
# that and nothing else, so "the icon appears" becomes a checkable fact on a
# machine with no panel: an item registered, it carries an icon, and its menu
# holds the rows the daemon built. Like a panel, it reads a submenu's rows
# only after opening it (Event "opened", then AboutToShow): the tray builds a
# submenu's rows when it is opened, not before.
#
# Usage:
#   sni_host.py --ready-file F --timeout S [--expect-label TEXT]...
#               [--expect-icon-file] [--exit-after-check] [--hold]
# Writes F once the watcher owns its name (so the caller starts the app only
# then), and prints one JSON report on stdout; with --hold, only once SIGTERM
# ends the session it keeps hosting. Exit 0 = every expectation held,
# 1 = an expectation failed, 2 = the environment could not host the test.

import argparse
import json
import os
import re
import signal
import sys
import time

try:
    from gi.repository import Gio, GLib
except ImportError:
    print("ENVIRONMENT: python3-gi (PyGObject) is required", file=sys.stderr)
    sys.exit(2)

WATCHER_XML = """
<node>
  <interface name="org.kde.StatusNotifierWatcher">
    <method name="RegisterStatusNotifierItem"><arg type="s" direction="in"/></method>
    <method name="RegisterStatusNotifierHost"><arg type="s" direction="in"/></method>
    <property name="RegisteredStatusNotifierItems" type="as" access="read"/>
    <property name="IsStatusNotifierHostRegistered" type="b" access="read"/>
    <property name="ProtocolVersion" type="i" access="read"/>
    <signal name="StatusNotifierItemRegistered"><arg type="s"/></signal>
    <signal name="StatusNotifierItemUnregistered"><arg type="s"/></signal>
    <signal name="StatusNotifierHostRegistered"/>
  </interface>
</node>
"""


def menu_rows(layout):
    """Flattens a dbusmenu GetLayout tree into (id, visible label) pairs, in order."""
    rows = []
    item_id, props, children = layout
    label = props.get("label")
    if label and props.get("visible", True):
        rows.append((item_id, label.replace("_", "")))
    for child in children:
        rows.extend(menu_rows(child.unpack() if hasattr(child, "unpack") else child))
    return rows


def menu_labels(layout):
    """The visible labels of a dbusmenu GetLayout tree, in order."""
    return [label for _, label in menu_rows(layout)]


def menu_nodes(layout):
    """Keeps parent properties and children for submenu protocol assertions."""
    yield layout
    for child in layout[2]:
        yield from menu_nodes(child.unpack() if hasattr(child, "unpack") else child)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--ready-file", required=True)
    parser.add_argument("--timeout", type=float, default=30.0)
    parser.add_argument("--expect-label", action="append", default=[])
    parser.add_argument("--expect-icon-file", action="store_true")
    # The indicator registers with an empty menu and the daemon fills it just
    # after: inspecting at once would read that placeholder.
    parser.add_argument("--settle", type=float, default=0.0)
    parser.add_argument("--min-labels", type=int, default=0)
    # A label shaped like "menu.global.reload" is an i18n key the catalogue did
    # not resolve — the whole menu reads like that when the locale files are
    # not found.
    parser.add_argument("--forbid-raw-keys", action="store_true")
    # Clicks the row with this label exactly as a panel does (dbusmenu Event
    # "clicked"), so the application's own handler runs through its real
    # signal path.
    parser.add_argument("--click-label")
    parser.add_argument("--expect-submenu", action="append", default=[])
    parser.add_argument("--rebuild-label")
    parser.add_argument("--expect-rebuilt-label")
    # A row the root layout must not hold before any submenu is opened: the
    # proof that submenu rows are built on open.
    parser.add_argument("--expect-lazy", action="append", default=[])
    # A check row whose click must flip its toggle-state in place: every row
    # keeps its dbusmenu id, so the tray updated that row, not the whole menu.
    parser.add_argument("--toggle-label")
    # A row that must carry a PNG image (dbusmenu "icon-data"), and one that
    # must not: a row image is checked once every submenu has been opened.
    parser.add_argument("--expect-icon-data", action="append", default=[])
    parser.add_argument("--expect-no-icon-data", action="append", default=[])
    # Stays the session's watcher after the check, as a panel does, and
    # prints the report on SIGTERM.
    parser.add_argument("--hold", action="store_true")
    args = parser.parse_args()

    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    node = Gio.DBusNodeInfo.new_for_xml(WATCHER_XML)
    items = []
    loop = GLib.MainLoop()
    report = {"registered": [], "failures": []}
    rebuilt = False
    # An item can register more than once; only the first inspection sees
    # submenus nobody has opened yet.
    lazy_checked = False

    def on_call(conn, sender, path, iface, method, params, invocation):
        if method == "RegisterStatusNotifierItem":
            service = params.unpack()[0]
            # Ayatana passes an object path and relies on the sender for the
            # bus name; others pass the bus name. Normalise to (name, path).
            if service.startswith("/"):
                items.append((sender, service))
            else:
                items.append((service, "/StatusNotifierItem"))
            conn.emit_signal(
                None,
                "/StatusNotifierWatcher",
                "org.kde.StatusNotifierWatcher",
                "StatusNotifierItemRegistered",
                GLib.Variant("(s)", (service,)),
            )
            GLib.timeout_add(int(args.settle * 1000), inspect)
        invocation.return_value(None)

    def on_get(conn, sender, path, iface, prop):
        if prop == "RegisteredStatusNotifierItems":
            return GLib.Variant("as", [name + path for name, path in items])
        if prop == "IsStatusNotifierHostRegistered":
            return GLib.Variant("b", True)
        if prop == "ProtocolVersion":
            return GLib.Variant("i", 0)
        return None

    def get_prop(name, path, prop):
        reply = bus.call_sync(
            name,
            path,
            "org.freedesktop.DBus.Properties",
            "Get",
            GLib.Variant("(ss)", ("org.kde.StatusNotifierItem", prop)),
            GLib.VariantType("(v)"),
            Gio.DBusCallFlags.NONE,
            5000,
            None,
        )
        return reply.unpack()[0]

    def menu_call(name, menu, method, signature, values, reply=None):
        return bus.call_sync(
            name,
            menu,
            "com.canonical.dbusmenu",
            method,
            GLib.Variant(signature, values),
            GLib.VariantType(reply) if reply else None,
            Gio.DBusCallFlags.NONE,
            5000,
            None,
        )

    def layout_of(name, menu, parent=0):
        return menu_call(
            name, menu, "GetLayout", "(iias)", (parent, -1, []), "(u(ia{sv}av))"
        ).unpack()[1]

    def open_submenus(name, menu):
        """Opens every submenu once, parents first, as a user browsing the panel does."""
        opened, pending = set(), [0]
        while pending:
            parent = pending.pop()
            for row_id, properties, _ in menu_nodes(layout_of(name, menu, parent)):
                if properties.get("children-display") != "submenu" or row_id in opened:
                    continue
                opened.add(row_id)
                menu_call(
                    name, menu, "Event", "(isvu)", (row_id, "opened", GLib.Variant("i", 0), 0)
                )
                menu_call(name, menu, "AboutToShow", "(i)", (row_id,), "(b)")
                pending.append(row_id)
        return len(opened)

    def labelled_ids(tree):
        return {label: row_id for row_id, label in menu_rows(tree)}

    def check_toggle(name, menu, item):
        before_tree = layout_of(name, menu)
        before = labelled_ids(before_tree)
        target = before.get(args.toggle_label)
        if target is None:
            report["failures"].append(f"no row labelled {args.toggle_label!r} to toggle")
            return
        state = {node[0]: node[1].get("toggle-state") for node in menu_nodes(before_tree)}
        menu_call(name, menu, "Event", "(isvu)", (target, "clicked", GLib.Variant("i", 0), 0))
        time.sleep(0.5)
        after_tree = layout_of(name, menu)
        after_state = {node[0]: node[1].get("toggle-state") for node in menu_nodes(after_tree)}
        if after_state.get(target) == state.get(target):
            report["failures"].append(
                f"{args.toggle_label!r} kept its toggle-state {state.get(target)!r}"
            )
        if labelled_ids(after_tree) != before:
            report["failures"].append("a toggle rebuilt the menu: dbusmenu row ids changed")
        item["toggled"] = {
            "label": args.toggle_label,
            "from": state.get(target),
            "to": after_state.get(target),
        }

    def inspect():
        nonlocal rebuilt, lazy_checked
        name, path = items[-1]
        item = {"service": name, "path": path}
        try:
            for prop in ("Id", "Title", "Status", "IconName", "IconThemePath", "Menu"):
                try:
                    item[prop] = get_prop(name, path, prop)
                except GLib.Error as err:
                    item[prop] = None
                    item.setdefault("errors", []).append(f"{prop}: {err.message}")
            labels = []
            if item.get("Menu"):
                root_labels = [label for _, label in menu_rows(layout_of(name, item["Menu"]))]
                for lazy in args.expect_lazy if not lazy_checked else []:
                    if lazy in root_labels:
                        report["failures"].append(
                            f"{lazy!r} was built before its submenu was opened"
                        )
                lazy_checked = True
                item["opened_submenus"] = open_submenus(name, item["Menu"])
                layout = bus.call_sync(
                    name,
                    item["Menu"],
                    "com.canonical.dbusmenu",
                    "GetLayout",
                    GLib.Variant("(iias)", (0, -1, [])),
                    GLib.VariantType("(u(ia{sv}av))"),
                    Gio.DBusCallFlags.NONE,
                    5000,
                    None,
                )
                tree = layout.unpack()[1]
                rows = menu_rows(tree)
                labels = [label for _, label in rows]
                # GNOME's AppIndicator extension first requests only structure,
                # then fetches row properties in a separate batched request.
                # A full GetLayout alone does not exercise its submenu path.
                structure = bus.call_sync(
                    name,
                    item["Menu"],
                    "com.canonical.dbusmenu",
                    "GetLayout",
                    GLib.Variant("(iias)", (0, -1, ["type", "children-display"])),
                    GLib.VariantType("(u(ia{sv}av))"),
                    Gio.DBusCallFlags.NONE,
                    5000,
                    None,
                ).unpack()[1]
                ids = [node[0] for node in menu_nodes(structure)]
                grouped = bus.call_sync(
                    name,
                    item["Menu"],
                    "com.canonical.dbusmenu",
                    "GetGroupProperties",
                    GLib.Variant("(aias)", (ids, [])),
                    GLib.VariantType("(a(ia{sv}))"),
                    Gio.DBusCallFlags.NONE,
                    5000,
                    None,
                ).unpack()[0]
                properties_by_id = dict(grouped)
                for row_id, expected_properties, _ in menu_nodes(tree):
                    observed = properties_by_id.get(row_id, {})
                    for key, default in (
                        ("label", ""),
                        ("visible", True),
                        ("enabled", True),
                        ("children-display", ""),
                    ):
                        if observed.get(key, default) != expected_properties.get(key, default):
                            report["failures"].append(
                                f"GNOME grouped property {key!r} differs for row {row_id}"
                            )
                if set(ids) != {node[0] for node in menu_nodes(tree)}:
                    report["failures"].append("GNOME filtered layout loses menu descendants")
                item["gnome_grouped_rows"] = len(grouped)
                for label, wanted in [(l, True) for l in args.expect_icon_data] + [
                    (l, False) for l in args.expect_no_icon_data
                ]:
                    matches = [
                        node
                        for node in menu_nodes(tree)
                        if node[1].get("label", "").replace("_", "") == label
                    ]
                    if len(matches) != 1:
                        report["failures"].append(f"expected one row {label!r}, got {len(matches)}")
                        continue
                    data = bytes(matches[0][1].get("icon-data", b""))
                    if wanted and not data.startswith(b"\x89PNG\r\n\x1a\n"):
                        report["failures"].append(f"{label!r} carries no PNG icon-data")
                    if not wanted and data:
                        report["failures"].append(f"{label!r} carries icon-data it should not")
                    item.setdefault("icon_data", {})[label] = len(data)
                for expected in args.expect_submenu:
                    matches = [
                        node
                        for node in menu_nodes(tree)
                        if node[1].get("label", "").replace("_", "") == expected
                    ]
                    if len(matches) != 1:
                        report["failures"].append(
                            f"expected one submenu {expected!r}, got {len(matches)}"
                        )
                        continue
                    row_id, properties, _ = matches[0]
                    if properties.get("children-display") != "submenu":
                        report["failures"].append(
                            f"{expected!r} does not advertise submenu children"
                        )
                    # GNOME sends opened, then asks about the submenu.
                    # Repeat after closing: a single root GetLayout misses a
                    # menu whose first open or subsequent reopen is empty.
                    for _ in range(2):
                        bus.call_sync(
                            name,
                            item["Menu"],
                            "com.canonical.dbusmenu",
                            "Event",
                            GLib.Variant("(isvu)", (row_id, "opened", GLib.Variant("i", 0), 0)),
                            None,
                            Gio.DBusCallFlags.NONE,
                            5000,
                            None,
                        )
                        bus.call_sync(
                            name,
                            item["Menu"],
                            "com.canonical.dbusmenu",
                            "AboutToShow",
                            GLib.Variant("(i)", (row_id,)),
                            GLib.VariantType("(b)"),
                            Gio.DBusCallFlags.NONE,
                            5000,
                            None,
                        )
                        subtree = bus.call_sync(
                            name,
                            item["Menu"],
                            "com.canonical.dbusmenu",
                            "GetLayout",
                            GLib.Variant("(iias)", (row_id, -1, [])),
                            GLib.VariantType("(u(ia{sv}av))"),
                            Gio.DBusCallFlags.NONE,
                            5000,
                            None,
                        ).unpack()[1]
                        if not any(child_id != row_id for child_id, _ in menu_rows(subtree)):
                            report["failures"].append(
                                f"{expected!r} opens with no visible children"
                            )
                            item.setdefault("empty_submenus", []).append(subtree)
                        bus.call_sync(
                            name,
                            item["Menu"],
                            "com.canonical.dbusmenu",
                            "Event",
                            GLib.Variant("(isvu)", (row_id, "closed", GLib.Variant("i", 0), 0)),
                            None,
                            Gio.DBusCallFlags.NONE,
                            5000,
                            None,
                        )
                if args.click_label:
                    target = [row_id for row_id, label in rows if label == args.click_label]
                    if not target:
                        report["failures"].append(f"no row labelled {args.click_label!r} to click")
                    else:
                        bus.call_sync(
                            name,
                            item["Menu"],
                            "com.canonical.dbusmenu",
                            "Event",
                            GLib.Variant("(isvu)", (target[0], "clicked", GLib.Variant("i", 0), 0)),
                            None,
                            Gio.DBusCallFlags.NONE,
                            5000,
                            None,
                        )
                        item["clicked"] = args.click_label
                if args.toggle_label and not rebuilt:
                    check_toggle(name, item["Menu"], item)
            item["labels"] = labels
        except GLib.Error as err:
            report["failures"].append(f"inspecting {name}{path}: {err.message}")
        report["registered"].append(item)

        if item.get("Status") != "Active":
            report["failures"].append(
                f"item status is {item.get('Status')!r}, not 'Active' — panels hide it"
            )
        icon = item.get("IconName") or ""
        if not icon:
            report["failures"].append("the item has no IconName — a blank, unclickable panel slot")
        if icon and not icon.startswith("/") and ("/" in icon or icon.startswith(".")):
            # The panel is another process with another working directory: a
            # relative path resolves to nothing there, whatever it names here.
            report["failures"].append(
                f"icon {icon!r} is a relative path — the panel cannot resolve it"
            )
        if args.expect_icon_file:
            theme = item.get("IconThemePath") or ""
            candidates = (
                [icon]
                if icon.startswith("/")
                else [os.path.join(theme, icon + ext) for ext in (".png", ".svg", "")]
            )
            if not any(os.path.isfile(c) for c in candidates):
                report["failures"].append(
                    f"icon {icon!r} (theme path {theme!r}) is not the bundled Ergopti logo file"
                )
        if len(labels) < args.min_labels:
            report["failures"].append(
                f"the menu has {len(labels)} row(s), expected at least {args.min_labels}"
            )
        if args.forbid_raw_keys:
            raw = [label for label in labels if re.fullmatch(r"[a-z_]+(\.[a-z0-9_]+)+", label)]
            if raw:
                report["failures"].append(f"untranslated i18n keys in the menu: {raw[:5]}")
        for expected in args.expect_label:
            if not any(expected in label for label in labels):
                report["failures"].append(f"no menu row contains {expected!r}")
        if rebuilt and args.expect_rebuilt_label not in labels:
            report["failures"].append(f"replacement menu has no {args.expect_rebuilt_label!r}")
        if args.rebuild_label and not rebuilt and not report["failures"]:
            targets = [row_id for row_id, label in rows if label == args.rebuild_label]
            if len(targets) != 1:
                report["failures"].append(f"expected one rebuild row {args.rebuild_label!r}")
            else:
                bus.call_sync(
                    name,
                    item["Menu"],
                    "com.canonical.dbusmenu",
                    "Event",
                    GLib.Variant("(isvu)", (targets[0], "clicked", GLib.Variant("i", 0), 0)),
                    None,
                    Gio.DBusCallFlags.NONE,
                    5000,
                    None,
                )
                rebuilt = True
                # Let the panel consume the published replacement, then fetch
                # fresh item IDs and exercise every submenu and click again.
                GLib.timeout_add(500, inspect)
                return False
        loop.quit()
        return False

    bus.register_object("/StatusNotifierWatcher", node.interfaces[0], on_call, on_get, None)

    def on_acquired(*_):
        with open(args.ready_file, "w") as fh:
            fh.write("ready\n")

    def on_lost(*_):
        report["failures"].append("could not own org.kde.StatusNotifierWatcher")
        loop.quit()

    Gio.bus_own_name_on_connection(
        bus, "org.kde.StatusNotifierWatcher", Gio.BusNameOwnerFlags.NONE, on_acquired, on_lost
    )

    timed_out = []

    def on_timeout():
        timed_out.append(True)
        report["failures"].append(f"no tray item registered within {args.timeout:.0f} s")
        loop.quit()
        return False

    timeout_source = GLib.timeout_add(int(args.timeout * 1000), on_timeout)
    # A real panel outlives its first look at the menu. With --hold the watcher
    # name stays owned until SIGTERM, so the daemon's later tray host check
    # (TRAY-03) still finds a host; the report waits for that end.
    held = GLib.MainLoop()
    terminated = []

    def on_term():
        if loop.is_running():
            report["failures"].append("stopped before the tray was inspected")
            loop.quit()
        terminated.append(True)
        held.quit()
        return False

    if args.hold:
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, on_term)
    loop.run()
    if args.hold and not terminated:
        if not timed_out:
            GLib.source_remove(timeout_source)
        held.run()
    print(json.dumps(report, indent=2, ensure_ascii=False, default=str))
    sys.exit(1 if report["failures"] else 0)


if __name__ == "__main__":
    main()
