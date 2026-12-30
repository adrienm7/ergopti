#!/usr/bin/env python3
# tools/bench/linux_session_bench_tray_cases_test.py
"""The panel side of the tray that linux-session-bench.py runs beside the daemon.

The embedded probe is executed over a fake GLib and session bus.
"""

from __future__ import annotations

import io
import json
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import linux_session_bench_cases_test as base  # noqa: E402

bench = base.bench


class Variant:
    def __init__(self, signature, value):
        self.signature, self.value = signature, value

    def unpack(self):
        return self.value


ROOT_LAYOUT = (
    0,
    {},
    [
        Variant("v", (7, {"children-display": "submenu", "label": "_Tools_"}, [])),
        (8, {"label": "Plain"}, []),
        (9, {"children-display": "submenu"}, []),
    ],
)


class Bus:
    """The session bus as a daemon with a tray answers it."""

    def __init__(self):
        self.calls, self.registered, self.signals, self.flags = [], [], [], None

    def call_sync(self, name, path, iface, method, values, reply, flags, timeout, cancel):
        self.calls.append(
            (name, path, iface, method, values.signature, values.value, reply, timeout)
        )
        if method == "Get":
            return Variant("v", ("/menu",))
        if method == "GetLayout":
            sub = (values.value[0], {}, ["a", "b"])
            return Variant("u", (1, ROOT_LAYOUT if values.value[0] == 0 else sub))
        return Variant("", ())

    def register_object(self, path, interface, on_call, on_get, extra):
        self.registered.append((path, interface))
        self.on_call, self.on_get = on_call, on_get

    def emit_signal(self, destination, path, iface, name, values):
        self.signals.append((destination, path, iface, name, values.value))


class Loop:
    def __init__(self, script):
        self.script, self.quits = script, 0

    def run(self):
        self.script()

    def quit(self):
        self.quits += 1


def run_tray_probe(register, rounds=2, settle=3.0, timeouts=()):
    """Runs the embedded probe over a fake GLib; returns what happened."""
    bus, seen = Bus(), types.SimpleNamespace(timers=[], out=io.StringIO(), sleeps=[])
    folder = tempfile.TemporaryDirectory()
    ready = Path(folder.name, "ready")
    ticks = iter(range(1, 1000))

    def script():
        seen.ready_before_name = ready.exists()
        seen.on_name(bus, "name")
        seen.ready = ready.read_text()
        for request in register:
            bus.on_call(bus, *request)
        seen.answers = [seen.timers[index][1]() for index in timeouts]

    gio = types.SimpleNamespace(
        BusType=types.SimpleNamespace(SESSION="session"),
        DBusCallFlags=types.SimpleNamespace(NONE="none"),
        BusNameOwnerFlags=types.SimpleNamespace(NONE="owner-none"),
        bus_get_sync=lambda kind, cancel: bus if kind == "session" else None,
        DBusNodeInfo=types.SimpleNamespace(
            new_for_xml=lambda xml: types.SimpleNamespace(interfaces=[xml])
        ),
        bus_own_name_on_connection=lambda conn, name, flags, on_name, lost: (
            setattr(seen, "on_name", on_name) or setattr(seen, "owned", name)
        ),
    )
    loop = Loop(script)
    glib = types.SimpleNamespace(
        MainLoop=lambda: loop,
        Variant=Variant,
        VariantType=lambda text: text,
        timeout_add=lambda ms, body: seen.timers.append((ms, body)),
    )
    repository = types.ModuleType("gi.repository")
    repository.Gio, repository.GLib = gio, glib
    fake_time = types.SimpleNamespace(
        perf_counter=lambda: next(ticks) * 0.001, sleep=seen.sleeps.append
    )
    with (
        folder,
        mock.patch.dict(
            sys.modules,
            {"gi": types.ModuleType("gi"), "gi.repository": repository, "time": fake_time},
        ),
        mock.patch("sys.argv", ["probe", str(ready), str(rounds), str(settle)]),
        mock.patch("sys.stdout", seen.out),
    ):
        exec(compile(bench.TRAY_PROBE, "tray-probe", "exec"), {"__name__": "probe"})
    seen.bus, seen.loop = bus, loop
    return seen


def register(service, sender=":1.5"):
    invocation = types.SimpleNamespace(returns=[])
    invocation.return_value = invocation.returns.append
    params = Variant("(s)", (service,))
    return (sender, "/p", "iface", "RegisterStatusNotifierItem", params, invocation)


class TrayProbeTests(unittest.TestCase):
    def test_the_panel_owns_the_watcher_name_and_announces_itself_ready(self):
        seen = run_tray_probe([])
        self.assertEqual(seen.owned, "org.kde.StatusNotifierWatcher")
        self.assertEqual((seen.ready_before_name, seen.ready), (False, "ready"))
        self.assertEqual(seen.bus.registered[0][0], "/StatusNotifierWatcher")
        xml = seen.bus.registered[0][1]
        for name in (
            "org.kde.StatusNotifierWatcher",
            "RegisterStatusNotifierItem",
            "IsStatusNotifierHostRegistered",
            "StatusNotifierItemRegistered",
        ):
            self.assertIn(name, xml)
        self.assertEqual([ms for ms, _ in seen.timers], [120000])

    def test_the_menu_is_walked_once_the_first_item_settled(self):
        first = register("/obj")
        seen = run_tray_probe([first, register("org.second")], rounds=2, settle=1.5, timeouts=(1,))
        self.assertEqual([ms for ms, _ in seen.timers], [120000, 1500])
        self.assertEqual(first[5].returns, [None])
        self.assertEqual(
            seen.bus.signals[0],
            (
                None,
                "/StatusNotifierWatcher",
                "org.kde.StatusNotifierWatcher",
                "StatusNotifierItemRegistered",
                ("/obj",),
            ),
        )
        report = json.loads(seen.out.getvalue())
        self.assertEqual(len(report["rounds"]), 2)
        entry = report["rounds"][0]
        self.assertEqual(sorted(entry["submenus"]), ["9", "Tools"])
        self.assertEqual(entry["submenus"]["Tools"]["rows"], 2)
        self.assertAlmostEqual(entry["submenus"]["Tools"]["ms"], 1.0)
        self.assertAlmostEqual(entry["root_ms"], 1.0)
        self.assertEqual(seen.sleeps, [0.2, 0.2])
        self.assertEqual(seen.loop.quits, 1)
        self.assertEqual(seen.answers, [False])

    def test_each_open_asks_the_daemon_as_a_panel_does(self):
        seen = run_tray_probe([register("/obj")], rounds=1, timeouts=(1,))
        calls = seen.bus.calls
        menu = ("com.canonical.dbusmenu",)
        self.assertEqual({(c[0], c[7]) for c in calls}, {(":1.5", 10000)})
        self.assertEqual(
            calls[0][1:7],
            (
                "/obj",
                "org.freedesktop.DBus.Properties",
                "Get",
                "(ss)",
                ("org.kde.StatusNotifierItem", "Menu"),
                "(v)",
            ),
        )
        self.assertEqual({(c[1], c[2]) for c in calls[1:]}, {("/menu", *menu)})
        walked = [(c[3], c[4], c[5], c[6]) for c in calls[1:8]]
        self.assertEqual(walked[0], ("AboutToShow", "(i)", (0,), "(b)"))
        self.assertEqual(walked[1], ("GetLayout", "(iias)", (0, 1, []), "(u(ia{sv}av))"))
        self.assertEqual(walked[2][:2], ("Event", "(isvu)"))
        self.assertEqual((walked[2][2][0], walked[2][2][1], walked[2][2][3]), (7, "opened", 0))
        self.assertEqual(walked[2][2][2].value, 0)
        self.assertIsNone(walked[2][3])
        self.assertEqual(walked[3], ("AboutToShow", "(i)", (7,), "(b)"))
        self.assertEqual(walked[4], ("GetLayout", "(iias)", (7, -1, []), "(u(ia{sv}av))"))
        self.assertEqual(walked[5][2][:2], (7, "closed"))
        self.assertEqual(calls[-1][5][:2], (0, "closed"))

    def test_a_service_given_by_name_uses_the_standard_item_path(self):
        seen = run_tray_probe([register("org.item")], rounds=1, timeouts=(1,))
        self.assertEqual(seen.bus.calls[0][:2], ("org.item", "/StatusNotifierItem"))

    def test_the_watcher_answers_its_properties(self):
        seen = run_tray_probe([register("/obj")])
        get = lambda name: seen.bus.on_get(None, "s", "p", "i", name)  # noqa: E731
        items = get("RegisteredStatusNotifierItems")
        self.assertEqual((items.signature, items.value), ("as", [":1.5/obj"]))
        host = get("IsStatusNotifierHostRegistered")
        self.assertEqual((host.signature, host.value), ("b", True))
        version = get("ProtocolVersion")
        self.assertEqual((version.signature, version.value), ("i", 0))

    def test_another_method_registers_nothing(self):
        call = register("/obj")
        other = (*call[:3], "RegisterStatusNotifierHost", *call[4:])
        seen = run_tray_probe([other])
        self.assertEqual((seen.bus.signals, call[5].returns), ([], [None]))

    def test_no_item_within_two_minutes_is_reported(self):
        seen = run_tray_probe([], timeouts=(0,))
        self.assertEqual(json.loads(seen.out.getvalue()), {"error": "no item"})
        self.assertEqual(seen.loop.quits, 1)


if __name__ == "__main__":
    unittest.main()
