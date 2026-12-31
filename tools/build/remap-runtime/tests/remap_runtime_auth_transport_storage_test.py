# tools/build/remap-runtime/tests/remap_runtime_auth_transport_storage_test.py
"""Ordered storage: queued closures keep their debt until their captures die."""

import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "lib" / "_generated"))
from repo_paths import repo_root  # noqa: E402

import remap_runtime_auth_transport_mutation_support as support

SUBJECT = support.SUBJECT
REFUSAL = "auth_transport_anchor_refused"
PRODUCTS_FILE = repo_root(Path(__file__).resolve().parent) / "manifest" / "products.json"
# The generated C++ keeps the namespace of the product's former name.
NAMESPACE = json.loads(PRODUCTS_FILE.read_text("utf-8"))["products"]["app"]["former"][0]["slug"]
WRAP = NAMESPACE + "::remap::auth::detail::retain_callable("
# Three captures are expected of this file; no other rule applies to it.
PEER = support.PEER


def ordered(path, text):
    return SUBJECT._ordered_storage(path, text.encode("utf-8")).decode("utf-8")


def closures(*bodies):
    return "".join(f"post([debt] {{{body}}});\n" for body in bodies)


def wrapped(*bodies):
    return "".join(f"post({WRAP}debt, [debt] {{{body}}}));\n" for body in bodies)


class Closures(unittest.TestCase):
    def test_each_capture_name_keeps_its_own_debt(self):
        for name in ("debt", "owned_debt", "owned_request", "ticket"):
            with self.subTest(name=name):
                source = f"[self, {name}]() {{ run(); }};\n" * 3
                expected = f"{WRAP}{name}, [self, {name}]() {{ run(); }});\n" * 3
                self.assertEqual(ordered(PEER, source), expected)

    def test_a_moved_debt_is_copied_into_the_closure(self):
        source = "[debt = std::move(debt)] {};\n" * 3
        expected = f"{WRAP}debt, [debt = debt] {{}});\n" * 3
        self.assertEqual(ordered(PEER, source), expected)

    def test_a_closing_brace_ends_the_closure_only_as_code(self):
        bodies = (
            ' log("}"); log("\\"}"); ',
            " c = '}'; d = '\\''; e = '{'; ",
            " // }\n run(); ",
            ' // { "\n run(); ',
            " /* } { */ run(); ",
            " /* * / } */ run(); ",
            " /* // */ run(); ",
            " a = 1 / 2; if (a) { b(); } ",
            ' log("//{"); ',
            " /**/ run(); ",
            " //\n run(); ",
            " /*/ } */ run(); ",
            ' log("\\\\"); ',
            " run(); /* a */",
            " /* a *//* b */ run(); ",
        )
        for body in bodies:
            with self.subTest(body=body):
                self.assertEqual(ordered(PEER, closures(body, "a", "b")), wrapped(body, "a", "b"))

    def test_the_closure_ending_the_file_is_wrapped(self):
        source = "[debt] {} [debt] {} [debt] {}"
        self.assertEqual(ordered(PEER, source), " ".join([f"{WRAP}debt, [debt] {{}})"] * 3))

    def test_an_unclosed_closure_is_refused(self):
        for source in ("[debt] {" * 3, "[debt] { // }\n" * 3, "[debt] { a(); " * 3):
            with self.subTest(source=source[:16]):
                with self.assertRaises(SUBJECT.AuthTransportRefusal) as caught:
                    ordered(PEER, source)
                self.assertEqual(str(caught.exception), REFUSAL)

    def test_bytes_that_are_not_text_are_refused(self):
        with self.assertRaises(UnicodeDecodeError):
            SUBJECT._ordered_storage(PEER, b"\xff")

    def test_nested_closures_are_each_wrapped(self):
        source = "[debt] { q([ticket] { x(); }); };\n[debt] {};\n"
        expected = (
            f"{WRAP}debt, [debt] {{ q({WRAP}ticket, [ticket] {{ x(); }})); }});\n"
            f"{WRAP}debt, [debt] {{}});\n"
        )
        self.assertEqual(ordered(PEER, source), expected)


class Counts(unittest.TestCase):
    def refused(self, path, source):
        with self.assertRaises(SUBJECT.AuthTransportRefusal) as caught:
            ordered(path, source)
        self.assertEqual(str(caught.exception), REFUSAL)

    def test_each_source_holds_its_own_number_of_captures(self):
        expected = {
            support.CONSOLE_CLIENT: 7,
            support.CORE_CLIENT: 6,
            support.SESSION_CLIENT: 5,
            support.SERVER: 4,
            support.CLIENT: 6,
            support.PEER: 3,
            support.TYPES: 0,
        }
        for path, count in expected.items():
            with self.subTest(path=path):
                self.assertEqual(ordered(path, closures(*["a"] * count)), wrapped(*["a"] * count))
                self.refused(path, closures(*["a"] * (count + 1)))
                if count:
                    self.refused(path, closures(*["a"] * (count - 1)))

    def test_a_capture_of_something_else_is_left_alone(self):
        source = "[self, debtor] {}; [] {}; values[debt\n] = 0;\n"
        self.assertEqual(ordered(support.TYPES, source), source)


class RequestOrder(unittest.TestCase):
    def setUp(self):
        composed = SUBJECT._request(support.parents()[support.REQUEST].decode("utf-8"))
        self.source = composed

    def test_composed_fields_are_reordered(self):
        result = ordered(support.REQUEST, self.source)
        self.assertLess(result.index("> owned_debt;"), result.index(" callback;"))

    def test_both_layouts_are_required_exactly_once(self):
        fields = self.source[self.source.index("    async_request_callback callback;") :]
        fields = fields[: fields.index("owned_debt;") + len("owned_debt;")]
        first = self.source[self.source.index("                                  .callback") :]
        first = first[: first.index(".owned_debt = owned_debt,") + len(".owned_debt = owned_debt,")]
        for label, block in (("fields", fields), ("initializers", first)):
            for case, source in (
                ("absent", self.source.replace(block, "")),
                ("repeated", self.source + block),
            ):
                with (
                    self.subTest(block=label, case=case),
                    self.assertRaises(SUBJECT.AuthTransportRefusal) as caught,
                ):
                    ordered(support.REQUEST, source)
                self.assertEqual(str(caught.exception), REFUSAL)


if __name__ == "__main__":
    unittest.main()
