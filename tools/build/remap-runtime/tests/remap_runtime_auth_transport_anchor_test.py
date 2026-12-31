# tools/build/remap-runtime/tests/remap_runtime_auth_transport_anchor_test.py
"""Every recipe region is required exactly once: the composition fails closed."""

import time
import unittest

import remap_runtime_auth_transport_mutation_support as support

SUBJECT = support.SUBJECT
REFUSAL = "auth_transport_anchor_refused"


# Blocks a recipe cuts out from their first marker on: repeating one is not counted.
SLICE_MARKERS = (
    "      client_->connected.connect",
    "  void report() {",
    "  void deliver() {",
    "  std::unique_ptr<pqrs::unix_domain_stream::client> client_;",
)


# Text outside every anchor, and native calls wrapped however many there are.
FILLER = (
    "using request_id",
    "  void reject() {",
    "  void arm() {",
    "  void pull() {",
    "  void push() {",
)
LONG_ANCHORS = {
    support.DAEMON_RECEIVER: "    server_->request_received",
    support.CORE_CLIENT: "            return get_shared_codesign_manager()",
    support.SESSION_SERVER: "    server_->peer_connected",
}


def compose(prepared):
    return SUBJECT.assemble_owned_auth_transport(prepared, support.HEADER, time.monotonic() + 600)


def region(path, start):
    """The one region of a parent that starts with the given text."""
    found = [part for part in support.PARTS[path] if part.startswith(start)]
    assert len(found) == 1, (path, start, len(found))
    return found[0]


class Anchors(unittest.TestCase):
    def refused(self, path, text, message, kind=RuntimeError):
        with self.assertRaises(kind) as caught:
            compose(support.with_text(path, text))
        self.assertEqual(str(caught.exception), message)

    def parent(self, path):
        return support.parents()[path].decode("utf-8")

    def test_a_removed_or_repeated_region_is_never_composed(self):
        baseline = compose(support.parents())
        for path, parts in support.PARTS.items():
            for index in range(len(parts)):
                for label, changed in (
                    ("removed", parts[:index] + parts[index + 1 :]),
                    ("repeated", parts[: index + 1] + parts[index:]),
                ):
                    with self.subTest(path=path, region=parts[index][:40], case=label):
                        if label == "repeated" and parts[index].startswith(SLICE_MARKERS):
                            continue
                        try:
                            result = compose(support.with_text(path, "".join(changed)))
                        except (RuntimeError, ValueError):
                            continue
                        # Only filler no recipe anchors on may pass, and it still shows.
                        self.assertTrue(parts[index].startswith(FILLER), (path, label))
                        self.assertNotEqual(result[path], baseline[path])

    def test_each_recipe_family_cuts_the_anchor_it_names(self):
        cases = (
            (support.PEER, "    asio::post(\n        socket_", 0, "anchor count 0: ", 70),
            (
                support.CLIENT,
                "            self->notification_scope_.enqueue(",
                0,
                "anchor count 0 ",
                60,
            ),
            (support.REQUEST, "  request_id add(", 2, "anchor 0 ", 60),
            (support.SERVER, "                not_null_shared_ptr_t", 0, "anchor count 0: ", 80),
        )
        for path, start, skipped, prefix, width in cases:
            with self.subTest(path=path):
                part = region(path, start)
                # A region may open with context lines before its anchor.
                anchor = "".join(part.splitlines(keepends=True)[skipped:])
                text = self.parent(path).replace(part, "")
                self.refused(path, text, prefix + anchor[:width])

    def test_receivers_wrappers_and_session_name_their_file(self):
        for path, label in (
            (support.DAEMON_RECEIVER, support.DAEMON_RECEIVER),
            (support.CONSOLE_RECEIVER, support.CONSOLE_RECEIVER),
            (support.CORE_CLIENT, "core_service_daemon_client"),
            (support.CONSOLE_CLIENT, "console_user_server_client"),
            (support.SESSION_SERVER, support.SESSION_SERVER),
            (support.SESSION_CLIENT, support.SESSION_CLIENT),
        ):
            with self.subTest(path=path):
                include = region(path, "#include")
                text = self.parent(path).replace(include, include * 2)
                self.refused(path, text, f"{label}: anchor 2 {include.rstrip(chr(10))}")

    def test_a_long_anchor_of_a_named_file_is_cut_at_eighty(self):
        for path, label in (
            (support.DAEMON_RECEIVER, support.DAEMON_RECEIVER),
            (support.CORE_CLIENT, "core_service_daemon_client"),
            (support.SESSION_SERVER, support.SESSION_SERVER),
        ):
            with self.subTest(path=path):
                part = region(path, LONG_ANCHORS[path])
                text = self.parent(path).replace(part, "")
                self.refused(path, text, f"{label}: anchor 0 {part.rstrip(chr(10))[:80]}")

    def test_a_native_call_without_its_handler_is_refused(self):
        text = self.parent(support.PEER) + "  timer_.async_wait(callback);\n"
        self.refused(support.PEER, text, "missing native handler")

    def test_the_types_namespace_opens_exactly_once(self):
        namespace = region(support.TYPES, "namespace")
        for text in ("", self.parent(support.TYPES) + namespace):
            with self.subTest(size=len(text)):
                self.refused(support.TYPES, text, REFUSAL, SUBJECT.AuthTransportRefusal)

    def test_a_received_handler_keeps_its_exact_closing(self):
        for path in (support.CORE_CLIENT, support.CONSOLE_CLIENT, support.SESSION_CLIENT):
            with self.subTest(path=path):
                text = self.parent(path).replace(
                    support.RECEIVED_TAIL, "        }, extra);\n      });\n\n"
                )
                self.refused(path, text, REFUSAL, SUBJECT.AuthTransportRefusal)

    def test_a_received_handler_holds_its_decoding_line_once(self):
        decode = "            auto json = nlohmann::json::from_msgpack(*buffer);\n"
        for path, line in (
            (support.CORE_CLIENT, support.OPERATION),
            (support.CONSOLE_CLIENT, support.OPERATION),
            (support.SESSION_CLIENT, decode),
        ):
            for label, replacement in (("absent", ""), ("repeated", line * 2)):
                with self.subTest(path=path, case=label):
                    text = self.parent(path).replace(line, replacement, 1)
                    self.refused(path, text, REFUSAL, SUBJECT.AuthTransportRefusal)


if __name__ == "__main__":
    unittest.main()
