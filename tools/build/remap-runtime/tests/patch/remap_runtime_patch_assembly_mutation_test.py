# tools/build/remap-runtime/tests/patch/remap_runtime_patch_assembly_mutation_test.py
"""What each namespace stage admits, produces and refuses.

The released digests were computed from the upstream checkout at the pinned
commit, not read back from the module. Stage outputs over the reduced fixtures
are snapshots of the reviewed transformation; any changed anchor or replacement
text moves one of them or refuses the input.
"""

import dataclasses
from pathlib import Path
import sys
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
from remap_runtime_patch_mutation_support import (  # noqa: E402
    FIXTURES,
    LIFECYCLE,
    RUNTIME,
    SUBJECT,
    UP,
    keyed,
    originals,
    owned_headers,
    pinned_to_fixtures,
    sha256,
    soon,
    tail,
    upstream,
)
from remap_runtime_patch_digest_mutation_support import (  # noqa: E402
    DERIVED,
    HEADERS,
    PRODUCED,
    RELEASED,
)

CONSOLE = upstream("ConsoleUserServer:project.yml")
CORE = upstream("CoreService:project.yml")
CLI = upstream("cli:project.yml")
DAEMON = upstream("main:daemon.hpp")
CONSTANTS = upstream("share:constants.hpp")

LIBRARY = "vendor/duktape-src/build/Release/libduktape.a"
LDFLAGS = "      OTHER_LDFLAGS:\n        - " + UP * 3 + LIBRARY + "\n"
RECIPES = {
    CONSOLE: b"  console:\n" + LDFLAGS.encode() + b"    dependencies:\n      - target: a\n",
    CORE: b"  core:\n" + LDFLAGS.encode() + b"    dependencies:\n",
    CLI: b"  cli:\n" + LDFLAGS.encode(),
}


def digests(outputs):
    return keyed({path: sha256(data) for path, data in outputs.items()})


def namespace():
    return SUBJECT.assemble_namespace(originals(SUBJECT.PREIMAGES), soon())


def headless():
    return SUBJECT.assemble_headless_namespace(originals(SUBJECT.HEADLESS_PREIMAGES), soon())


def parent():
    return SUBJECT.assemble_parent_namespace(
        originals(SUBJECT.PARENT_PREIMAGES), owned_headers(), soon()
    )


def lifecycle():
    inputs = originals((*SUBJECT.PARENT_PREIMAGES, SUBJECT.PARENT_LIFECYCLE_PREIMAGE))
    return SUBJECT.assemble_parent_lifecycle_namespace(inputs, owned_headers(), soon())


class Refusals(unittest.TestCase):
    def refused(self, code, message, operation):
        with self.assertRaises(SUBJECT.PatchRefusal) as caught:
            operation()
        self.assertEqual((caught.exception.code, str(caught.exception)), (code, message))


class Releases(unittest.TestCase):
    def test_the_pins_are_the_released_upstream_files(self):
        self.assertEqual(SUBJECT.UPSTREAM, "9312593e1a3bf72b94c63c524ebabe2637442e8a")
        self.assertEqual(SUBJECT.CPM, "6a8b2d64b993746d489432b45455e33b7fb8e09f")
        self.assertEqual(SUBJECT.VHD, "bdfcb459b2eaca8ccda680a73b0dc898f330f4bb")
        for rows, count in (
            (SUBJECT.PREIMAGES, 5),
            (SUBJECT.HEADLESS_PREIMAGES, 12),
            (SUBJECT.PARENT_PREIMAGES, 13),
            ((SUBJECT.PARENT_LIFECYCLE_PREIMAGE,), 1),
        ):
            self.assertEqual(len(dict(rows)), count)
            self.assertEqual(dict(rows), {path: RELEASED[tail(path)] for path, _ in rows})

    def test_the_later_stages_admit_only_the_released_outputs(self):
        self.assertEqual(SUBJECT.AUTH_RUNTIME_PREIMAGE, DERIVED["parent"][tail(RUNTIME)])
        for name, rows in (
            ("auth", SUBJECT.AUTH_FRAMEWORK_PREIMAGES),
            ("framework", SUBJECT.AUTH_CLEANUP_TRANSPORT_PREIMAGES),
            ("parent", SUBJECT.AUTH_RECIPE_PREIMAGES),
        ):
            self.assertEqual(dict(rows), {path: DERIVED[name][tail(path)] for path, _ in rows})

    def test_the_checked_in_headers_are_the_admitted_ones(self):
        headers = owned_headers()
        self.assertEqual(digests(headers), HEADERS)
        for path, data in headers.items():
            self.assertEqual(data, (Path(__file__).parents[2] / Path(path).name).read_bytes(), path)
        self.assertEqual(keyed(dict(SUBJECT.PARENT_HEADER_PREIMAGES)), HEADERS)


class Outputs(unittest.TestCase):
    def setUp(self):
        context = pinned_to_fixtures()
        context.__enter__()
        self.addCleanup(context.__exit__, None, None, None)

    def test_each_source_stage_produces_the_reviewed_files(self):
        for name, stage in (
            ("namespace", namespace),
            ("headless", headless),
            ("parent", parent),
            ("lifecycle", lifecycle),
        ):
            with self.subTest(name=name):
                self.assertEqual(digests(stage()), PRODUCED[name])

    def test_each_stage_changes_exactly_the_listed_files(self):
        for stage, rows in ((namespace, SUBJECT.PREIMAGES), (headless, SUBJECT.HEADLESS_PREIMAGES)):
            output = stage()
            self.assertEqual(set(output), {path for path, _ in rows})
            for path, _ in rows:
                self.assertNotEqual(output[path], FIXTURES[path], path)
        output = lifecycle()
        added = set(output) - {path for path, _ in SUBJECT.PARENT_PREIMAGES}
        self.assertEqual({tail(path) for path in added}, set(HEADERS) | {tail(LIFECYCLE)})
        for path, _ in SUBJECT.PARENT_PREIMAGES:
            self.assertNotEqual(output[path], FIXTURES[path], path)

    def test_every_upstream_identifier_is_renamed(self):
        output = headless()
        constants = output[CONSTANTS].decode()
        self.assertNotIn("karabiner_console_user_server.sock", constants)
        self.assertNotIn("/Library/Application Support/org.pqrs/tmp", constants)
        self.assertNotIn(b"/var/log/karabiner/", output[DAEMON])
        for path, identifier in ((CORE, "core"), (CONSOLE, "console"), (CLI, "cli")):
            owned = dict(SUBJECT.OWNED_PRODUCT_IDENTIFIERS)[identifier]
            text = output[path].decode()
            self.assertIn("PRODUCT_BUNDLE_IDENTIFIER: " + owned + "\n", text)
            self.assertNotIn("org.pqrs.Karabiner", text)

    def test_the_callers_mapping_is_left_as_it_was(self):
        supplied = originals(SUBJECT.HEADLESS_PREIMAGES)
        before = dict(supplied)
        SUBJECT.assemble_headless_namespace(supplied, soon())
        self.assertEqual(supplied, before)


class Admission(Refusals):
    def setUp(self):
        context = pinned_to_fixtures()
        context.__enter__()
        self.addCleanup(context.__exit__, None, None, None)

    def check(self, run, good, wording):
        first = next(iter(good))
        missing = {path: data for path, data in good.items() if path != first}
        self.refused("missing", wording["missing"], lambda: run(missing))
        self.refused("extra", wording["extra"], lambda: run({**good, "foreign": b""}))
        for drift in (good[first] + b" ", bytearray(good[first]), good[first].decode()):
            self.refused(
                "preimage", wording["preimage"](first), lambda: run({**good, first: drift})
            )
        if "mapping" in wording:
            self.refused("missing", wording["mapping"], lambda: run(list(good.items())))

    def test_the_first_stage_names_what_is_wrong(self):
        self.check(
            lambda inputs: SUBJECT.assemble_namespace(inputs, soon()),
            originals(SUBJECT.PREIMAGES),
            {
                "mapping": "Original inputs must be a path mapping",
                "missing": "A required original is missing",
                "extra": "An input expands the owned source scope",
                "preimage": lambda path: "A fixed original preimage changed: " + path,
            },
        )

    def test_the_headless_stage_names_what_is_wrong(self):
        self.check(
            lambda inputs: SUBJECT.assemble_headless_namespace(inputs, soon()),
            originals(SUBJECT.HEADLESS_PREIMAGES),
            {
                "mapping": "Original inputs must be a path mapping",
                "missing": "A required headless original is missing",
                "extra": "An input expands the owned headless scope",
                "preimage": lambda path: "A fixed headless original preimage changed: " + path,
            },
        )

    def test_the_parent_stage_names_what_is_wrong(self):
        headers = owned_headers()
        self.check(
            lambda inputs: SUBJECT.assemble_parent_namespace(inputs, headers, soon()),
            originals(SUBJECT.PARENT_PREIMAGES),
            {
                "mapping": "original must be a mapping",
                "missing": "A required original is missing",
                "extra": "An input expands original",
                "preimage": lambda path: "An input drifts from released " + path,
            },
        )
        inputs = originals(SUBJECT.PARENT_PREIMAGES)
        self.check(
            lambda changed: SUBJECT.assemble_parent_namespace(inputs, changed, soon()),
            headers,
            {
                "mapping": "header must be a mapping",
                "missing": "A required header is missing",
                "extra": "An input expands header",
                "preimage": lambda path: "An input drifts from released " + path,
            },
        )

    def test_the_lifecycle_stage_names_what_is_wrong(self):
        headers = owned_headers()
        self.check(
            lambda inputs: SUBJECT.assemble_parent_lifecycle_namespace(inputs, headers, soon()),
            originals((*SUBJECT.PARENT_PREIMAGES, SUBJECT.PARENT_LIFECYCLE_PREIMAGE)),
            {
                "mapping": "Originals must be a mapping",
                "missing": "A lifecycle original is missing",
                "extra": "An input expands lifecycle scope",
                "preimage": lambda path: "A lifecycle original drifts",
            },
        )

    def test_an_anchor_must_occur_exactly_as_often_as_released(self):
        good = originals(SUBJECT.PREIMAGES)
        for changed in (good[DAEMON] * 2, b"nothing"):
            drifted = {**good, DAEMON: changed}
            rows = tuple((path, sha256(data)) for path, data in drifted.items())
            with mock.patch.object(SUBJECT, "PREIMAGES", rows):
                self.refused(
                    "preimage",
                    "An exact transformation anchor changed",
                    lambda: SUBJECT.assemble_namespace(drifted, soon()),
                )


class AuthStages(Refusals):
    FRAMEWORK = {RUNTIME: b"runtime\n", LIFECYCLE: b"lifecycle\n"}

    def pinned(self, name, inputs):
        rows = tuple((path, sha256(data)) for path, data in inputs.items())
        return mock.patch.object(SUBJECT, name, rows)

    def test_the_runtime_binding_replaces_only_the_reviewed_parent(self):
        with mock.patch.object(SUBJECT, "AUTH_RUNTIME_PREIMAGE", sha256(b"parent\n")):
            output = SUBJECT.assemble_auth_runtime_binding(b"parent\n", soon())
            self.assertEqual(sha256(output), PRODUCED["auth_runtime"])
            for drift in (b"parent", "parent\n", bytearray(b"parent\n")):
                self.refused(
                    "preimage",
                    "Complete reviewed parent Runtime source differs",
                    lambda: SUBJECT.assemble_auth_runtime_binding(drift, soon()),
                )

    def test_each_retirement_stage_admits_two_files_and_emits_two(self):
        for name, run, pins, label, scope, drifted in (
            (
                "framework",
                SUBJECT.assemble_authenticated_framework_retirement,
                "AUTH_FRAMEWORK_PREIMAGES",
                "Framework",
                "Framework scope expanded",
                "Actual selected framework preimage changed",
            ),
            (
                "cleanup",
                SUBJECT.assemble_current_framework_retirement,
                "AUTH_CLEANUP_TRANSPORT_PREIMAGES",
                "Cleanup",
                "Cleanup scope expanded",
                "Actual selected cleanup preimage changed",
            ),
        ):
            with self.subTest(name=name), self.pinned(pins, self.FRAMEWORK):
                good = self.FRAMEWORK
                self.assertEqual(digests(run(good, soon())), PRODUCED[name])
                self.refused(
                    "missing", label + " inputs must be a mapping", lambda: run([], soon())
                )
                short = {RUNTIME: good[RUNTIME]}
                self.refused("missing", label + " input missing", lambda: run(short, soon()))
                self.refused("extra", scope, lambda: run({**good, "foreign": b""}, soon()))
                for drift in (b"other", bytearray(good[LIFECYCLE])):
                    changed = {**good, LIFECYCLE: drift}
                    self.refused("preimage", drifted, lambda: run(changed, soon()))

    def test_the_link_stage_adds_the_security_libraries(self):
        with self.pinned("AUTH_RECIPE_PREIMAGES", RECIPES):
            output = SUBJECT.assemble_auth_link_dependencies(RECIPES, soon())
        self.assertEqual(digests(output), PRODUCED["links"])
        for data in output.values():
            self.assertEqual(data.count(b"    dependencies:\n"), 1)
            self.assertIn(b"      - sdk: Security.framework\n", data)
            self.assertIn(b"        - -lbsm\n", data)

    def test_the_link_stage_refuses_anything_but_its_recipes(self):
        run = SUBJECT.assemble_auth_link_dependencies
        with self.pinned("AUTH_RECIPE_PREIMAGES", RECIPES):
            self.refused("missing", "Recipes must be a mapping", lambda: run([], soon()))
            short = {CONSOLE: RECIPES[CONSOLE]}
            self.refused("missing", "An owned recipe is missing", lambda: run(short, soon()))
            more = {**RECIPES, "foreign": b""}
            self.refused("extra", "An input expands owned recipes", lambda: run(more, soon()))
            for drift in (b"other", bytearray(RECIPES[CORE])):
                changed = {**RECIPES, CORE: drift}
                self.refused(
                    "preimage",
                    "An owned recipe drifts from released output",
                    lambda: run(changed, soon()),
                )
        bare = {**RECIPES, CORE: LDFLAGS.encode()}
        with self.pinned("AUTH_RECIPE_PREIMAGES", bare):
            self.refused(
                "preimage", "Expected dependency list is missing", lambda: run(bare, soon())
            )


class Records(unittest.TestCase):
    def test_plans_and_seals_cannot_be_altered(self):
        for record in (
            SUBJECT.SourceSeal("path", "100644", "oid", "digest"),
            SUBJECT.NamespaceReplacement("path", "digest", b"data"),
            SUBJECT.NamespacePlan("root", (), (), (), ()),
        ):
            with self.subTest(record=type(record).__name__):
                name = dataclasses.fields(record)[0].name
                with self.assertRaises(dataclasses.FrozenInstanceError):
                    setattr(record, name, "other")
                self.assertFalse(hasattr(record, "__dict__"))


if __name__ == "__main__":
    unittest.main()
