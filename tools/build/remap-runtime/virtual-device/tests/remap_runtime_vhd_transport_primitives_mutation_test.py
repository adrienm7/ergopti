# tools/build/remap-runtime/virtual-device/tests/remap_runtime_vhd_transport_primitives_mutation_test.py
"""Lexing, closed anchors and projection bytes of the VirtualHID transport recipe.

Covers: Primitives, Dispatchers, Projections, Assembly, Pins.
"""

import hashlib
from pathlib import Path
import unittest
from unittest.mock import patch
from remap_runtime_vhd_transport_mutation_support import (
    ANCHORS,
    Base,
    FORMER,
    PROJECTED,
    SRC,
    SUBJECT,
    fixture,
)


class Primitives(Base):
    def test_budget(self):
        with patch.object(SUBJECT.time, "monotonic", return_value=10.0):
            SUBJECT.budget(11)
            SUBJECT.budget(10.5)
            for value in (True, "11", None, float("nan"), float("inf")):
                with self.subTest(value=value):
                    self.refused("vhd_deadline_refused", lambda: SUBJECT.budget(value))
            for value in (10, 9.0):
                self.refused("vhd_deadline_expired", lambda: SUBJECT.budget(value))

    def test_recipe_replaces_exactly_one_anchor(self):
        recipe = SUBJECT.Recipe("é a b".encode())
        recipe.one("a", "c")
        self.assertEqual(recipe.result(), "é c b".encode())
        self.refused("vhd_anchor_refused:absent", lambda: recipe.one("absent", "x"))
        twice = SUBJECT.Recipe(b"aa")
        self.refused("vhd_anchor_refused:a", lambda: twice.one("a", "x"))
        long = "z" * 80
        self.refused("vhd_anchor_refused:" + "z" * 60, lambda: twice.one(long, "x"))
        with self.assertRaises(UnicodeDecodeError):
            SUBJECT.Recipe(b"\xff")

    def test_lambda_end_finds_the_matching_brace(self):
        cases = (
            "{}",
            "[] { a { b } c }",
            "{ // }\n }",
            "{ /* } */ }",
            "{ /* ** / */ }",
            '{ "}" }',
            "{ '}' }",
            '{ "a\\"}" }',
            '{ "\\\\" }',
            '{ // " \n }',
            '{ /* " */ }',
            '{ "//" }',
            '{ "/*" }',
            "{ a / b }",
            "{ // /* \n }",
            "{ /* // \n */ }",
            "{ /*/ } */ }",
            "{ /* a */* }",
            "{/**/}",
            "{//\n}",
            '{ "a}" }',
            "{ X }",
        )
        for body in cases:
            with self.subTest(body=body):
                self.assertEqual(SUBJECT.lambda_end("xx" + body + "}{tail", 2), 2 + len(body))

    def test_lambda_end_refuses_unclosed_or_absent_bodies(self):
        for source in ("no brace", "{ { }", "{ // }", '{ "}', "{ /* }"):
            with self.subTest(source=source):
                self.refused("vhd_lambda_refused", lambda: SUBJECT.lambda_end(source, 0))
        self.refused("vhd_lambda_refused", lambda: SUBJECT.lambda_end("{}x", 2))
        # A closing brace without an opening one is not a body.
        self.refused("vhd_lambda_refused", lambda: SUBJECT.lambda_end("a}b", 0))
        self.assertEqual(SUBJECT.lambda_end("{}", 0), 2)


class Dispatchers(Base):
    def wrap(self, source):
        return SUBJECT.tracked_dispatchers(source)

    def test_only_registration_sites_are_wrapped(self):
        self.assertEqual(
            self.wrap("enqueue_to_dispatcher([this] { a(); });"),
            "enqueue_to_dispatcher(vhd_dispatch([this] { a(); }));",
        )
        self.assertEqual(
            self.wrap("self->enqueue_to_dispatcher([self] { a(); });"),
            "self->enqueue_to_dispatcher(self->vhd_dispatch([self] { a(); }));",
        )
        self.assertEqual(
            self.wrap("notification_scope_.enqueue(notification_token,\n [self] { a(); });"),
            "notification_scope_.enqueue(notification_token,\n vhd_dispatch([self] { a(); }));",
        )
        self.assertEqual(
            self.wrap("self->notification_scope_.enqueue(notification_token, [self] {});"),
            "self->notification_scope_.enqueue(notification_token, self->vhd_dispatch([self] {}));",
        )
        self.assertEqual(
            self.wrap("reconnect_task_.enqueue([this] {});"),
            "reconnect_task_.enqueue(vhd_dispatch([this] {}));",
        )
        for source in (
            "other([this] { a(); });",
            "enqueue_to_dispatcher([value] {});",
            "enqueue_to_dispatcher(wrap([this] {}));",
            "timer_.async_wait([this] {});",
        ):
            with self.subTest(source=source):
                self.assertEqual(self.wrap(source), source)

    def test_every_site_is_wrapped_and_an_earlier_statement_grants_no_prefix(self):
        source = (
            "self->enqueue_to_dispatcher(x); enqueue_to_dispatcher([this] { 1; });\n"
            "enqueue_to_dispatcher([this] { 2; });"
        )
        self.assertEqual(
            self.wrap(source),
            "self->enqueue_to_dispatcher(x); enqueue_to_dispatcher(vhd_dispatch([this] { 1; }));\n"
            "enqueue_to_dispatcher(vhd_dispatch([this] { 2; }));",
        )

    def test_far_registration_is_not_seen(self):
        # The site lies 250 characters back at most.
        near = "enqueue_to_dispatcher(" + " " * 228 + "[this] {}"
        far = "enqueue_to_dispatcher(" + " " * 229 + "[this] {}"
        self.assertEqual(
            self.wrap(near), "enqueue_to_dispatcher(" + " " * 228 + "vhd_dispatch([this] {})"
        )
        self.assertEqual(self.wrap(far), far)

    def test_native_posts(self):
        def native(source):
            return SUBJECT.tracked_native_posts(source)

        self.assertEqual(
            native("asio::post(io_ctx_, [this] { a(); });"),
            "asio::post(io_ctx_, vhd_native([this] { a(); }));",
        )
        self.assertEqual(
            native("asio::post(self->io_ctx_, [self] {});"),
            "asio::post(self->io_ctx_, self->vhd_native([self] {}));",
        )
        self.assertEqual(
            native("asio::post(shared_self->io_ctx_, [shared_self] {});"),
            "asio::post(shared_self->io_ctx_, shared_self->vhd_native([shared_self] {}));",
        )
        self.assertEqual(
            native("asio::post(a, [this] {}); asio::post(b, [this] {});"),
            "asio::post(a, vhd_native([this] {})); asio::post(b, vhd_native([this] {}));",
        )
        self.assertEqual(native("post([this] {});"), "post([this] {});")
        self.refused("vhd_native_post_refused", lambda: native("asio::post(io_ctx_, handler);"))

    def test_constructor_captures_retain_their_debts(self):
        prefix = FORMER + "::remap::auth::detail::retain_callable("
        self.assertEqual(
            SUBJECT.ordered_vhd_captures("a([x, vhd_constructor] { 1; }, [y] {});"),
            "a(" + prefix + "vhd_constructor, [x, vhd_constructor] { 1; }), [y] {});",
        )
        both = "[vhd_dispatch_debt, vhd_constructor] {}"
        self.assertEqual(
            SUBJECT.ordered_vhd_captures(both + " " + both),
            " ".join(
                [prefix + "vhd_constructor, " + prefix + "vhd_dispatch_debt, " + both + "))"] * 2
            ),
        )
        self.assertEqual(
            SUBJECT.ordered_vhd_captures("[vhd_constructor_x] {}"), "[vhd_constructor_x] {}"
        )

    def test_wrappers_move_to_the_head_of_their_class(self):
        def wrapper(name):
            return "  template<class F> auto " + name + "(F function) {\n    { body(); }\n  }\n"

        for name in ("vhd_cleanup", "vhd_native", "vhd_dispatch", "vhd_callback"):
            with self.subTest(name=name):
                source = "class other {}; class target final {\n  int a;\n" + wrapper(name) + "};"
                self.assertEqual(
                    SUBJECT.declare_wrappers_before_use(source, "class target"),
                    "class other {}; class target final {\n" + wrapper(name) + "\n  int a;\n};",
                )
        source = "class t {\n" + wrapper("vhd_native") + wrapper("vhd_cleanup") + "};"
        self.assertEqual(
            SUBJECT.declare_wrappers_before_use(source, "class t"),
            "class t {\n" + wrapper("vhd_cleanup") + wrapper("vhd_native") + "\n};",
        )
        self.refused(
            "vhd_wrapper_inventory",
            lambda: SUBJECT.declare_wrappers_before_use(
                "class t {\n" + wrapper("vhd_native") * 2 + "};", "class t"
            ),
        )

    def test_queue_results_are_checked(self):
        result = SUBJECT.checked_vhd_dispatch_queues(
            "class t {\n  void f() { enqueue_to_dispatcher(g); }\n};", "class t", "lost();"
        )
        self.assertEqual(
            result,
            "class t {\n"
            "  bool vhd_enqueue(std::function<void()> function) {\n"
            "    const bool queued = pqrs::dispatcher::extra::dispatcher_client::"
            "enqueue_to_dispatcher(std::move(function));\n"
            "    if (!queued && vhd_selected_) { lost(); }\n"
            "    return queued;\n"
            "  }\n"
            "\n  void f() { vhd_enqueue(g); }\n};",
        )


class Projections(Base):
    def test_every_recipe_is_the_reviewed_one(self):
        for name, expected in PROJECTED.items():
            with self.subTest(name=name):
                result = getattr(SUBJECT, name)(fixture(name))
                self.assertEqual(hashlib.sha256(result).hexdigest(), expected)

    def test_every_anchor_is_required_exactly_once(self):
        for name, rows in ANCHORS.items():
            project = getattr(SUBJECT, name)
            for index in range(len(rows)):
                for label, changed in (
                    ("removed", rows[:index] + rows[index + 1 :]),
                    ("doubled", rows[: index + 1] + rows[index:]),
                ):
                    with self.subTest(name=name, anchor=index, case=label):
                        with self.assertRaises(SUBJECT.VHDTransportRefusal):
                            project(fixture(name, changed))

    def refused_without(self, name, old, new, message):
        source = fixture(name).decode()
        self.assertEqual(source.count(old), 1, old)
        self.refused(message, lambda: getattr(SUBJECT, name)(source.replace(old, new).encode()))

    def test_lower_structure_refusals(self):
        option = "std::optional<std::shared_ptr<" + FORMER + "::remap::auth::channel_owner>>"
        source = fixture("lower").decode()
        self.assertEqual(source.count(option + " owned = std::nullopt)"), 2)
        for changed in (
            source.replace("owned = std::nullopt)", "owned)", 1),
            source + option + " owned = std::nullopt)",
        ):
            self.refused("vhd_constructor_count", lambda: SUBJECT.lower(changed.encode()))
        self.refused_without(
            "lower",
            "self->enqueue_to_dispatcher([self] {",
            "self->other([self] {",
            "vhd_closed_cleanup_anchor",
        )
        inventory = "vhd_retirement_callable_inventory"
        self.refused_without(
            "lower",
            "shared_self->release();\n    });",
            "shared_self->release();\n    });\n    detach_from_dispatcher([this] {});",
            inventory,
        )
        self.refused_without(
            "lower",
            "  void async_invalidate_connection() {",
            "  asio::post(io_ctx_, [this] {});\n  }\n  void async_invalidate_connection() {",
            inventory,
        )
        self.refused_without(
            "lower",
            "shared_self->close_peer(asio::error::operation_aborted);",
            "shared_self->close_peer();",
            "vhd_shutdown_tail_refused",
        )

    def shutdown_with(self, extra):
        anchor = "  void async_shutdown() {\n"
        source = fixture("lower").decode()
        self.assertEqual(source.count(anchor), 1)
        return SUBJECT.lower(source.replace(anchor, anchor + extra).encode()).decode()

    def test_unrelated_captures_get_no_retirement_debt(self):
        result = self.shutdown_with("    other([this] {});\n")
        self.assertIn("other([this] {});", result)

    def test_retirement_debt_joins_the_capture_list_only(self):
        source = fixture("lower").decode()
        body = "shared_self->release();"
        self.assertEqual(source.count(body), 1)
        result = SUBJECT.lower(source.replace(body, "rows[0] = 1;").encode()).decode()
        self.assertIn("rows[0] = 1;", result)

    def test_retirement_window_is_eighty_characters(self):
        source = fixture("lower").decode()
        call = "detach_from_dispatcher([this] {"
        self.assertEqual(source.count(call), 1)

        def padded(spaces):
            gap = "detach_from_dispatcher(" + " " * spaces + "[this] {"
            return SUBJECT.lower(source.replace(call, gap).encode())

        padded(80 - len("detach_from_dispatcher("))
        self.refused(
            "vhd_retirement_callable_inventory",
            lambda: padded(81 - len("detach_from_dispatcher(")),
        )

    def test_upper_stop_needs_its_cleanup_dispatch(self):
        self.refused_without(
            "upper",
            "      client_ = nullptr;\n\n      clear_state();\n    });\n  }\n",
            "      client_ = nullptr;\n\n      clear_state();\n    });\n"
            "    enqueue_to_dispatcher(vhd_cleanup([this] {}));\n  }\n",
            "vhd_stop_anchor",
        )


class Assembly(Base):
    """The admission in front of the five recipes, over stand-in pins."""

    def setUp(self):
        self.paths = (SUBJECT.LOWER, SUBJECT.PEER, SUBJECT.REQUESTS, SUBJECT.CORE, SUBJECT.UPPER)
        self.rows = {path: path.encode() for path in self.paths}
        self.header = b"header"
        self.deadline = SUBJECT.time.monotonic() + 30
        pins = tuple((p, hashlib.sha256(d).hexdigest()) for p, d in self.rows.items())
        patches = [
            patch.object(SUBJECT, "PREIMAGES", pins),
            patch.object(SUBJECT, "HEADER_SHA256", hashlib.sha256(self.header).hexdigest()),
        ]
        for name in ("lower", "peer", "upper", "core", "requests"):
            patches.append(patch.object(SUBJECT, name, lambda data, n=name: n.encode() + data))
        for entry in patches:
            entry.start()
            self.addCleanup(entry.stop)

    def assemble(self, rows=None, header=None, deadline=None):
        return SUBJECT.assemble_vhd_transport(
            self.rows if rows is None else rows,
            self.header if header is None else header,
            self.deadline if deadline is None else deadline,
        )

    def test_each_path_gets_its_own_recipe(self):
        expected = {
            SUBJECT.LOWER: b"lower",
            SUBJECT.PEER: b"peer",
            SUBJECT.UPPER: b"upper",
            SUBJECT.CORE: b"core",
            SUBJECT.REQUESTS: b"requests",
        }
        self.assertEqual(
            self.assemble(), {path: tag + path.encode() for path, tag in expected.items()}
        )

    def test_admission_refusals(self):
        for rows in (
            list(self.rows),
            tuple(self.rows.items()),
            dict(self.rows, extra=b""),
            {p: d for p, d in self.rows.items() if p != SUBJECT.CORE},
        ):
            self.refused("vhd_inventory_refused", lambda: self.assemble(rows))
        for header in (bytearray(self.header), b"other", "header"):
            self.refused("vhd_header_refused", lambda: self.assemble(header=header))
        for value in (b"other", bytearray(self.rows[SUBJECT.CORE])):
            rows = dict(self.rows, **{SUBJECT.CORE: value})
            self.refused("vhd_preimage_refused:" + SUBJECT.CORE, lambda: self.assemble(rows))
        self.refused("vhd_deadline_expired", lambda: self.assemble(deadline=0.5))

    def test_deadline_is_rechecked_between_steps(self):
        calls = []

        def clock():
            calls.append(None)
            return 0.0

        with patch.object(SUBJECT.time, "monotonic", clock):
            self.assemble(deadline=1.0)
        # entry, five preimages, five recipes, final
        self.assertEqual(len(calls), 12)
        for expire in range(1, 13):
            ticks = iter([0.0] * (expire - 1) + [2.0] * 20)
            with self.subTest(expire=expire):
                with patch.object(SUBJECT.time, "monotonic", lambda: next(ticks)):
                    self.refused("vhd_deadline_expired", lambda: self.assemble(deadline=1.0))

    def test_a_recipe_may_not_change_the_path_set(self):
        rows = dict(self.rows)

        def grows(data):
            rows["extra"] = b""
            return data

        with patch.object(SUBJECT, "requests", grows):
            self.refused("vhd_result_inventory_refused", lambda: self.assemble(rows))


class Pins(Base):
    def test_declared_scope(self):
        source = (Path(__file__).resolve().parents[1] / "remap_runtime_vhd.hpp").read_bytes()
        self.assertEqual(hashlib.sha256(source).hexdigest(), SUBJECT.HEADER_SHA256)
        base = "vendor/vendor/include/pqrs/unix_domain_stream/"
        self.assertEqual(
            [path for path, _ in SUBJECT.PREIMAGES],
            [
                base + "client.hpp",
                base + "impl/peer.hpp",
                base + "impl/request_manager.hpp",
                (SRC + "/apps/CoreService/include/core_service/daemon/device_grabber.hpp"),
                "vendor/Karabiner-DriverKit-VirtualHIDDevice/include/pqrs/karabiner/driverkit/"
                "virtual_hid_device_service/client.hpp",
            ],
        )
        for _, digest in SUBJECT.PREIMAGES:
            self.assertRegex(digest, "^[0-9a-f]{63,64}$")


if __name__ == "__main__":
    unittest.main()
