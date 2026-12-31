# tools/build/remap-runtime/virtual-device/tests/remap_runtime_vhd_transport_anchors_mutation_test.py
"""VirtualHID transport recipe: each anchor is found where it belongs, not earlier.

Covers: Lexing, Wrappers, Lower, Upper.
"""

import unittest

from remap_runtime_vhd_transport_mutation_support import Base, SUBJECT, fixture

PROLOGUE = "struct before {\n};\n"


def inserted(name, before, text):
    """The skeleton of one part with extra source ahead of an existing line."""
    source = fixture(name).decode("utf-8")
    assert source.count(before) >= 1
    return source.replace(before, text + before, 1).encode("utf-8")


class Lexing(Base):
    def test_a_closed_block_comment_swallows_its_slash(self):
        # The slash that ends the first comment must not open the next one.
        body = "{/**//*}*/}"
        self.assertEqual(SUBJECT.lambda_end(body + "tail", 0), len(body))


class Wrappers(Base):
    def test_only_the_four_private_wrappers_move(self):
        source = (
            "class peer final {\n  int a;\n"
            "  template<class F> auto vhd_native_other(int F) {}\n"
            "};\n"
        )
        self.assertEqual(
            SUBJECT.declare_wrappers_before_use(source, "class peer final"),
            source.replace("{\n  int a;", "{\n\n  int a;", 1),
        )

    def test_the_peer_and_client_wrappers_stay_inside_their_class(self):
        for project, name in ((SUBJECT.peer, "peer"), (SUBJECT.upper, "upper")):
            with self.subTest(part=name):
                plain = project(fixture(name)).decode("utf-8")
                prefixed = project(PROLOGUE.encode() + fixture(name)).decode("utf-8")
                self.assertEqual(prefixed, PROLOGUE + plain)


class Lower(Base):
    def test_only_the_closed_registration_gets_the_cleanup_route(self):
        earlier = "  void early() {\n    self->enqueue_to_dispatcher([self] {\n    });\n  }\n"
        result = SUBJECT.lower(inserted("lower", "  void wire() {\n", earlier)).decode("utf-8")
        head = result.split("p->closed.connect(")[0]
        self.assertIn("self->vhd_enqueue(self->vhd_dispatch([self]", head)
        self.assertIn("self->vhd_cleanup([self]", result.split("p->closed.connect(")[1])

    def test_each_retirement_method_is_taken_by_its_whole_name(self):
        for method, following in (
            ("async_stop", "async_invalidate_connection"),
            ("async_shutdown", "async_start"),
        ):
            decoys = (
                "  void " + method + "_later() {\n    detach_from_dispatcher([this] {});\n  }\n",
                "  bool " + method + "() {\n    detach_from_dispatcher([this] {});\n  }\n",
            )
            plain = SUBJECT.lower(fixture("lower")).decode("utf-8")
            for decoy in decoys:
                with self.subTest(method=method, decoy=decoy.split("(")[0]):
                    source = inserted("lower", "  void async_stop() {", decoy)
                    result = SUBJECT.lower(source).decode("utf-8")
                    self.assertEqual(result.replace(decoy, ""), plain)

    def test_a_comment_naming_the_next_method_does_not_end_the_body(self):
        for method, following in (
            ("async_stop", "async_invalidate_connection"),
            ("async_shutdown", "async_start"),
        ):
            note = (
                "    // " + following + "() {\n"
                "    // void " + following + "_later, then:   void " + following + "\n"
            )
            opening = "  void " + method + "() {\n"
            source = fixture("lower").decode("utf-8").replace(opening, opening + note, 1)
            with self.subTest(method=method):
                result = SUBJECT.lower(source.encode("utf-8")).decode("utf-8")
                plain = SUBJECT.lower(fixture("lower")).decode("utf-8")
                self.assertEqual(result.replace(note, ""), plain)


class Upper(Base):
    def test_only_the_stop_body_gets_the_extra_retention(self):
        earlier = "  void flush() {\n    enqueue([this] {\n    }));\n  }\n"
        result = SUBJECT.upper(inserted("upper", "  void async_stop() {", earlier))
        plain = SUBJECT.upper(fixture("upper")).decode("utf-8")
        self.assertEqual(result.decode("utf-8").replace(earlier, ""), plain)


if __name__ == "__main__":
    unittest.main()
