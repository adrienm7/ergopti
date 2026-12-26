# tools/build/remap-runtime/tests/remap_runtime_producer_mutation_test.py
"""Fixed producer projections over frozen synthetic anchors and checked-in headers.

The upstream sources are not in the repository, so each upstream projection runs
over a fixture holding exactly its anchors. The four diagnostics headers that are
tracked are projected from their real bytes. Output digests are snapshots of the
reviewed projection (the source factory pins the module the same way); every
anchor is then removed and duplicated to prove the projection fails closed.
"""

import hashlib
import importlib.util
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "lib" / "_generated"))
from repo_paths import PRODUCTS, repo_root  # noqa: E402

REPOSITORY = repo_root(Path(__file__).resolve().parent)
SLUG = PRODUCTS["app.slug"]
DNS = PRODUCTS["reverse_dns"]
FORMER = json.loads((REPOSITORY / "manifest" / "products.json").read_text("utf-8"))["products"][
    "app"
]["former"][0]["slug"]

SPEC = importlib.util.spec_from_file_location(
    "remap_runtime_producer_mutation_subject",
    Path(__file__).resolve().parents[1] / "remap_runtime_producer.py",
)
SUBJECT = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = SUBJECT
SPEC.loader.exec_module(SUBJECT)

DIAGNOSTICS = Path(__file__).resolve().parents[3] / "diagnostics" / "hs274" / "native"
SEPARATOR = "// --\n"
REFUSAL = "Expected one fixed owned producer anchor"

# name -> (fixture parts, how many leading parts are free context)
FIXTURES = {
    "owned_stream_monitor": (
        "      use(hs274_probe_device_id_, hs274_probe_device_id_);\n",
        '        hs274_probe_owned_(type_safe::get(device_properties.get_product()) == "HS274 CI Keyboard"),\n',
        "  bool hs274_probe_owned_;\n",
        "      if (hs274_probe_owned_) hs274_stream_protocol::runtime::reference(hs274_monitor_, device, hs274_probe_device_id_);\n",
        "hs274_stream_protocol::runtime::append(hs274_monitor_, hs274_probe_owned_, {",
        "  void async_start(IOOptionBits open_options,",
    ),
    "owned_stream_shutdown": ("  return 0;",),
    "owned_idle_receiver": (
        "\n    start_grabbing_if_system_core_configuration_file_exists();\n",
        "      stop_device_grabber();\n      start_grabbing_if_system_core_configuration_file_exists();\n",
    ),
    "owned_idle_core_project": (
        "    PRODUCT_BUNDLE_IDENTIFIER: @DNS@.@SLUG@.remap.core\n",
        "      CODE_SIGN_ENTITLEMENTS: ''\n",
        "    type: application\n",
    ),
    "owned_inventory_grabber": (
        '#include "device_grabber_details/entry.hpp"',
        "    hid_manager_->device_matched.connect",
        "      hid_manager_ = nullptr;",
        "  std::unique_ptr<pqrs::osx::iokit_hid_manager> hid_manager_;",
    ),
    "owned_inventory_service_monitor": (
        "  // Methods\n",
        "  void start() {\n",
        "        matched_callback(make_services(matched_notification_));",
        "        terminated_callback(make_services(terminated_notification_));",
        "    //\n    // Setup scan timer",
        "  void stop() {\n",
        "          invoke_service_matched(*registry_entry_id, s);\n        });\n      }",
        "          invoke_service_terminated(*registry_entry_id);\n        });\n      }",
        "    auto services = make_services(iokit_iterator(iterator));\n",
        "    auto services = make_services(iokit_iterator(iterator));\n",
        "      self->matched_callback(services);",
        "      self->terminated_callback(services);",
        "              auto services = make_services(adopt_iokit_iterator(it));",
        "                  invoke_service_matched(*registry_entry_id, s);\n                }",
        "  pqrs::not_null_shared_ptr_t<cf::run_loop_thread> run_loop_thread_;",
    ),
    "owned_inventory_hid_manager": (
        "#include <unordered_map>",
        "  // Methods\n",
        "    for (const auto& matching_dictionary : matching_dictionaries_) {",
        "        monitor->service_matched.connect([this](auto&& registry_entry_id, auto&& service_ptr) {",
        "          if (devices_.find(registry_entry_id) == std::end(devices_)) {",
        "                  [this, registry_entry_id, device_ptr] {",
        "                    device_matched_called_ids_.insert(registry_entry_id);",
        "                  when);\n            }",
        "          if (it != std::end(devices_)) {",
        "              // (The device is disconnected before `deviec_matched` is called.)\n              return;",
        "            device_matched_called_ids_.erase(registry_entry_id);",
        "        monitor->error_occurred.connect([this](auto&& message, auto&& r) {",
        "      }\n    }\n  }\n\n  // This method is executed in the dispatcher thread.\n  void stop()",
        "  void stop() {\n",
        "    device_matched_called_ids_.clear();",
        "  pqrs::not_null_shared_ptr_t<cf::run_loop_thread> run_loop_thread_;",
    ),
    "owned_input_values_queue_acquisition": (
        "    if (observe_input_values_) {\n      start_input_values_queue();\n    }\n",
        "  void start_input_values_queue() {",
        "        IOHIDQueueStart(*input_values_queue_);\n      }\n    }\n  }\n",
        "  static void static_input_values_available_callback(void* context,\n                                                     IOReturn result,\n                                                     void* sender) {\n    if (result != kIOReturnSuccess) {\n      return;\n    }\n\n    auto self = static_cast<iokit_hid_device_events_monitor*>(context);\n    if (!self) {\n      return;\n    }\n\n    self->input_values_available_callback();\n  }\n",
        "  void input_values_available_callback() {\n",
        "#include <IOKit/hid/IOHIDQueue.h>",
        "  [[nodiscard]] bool seized() const {",
        "private:\n  void schedule_device() {",
        "    IOOptionBits open_options = kIOHIDOptionsTypeNone;",
        "      open_options = *requested_open_options_;",
        "      current_open_options_ = open_options;",
        "      open_options = current_open_options_;",
    ),
}

PROJECTED = {
    "owned_stream_monitor": "efdaa1cc0829ed8baac1a7f59128db1e85f502fbac79d82ea5ddc563dc69672a",
    "owned_stream_shutdown": "bfa75ac29aa9a5f4ade5311d0f55874fd7071c9bd1eabf0f69df0fb54c569504",
    "owned_idle_receiver": "ebb37e3fedaee893e21fd4e88c5c6b28ce990325a156c72d035b07734e743c93",
    "owned_idle_core_project": "6c55e6f5795ce905ce1e3c7fed72e42efd68ffbbaee21656ea4f78d6d87d5d17",
    "owned_inventory_grabber": "ac80b2fb7c438e655e56a28fba65b00356360d77f9f464bd958a30c1e59a1a3e",
    "owned_inventory_service_monitor": "c610360591d43fd034e4d2107de44cccff828c7667188f08e27b685dd2b196fe",
    "owned_inventory_hid_manager": "5614c58cfe72c91c9f242a73d068653ec7812e9f817df06053d9dd4177bebb5b",
    "owned_input_values_queue_acquisition": "6e9c971fc1020324bb6fdfec5fd85c5c77c6925e63dfb5320e5f37066ba4b757",
}

HEADERS = {
    "owned_stream_runtime": (
        "hs274-stream-runtime.hpp",
        "219d623098ad73bb440e7220eecfb08070ba945f158bcc8988a38cde0e68d48a",
    ),
    "owned_stream_baseline_probe": (
        "hs274-stream-baseline-probe.hpp",
        "8168451ab4c208bcfe1de1643644467af251a783c55aebb0f9bd6dc7856c3f1e",
    ),
    "owned_stream_record": (
        "hs274-raw-capture.hpp",
        "170c966b6a037ee760e2176f8e51ad5eb1946b81a1f9992981e171d43b4243d4",
    ),
    "owned_inventory_source": (
        "hs274-stream-source.hpp",
        "dff17b41f1721e23de5ca6bc253536d71006d23bcb64da1fcf92ddbcc18b888e",
    ),
}


def named(text):
    """Fill the product names the fixtures may not spell."""
    return text.replace("@FORMER@", FORMER).replace("@DNS@", DNS).replace("@SLUG@", SLUG)


def fixture(parts):
    text = "".join((part if part.endswith("\n") else part + "\n") + SEPARATOR for part in parts)
    return named(text)


def digest(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


class Anchoring(unittest.TestCase):
    def refused(self, message, operation):
        with self.assertRaises(RuntimeError) as caught:
            operation()
        self.assertEqual(str(caught.exception), message)

    def test_replace_once_needs_exactly_one_text_occurrence(self):
        self.assertEqual(SUBJECT.replace_once("abc", "b", "xy"), "axyc")
        for source in ("ac", "abb", b"abc", None):
            with self.subTest(source=source):
                self.refused(REFUSAL, lambda: SUBJECT.replace_once(source, "b", "x"))


class Projections(Anchoring):
    def test_every_projection_is_the_reviewed_one(self):
        for name, parts in FIXTURES.items():
            with self.subTest(name=name):
                self.assertEqual(digest(getattr(SUBJECT, name)(fixture(parts))), PROJECTED[name])

    def test_every_checked_in_header_projection_is_the_reviewed_one(self):
        for name, (header, expected) in HEADERS.items():
            with self.subTest(name=name):
                text = (DIAGNOSTICS / header).read_text(encoding="utf-8")
                self.assertEqual(digest(getattr(SUBJECT, name)(text)), expected)

    def test_every_anchor_is_required_exactly_once(self):
        for name, parts in FIXTURES.items():
            project = getattr(SUBJECT, name)
            good = fixture(parts)
            baseline = project(good)
            for index, part in enumerate(parts):
                piece = fixture((part,))
                others = good.replace(piece, "", 1)
                doubled = good + piece
                for label, source in (("removed", others), ("doubled", doubled)):
                    with self.subTest(name=name, anchor=index, case=label):
                        try:
                            result = project(source)
                        except RuntimeError:
                            continue
                        # Only free context lines may change without a refusal.
                        self.assertIn((name, part), UNANCHORED)
                        self.assertNotEqual(result, baseline)

    def test_wrong_type_is_refused(self):
        for name in list(FIXTURES) + list(HEADERS):
            if name == "owned_idle_core_project":
                continue
            with self.subTest(name=name):
                self.refused(REFUSAL, lambda: getattr(SUBJECT, name)(b""))


class Roles(Anchoring):
    def test_monitor_drops_the_finite_fixture_role(self):
        result = SUBJECT.owned_stream_monitor(fixture(FIXTURES["owned_stream_monitor"]))
        self.assertNotIn("hs274_probe_owned_", result)
        self.assertNotIn("hs274_probe_device_id_", result)
        self.assertIn("use(hs274_capture_device_id_, hs274_capture_device_id_);", result)

    def test_shutdown_leaves_the_daemon_bytes(self):
        source = "int main() {\n  return 0;\n}\n"
        self.assertEqual(SUBJECT.owned_stream_shutdown(source), source)

    def test_idle_receiver_never_starts_from_retained_configuration(self):
        result = SUBJECT.owned_idle_receiver(fixture(FIXTURES["owned_idle_receiver"]))
        self.assertNotIn("start_grabbing_if_system_core_configuration_file_exists", result)
        self.assertIn("stop_device_grabber();", result)

    def test_core_project_needs_the_owned_identity(self):
        parts = FIXTURES["owned_idle_core_project"]
        good = fixture(parts)
        identity = "PRODUCT_BUNDLE_IDENTIFIER: " + DNS + "." + SLUG + ".remap.core"
        self.assertEqual(good.count(identity), 1)
        message = "Expected exact owned Core project identity"
        for source in (good.replace(identity, "other"), good + identity):
            self.refused(message, lambda: SUBJECT.owned_idle_core_project(source))

    def test_service_monitor_needs_both_iterator_anchors(self):
        parts = FIXTURES["owned_inventory_service_monitor"]
        good = fixture(parts)
        anchor = "    auto services = make_services(iokit_iterator(iterator));"
        self.assertEqual(good.count(anchor), 2)
        message = "Expected both fixed native notification iterator anchors"
        for source in (good.replace(anchor, "x", 1), good + anchor):
            self.refused(message, lambda: SUBJECT.owned_inventory_service_monitor(source))
        result = SUBJECT.owned_inventory_service_monitor(good)
        self.assertEqual(result.count("const bool ergopti_valid = ergopti_valid_before"), 2)

    def test_queue_source_invalidates_the_cut_on_every_interruption(self):
        source = (DIAGNOSTICS / "hs274-stream-source.hpp").read_text(encoding="utf-8")
        result = SUBJECT.owned_queue_source(source)
        self.assertIn("owner->invalidate_queue(); owner->protocol.interrupt();", result)
        self.assertIn("state_->invalidate_queue(); state_->protocol.interrupt();", result)


UNANCHORED = tuple(
    (name, part)
    for name, parts in FIXTURES.items()
    for part in parts
    if part
    in (
        "      use(hs274_probe_device_id_, hs274_probe_device_id_);\n",
        "    owner->protocol.interrupt();\n",
        "    state_->protocol.interrupt();\n",
        "    native_fault reason() const noexcept { return reason_; }\n",
    )
)


if __name__ == "__main__":
    unittest.main()
