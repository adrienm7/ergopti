# tools/build/remap-runtime/tests/build/remap_runtime_build_images_mutation_test.py
"""The four native images: the plain path, the coordinator and its owners.

Covers: Plain, Coordinator, Drain, Sinks.
"""

import contextlib
import io
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from remap_runtime_build_compile_mutation_support import BUILD, LABELS, CompileCase
from remap_runtime_build_owned_mutation_support import put

ASSET_FLAG = "ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS=NO"


class Sink:
    """Records when the shipping owner was asked to check or to capture."""

    def __init__(self, events):
        self.events = events

    def current(self, deadline):
        self.events.append("sink")

    def capture(self, label, root, deadline):
        self.events.append("capture " + label)


class PlainCase(CompileCase):
    """A compilation from a plain input snapshot, without a staged image."""

    def setUp(self):
        super().setUp()
        self.expected = self.write_stage()
        self.deadline = BUILD.time.monotonic() + 120
        self.inputs = BUILD.snapshot_inputs(self.stage, self.expected, self.deadline)

    def native(self):
        return {name: str(self.tools[name]) for name in ("xcodegen", "xcodebuild", "xcrun")}

    def images(self, tools=None, sink=None, owner=None):
        with contextlib.redirect_stderr(io.StringIO()):
            return BUILD._compile_product_images(
                self.inputs,
                owner or self.owner,
                self.native() if tools is None else tools,
                self.deadline,
                shipping_sink=sink,
            )


class Plain(PlainCase):
    def test_the_products_and_their_phases_come_back_in_order(self):
        products, phases = self.images()
        self.assertEqual([row["target"] for row in products], list(LABELS))
        self.assertEqual(
            [row["phase"] for row in phases],
            [l + "_" + s for l in LABELS for s in ("generate", "build", "architectures")],
        )
        core, cwd = self.commands["core_build"]
        self.assertEqual(core[-1], ASSET_FLAG)
        self.assertNotIn(ASSET_FLAG, self.commands["console_build"][0])
        self.assertEqual(
            [(label, options["repository"]) for label, _, options in self.plists],
            [("core", None), ("console", None)],
        )

    def test_the_sink_captures_each_built_target(self):
        self.images(sink=Sink(self.events))
        for label in LABELS:
            at = self.events.index("capture " + label)
            self.assertEqual(self.events[at - 2], label + "_build", self.events)
        self.assertEqual(self.events.count("sink"), 24)

    def test_the_platform_owner_and_tool_inventory_are_checked(self):
        with patch.object(BUILD.sys, "platform", "linux"):
            self.refused("tool_unavailable", self.images, "Actual Darwin SDK is mandatory")
        self.owner.chmod(0o755)
        self.refused("owner_mode", self.images)
        self.owner.chmod(0o700)
        extra = dict(self.native(), git=str(self.tools["git"]))
        for tools in ({}, extra, list(self.native())):
            self.refused(
                "tool_unavailable",
                lambda: self.images(tools),
                "Exact actual native tool inventory is required",
            )
        link = self.base / "link"
        link.symlink_to(self.tools["xcrun"])
        for value in (str(link), "bin/xcrun"):
            with self.subTest(value=value):
                self.refused(
                    "tool_unavailable",
                    lambda: self.images(dict(self.native(), xcrun=value)),
                )
        self.assertEqual(self.events, [])

    def test_an_edited_input_stops_before_the_first_command(self):
        (self.stage / next(iter(self.expected))).write_bytes(b"name: other\n")
        self.refused("source_identity", self.images, "Retained source changed")
        self.assertEqual(self.events, [])

    def test_a_prebuilt_product_and_an_open_project_name_are_refused(self):
        put(self.product("duktape"), b"old", 0o755)
        self.refused("product_identity", self.images, "A native product predates this actual build")
        self.assertEqual(self.events, [])

    def test_a_tool_changed_during_a_target_is_refused_after_it(self):
        self.hooks["duktape_architectures"] = lambda: self.tools["xcrun"].write_bytes(b"x")
        self.refused(
            "source_identity",
            self.images,
            "Native tool image changed across actual compilation",
        )
        self.assertNotIn("core_generate", self.events)

    def test_a_product_changed_by_any_later_step_is_refused(self):
        for name, victim in (("cli_build", "duktape"), ("cli_architectures", "console")):
            with self.subTest(name=name):
                self.setUp()
                self.hooks[name] = lambda: self.product(victim).write_bytes(b"other")
                self.refused("source_identity", self.images)

    def test_a_lipo_answer_changed_afterwards_is_refused(self):
        lipo = self.owner / "duktape_architectures.stdout"
        self.hooks["cli_build"] = lambda: lipo.write_bytes(b"arm64 x86_64 \n")
        self.refused("source_identity", self.images)


class Coordinated(CompileCase):
    def images(self, sink=None, **arguments):
        self.expected = self.write_stage()
        self.deadline = BUILD.time.monotonic() + 120
        inputs = BUILD.snapshot_inputs(self.stage, self.expected, self.deadline)
        image = SimpleNamespace(root=self.stage, projection=self.projection)
        tools = arguments.get("tools") or {
            name: str(self.tools[name]) for name in ("xcodegen", "xcodebuild", "xcrun")
        }
        with contextlib.redirect_stderr(io.StringIO()):
            return BUILD._compile_owned_product_images(
                inputs, self.owner, tools, self.deadline, image, sink
            )


class Coordinator(Coordinated):
    def test_every_target_is_generated_before_the_apps_are_built(self):
        products, phases, retained = self.images()
        self.assertEqual([row["target"] for row in products], list(LABELS))
        self.assertEqual(
            [row["phase"] for row in phases],
            [l + "_" + s for l in LABELS for s in ("generate", "build", "architectures")],
        )
        self.assertEqual(
            self.events,
            ["duktape_generate", "duktape_build", "duktape_architectures"]
            + ["core_generate", "console_generate", "cli_generate"]
            + [l + "_" + s for l in ("core", "console", "cli") for s in ("build", "architectures")],
        )
        self.assertEqual(self.commands["core_build"][0][-1], ASSET_FLAG)
        self.assertNotIn(ASSET_FLAG, self.commands["console_build"][0])
        # four projects, four images, four lipo answers and two plists
        self.assertEqual(len(retained), 14)

    def test_the_sink_captures_the_targets_in_the_fixed_order(self):
        self.images(Sink(self.events))
        captured = [event for event in self.events if event.startswith("capture ")]
        self.assertEqual(captured, ["capture " + label for label in LABELS])
        self.assertGreater(
            self.events.index("capture core"), self.events.index("core_architectures")
        )

    def test_the_platform_and_tool_inventory_are_checked(self):
        with patch.object(BUILD.sys, "platform", "linux"):
            self.refused("tool_unavailable", self.images, "Actual Darwin SDK is mandatory")
        for tools in ({"xcrun": "x"}, {name: "bin/x" for name in ("xcodegen", "xcodebuild")}):
            self.setUp()
            self.refused(
                "tool_unavailable",
                lambda: self.images(tools=tools),
                "Exact actual native tool inventory is required",
            )
        self.setUp()
        tools = {name: str(self.tools[name]) for name in ("xcodegen", "xcodebuild")}
        self.refused(
            "tool_unavailable",
            lambda: self.images(tools=dict(tools, xcrun="bin/xcrun")),
            "Native tool redirects or is relative",
        )
        self.assertEqual(self.events, [])

    def test_a_prebuilt_product_is_refused_before_its_generation(self):
        real = self.write_stage

        def prebuilt():
            expected = real()
            put(self.product("core"), b"old", 0o755)
            return expected

        self.write_stage = prebuilt
        self.refused("product_identity", self.images, "A native product predates this actual build")
        self.assertNotIn("core_generate", self.events)

    def test_an_open_project_name_is_refused(self):
        self.project_recipe = lambda label: "name: a b\n"
        self.refused(
            "source_identity", self.images, "The actual verified project name is not closed"
        )


class Drain(Coordinated):
    def failed(self, operation=None):
        with self.assertRaises(BaseException) as caught:
            (operation or self.images)()
        return caught.exception

    def exploding(self, message):
        def raising():
            raise KeyError(message)

        return raising

    def test_a_refused_build_stops_the_later_acquisitions(self):
        self.hooks["core_build"] = self.exploding("core")
        error = self.failed()
        self.assertEqual(error.args, ("core",))
        self.assertEqual([owner.name for owner in self.begun], ["core_build"])
        self.assertEqual(error._owned_phase_failures, ())

    def test_an_owner_registered_before_a_refused_acquisition_is_drained(self):
        self.hooks["begin_core_build"] = self.exploding("acquisition")
        error = self.failed()
        self.assertEqual(error.args, ("acquisition",))
        self.assertIn("core_build", self.events)
        self.assertNotIn("core_architectures", self.events)

    def test_the_first_failure_is_kept_and_the_drain_failure_listed(self):
        self.hooks["begin_core_build"] = self.exploding("first")
        self.hooks["core_build"] = self.exploding("drain")
        error = self.failed()
        self.assertEqual(error.args, ("first",))
        self.assertEqual([failure.args for failure in error._owned_phase_failures], [("drain",)])

    def test_an_owner_registered_twice_is_refused(self):
        def begin(name, command, cwd, owner, deadline, register):
            operation = SimpleNamespace(name=name, command=command, cwd=cwd)
            register(operation)
            register(operation)
            return operation

        with patch.object(BUILD, "_BEGIN_PHASE", begin):
            self.refused("phase_failed", self.images, "Native phase registered twice")

    def test_an_acquisition_must_return_its_registered_owner(self):
        for returned in ("another", "unregistered"):
            with self.subTest(returned=returned):
                self.setUp()

                def begin(name, command, cwd, owner, deadline, register):
                    operation = SimpleNamespace(name=name, command=command, cwd=cwd)
                    if returned == "another":
                        register(operation)
                        return object()
                    return operation

                with patch.object(BUILD, "_BEGIN_PHASE", begin):
                    self.refused(
                        "phase_failed",
                        self.images,
                        "Native acquisition lost its retained original owner",
                    )

    def test_a_finished_owner_is_never_waited_twice(self):
        waited = []
        real = self.finish

        def finish(operation):
            waited.append(operation.name)
            return real(operation)

        self.ready = True
        with patch.object(BUILD, "_FINISH_PHASE", finish):
            self.images()
        self.assertEqual(waited, ["core_build", "console_build", "cli_build"])

    def test_the_journal_closes_each_dispatch_with_its_outcome(self):
        def observed():
            with BUILD._observe_compilation(self.owner):
                self.images()

        for failing in (None, "console_build"):
            with self.subTest(failing=failing):
                self.setUp()
                if failing:

                    def refuse():
                        raise BUILD.BASE.NativeBuildError("phase_exit", "x")

                    self.hooks[failing] = refuse
                    self.failed(observed)
                else:
                    observed()
                text = (self.owner / "owned-compilation-boundaries.jsonl").read_text()
                rows = [__import__("json").loads(line) for line in text.splitlines()]
                ends = {
                    (row["phase"], row["event"], row["code"])
                    for row in rows
                    if row["stage"] == "native_dispatch"
                    and row["event"] != "enter"
                    and row["phase"] == "console_build"
                }
                expected = ("refused", "phase_exit") if failing else ("complete", "")
                self.assertEqual(ends, {("console_build", *expected)})

    def test_no_receipt_when_the_last_checks_find_a_changed_product(self):
        self.hooks["cli_build"] = lambda: self.product("duktape").write_bytes(b"other")
        self.refused("source_identity", self.images)


class Sinks(CompileCase):
    """The mode picks the one shipping owner and checks it around every command."""

    def run_with(self, name, **options):
        made = []
        events = self.events

        class Owner(Sink):
            def __init__(self, *arguments):
                super().__init__(events)
                made.append((name, arguments))

            def prepare(self, record, inputs, image, retained, deadline):
                events.append("prepare")
                return ("prepared", record["status"], len(retained))

        with patch.object(BUILD, name, Owner):
            result = self.compile(**options)
        return result, made

    def test_preparation_and_signing_use_their_own_owner(self):
        for name, options, extra in (
            ("_PreparationSink", {"prepare": True}, ()),
            ("_SigningSink", {"prepare": True, "signing": ("i", "k", "l")}, ("i", "k", "l")),
            (
                "_DistributionSink",
                {"prepare": True, "signing": ("i", "k", "l"), "distribution": True},
                ("i", "k", "l"),
            ),
        ):
            with self.subTest(name=name):
                self.setUp()
                result, made = self.run_with(name, **options)
                self.assertEqual(result, ("prepared", "passed", 14))
                arguments = made[0][1]
                self.assertEqual(arguments[:2], (str(self.repository), self.owner))
                stamp = BUILD._directory_identity(self.owner.lstat())
                self.assertEqual(arguments[3], stamp)
                self.assertEqual(arguments[4:], extra)

    def test_the_owner_is_checked_before_and_after_each_dispatch(self):
        self.run_with("_PreparationSink", prepare=True)
        for name in ("xcode_version", "xcodegen_version", "sdk_path", "version"):
            at = self.events.index(name)
            self.assertEqual((self.events[at - 1], self.events[at + 1]), ("sink", "sink"), name)
        at = self.events.index("xcodegen_acquisition")
        self.assertEqual((self.events[at - 1], self.events[at + 1]), ("sink", "sink"))


if __name__ == "__main__":
    unittest.main()
