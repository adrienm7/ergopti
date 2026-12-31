# tools/diagnostics/hs274/session/tests/hs274_patch_set_test.py
"""The capture patch set applies whole to the pinned upstream anchors, or not at all."""

from contextlib import redirect_stdout
import io
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "native"))
import hs274_raw_patch as raw
import hs274_stream_patch as stream

# Karabiner's own source tree, spelled apart from this repository's former folders.
SRC = "src"
SHARE = f"{SRC}/share"
CORE = f"{SRC}/apps/CoreService/include/core_service"
MONITOR = f"{SHARE}/hid_device_events_monitor.hpp"
DAEMON = f"{CORE}/main/daemon.hpp"
SOCKET_OPS = "vendor/vendor/include/asio/detail/impl/socket_ops.ipp"
SERVER = "vendor/vendor/include/pqrs/unix_domain_stream/server.hpp"
OPERATIONS = f"{SHARE}/types/operation_type.hpp"
RECEIVER = f"{CORE}/daemon/receiver.hpp"
ENTRY = f"{CORE}/daemon/device_grabber_details/entry.hpp"
CLIENT = f"{SHARE}/core_service_daemon_client.hpp"
CLI = f"{SRC}/bin/cli/src/main.cpp"
PINNED = "9312593e1a3bf72b94c63c524ebabe2637442e8a"

# Minimal upstream excerpts: only the lines the patch set anchors on.
UPSTREAM = {
    MONITOR: """#pragma once

        last_time_stamp_(0) {
      device_events_monitor_->started.connect([this] {
      started();
    });
      stopped();
      error_occurred(message, result);
        hid_values->emplace_back(*value);
      input_values_arrived(hid_values);
    });
      device_events_monitor_ = nullptr;
  pqrs::osx::chrono::absolute_time_point last_time_stamp_;
""",
    DAEMON: "#pragma once\n\nint daemon() {\n  return 0;\n}\n",
    SOCKET_OPS: """  int result = ::setsockopt(new_s, SOL_SOCKET,
      SO_NOSIGPIPE, &optval, sizeof(optval));
  get_last_error(ec, result != 0);
  if (result != 0)
  {
    ::close(new_s);
    return invalid_socket;
  }
""",
    SERVER: """#pragma once
              self->close_acceptor();
  void handle_socket_path_health_check_failed(const asio::error_code&,
    close_socket_path_health_check_peer();

    close_acceptor();
""",
    OPERATIONS: '  end_,\n        {operation_type::end_, "end_"},\n',
    RECEIVER: """#pragma once
    connected_devices_observer_peer_ids_.erase(peer_id);
        case operation_type::observe_connected_devices:
  std::optional<uid_t> current_console_user_id_;
  void update_temporarily_ignored_device_ids() {
""",
    ENTRY: """#pragma once
    return false;
  }

  // Return whether the device is a target for modifying input events.
""",
    CLIENT: "  void async_stop() {\n",
    CLI: """#include "watch_multitouch_extension_variables.hpp"
  options.add_options()("select-profile",
    bool silent = parse_result["silent"].as<bool>();
""",
}
TRANSFORMS = {
    MONITOR: stream.stream_monitor,
    SOCKET_OPS: stream.stream_socket_ops,
    SERVER: stream.stream_server,
    OPERATIONS: stream.stream_operations,
    RECEIVER: stream.stream_receiver,
    ENTRY: stream.stream_entry,
    CLIENT: stream.stream_client,
    CLI: stream.stream_cli,
}
# What each hook does, in the order the instrumented source runs or declares it.
HOOKS = {
    MONITOR: (
        '#include "hs274-stream-runtime.hpp"',
        '#include "hs274-stream-baseline-probe.hpp"',
        '#include "hs274-stream-key-policy.hpp"',
        "hs274_probe_device_id_(type_safe::get(device_properties.get_device_id())),",
        'hs274_probe_owned_(type_safe::get(device_properties.get_product()) == "HS274 CI Keyboard"),',
        "hs274_stream_selected_(!device_properties.get_device_identifiers().get_is_virtual_device()),",
        "hs274_native_binding_(hs274_stream_selected_ ? device : nullptr, hs274_probe_device_id_),",
        "device_events_monitor_->started.connect([this, device] {",
        "runtime::started(hs274_monitor_, hs274_native_binding_, device);",
        "runtime::reference(hs274_monitor_, device, hs274_probe_device_id_);",
        "      started();",
        "      hs274_monitor_.stopped();\n      stopped();",
        "      hs274_monitor_.stopped();\n      error_occurred(message, result);",
        "const auto element = IOHIDValueGetElement(*value);",
        "hs274_key_policy::admit_button(page, usage, descriptor, integer)",
        "        hid_values->emplace_back(*value);",
        "    if (hs274_stream_selected_) {",
        "hs274_stream_protocol::runtime::append(hs274_monitor_, hs274_probe_owned_, {",
        "input_values_arrived(hid_values);",
        "      hs274_monitor_.retire();\n      device_events_monitor_ = nullptr;",
        "  std::uint64_t hs274_probe_device_id_;",
        "  bool hs274_probe_owned_;",
        "  bool hs274_stream_selected_;",
        "  const hs274_stream_protocol::native_binding hs274_native_binding_;",
        "  hs274_stream_protocol::runtime::monitor hs274_monitor_;",
        "  pqrs::osx::chrono::absolute_time_point last_time_stamp_;",
    ),
    SOCKET_OPS: (
        "::close(new_s);",
        "#if defined(__MACH__) && defined(__APPLE__)",
        "ec = asio::error::connection_aborted;",
        "return invalid_socket;",
    ),
    SERVER: (
        "#pragma once\n\n#include <cstdio>\n",
        'std::fprintf(stderr, "hs274_transport_failure phase=accept code=%d category=%s\\n",',
        "self->close_acceptor();",
        "const asio::error_code& error_code,",
        'std::fprintf(stderr, "hs274_transport_failure phase=health code=%d category=%s\\n",',
        "close_socket_path_health_check_peer();\n\n    close_acceptor();",
    ),
    OPERATIONS: (
        "  hs274_capture,\n  end_,",
        '{operation_type::hs274_capture, "hs274_capture"},',
        '{operation_type::end_, "end_"},',
    ),
    RECEIVER: (
        '#pragma once\n\n#include "hs274-stream-runtime.hpp"',
        "hs274_capture_.peer_closed(peer_id);",
        "connected_devices_observer_peer_ids_.erase(peer_id);",
        "case operation_type::hs274_capture: {",
        "case operation_type::observe_connected_devices:",
        "hs274_stream_protocol::runtime hs274_capture_;",
        "std::optional<uid_t> current_console_user_id_;",
        "void hs274_refresh_observation(bool previously_observing) {",
        "void update_temporarily_ignored_device_ids() {",
    ),
    ENTRY: (
        '#pragma once\n\n#include "hs274-stream-runtime.hpp"',
        "return hs274_stream_protocol::runtime::observes(",
        "// Return whether the device is a target for modifying input events.",
    ),
    CLIENT: ("void async_hs274_capture(nlohmann::json capture,", "void async_stop() {"),
    CLI: (
        '#include "hs274-stream-cli.hpp"',
        '#include "hs274-stream-clock.hpp"',
        'options.add_options()("hs274-clock", "Describe the physical timestamp timebase");',
        'options.add_options()("hs274-capture",',
        'options.add_options()("select-profile",',
        'bool silent = parse_result["silent"].as<bool>();',
        'if (parse_result.count("hs274-clock")) {',
        'if (parse_result.count("hs274-capture")) {',
    ),
}
STREAM_HEADERS = (
    "raw-capture stream-clock stream-session stream-protocol stream-ack stream-baseline-probe "
    "key-element stream-key-policy stream-native-control stream-native-fault "
    "stream-native-boundary stream-native-binding keyboard-type-observation observation-control "
    "stream-inventory key-state stream-baseline-pages stream-baseline-client stream-source "
    "stream-input stream-readiness stream-runtime stream-cli"
).split()


class Transforms(unittest.TestCase):
    def test_every_hook_lands_in_order(self):
        for target, transform in TRANSFORMS.items():
            result = transform(UPSTREAM[target])
            position = 0
            for hook in HOOKS[target]:
                with self.subTest(target=target, hook=hook):
                    self.assertIn(hook, result[position:])
                    position = result.index(hook, position)

    def test_an_instrumented_source_is_never_patched_twice(self):
        for target, transform in TRANSFORMS.items():
            with self.subTest(target=target), self.assertRaises(RuntimeError) as caught:
                transform(UPSTREAM[target] + "// hs274_\n")
            self.assertEqual(str(caught.exception), "Source already contains HS274 instrumentation")

    def test_missing_or_duplicated_anchor_is_refused(self):
        for target, transform in TRANSFORMS.items():
            for source in ("unrelated\n", UPSTREAM[target] * 2):
                with self.subTest(target=target), self.assertRaises(RuntimeError) as caught:
                    transform(source)
                self.assertRegex(str(caught.exception), "^Expected one upstream anchor: ")

    def test_replacement_changes_the_single_anchor_only(self):
        self.assertEqual(raw.replace_once("a-b-c", "b", "x"), "a-x-c")
        with self.assertRaisesRegex(RuntimeError, "^Expected one upstream anchor: 'z'$"):
            raw.replace_once("a-b-c", "z", "x")

    def test_shutdown_publishes_the_capture_before_returning(self):
        result = raw.instrument_shutdown(UPSTREAM[DAEMON])
        self.assertEqual(
            result,
            '#pragma once\n\n#include "hs274-raw-capture.hpp"\n\nint daemon() {\n'
            "  return hs274_raw_capture::finish() ? 0 : 1;\n}\n",
        )


class Checkout(unittest.TestCase):
    """A real git checkout of the excerpts, whose HEAD stands for the pinned revision."""

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve() / "upstream"
        for relative, contents in UPSTREAM.items():
            path = self.root / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(contents, encoding="utf-8")
        for command in (
            ["init", "-q"],
            ["add", "-A"],
            ["-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-qm", "base"],
        ):
            subprocess.run(["git", "-C", str(self.root), *command], check=True)
        head = subprocess.check_output(
            ["git", "-C", str(self.root), "rev-parse", "HEAD"], text=True
        )
        pinned = patch.object(raw, "REVISION", head.strip())
        pinned.start()
        self.addCleanup(pinned.stop)

    def apply(self, stream_mode):
        output = io.StringIO()
        with redirect_stdout(output):
            raw.main(self.root, stream_mode)
        return output.getvalue()

    def headers(self):
        return sorted(path.name for path in (self.root / SHARE).glob("hs274*"))

    def changed(self):
        return {
            relative
            for relative, contents in UPSTREAM.items()
            if (self.root / relative).read_text(encoding="utf-8") != contents
        }

    def refused(self, message, stream_mode=True):
        with self.assertRaises(RuntimeError) as caught:
            self.apply(stream_mode)
        self.assertEqual(str(caught.exception), message)

    def test_capture_only_patches_monitor_and_shutdown(self):
        self.assertEqual(
            self.apply(False),
            "Applied fixture-only capture before normalization; stream=False\n",
        )
        self.assertEqual(self.changed(), {MONITOR, DAEMON})
        self.assertEqual(self.headers(), ["hs274-raw-capture.hpp"])

    def test_stream_mode_patches_the_whole_producer_and_copies_its_headers(self):
        self.assertTrue(self.apply(True).endswith("stream=True\n"))
        self.assertEqual(self.changed(), set(UPSTREAM))
        self.assertEqual(self.headers(), sorted(f"hs274-{n}.hpp" for n in STREAM_HEADERS))
        here = Path(raw.__file__).parent
        for name in self.headers():
            self.assertEqual((self.root / SHARE / name).read_bytes(), (here / name).read_bytes())
        self.assertIn("hs274_monitor_", (self.root / MONITOR).read_text(encoding="utf-8"))

    def test_a_relative_checkout_captures_only_by_default(self):
        relative = Path(os.path.relpath(self.root))
        with redirect_stdout(io.StringIO()):
            raw.main(relative)
        self.assertEqual(self.headers(), ["hs274-raw-capture.hpp"])

    def test_another_revision_is_refused(self):
        with patch.object(raw, "REVISION", "0" * 40):
            self.refused("Raw capture requires the inspected upstream revision")
        self.assertEqual((self.changed(), self.headers()), (set(), []))

    def test_existing_or_redirected_header_is_never_replaced(self):
        message = "Refusing to replace or redirect a capture header"
        header = self.root / f"{SHARE}/hs274-stream-cli.hpp"
        header.write_text("mine")
        self.refused(message)
        self.assertEqual(header.read_text(), "mine")
        header.unlink()
        header.symlink_to(self.root / "nowhere")
        self.refused(message)
        header.unlink()
        moved = self.root / f"{SRC}/moved"
        (self.root / SHARE).rename(moved)
        (self.root / SHARE).symlink_to(moved)
        self.refused(message)
        self.assertEqual(list(moved.glob("hs274*")), [])

    def test_redirected_source_is_refused_before_any_write(self):
        real = self.root / "real.cpp"
        (self.root / CLI).rename(real)
        (self.root / CLI).symlink_to(real)
        self.refused("Refusing a redirected upstream source")
        self.assertEqual((self.changed(), self.headers()), (set(), []))

    def test_modified_source_is_refused_before_any_write(self):
        (self.root / CLI).write_text("changed")
        self.refused("Refusing to overwrite modified upstream source")
        self.assertEqual((self.changed(), self.headers()), ({CLI}, []))


class CommandLine(unittest.TestCase):
    def run_script(self, *arguments):
        """Run the generator as a script against a git that reports a foreign revision."""
        calls = []

        def git(command, **options):
            calls.append(command)
            return "0" * 40 + "\n"

        with (
            patch.object(sys, "argv", ["hs274_raw_patch.py", *arguments]),
            patch.object(subprocess, "check_output", git),
        ):
            with self.assertRaisesRegex(RuntimeError, "inspected upstream revision"):
                runpy.run_path(raw.__file__, run_name="__main__")
        return calls

    def test_script_checks_the_given_checkout(self):
        for arguments in (("/checkout",), ("/checkout", "--stream")):
            self.assertEqual(
                self.run_script(*arguments),
                [["git", "-C", "/checkout", "rev-parse", "HEAD"]],
            )

    def test_script_passes_the_stream_flag(self):
        for arguments, headers in (([], 1), (["--stream"], 23)):
            with tempfile.TemporaryDirectory() as directory:
                root = Path(directory).resolve()
                for relative, contents in UPSTREAM.items():
                    (root / relative).parent.mkdir(parents=True, exist_ok=True)
                    (root / relative).write_text(contents, encoding="utf-8")

                def git(command, **options):
                    if command[3] == "rev-parse":
                        return PINNED + "\n"
                    return UPSTREAM[command[4].removeprefix("HEAD:")].encode()

                with (
                    patch.object(sys, "argv", ["p", str(root), *arguments]),
                    patch.object(subprocess, "check_output", git),
                    redirect_stdout(io.StringIO()),
                ):
                    runpy.run_path(raw.__file__, run_name="__main__")
                self.assertEqual(len(list((root / SHARE).glob("hs274*"))), headers)


if __name__ == "__main__":
    unittest.main()
