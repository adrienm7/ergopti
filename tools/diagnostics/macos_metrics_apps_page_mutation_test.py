#!/usr/bin/env python3
# tools/diagnostics/macos_metrics_apps_page_mutation_test.py
"""Pin the MetricsApps page receiver: asset census, expected page and receipts.

The page snapshots are written out by hand for the fixed fixture durations, so
a changed label, duration, selection or schema rule in the receiver fails here.
Shared receiver rules come from the ActionPicker mutation test.
"""

import copy
import hashlib
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import macos_action_picker_pool_mutation_test as pool

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib" / "_generated"))
from repo_paths import rel

SRC = rel("ergoptia.macos").removesuffix("macos")
CALLER = SRC + "macos/metrics/ui/metrics_apps/init.lua"
PAGE = SRC + "_shared/ui/metrics_apps/index.html"
QUERY_LINE = (
    'return submit_javascript(generation, webview, "typeof window.publishMetricsAppsData", nil)\n'
)
HTML = (
    "<html><head>"
    '<link rel="stylesheet" href="page.css">'
    '<link rel="preload" href="absent.css">'
    '<a src="absent.js" rel="stylesheet" href="absent.css"></a>'
    '<script src="b.js"></script><script>inline()</script>'
    '<script src="../a.js"></script>'
    "</head></html>"
)


def nbsp(minutes):
    return f"{minutes}\u00a0min"


def snapshot(
    editor,
    browser,
    label="constructor",
    score=0,
    rows=("Editor", "Browser"),
    types=None,
    selection=None,
    buttons=None,
):
    """One page state; `editor` and `browser` are whole minutes."""
    labels = {"Editor": label, "Browser": "toString"}
    durations = {"Editor": editor, "Browser": browser}
    return {
        "row_count": len(rows),
        "rows": {
            name: {"category": labels[name], "duration": nbsp(durations[name])} for name in rows
        },
        "times": {name: durations[name] * 60000 for name in rows},
        "categories": {
            "Editor": {"type": label, "score": score},
            "Browser": {"type": "toString", "score": 0},
        },
        "by_category": {labels[name]: durations[name] * 60000 for name in rows},
        "types": types,
        "filter_buttons": buttons or {label: True, "toString": True},
        "filter_selection": selection,
        "render_error": False,
        "script_errors": 0,
        "same_publishers": True,
    }


def both(editor, browser, label="constructor"):
    return [["toString", nbsp(browser)], [label, nbsp(editor)]]


TEAM = "Mon \u00e9quipe"


def steps():
    initial = snapshot(1, 2, types=both(1, 2))
    filtered = snapshot(
        1,
        2,
        rows=("Editor",),
        types=[["constructor", nbsp(1)]],
        selection=["constructor"],
        buttons={"constructor": True, "toString": False},
    )
    edited = snapshot(1, 2, TEAM, 1, types=both(1, 2, TEAM))
    fresh = snapshot(2, 4, TEAM, 1, types=both(2, 4, TEAM))
    latest = snapshot(2, 4, types=both(2, 4))
    values = {
        "initial": initial,
        "filter": filtered,
        "filter_reset": initial,
        "category_edit": edited,
        "newer_manifest": fresh,
        "stale": fresh,
        "newer_categories": latest,
        "select_before_rename": snapshot(
            2,
            4,
            rows=("Editor",),
            types=[["constructor", nbsp(2)]],
            selection=["constructor"],
            buttons={"constructor": True, "toString": False},
        ),
        "rename_selected": snapshot(
            2,
            4,
            TEAM,
            1,
            rows=(),
            types=[],
            selection=["constructor"],
            buttons={TEAM: False, "toString": False},
        ),
        "include_renamed": snapshot(
            2,
            4,
            TEAM,
            1,
            rows=("Editor",),
            types=[[TEAM, nbsp(2)]],
            selection=[TEAM, "constructor"],
            buttons={TEAM: True, "toString": False},
        ),
        "include_remaining": fresh,
        "restore_categories": latest,
    }
    return {
        name: {"applied": name != "stale", "snapshot": copy.deepcopy(value)}
        for name, value in values.items()
    }


class MetricsPage(pool.PoolContract, unittest.TestCase):
    probe = pool.load("macos_metrics_apps_page")
    folder = "metrics-apps-page"
    config_name = "metrics-page-config.json"
    startup_name = "metrics-page-start.lua"
    module_name = "macos_metrics_apps_page.lua"
    payload_copies = ("macos_metrics_apps_page.lua",)
    deadline = 50
    result_bound = 65536
    dependencies = (
        SRC + "macos/core/ui/ui/builder.lua",
        SRC + "macos/core/ui/ui/webview_close_owner.lua",
        SRC + "macos/core/events/timer_scheduler.lua",
        SRC + "macos/core/timing/engine/deferred_work.lua",
        SRC + "macos/core/ui/adapters/webview_result.lua",
        CALLER,
        SRC + "_shared/core/ui/engine/webview/i18n_seed.lua",
        SRC + "_shared/core/i18n/data/locales/fr.json",
    )

    def message(self, kind):
        return {
            "missing": "native page log unavailable or oversized: ",
            "oversized": "native page log unavailable or oversized: ",
            "failure": "native page runtime failure in ",
            "exited": "native page owner exited before receipt",
            "exited_after": "native page owner exited during final observation",
            "redirected": "native page result redirected or oversized",
            "changed": "native page receipt changed",
            "deadline": "native page receipt deadline exceeded",
            "owner": "native page process retirement incomplete",
            "incomplete": "native page observation or cleanup failed",
            "architecture": "native page architecture unavailable",
            "source_changed": "native page production source changed",
            "payload_changed": "native page diagnostic payload changed",
            "final": "native page final logs refused",
        }[kind]

    def oversized_suffix(self, name):
        return name

    def receipt(self, nonce="n" * 32, source_digest="b" * 64):
        return {
            "schema_version": 1,
            "contract": "native.metrics-apps-page",
            "scope": (
                "actual UiBuilder and MetricsApps page; Host.show, SQLite and native choosers "
                "unmeasured"
            ),
            "native_input": "not attempted; JavaScript DOM click only",
            "ucc_userdata_gc": "unmeasured",
            "nonce": nonce,
            "source_revision": "a" * 40,
            "source_manifest_digest": source_digest,
            "pid": 711,
            "version": "1.1.1",
            "arch": "arm64",
            "status": "ok",
            "errors": [],
            "phase": "complete",
            "navigation_completed": True,
            "native_apis_unmodified": True,
            "filter_scope": (
                "category rename and DOM filter with non-null selection; Host.show and "
                "persistence unmeasured"
            ),
            "readiness": {
                "data": "function",
                "categories": "function",
                "ready_state": "complete",
                "dependencies": ["function", "function", "function", "function"],
                "private_owner_exposed": False,
            },
            "native_message": {
                "name": "metrics_apps_bridge",
                "webview_type": "userdata",
                "webview_exact": True,
                "main_frame": True,
                "body": {"action": "edit", "app": "Editor", "cat": "constructor", "score": 0},
            },
            "steps": {name: json.dumps(value) for name, value in steps().items()},
            "cleanup": {
                "callback_detached": True,
                "window_consumed": True,
                "product_timer_baseline": 2,
                "product_timer_final": 2,
                "probe_timers_final": 0,
                "evaluation_pending": False,
            },
        }

    def admit(self, value, architecture="arm64"):
        self.probe.validate(value, 711, "1.1.1", "n" * 32, "a" * 40, architecture, "b" * 64)

    def test_expected_snapshot_follows_the_page(self):
        build = self.probe.expected_snapshot
        self.assertEqual(build(60000, 120000), steps()["initial"]["snapshot"])
        self.assertEqual(build(179999, 240000)["rows"]["Editor"]["duration"], "2\u00a0min")
        self.assertEqual(
            build(120000, 240000, filtered=True), steps()["select_before_rename"]["snapshot"]
        )
        self.assertEqual(
            build(120000, 240000, edited=True, empty=True, selection=["constructor"]),
            steps()["rename_selected"]["snapshot"],
        )

    def test_the_complete_receipt_is_admitted_for_both_architectures(self):
        self.admit(self.receipt())
        intel = self.receipt()
        intel["arch"] = "x86_64"
        self.admit(intel, "x86_64")
        zero = self.receipt()
        zero["cleanup"].update(product_timer_baseline=0, product_timer_final=0)
        self.admit(zero)

    def test_refusals(self):
        def refused(message, change=None, value=None, architecture="arm64"):
            value = self.receipt() if value is None else value
            if change:
                change(value)
            self.refused(message, lambda: self.admit(value, architecture))

        refused("native page failed: []", value=[])
        refused("native page failed: {'status': 'no'}", value={"status": "no"})
        value = self.receipt()
        value["arch"] = "mips"
        refused("unsupported native page architecture", value=value, architecture="mips")
        refused("native page receipt schema differs", lambda v: v.pop("steps"))
        refused("native page receipt schema differs", lambda v: v.update(extra=1))
        for key in self.receipt():
            if key in ("status", "steps", "cleanup"):
                continue
            with self.subTest(key=key):
                refused(
                    "native page identity or observation differs: " + key,
                    lambda v: v.update({key: [v[key]]}),
                )
        for key in ("readiness", "native_message"):
            for inner in self.receipt()[key]:
                with self.subTest(inner=inner):
                    refused(
                        "native page identity or observation differs: " + key,
                        lambda v: v[key].update({inner: None}),
                    )
        census = "native page step census differs"
        refused(census, lambda v: v["steps"].pop("stale"))
        refused(census, lambda v: v.update(steps=[]))
        for raw in (1, " " * 8193):
            refused(
                "native step JSON result missing or oversized",
                lambda v: v["steps"].update(stale=raw),
            )
        longest = self.receipt()
        longest["steps"]["stale"] = longest["steps"]["stale"].ljust(8192)
        self.admit(longest)
        differs = "native page publication, categories or stale result differs"
        for name in self.receipt()["steps"]:
            value = steps()[name]
            value["applied"] = not value["applied"]
            refused(differs, lambda v: v["steps"].update({name: json.dumps(value)}))
        refused("native cleanup facts missing", lambda v: v.update(cleanup=[]))
        for baseline in (-1, True, None):
            refused(
                "native timer baseline unavailable",
                lambda v: v["cleanup"].update(product_timer_baseline=baseline),
            )
        for key in self.receipt()["cleanup"]:
            if key == "product_timer_baseline":
                continue
            refused("native page retains cleanup debt", lambda v: v["cleanup"].update({key: None}))

    # Assets and page contract

    def repository(self, html=HTML, caller=QUERY_LINE):
        repo = super().repository()
        page = repo / PAGE
        page.parent.mkdir(parents=True, exist_ok=True)
        page.write_text(html, encoding="utf-8")
        for path, text in (
            (page.parent / "page.css", "css"),
            (page.parent / "b.js", "b"),
            (page.parent.parent / "a.js", "a"),
        ):
            path.write_text(text, encoding="utf-8")
        (repo / CALLER).write_text(caller, encoding="utf-8")
        return repo

    def test_source_identity_hashes_the_declared_owners(self):
        self.assertEqual(self.probe.DEPENDENCIES, self.dependencies)
        self.assertEqual(self.probe.PAGE, PAGE)
        self.assertEqual(self.probe.CALLER, CALLER)
        repo = self.repository()
        sources, digest = self.probe.source_identity(repo)
        shared = SRC + "_shared/ui/"
        names = sorted(
            [*self.dependencies, PAGE]
            + [shared + "metrics_apps/page.css", shared + "metrics_apps/b.js", shared + "a.js"],
            key=lambda name: tuple(name.split("/")),
        )
        self.assertEqual(list(sources), names)
        for name in names:
            self.assertEqual(sources[name], hashlib.sha256((repo / name).read_bytes()).hexdigest())
        canonical = (
            '{"scripts":["b.js","../a.js"],"sources":{'
            + ",".join(f'"{k}":"{sources[k]}"' for k in sorted(sources))
            + "}}"
        )
        self.assertEqual(digest, hashlib.sha256(canonical.encode()).hexdigest())

    def test_source_identity_refusals(self):
        identity = self.probe.source_identity
        tag = '<script src="{}"></script>'
        repo = self.repository(tag.format("b.js") * 2)
        self.refused("page declares a script twice", lambda: identity(repo))
        repo = self.repository(tag.format("script.js"))
        self.refused("legacy dashboard cannot qualify the loaded page", lambda: identity(repo))
        for name in ("https://x/a.js", "/a.js"):
            repo = self.repository(tag.format(name))
            self.refused("page asset is not a local declaration", lambda: identity(repo))
        repo = self.repository(tag.format("missing.js"))
        self.refused("declared page asset redirected", lambda: identity(repo))
        repo = self.repository(tag.format("link.js"))
        (repo / PAGE).with_name("link.js").symlink_to((repo / PAGE).with_name("b.js"))
        self.refused("declared page asset redirected", lambda: identity(repo))
        (self.root / "outside.js").write_text("x")
        repo = self.repository(tag.format("../" * 7 + "outside.js"))
        self.refused("page asset escaped source root", lambda: identity(repo))
        repo = self.repository()
        (repo / CALLER).unlink()
        self.refused("source missing or redirected: " + str(repo / CALLER), lambda: identity(repo))

    def test_page_contract_is_the_callers_single_query(self):
        repo = self.repository()
        self.assertEqual(self.probe.page_contract(repo), "typeof window.publishMetricsAppsData")
        for caller in ("", QUERY_LINE * 2, QUERY_LINE.replace("publishMetricsAppsData", "other")):
            (repo / CALLER).write_text(caller)
            self.refused("native readiness query differs", lambda: self.probe.page_contract(repo))

    # Qualification

    def expected_configuration(self, repo, digest):
        return {
            "production_root": str(repo / rel("ergoptia.macos").removesuffix("/macos")),
            "expected_version": "1.1.1",
            "source_revision": "a" * 40,
            "source_manifest_digest": digest,
            "readiness_query": "typeof window.publishMetricsAppsData",
            "output_dir": str(self.destination),
        }

    def expected_annotations(self, sources, digest):
        return {
            "source_revision": "a" * 40,
            "architecture": "arm64",
            "source_manifest": sources,
            "source_manifest_digest": digest,
            "diagnostic_payload": {
                name: hashlib.sha256((self.work / name).read_bytes()).hexdigest()
                for name in (self.module_name, self.config_name, self.startup_name)
            },
        }

    FAKE_MODULE = (
        "return {run=function(config,done)\n"
        ' done("RESULT:"..config.output_dir,"EVALUATIONS",MESSAGE)\n'
        "end}\n"
    )

    def startup_outputs(self, produced):
        return {
            "console.txt": "CONSOLE",
            "evaluations.json": "EVALUATIONS|true|true",
            "native-message.txt": "unobserved",
            "result.json": "RESULT:" + produced + "|true|true",
        }

    def test_startup_script_keeps_an_observed_message(self):
        self.FAKE_MODULE = self.FAKE_MODULE.replace("MESSAGE)", '"seen")')
        outputs = self.startup_outputs
        self.startup_outputs = lambda produced: {**outputs(produced), "native-message.txt": "seen"}
        self.test_startup_script_runs_the_probe_and_publishes_atomically()


if __name__ == "__main__":
    unittest.main()
