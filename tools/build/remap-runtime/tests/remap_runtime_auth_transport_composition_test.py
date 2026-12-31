# tools/build/remap-runtime/tests/remap_runtime_auth_transport_composition_test.py
"""What the owned authentication transport composes over its eleven parents.

The output digests are snapshots of the reviewed recipes over the synthetic
parents. The other cases state the properties the composition exists for: every
route checks its peer, each request carries its operation, and task debt
outlives the captures that queued work holds.
"""

import hashlib
import time
import unittest

import remap_runtime_auth_transport_mutation_support as support

SUBJECT = support.SUBJECT
COMPOSED = {
    support.PEER: "1ef1bcd3b8350051404183ed003aa7410be1e0506d99399a370f495fa9303e34",
    support.CLIENT: "3aa895456deb360a64bd32fb4f649110f3238ff8e35daef61c6ef4d69e9e784a",
    support.REQUEST: "c34838b23969b21194385ee7f4edded692fbff73a82c7bb6498712f686a4a853",
    support.SERVER: "a66549c06e03417fc1161632c2f0021a565f36b96a48d469cff0c87354f26786",
    support.TYPES: "53f49655c8b52edb670dc5b7ae603592562bfd32668cca5f1afd2117f5c89c52",
    support.DAEMON_RECEIVER: "b5daa8ed91aa45d380a7039d90e7c543f876cf77a0d6d9de7d45cd3583836fb5",
    support.CONSOLE_RECEIVER: "35fda58428c326ea2d614ae3d5cf205fa03fc0f7fab74003b12497c3886ba25a",
    support.CORE_CLIENT: "b3c417bc7c3c6b76a79e5e7105c79d079493332ee710783e347a1cc81caddb80",
    support.CONSOLE_CLIENT: "94f7371a0ea4fb3b726a2ae853e063139bdbb6ce8a6dade46348d90f35566fcc",
    support.SESSION_SERVER: "893d7b01ef81cfbde967381a38a3721a0ee09c4bc1bd172a4d6688170e8c981d",
    support.SESSION_CLIENT: "42a25bf65daef2a8e14603537bd6ce70a8511f798f3b86db166a0e8df6f6e398",
}
ROLES = {
    support.CORE_CLIENT: "daemon_client()",
    support.CONSOLE_CLIENT: "console_client()",
    support.DAEMON_RECEIVER: "daemon_server(current_console_user_id)",
    support.CONSOLE_RECEIVER: "console_server()",
    support.SESSION_SERVER: "session_server()",
    support.SESSION_CLIENT: "session_client()",
}


def compose(prepared=None):
    return SUBJECT.assemble_owned_auth_transport(
        support.parents() if prepared is None else prepared,
        support.HEADER,
        time.monotonic() + 600,
    )


class Composition(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.parents = support.parents()
        cls.result = {path: value.decode("utf-8") for path, value in compose(cls.parents).items()}

    def test_every_source_is_the_reviewed_one(self):
        self.assertEqual(set(self.result), set(SUBJECT.INPUT_PATHS))
        self.assertEqual(set(self.result), set(COMPOSED))
        for path, expected in COMPOSED.items():
            with self.subTest(path=path):
                digest = hashlib.sha256(self.result[path].encode("utf-8")).hexdigest()
                self.assertEqual(digest, expected)

    def test_parents_are_left_as_they_were(self):
        self.assertEqual(self.parents, support.parents())

    def test_each_end_owns_the_channel_of_its_own_role(self):
        for path, role in ROLES.items():
            with self.subTest(path=path):
                self.assertEqual(self.result[path].count("channel_owner::" + role), 1)

    def test_a_socket_is_bound_to_its_channel_before_any_frame(self):
        for path in (support.CLIENT, support.SERVER):
            with self.subTest(path=path):
                source = self.result[path]
                self.assertLess(
                    source.index("socket_lifetime::bind("), source.index("make_peer_credentials(")
                )
        peer = self.result[support.PEER]
        for entry in ("void read_header() {", "void read_body() {", "void write() {"):
            with self.subTest(entry=entry):
                body = peer[peer.index(entry) :].split("\n")[1]
                self.assertIn("!owned_socket_->current()", body)

    def test_every_native_handler_holds_the_socket_debt(self):
        peer = self.result[support.PEER]
        for call in ("async_wait(", "async_read(", "async_write("):
            with self.subTest(call=call):
                handler = peer[peer.index(call, peer.index("void arm()")) :]
                self.assertIn("owned_native([self = shared_from_this()]", handler[:120])
        self.assertIn("{ self->read_header(); }\n        }));\n  }\n", peer)

    def test_a_native_call_opening_the_source_is_wrapped(self):
        handler = "[self = shared_from_this()] {}"
        prepared = support.parents()
        prepared[support.PEER] = (
            b"asio::async_write(" + handler.encode() + b");\n" + (prepared[support.PEER])
        )
        source = compose(prepared)[support.PEER].decode("utf-8")
        self.assertTrue(source.startswith(f"asio::async_write(owned_native({handler}));\n"))

    def test_a_call_inside_a_wrapped_handler_is_not_wrapped_again(self):
        handler = "[self = shared_from_this()] { t.async_wait(}"
        prepared = support.parents()
        prepared[support.PEER] += f"x.async_wait({handler});\n".encode()
        source = compose(prepared)[support.PEER].decode("utf-8")
        self.assertTrue(source.endswith(f"x.async_wait(owned_native({handler}));\n"))

    def test_only_a_refused_connected_socket_is_revoked_instead_of_closed(self):
        source = self.result[support.CLIENT]
        outside = source[
            source.index("void reject()") : source.index("void handle_connected_socket(")
        ]
        self.assertNotIn("owned", outside)
        inside = source[source.index("void handle_connected_socket(") :]
        self.assertIn("if (owned) owned->revoke();", inside)
        self.assertIn("if (!verified || (owned_selected_", inside)

    def test_the_daemon_receiver_alone_compares_the_console_user(self):
        check = "owned_scope->view().peer_uid() != *current_console_user_id_"
        self.assertIn(check, self.result[support.DAEMON_RECEIVER])
        self.assertNotIn(check, self.result[support.CONSOLE_RECEIVER])
        for path in (support.DAEMON_RECEIVER, support.CONSOLE_RECEIVER):
            self.assertIn("!owned_scope->permit(operation)) return;", self.result[path])

    def test_every_receiving_end_asks_the_frame_for_permission(self):
        for path in (
            support.CORE_CLIENT,
            support.CONSOLE_CLIENT,
            support.SESSION_SERVER,
            support.SESSION_CLIENT,
        ):
            with self.subTest(path=path):
                self.assertIn('permit(json.at("operation_type")', self.result[path])

    def test_a_request_carries_its_operation_and_owned_callback(self):
        client = self.result[support.CLIENT]
        self.assertIn("}, owned_callback, request_operation, owned_request);", client)
        self.assertIn("if (owned_selected_ && id == 0) return;", client)
        for path in (support.CORE_CLIENT, support.CONSOLE_CLIENT, support.SESSION_CLIENT):
            with self.subTest(path=path):
                self.assertIn("client_->async_request_owned(", self.result[path])
                self.assertNotIn("client_->async_request(", self.result[path])

    def test_debt_is_declared_and_initialized_before_what_it_guards(self):
        source = self.result[support.REQUEST]
        for guarded in (
            "    async_request_callback callback;",
            "    owned_async_request_callback owned_callback;",
            "                                  .callback = request_callback,",
        ):
            debt = "owned_debt;" if guarded.endswith(";") else ".owned_debt = owned_debt,"
            with self.subTest(guarded=guarded):
                self.assertEqual(source.count(guarded), 1)
                self.assertLess(source.index(debt), source.index(guarded))

    def test_queued_closures_retain_their_debt(self):
        for path in (
            support.PEER,
            support.CLIENT,
            support.REQUEST,
            support.SERVER,
            support.CORE_CLIENT,
            support.CONSOLE_CLIENT,
            support.SESSION_CLIENT,
        ):
            with self.subTest(path=path):
                self.assertIn("auth::detail::retain_callable(", self.result[path])
                self.assertNotIn(
                    "debt = std::move(debt)](", self.result[path].split("owned_native(F")[0]
                )
        for path in (support.CORE_CLIENT, support.CONSOLE_CLIENT, support.SESSION_CLIENT):
            with self.subTest(queue=path):
                source = self.result[path]
                self.assertNotIn(" enqueue_to_dispatcher([this] {\n      client_", source)
                self.assertIn("return enqueue_to_dispatcher(", source)


if __name__ == "__main__":
    unittest.main()
