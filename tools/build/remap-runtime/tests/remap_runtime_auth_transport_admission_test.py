# tools/build/remap-runtime/tests/remap_runtime_auth_transport_admission_test.py
"""What the owned authentication transport refuses before composing anything."""

import math
import time
import unittest
from unittest import mock

import remap_runtime_auth_transport_mutation_support as support

SUBJECT = support.SUBJECT
# One check on entry, one after each recipe family, one after ordering.
DEADLINE_CHECKS = 9


class Admission(unittest.TestCase):
    def refused(self, code, prepared=None, header=None, deadline=None):
        with self.assertRaises(SUBJECT.AuthTransportRefusal) as caught:
            SUBJECT.assemble_owned_auth_transport(
                support.parents() if prepared is None else prepared,
                support.HEADER if header is None else header,
                time.monotonic() + 600 if deadline is None else deadline,
            )
        self.assertEqual(str(caught.exception), code)

    def test_the_refusal_is_a_runtime_error(self):
        self.assertTrue(issubclass(SUBJECT.AuthTransportRefusal, RuntimeError))

    def test_a_deadline_is_a_finite_number(self):
        for deadline in ("1", True, math.inf, -math.inf, math.nan, 1 + 0j):
            with self.subTest(deadline=deadline):
                self.refused("auth_transport_deadline_refused", deadline=deadline)

    def test_a_reached_deadline_is_expired(self):
        with mock.patch.object(SUBJECT.time, "monotonic", return_value=50.0):
            for deadline in (50, 50.0, 49.0):
                with self.subTest(deadline=deadline):
                    self.refused("auth_transport_deadline_expired", deadline=deadline)
            SUBJECT.assemble_owned_auth_transport(support.parents(), support.HEADER, 51)

    def test_the_deadline_is_honored_between_every_step(self):
        for passed in range(DEADLINE_CHECKS):
            clock = iter([0.0] * passed + [100.0] * DEADLINE_CHECKS)
            with (
                self.subTest(passed=passed),
                mock.patch.object(SUBJECT.time, "monotonic", lambda: next(clock)),
            ):
                self.refused("auth_transport_deadline_expired", deadline=10.0)

    def test_the_inventory_is_exactly_the_eleven_parents(self):
        missing = support.parents()
        del missing[support.TYPES]
        extra = support.parents() | {"other.hpp": b""}
        renamed = dict(missing) | {"other.hpp": b""}

        class Subclass(dict):
            pass

        for prepared in (missing, extra, renamed, {}, Subclass(support.parents())):
            with self.subTest(prepared=sorted(prepared)[:1], size=len(prepared)):
                self.refused("auth_transport_inventory_refused", prepared=prepared)

    def test_every_parent_is_exact_bytes(self):
        for value in ("text", bytearray(b"x"), None):
            with self.subTest(value=value):
                prepared = support.parents() | {support.TYPES: value}
                self.refused("auth_transport_bytes_refused", prepared=prepared)

    def test_an_already_composed_parent_is_refused(self):
        for marker in (
            b'#include "remap_runtime_auth.hpp"',
            b"using owned_async_request_callback",
            b"const bool owned_selected_;",
        ):
            for path in (support.PEER, support.SESSION_CLIENT):
                with self.subTest(marker=marker, path=path):
                    prepared = support.parents()
                    prepared[path] += marker
                    self.refused("auth_transport_already_modified", prepared=prepared)

    def test_composed_output_is_not_admitted_again(self):
        composed = SUBJECT.assemble_owned_auth_transport(
            support.parents(), support.HEADER, time.monotonic() + 600
        )
        self.refused("auth_transport_already_modified", prepared=composed)

    def test_only_the_pinned_header_is_admitted(self):
        for header in (
            support.HEADER + b"\n",
            support.HEADER[:-1],
            b"",
            bytearray(support.HEADER),
            support.HEADER.decode("utf-8"),
        ):
            with self.subTest(kind=type(header).__name__, size=len(header)):
                self.refused("auth_transport_header_refused", header=header)

    def test_a_parent_that_is_not_utf8_is_not_composed(self):
        for path in SUBJECT.INPUT_PATHS:
            with self.subTest(path=path):
                prepared = support.parents()
                prepared[path] += b"\xff"
                with self.assertRaises(UnicodeDecodeError):
                    SUBJECT.assemble_owned_auth_transport(
                        prepared, support.HEADER, time.monotonic() + 600
                    )

    def test_a_result_that_lost_a_source_is_refused(self):
        with mock.patch.object(SUBJECT, "_receivers", lambda prepared: {}):
            self.refused("auth_transport_result_refused")


if __name__ == "__main__":
    unittest.main()
