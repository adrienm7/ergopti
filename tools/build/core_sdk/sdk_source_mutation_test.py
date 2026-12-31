"""The fixed SDK roster against the committed sources, and its composition rules."""

import hashlib
import importlib.util
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import HERE

CORE = HERE / "core_sdk"
SPEC = importlib.util.spec_from_file_location("sdk_source", CORE / "sdk_source.py")
SDK = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SDK)

# The upstream Karabiner source folder, not a folder of this repository.
UPSTREAM_TREE = "src"
RECIPE = f"{UPSTREAM_TREE}/apps/CoreService/project.yml"
ANCHOR = f"    sources:\n      - path: {UPSTREAM_TREE}\n".encode()
RECIPE_BEFORE = b"name: x\n" + ANCHOR + b"tail\n"
RECIPE_AFTER = (
    b"name: x\n    sources:\n      - path: observer-support/OwnedRuntimeLifecycleContract.c\n"
    + f"      - path: {UPSTREAM_TREE}\ntail\n".encode()
)


def sha(data):
    return hashlib.sha256(data).hexdigest()


class Roster(unittest.TestCase):
    def test_every_output_identity_matches_the_committed_source(self):
        committed = {
            path.relative_to(CORE / "source").as_posix()
            for path in (CORE / "source").rglob("*")
            if path.is_file() and "__pycache__" not in path.parts
        }
        paths = [row[0] for row in SDK.ROWS]
        self.assertEqual(len(paths), len(set(paths)))
        self.assertEqual(set(paths), committed)
        for path, pre, post, size in SDK.ROWS:
            data = (CORE / "source" / path).read_bytes()
            self.assertEqual((sha(data), len(data)), (post, size), path)
            if pre is not None:
                self.assertRegex(pre, r"\A[0-9a-f]{64}\Z", path)

    def test_the_new_observer_sources_have_no_preimage(self):
        new = {row[0] for row in SDK.ROWS if row[1] is None}
        for path in (
            f"{UPSTREAM_TREE}/apps/CoreService/observer-project.yml",
            f"{UPSTREAM_TREE}/share/hs274-installed-cli.hpp",
            f"{UPSTREAM_TREE}/share/hs274-installed-intent.hpp",
        ):
            self.assertIn(path, new)
        self.assertNotIn(f"{UPSTREAM_TREE}/bin/cli/src/main.cpp", new)


class Pin(unittest.TestCase):
    """Apart from the composition, whose cases replace the pin with their own."""

    def test_the_pinned_recipe_is_a_whole_digest(self):
        self.assertRegex(SDK.CORE_RECIPE_PRE, r"\A[0-9a-f]{64}\Z")


class Compose(unittest.TestCase):
    def setUp(self):
        self.inputs = {path: ("out " + path).encode() for path, _, _, _ in SDK.ROWS}
        self.current = {
            path: ("in " + path).encode() for path, pre, _, _ in SDK.ROWS if pre is not None
        }
        rows = tuple(
            (
                path,
                None if pre is None else sha(self.current[path]),
                sha(self.inputs[path]),
                len(self.inputs[path]),
            )
            for path, pre, _, _ in SDK.ROWS
        )
        for name, value in (("ROWS", rows), ("CORE_RECIPE_PRE", sha(RECIPE_BEFORE))):
            patcher = mock.patch.object(SDK, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        # 101 outputs from 65 canonical ones and 53 rows: 17 rows replace one.
        shared = list(self.current)[:17]
        self.base = {path: b"canonical" for path in shared}
        self.base[RECIPE] = RECIPE_BEFORE
        self.base.update({f"filler/{i:02}": b"f" for i in range(65 - len(self.base))})

    def refused(self, reason, base=None, current=None, inputs=None):
        with self.assertRaises(ValueError) as caught:
            SDK.compose(
                self.base if base is None else base,
                self.current if current is None else current,
                self.inputs if inputs is None else inputs,
            )
        self.assertEqual(str(caught.exception), reason)

    def test_composed_outputs(self):
        result = SDK.compose(self.base, self.current, self.inputs)
        expected = {**self.base, **self.inputs, RECIPE: RECIPE_AFTER}
        self.assertEqual(result, tuple(sorted(expected.items())))
        self.assertEqual(len(result), 101)
        self.assertEqual(self.base[RECIPE], RECIPE_BEFORE)

    def test_rosters_are_complete(self):
        short = dict(self.base)
        short.pop("filler/00")
        for base in (short, {**self.base, "one more": b""}, list(self.base)):
            self.refused("Complete canonical source outputs are required", base=base)
        for current in ({**self.current, "x": b""}, list(self.current)):
            self.refused("Exact genuine SDK preimage roster is required", current=current)
        for inputs in ({**self.inputs, "x": b""}, list(self.inputs)):
            self.refused("Exact fixed SDK source input roster is required", inputs=inputs)

    def test_each_input_is_checked(self):
        first = next(iter(self.current))
        for value in (self.inputs[first] + b"x", b"y" * len(self.inputs[first]), "text"):
            self.refused("Fixed SDK source bytes changed", inputs={**self.inputs, first: value})
        for value in (b"other", bytearray(self.current[first])):
            self.refused("Genuine SDK preimage differs", current={**self.current, first: value})

    def test_size_is_checked_apart_from_the_digest(self):
        path, pre, post, size = SDK.ROWS[0]
        with mock.patch.object(SDK, "ROWS", ((path, pre, post, size + 1),) + SDK.ROWS[1:]):
            self.refused("Fixed SDK source bytes changed")

    def test_new_sources_may_not_collide(self):
        new = next(path for path, pre, _, _ in SDK.ROWS if pre is None)
        base = dict(self.base)
        base.pop("filler/00")
        base[new] = b""
        self.refused("New SDK source collides with the canonical generator", base=base)

    def test_recipe(self):
        reason = "Genuine production Core recipe differs"
        self.refused(reason, base={**self.base, RECIPE: RECIPE_BEFORE + b"x"})
        missing = dict(self.base)
        missing["filler/xx"] = missing.pop(RECIPE)
        self.refused(reason, base=missing)
        for body in (b"nothing", ANCHOR + ANCHOR):
            with mock.patch.object(SDK, "CORE_RECIPE_PRE", sha(body)):
                self.refused(
                    "Production Core source anchor differs", base={**self.base, RECIPE: body}
                )

    def test_inventory_counts(self):
        base = dict(self.base)
        shared = list(self.current)[0]
        del base[shared]
        base["filler/extra"] = b""
        self.refused("Fixed SDK composition inventory differs", base=base)
        # One row fewer can still give 101 outputs; it is not the reviewed roster.
        dropped = SDK.ROWS[0][0]
        current = {k: v for k, v in self.current.items() if k != dropped}
        inputs = {k: v for k, v in self.inputs.items() if k != dropped}
        overlapping = list(current)[:16]
        base = {path: b"canonical" for path in overlapping}
        base[RECIPE] = RECIPE_BEFORE
        base.update({f"filler/{i:02}": b"f" for i in range(65 - len(base))})
        with mock.patch.object(SDK, "ROWS", SDK.ROWS[1:]):
            self.refused(
                "Fixed SDK composition inventory differs",
                base=base,
                current=current,
                inputs=inputs,
            )


if __name__ == "__main__":
    unittest.main()
