# tools/build/remap-runtime/tests/patch/remap_runtime_patch_deadline_mutation_test.py
"""The caller's deadline stops every stage between two pieces of work."""

from collections.abc import Mapping
import contextlib
import hashlib
from pathlib import Path
import sys
import time
from types import SimpleNamespace
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
from remap_runtime_patch_mutation_support import (  # noqa: E402
    Clock,
    LIFECYCLE,
    RUNTIME,
    SUBJECT,
    UP,
    originals,
    owned_headers,
    pinned_to_fixtures,
    sha256,
    soon,
)

INVALID = "The caller's finite absolute deadline expired or is invalid"
FRAMEWORK = {RUNTIME: b"runtime\n", LIFECYCLE: b"lifecycle\n"}
LIBRARY = "vendor/duktape-src/build/Release/libduktape.a"
LDFLAGS = ("      OTHER_LDFLAGS:\n        - " + UP * 3 + LIBRARY + "\n").encode()
RECIPE = b"    dependencies:\n" + LDFLAGS
NAMESPACE_BASED = ("namespace", "headless", "parent", "lifecycle")
# The daemon log follows the constants, and each of three recipes takes three edits.
GROUPED_EDITS = 1 + 3 * 2


class Copying(Mapping):
    """A caller mapping that reports, and can react to, being copied."""

    def __init__(self, data, on_copy):
        self.data, self.on_copy = data, on_copy

    def __getitem__(self, key):
        return self.data[key]

    def __len__(self):
        return len(self.data)

    def __iter__(self):
        self.on_copy()
        return iter(self.data)


@contextlib.contextmanager
def traced(clock):
    """Record every hash and every textual replacement between clock readings."""
    replace = SUBJECT._replace

    def hashed(data=b""):
        clock.events.append("hash")
        return hashlib.sha256(data)

    def replaced(*args):
        clock.events.append("replace")
        return replace(*args)

    with (
        clock.installed(),
        mock.patch.object(SUBJECT, "hashlib", SimpleNamespace(sha256=hashed)),
        mock.patch.object(SUBJECT, "_replace", replaced),
    ):
        yield


def stages(wrap=lambda data: data):
    """Every stage as a call taking its absolute deadline, with admitted inputs."""
    headers = owned_headers()
    lifecycle = originals((*SUBJECT.PARENT_PREIMAGES, SUBJECT.PARENT_LIFECYCLE_PREIMAGE))
    recipes = {path: RECIPE for path, _ in SUBJECT.AUTH_RECIPE_PREIMAGES}
    return {
        "namespace": lambda d: SUBJECT.assemble_namespace(wrap(originals(SUBJECT.PREIMAGES)), d),
        "headless": lambda d: SUBJECT.assemble_headless_namespace(
            wrap(originals(SUBJECT.HEADLESS_PREIMAGES)), d
        ),
        "parent": lambda d: SUBJECT.assemble_parent_namespace(
            wrap(originals(SUBJECT.PARENT_PREIMAGES)), wrap(headers), d
        ),
        "lifecycle": lambda d: SUBJECT.assemble_parent_lifecycle_namespace(
            wrap(lifecycle), wrap(headers), d
        ),
        "auth_runtime": lambda d: SUBJECT.assemble_auth_runtime_binding(b"parent\n", d),
        "framework": lambda d: SUBJECT.assemble_authenticated_framework_retirement(
            wrap(FRAMEWORK), d
        ),
        "cleanup": lambda d: SUBJECT.assemble_current_framework_retirement(wrap(FRAMEWORK), d),
        "links": lambda d: SUBJECT.assemble_auth_link_dependencies(wrap(recipes), d),
    }


class Admitted(unittest.TestCase):
    def setUp(self):
        framework = tuple((path, sha256(data)) for path, data in FRAMEWORK.items())
        for context in (
            pinned_to_fixtures(),
            mock.patch.multiple(
                SUBJECT,
                UP,
                AUTH_RUNTIME_PREIMAGE=sha256(b"parent\n"),
                AUTH_FRAMEWORK_PREIMAGES=framework,
                AUTH_CLEANUP_TRANSPORT_PREIMAGES=framework,
                AUTH_RECIPE_PREIMAGES=tuple(
                    (path, sha256(RECIPE)) for path, _ in SUBJECT.AUTH_RECIPE_PREIMAGES
                ),
            ),
        ):
            context.__enter__()
            self.addCleanup(context.__exit__, None, None, None)

    def expired(self, operation):
        with self.assertRaises(SUBJECT.PatchRefusal) as caught:
            operation()
        self.assertEqual((caught.exception.code, str(caught.exception)), ("deadline", INVALID))


class Between(Admitted):
    def test_the_clock_is_read_between_any_two_pieces_of_work(self):
        for name, stage in stages().items():
            with self.subTest(name=name):
                clock = Clock()
                with traced(clock):
                    stage(clock.deadline)
                self.assertEqual((clock.events[0], clock.events[-1]), ("clock", "clock"))
                pairs = list(zip(clock.events, clock.events[1:]))
                self.assertNotIn(("hash", "hash"), pairs)
                self.assertNotIn(("replace", "hash"), pairs)
                # Only the few edits of one recipe run without a reading between them.
                grouped = GROUPED_EDITS if name in NAMESPACE_BASED else 0
                self.assertEqual(pairs.count(("replace", "replace")), grouped)

    def test_an_expiry_during_any_replacement_or_hash_stops_the_stage(self):
        for name, stage in stages().items():
            clock = Clock()
            with traced(clock):
                stage(clock.deadline)
            work = [event for event in clock.events if event != "clock"]
            for index in sorted({0, len(work) // 2, len(work) - 1}):
                with self.subTest(name=name, work=index):
                    self.expired_after(stage, index)

    def expired_after(self, stage, index):
        clock = Clock()
        with traced(clock):
            done = []

            def watched(run):
                def call(*args):
                    result = run(*args)
                    done.append(1)
                    if len(done) == index + 1:
                        clock.expire()
                        clock.events.append("expired")
                    return result

                return call

            with (
                mock.patch.object(
                    SUBJECT, "hashlib", SimpleNamespace(sha256=watched(SUBJECT.hashlib.sha256))
                ),
                mock.patch.object(SUBJECT, "_replace", watched(SUBJECT._replace)),
            ):
                self.expired(lambda: stage(clock.deadline))
        after = clock.events[clock.events.index("expired") + 1 :]
        # The next reading refuses, and nothing runs once it has been taken.
        self.assertEqual(after.index("clock"), len(after) - 1)

    def test_an_expiry_while_copying_the_inputs_wins_over_their_content(self):
        for name in ("namespace", "headless", "parent"):
            clock = Clock()

            def incomplete(data):
                return Copying(dict(list(data.items())[1:]), clock.expire)

            with self.subTest(name=name), clock.installed():
                self.expired(lambda: stages(incomplete)[name](clock.deadline))

    def test_the_owned_headers_copy_is_checked_too(self):
        clock = Clock()
        headers = Copying({}, clock.expire)
        inputs = originals(SUBJECT.PARENT_PREIMAGES)
        with clock.installed():
            self.expired(lambda: SUBJECT.assemble_parent_namespace(inputs, headers, clock.deadline))


class Identity(Admitted):
    def rendered(self, expire_at):
        """Expire while the roster yields its n-th row; report the rows formatted."""
        clock, yielded, formatted = Clock(), [], []

        class Name(str):
            def __format__(self, spec):
                formatted.append(str(self))
                return str.__format__(self, spec)

        rows = tuple((Name(role), name) for role, name in SUBJECT.OWNED_PRODUCT_IDENTIFIERS)

        class Roster:
            def __iter__(self):
                for row in (*rows, None):
                    yielded.append(row)
                    if len(yielded) == expire_at:
                        clock.expire()
                    if row is not None:
                        yield row

        with clock.installed(), mock.patch.object(SUBJECT, "OWNED_PRODUCT_IDENTIFIERS", Roster()):
            self.expired(lambda: SUBJECT.render_identity_header(clock.deadline))
        return formatted

    def test_no_role_is_rendered_after_the_expiry(self):
        count = len(SUBJECT.OWNED_PRODUCT_IDENTIFIERS)
        self.assertEqual(self.rendered(1), [])
        # The second pass starts after every row and the end mark of the first.
        self.assertEqual(len(self.rendered(count + 2)), count)

    def test_an_expiry_as_the_last_row_is_read_refuses_the_header(self):
        self.rendered(2 * (len(SUBJECT.OWNED_PRODUCT_IDENTIFIERS) + 1))

    def test_an_expired_caller_does_not_even_have_the_roster_read(self):
        read = []

        class Roster:
            def __iter__(self):
                read.append(1)
                return iter(())

        with mock.patch.object(SUBJECT, "OWNED_PRODUCT_IDENTIFIERS", Roster()):
            self.expired(lambda: SUBJECT.render_identity_header(time.monotonic() - 1))
        self.assertEqual(read, [])


class Expired(Admitted):
    def test_an_expired_caller_is_told_so_before_its_inputs_are_judged(self):
        past = time.monotonic() - 1
        for name, stage in stages(lambda data: list(data)).items():
            with self.subTest(name=name):
                self.expired(lambda: stage(past))
        with self.subTest(name="auth_runtime"):
            self.expired(lambda: SUBJECT.assemble_auth_runtime_binding(b"foreign", past))


class Values(Admitted):
    def test_only_a_finite_future_number_is_a_deadline(self):
        for value in (
            None,
            "9999999999",
            True,
            float("nan"),
            float("inf"),
            10**400,
            time.monotonic() - 1,
        ):
            with self.subTest(value=str(value)[:20]):
                self.expired(lambda: SUBJECT.render_identity_header(value))
        for value in (soon(), int(soon())):
            self.assertTrue(SUBJECT.render_identity_header(value).startswith(b"#pragma once"))

    def test_the_instant_of_the_deadline_is_already_too_late(self):
        clock = Clock()
        clock.now = clock.deadline
        with clock.installed():
            self.expired(lambda: SUBJECT.render_identity_header(clock.deadline))


if __name__ == "__main__":
    unittest.main()
