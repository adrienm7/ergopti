# tools/build/remap-runtime/virtual-device/tests/remap_runtime_vhd_transport_mutation_support.py
"""Shared fixtures of the mutation tests: lexing, closed anchors and projection bytes of the VirtualHID transport recipe."""

import importlib.util
import json
from pathlib import Path
import sys
import unittest


sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))


from repo_paths import PRODUCTS, repo_root  # noqa: E402


REPOSITORY = repo_root(Path(__file__).resolve().parent)


SLUG = PRODUCTS["app.slug"]


DNS = PRODUCTS["reverse_dns"]


FORMER = json.loads((REPOSITORY / "manifest" / "products.json").read_text("utf-8"))["products"][
    "app"
]["former"][0]["slug"]


# First folder of the upstream tree, not of this repository.
SRC = "src"


SPEC = importlib.util.spec_from_file_location(
    "remap_runtime_vhd_transport_mutation_subject",
    Path(__file__).resolve().parents[1] / "remap_runtime_vhd_transport.py",
)


SUBJECT = importlib.util.module_from_spec(SPEC)


sys.modules[SPEC.name] = SUBJECT


SPEC.loader.exec_module(SUBJECT)


SKELETONS = {
    "peer": (
        "class peer final {\n"
        "public:\n"
        "  void wire() {\n"
        "    self->enqueue_to_dispatcher([self] {\n"
        "      self->closed();\n"
        "    });\n"
        "    asio::post(io_ctx_, [this] {\n"
        "      posted();\n"
        "    });\n"
        "  }\n"
        "@@\n"
        "};\n"
    ),
    "lower": (
        "namespace impl {\n"
        "class client_state final {\n"
        "public:\n"
        "  client_state(int a, std::optional<std::shared_ptr<@FORMER@::remap::auth::channel_owner>> owned = std::nullopt) {}\n"
        "  void async_stop() {\n"
        "    enqueue_to_dispatcher([this] {\n"
        "      stop();\n"
        "    });\n"
        "  }\n"
        "  void async_invalidate_connection() {\n"
        "  }\n"
        "  void async_shutdown() {\n"
        "    auto shared_self = shared_from_this();\n"
        "    detach_from_dispatcher([this] {\n"
        "      stop();\n"
        "    });\n"
        "    asio::post(io_ctx_, [shared_self] {\n"
        "      shared_self->close_peer(asio::error::operation_aborted);\n"
        "    });\n"
        "    asio::post(io_ctx_, [shared_self] {\n"
        "      shared_self->release();\n"
        "    });\n"
        "  }\n"
        "  void async_start() {\n"
        "  }\n"
        "  void wire() {\n"
        "    if (owned) owned->revoke();\n"
        "    enqueue_to_dispatcher([this] {\n"
        "      tick();\n"
        "    });\n"
        "    notification_scope_.enqueue(notification_token, [self] {\n"
        "      self->notified();\n"
        "    });\n"
        "    reconnect_task_.enqueue([this] {\n"
        "      connect_again();\n"
        "    });\n"
        "    asio::post(io_ctx_, [this] {\n"
        "      posted();\n"
        "    });\n"
        "    p->closed.connect([this] {\n"
        "      self->enqueue_to_dispatcher([self] {\n"
        "        self->peer_closed();\n"
        "      });\n"
        "    });\n"
        "    if (owned_selected_) {\n"
        "    }\n"
        "  }\n"
        "@@\n"
        "};\n"
        "} // namespace impl\n"
        "class client {\n"
        "  client(std::optional<std::shared_ptr<@FORMER@::remap::auth::channel_owner>> owned = std::nullopt) {}\n"
        "};\n"
    ),
    "upper": (
        "class client final {\n"
        "public:\n"
        "  void async_stop() {\n"
        "    enqueue_to_dispatcher([this] {\n"
        "      client_ = nullptr;\n"
        "\n"
        "      clear_state();\n"
        "    });\n"
        "  }\n"
        "  void async_virtual_hid_keyboard_initialize(parameters) {\n"
        "      async_request(make_request_buffer(request::virtual_hid_keyboard_initialize,\n"
        "                                        parameters));\n"
        "  }\n"
        "  void async_request(pqrs::not_null_shared_ptr_t<std::vector<uint8_t>> request_buffer) {\n"
        "    enqueue_to_dispatcher([this, request_buffer] {\n"
        "      if (client_) {\n"
        "        client_->async_request(\n"
        "            *request_buffer,\n"
        "            [this](auto&& error_code, auto&& response_buffer) {\n"
        "              handle(response_buffer);\n"
        "            });\n"
        "      }\n"
        "    });\n"
        "  }\n"
        "\n"
        "  pqrs::not_null_shared_ptr_t<std::vector<uint8_t>> make_request_buffer(request r) {}\n"
        "@@\n"
        "};\n"
    ),
    "core": ("@@\n"),
    "requests": ("@@\n"),
}


# Text inserted at the @@ mark of each skeleton, one row per anchor.
ANCHORS = {
    "peer": (
        '#include "remap_runtime_auth.hpp"\n// --\n',
        "std::optional<std::shared_ptr<@FORMER@::remap::auth::socket_lifetime>> owned = std::nullopt)\n// --\n",
        "        owned_socket_(owned.value_or(nullptr)),\n// --\n",
        "  const std::shared_ptr<@FORMER@::remap::auth::socket_lifetime> owned_socket_;\n// --\n",
        "  template<class F> auto owned_native(F function) {\n// --\n",
        "    return @FORMER@::remap::auth::detail::retain_callable(debt, [function = std::move(function), debt = debt](auto&&... arguments) mutable {\n      function(std::forward<decltype(arguments)>(arguments)...);\n    });\n// --\n",
        "          self->ensure_owned_ports();\n          if (self->owned_selected_\n// --\n",
        "    if (owned_socket_) owned_socket_->revoke();\n    asio::post( [this] {}\n// --\n",
        "          if (self->owned_selected_ && self->owned_socket_) {\n// --\n",
        "  void ensure_ready() {\n// --\n",
        "  void read_header() {\n// --\n",
        "  void read_body() {\n// --\n",
        "  void push_frame(std::vector<uint8_t> frame) {\n// --\n",
        "  void write() {\n// --\n",
        "  void close() {\n    if (owned_selected_\n// --\n",
    ),
    "lower": (
        "        owned_channel_(owned.value_or(nullptr)),\n// --\n",
        "                                                    std::move(owned))),\n// --\n",
        "  const bool owned_selected_;\n// --\n",
        "  void connect() {\n// --\n",
        "[weak_self, notification_token, owned_constructor]\n// --\n",
        "[self, socket, notification_token, owned_constructor]\n// --\n",
        "                std::shared_ptr<@FORMER@::remap::auth::socket_lifetime> owned;\n// --\n",
        "[self, socket, credentials, notification_token, owned, owned_dispatch, owned_constructor]\n// --\n",
        "                          auto verified = self->owned_selected_ ? owned && owned->current()\n// --\n",
        "[self, socket, credentials, verified, notification_token, owned, owned_dispatch, owned_constructor]\n// --\n",
        "                                                              owned);\n// --\n",
        "                               std::shared_ptr<@FORMER@::remap::auth::socket_lifetime> owned = nullptr)\n// --\n",
        "    if (!verified || (owned_selected_\n// --\n",
        "                                                                     owned_selected_ ? std::optional{owned} : std::nullopt));\n// --\n",
        "                         owned_channel_) {\n// --\n",
        "    p->async_start();\n// --\n",
        "    if (connecting_socket_) {\n      if (connecting_owned_)\n// --\n",
        "private:\n  friend class client_test_access;\n// --\n",
        "                self->request_manager_.complete(request_id,\n// --\n",
        "                     owned_async_request_callback owned_callback = nullptr) {\n// --\n",
        "[weak_self, data, timeout, callback, owned_callback, owned_request]\n// --\n",
        "                             owned_callback, owned_request);\n// --\n",
        "std::shared_ptr<@FORMER@::remap::auth::channel_owner::construction_marker> owned_request = nullptr) {\n// --\n",
        "    if (!peer_) {\n// --\n",
        "                                   }, owned_callback, request_operation, owned_request);\n// --\n",
        "    if (owned_selected_ && id == 0) return;\n// --\n",
        "  void async_request_owned(const std::vector<uint8_t>& data,\n// --\n",
    ),
    "upper": (
        '#include "../client_protocol_version.hpp"\n// --\n',
        "  client()\n      : dispatcher_client() {\n  }\n// --\n",
        "  ~client() override {\n// --\n",
        "  void create_client() {\n// --\n",
        "                                                           options);\n// --\n",
        "  std::unique_ptr<unix_domain_stream::client> client_;\n// --\n",
        "    for (auto index : std::views::iota(size_t{0}, response_buffer.size() / 2)) {\n// --\n",
        "        case response::virtual_hid_keyboard_ready:\n// --\n",
        "        case response::virtual_hid_pointing_ready:\n// --\n",
        "      async_request(make_request_buffer(request::virtual_hid_pointing_initialize));\n// --\n",
    ),
    "core": (
        "virtual_hid_device_service_client_ = std::make_shared<pqrs::karabiner::driverkit::virtual_hid_device_service::client>();\n// --\n",
    ),
    "requests": (
        '#include "remap_runtime_auth.hpp"\n// --\n',
        "std::shared_ptr<@FORMER@::remap::auth::channel_owner> owned = nullptr)\n// --\n",
        "dispatcher_client_(dispatcher_client), owned_channel_(std::move(owned))\n// --\n",
        "    auto owned_debt = inherited_debt\n// --\n",
        "timer->async_wait(@FORMER@::remap::auth::detail::retain_callable(owned_debt, [this, id, timeout_callback, owned_debt]\n// --\n",
        "    }));\n\n    pending_requests_.emplace\n// --\n",
        "if (!error_code && pending_requests_.contains(id))\n// --\n",
        "                                  .owned_debt = owned_debt,\n// --\n",
        "    async_request_callback callback;\n// --\n",
        "    request.timer->cancel();\n    dispatcher_client_.enqueue_to_dispatcher(\n        [request = std::move(request), error_code, data = std::move(data)] {\n// --\n",
        "          else request.callback(error_code, data);\n        });\n// --\n",
        "  const std::shared_ptr<@FORMER@::remap::auth::channel_owner> owned_channel_;\n// --\n",
        "std::shared_ptr<@FORMER@::remap::auth::channel_owner::construction_marker> inherited_debt = nullptr) {\n// --\n",
        "    auto id = ++next_request_id_;\n// --\n",
        "private:\n  void callback_error(\n// --\n",
    ),
}


PROJECTED = {
    "peer": "59e5274fc7ca9b8382b4af5be44acb388c53113b3043047c4f9b2b7dfddc1a01",
    "lower": "8d82f5812389aaf8a7aa2dca0996dd2ed1b225b2b9f5ffa2cb5a37d241fe9b5a",
    "upper": "17c3d23405990f0c5411d1ac6df933c6a3978884b02e3078e9cdb6745b8a23b5",
    "core": "e1746b6c1b43282fd193b8253c37ccfdaa22d76f9d02f3c35e648d79a4b95cb1",
    "requests": "b2034560bd30dab57480d95a03c185aef43d28c9cf026de1d4a812546785e2b1",
}


def named(text):
    """Fill the product names the fixtures may not spell."""
    return text.replace("@FORMER@", FORMER).replace("@DNS@", DNS).replace("@SLUG@", SLUG)


def fixture(name, rows=None):
    rows = ANCHORS[name] if rows is None else rows
    return named(SKELETONS[name].replace("@@", "".join(rows))).encode("utf-8")


class Base(unittest.TestCase):
    def refused(self, message, operation):
        with self.assertRaises(SUBJECT.VHDTransportRefusal) as caught:
            operation()
        self.assertEqual(str(caught.exception), message)
