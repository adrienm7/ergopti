# tools/build/remap-runtime/tests/remap_runtime_auth_transport_mutation_support.py
"""Synthetic parent sources for the owned authentication transport recipes.

The pinned vendor sources are not in the repository, so each of the eleven
parents is a skeleton holding exactly the regions a recipe reads, one region per
list entry: a test removes or doubles an entry to prove the composition fails
closed. The authentication header is the tracked one, byte for byte.
"""

import importlib.util
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location(
    "remap_runtime_auth_transport_subject", HERE / "remap-runtime/remap_runtime_auth_transport.py"
)
SUBJECT = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = SUBJECT
SPEC.loader.exec_module(SUBJECT)

HEADER = (HERE / "remap-runtime/remap_runtime_auth.hpp").read_bytes()
# The upstream parents by role, in the order the subject declares them.
(
    PEER,
    CLIENT,
    REQUEST,
    SERVER,
    TYPES,
    DAEMON_RECEIVER,
    CONSOLE_RECEIVER,
    CORE_CLIENT,
    CONSOLE_CLIENT,
    SESSION_SERVER,
    SESSION_CLIENT,
) = SUBJECT.INPUT_PATHS

PARTS = {}

PARTS[PEER] = [
    '#include "../options.hpp"\n',
    "  peer(asio::local::stream_protocol::socket socket,\n       const common_options& options)\n",
    "      : options_(options),\n",
    "  void async_start() {\n          self->start_ready_deadline();\n  }\n",
    "  void async_close(std::function<void()> completion = nullptr) {\n    asio::post(\n"
    "        executor, [] {\n          self->close();\n          if (completion) {\n          }\n"
    "        });\n  }\n",
    "private:\n  void async_push_frame(std::vector<uint8_t> frame) {\n",
    "    asio::post(\n        socket_.get_executor(),\n"
    "        [self = shared_from_this(), frame = std::move(frame)]() mutable {\n"
    "          self->push_frame(std::move(frame));\n        });\n  }\n",
    "  void ensure_ready() {\n    if (ready_) {\n      return;\n    }\n"
    "    enqueue_to_dispatcher([this] {\n      ready();\n    });\n  }\n",
    "  void read_header() {\n  }\n",
    "  void read_body() {\n  }\n",
    "  void push_frame(std::vector<uint8_t> frame) {\n",
    "    if (!valid_outgoing_frame(frame) || full) {\n      return;\n    }\n  }\n",
    "  void write() {\n  }\n",
    "          self->refresh_heartbeat_deadline();\n\n          auto type = first;\n",
    "          auto type = static_cast<protocol::message_type>(self->read_body_[0]);\n"
    "          switch (type) {\n",
    "            case protocol::message_type::health_check:\n              if (self->ready_) {\n"
    "              }\n",
    "            case protocol::message_type::health_check_response:\n"
    "              self->enqueue_to_dispatcher([p = self.get()] {\n"
    "                p->health_check_response_received();\n              });\n",
    "              self->enqueue_to_dispatcher([p = self.get(), v] {\n"
    "                p->received(v);\n              });\n",
    "              if (type == protocol::message_type::request) {\n"
    "                self->enqueue_to_dispatcher([p = self.get()] {});\n              }\n",
    "          self->write_queue_.pop_front();\n",
    "  void close() {\n    const auto socket_was_open = socket_.is_open();\n  }\n",
    "  void arm() {\n    ready_deadline_.async_wait(\n"
    "        [self = shared_from_this()](const auto& error_code) {\n"
    "          if (!error_code) { self->close(); }\n        });\n  }\n",
    "  void pull() {\n    asio::async_read(\n        socket_,\n        buffer,\n"
    "        [self = shared_from_this()](auto&&, auto) {\n          { self->read_header(); }\n"
    "        });\n  }\n",
    "  void push() {\n    asio::async_write(\n        socket_,\n        buffer,\n"
    "        [self = shared_from_this()](auto&&, auto) {});\n  }\n",
    "  common_options options_;\n",
]

PARTS[CLIENT] = [
    "  client_state(const std::filesystem::path& path,\n"
    "               std::function<bool(const peer_credentials&)> verify_peer)\n",
    "      : dispatcher_client(),\n        verify_peer_(verify_peer),\n",
    "        request_manager_(io_ctx_,\n                         *this) {\n  }\n",
    "  void async_shutdown() {\n  }\n",
    "  void async_stop() {\n  }\n",
    "  void connect() {\n    auto weak_self = weak_from_this();\n",
    "    asio::post(io_ctx_, [weak_self, notification_token] {\n          auto self = weak_self.lock();\n"
    "          if (!self ||\n              !current) {\n            return;\n          }\n",
    "          socket->async_connect(endpoint,\n"
    "              [self, socket, notification_token](auto&& error_code) mutable {\n",
    "                auto credentials = impl::make_peer_credentials(*socket);\n",
    "                asio::post(pool,\n                        [self, socket, credentials, notification_token] {\n"
    "                          auto verified = self->verify_peer_(credentials);\n",
    "                          asio::post(ctx,\n"
    "                              [self, socket, credentials, verified, notification_token] {\n",
    "                                self->handle_connected_socket(socket, credentials, verified,\n"
    "                                                              notification_token);\n",
    "                  self->connecting_socket_.reset();\n\n"
    "                  asio::error_code close_error_code;\n"
    "                  socket->close(close_error_code);\n                }\n",
    "  void abandon() {\n    if (connecting_socket_) {\n      asio::error_code close_error_code;\n"
    "      connecting_socket_->close(close_error_code);\n    }\n  }\n",
    "  void reject() {\n      asio::error_code close_error_code;\n      socket->close(close_error_code);\n"
    "    connecting_socket_.reset();\n    if (!verified) {\n    }\n  }\n",
    "  void handle_connected_socket(std::shared_ptr<socket_type> socket,\n"
    "                               const peer_credentials& credentials,\n"
    "                               bool verified,\n"
    "                               notification_scope::token notification_token) {\n"
    "    connecting_socket_.reset();\n"
    "    if (!verified) {\n      asio::error_code close_error_code;\n"
    "      socket->close(close_error_code);\n      return;\n    }\n",
    "    not_null_shared_ptr_t<impl::peer> p(std::make_shared<impl::peer>(weak_dispatcher_,\n"
    "                                                                     std::move(*socket),\n"
    "                                                                     options_));\n",
    "    p->async_start();\n\n    asio::post(\n        io_ctx_, [] {\n",
    "            self->notification_scope_.enqueue(\n                notification_token,\n"
    "                [self, credentials] {\n                  self->connected(credentials);\n"
    "                });\n        });\n  }\n",
    "private:\n  friend class client_test_access;\n",
    "  std::function<bool(const peer_credentials&)> verify_peer_;\n",
    "  bool close_peer(const asio::error_code& pending_request_error_code) {\n    if (peer_) {\n"
    "    }\n  }\n",
    "  client(const std::filesystem::path& path,\n"
    "         std::function<bool(const peer_credentials&)> verify_peer = default_client_verify_peer)\n",
    "      : state_(std::make_shared<client_state>(path,\n"
    "                                                    std::move(verify_peer))),\n",
    "  ~client() override {\n  }\n",
    "  void send(const std::vector<uint8_t>& data,\n"
    "                     async_request_callback callback) {\n    auto weak_self = weak_from_this();\n",
    "    asio::post(io_ctx_, [weak_self, data, timeout, callback] {\n",
    "          self->async_request(data,\n                             timeout,\n"
    "                             callback);\n        });\n  }\n",
    "  void async_request(const std::vector<uint8_t>& data,\n"
    "                    std::chrono::milliseconds timeout,\n"
    "                    async_request_callback callback) {\n    if (!peer_) {\n",
    "      enqueue_to_dispatcher([callback] {\n        callback(asio::error::not_connected,\n"
    "                 nullptr);\n      });\n      return;\n    }\n",
    "    auto id = request_manager_.add(std::nullopt,\n"
    "                                   timeout,\n"
    "                                   callback,\n"
    "                                   [] {\n                                   });\n\n"
    "    peer_->async_send_request(id, data);\n  }\n",
    "  void async_request(const std::vector<uint8_t>& data,\n"
    "                     async_request_callback callback) const {\n  }\n",
]

PARTS[REQUEST] = [
    '#include "../types.hpp"\n',
    "  request_manager(asio::io_context& io_ctx,\n"
    "                  dispatcher::extra::dispatcher_client& dispatcher_client)\n",
    "      : io_ctx_(io_ctx),\n        dispatcher_client_(dispatcher_client) {\n  }\n",
    "  request_id add(std::optional<peer_id> peer_id_value,\n"
    "                 async_request_callback request_callback,\n"
    "                 std::function<void()> timeout_callback = nullptr) {\n",
    "    auto id = ++next_request_id_;\n",
    "    timer->async_wait([this, id, timeout_callback](const auto& error_code) {\n    });\n",
    "    pending_requests_.emplace(id, pending_request{\n"
    "                                  .callback = request_callback,\n                                  });\n",
    "          request.callback(error_code, data);\n",
    "private:\n  struct pending_request {\n",
    "    async_request_callback callback;\n  };\n",
    "  request_id next_request_id_ = 0;\n",
]

PARTS[SERVER] = [
    "#include <atomic>\n",
    "  server_state(const std::filesystem::path& path,\n"
    "               std::function<bool(const peer_credentials&)> verify_peer)\n",
    "      : dispatcher_client(),\n        verify_peer_(verify_peer),\n",
    "        request_manager_(io_ctx_,\n                         *this) {\n  }\n",
    "  void async_shutdown() {\n  }\n",
    "  void async_stop() {\n  }\n",
    "  friend class server_test_access;\n",
    "  void bind() {\n    auto weak_self = weak_from_this();\n",
    "    asio::post(io_ctx_, [weak_self, notification_token] {\n          auto self = weak_self.lock();\n"
    "          if (!self ||\n              !self->notification_scope_.is_current(notification_token) ||\n"
    "              self->acceptor_) {\n            return;\n          }\n",
    "          runtime::remove_socket_file_path(self->socket_file_path_);\n",
    "          self->acceptor_ = std::make_unique<asio::local::stream_protocol::acceptor>(self->io_ctx_);\n",
    "          self->notification_scope_.enqueue(token,\n              [self] {\n                self->bound();\n"
    "              });\n",
    "    acceptor_->async_accept(\n"
    "        [self = shared_from_this(), notification_token](auto&& error_code,\n"
    "                                                        auto socket) {\n        });\n",
    "    auto credentials = impl::make_peer_credentials(socket);\n    auto id = ++next_peer_id_;\n",
    "    not_null_shared_ptr_t<impl::peer> p(std::make_shared<impl::peer>(weak_dispatcher_,\n"
    "                                                                     std::move(socket),\n"
    "                                                                     options_));\n",
    "    p->async_start();\n\n    accept(notification_token);\n  }\n",
    "      acceptor_->close(error_code);\n      acceptor_.reset();\n",
    "                not_null_shared_ptr_t<impl::peer> p(std::make_shared<impl::peer>(self->weak_dispatcher_,\n"
    "                                                                                 std::move(*socket),\n"
    "                                                                                 self->options_));\n",
    "    auto id = request_manager_.add(peer_id_value,\n                                   callback);\n",
    "    peer->async_send_request(id, data);\n",
    "  std::function<bool(const peer_credentials&)> verify_peer_;\n",
    "  void socket_path_health_check() {\n    auto weak_self = weak_from_this();\n",
    "    asio::post(io_ctx_, [weak_self, notification_token] {\n          auto self = weak_self.lock();\n"
    "          if (!self ||\n              !self->notification_scope_.is_current(notification_token) ||\n"
    "              !self->acceptor_) {\n            return;\n          }\n",
    "          timeout->expires_after(self->options_.socket_path_health_check_timeout);\n",
    "          timeout->async_wait([self, socket, timeout, notification_token](const auto& error_code) {\n",
    "            asio::error_code close_error_code;\n            socket->close(close_error_code);\n"
    "            if (!error_code) {\n            }\n          });\n",
    "          socket->async_connect(endpoint,\n"
    "              [self, socket, timeout, notification_token](auto&& error_code) mutable {\n"
    "              });\n",
    "  server(const std::filesystem::path& path,\n"
    "         std::function<bool(const peer_credentials&)> verify_peer = default_verify_peer)\n",
    "      : state_(std::make_shared<server_state>(path,\n"
    "                                                    std::move(verify_peer))),\n",
    "  ~server() override {\n  }\n",
]

PARTS[TYPES] = ["namespace pqrs::unix_domain_stream {\n", "using request_id = std::uint32_t;\n}\n"]


def _receiver_parts(factory):
    """One receiver parent; both receivers hold the same recipe regions."""
    return [
        '#include "types.hpp"\n',
        "  receiver(const std::string& current_console_user_id)\n      : dispatcher_client(),\n"
        f"        name_({factory}) {{\n",
        "          return result;\n        });\n",
        "    server_->peer_connected.connect([](auto, auto&&) {\n      // Do nothing\n    });\n",
        "    server_->received.connect([](auto, auto&&) {\n      // Do nothing\n    });\n",
        "    server_->request_received.connect([this](auto peer_id, auto request_id, auto&& buffer) {\n"
        "      handle_request(peer_id,\n                     request_id,\n"
        "                     buffer);\n    });\n",
        "  ~receiver() override {\n  }\n",
        "  void handle_request(pqrs::unix_domain_stream::peer_id peer_id,\n"
        "                      pqrs::unix_domain_stream::request_id request_id,\n"
        "                      pqrs::not_null_shared_ptr_t<std::vector<uint8_t>> buffer) {\n",
        "      nlohmann::json json = nlohmann::json::from_msgpack(*buffer);\n      switch (json) {}\n  }\n",
        "private:\n  std::unique_ptr<pqrs::unix_domain_stream::server> server_;\n",
    ]


PARTS[DAEMON_RECEIVER] = _receiver_parts("current_console_user_id")
PARTS[CONSOLE_RECEIVER] = _receiver_parts("console")

VERIFIED = (
    "            return get_shared_codesign_manager()->same_team_id(peer_credentials.pid);\n"
    "          });\n"
)
CONNECTED = (
    "      client_->connected.connect([this](auto&&) {\n        enqueue_to_dispatcher([this] {\n"
    "          connected();\n        });\n      });\n\n"
    "      client_->connect_failed.connect([this](auto&&) {});\n\n"
)
OPERATION = '            auto ot = json.at("operation_type").template get<operation_type>();\n'
RECEIVED_HEAD = (
    "      client_->received.connect([this](auto&& buffer) {\n"
    "        enqueue_to_dispatcher([this, buffer] {\n"
)
RECEIVED_TAIL = "        });\n      });\n\n"
HANDLE = (
    "  void handle_message(pqrs::not_null_shared_ptr_t<std::vector<uint8_t>> buffer) const {\n"
    "      nlohmann::json json = nlohmann::json::from_msgpack(*buffer);\n"
    '      auto ot = json.at("operation_type").template get<operation_type>();\n'
    "      if (ot == operation_type::none) {\n      }\n  }\n"
)
DETACH = (
    "  void unregister_callbacks_and_detach() {\n"
    "    std::call_once(unregister_callbacks_and_detach_once_, [this] {\n"
    "      detach_from_dispatcher([this] {\n      });\n    });\n  }\n"
)
STOP = "  void async_stop() {\n    enqueue_to_dispatcher([this] {\n      client_ = nullptr;\n    });\n  }\n"
PRIVATE = "private:\n  std::unique_ptr<pqrs::unix_domain_stream::client> client_;\n"


def _received(body):
    """The received handler block, from its connect to the next registration."""
    return RECEIVED_HEAD + body + RECEIVED_TAIL


PARTS[CORE_CLIENT] = [
    '#include "types.hpp"\n',
    "  core_service_daemon_client()\n      : dispatcher_client() {\n  }\n",
    VERIFIED,
    CONNECTED,
    _received("          auto json = parse(*buffer);\n" + OPERATION + "          handle(ot);\n"),
    "      client_->request_received.connect([this](auto request_id, auto&& buffer) {\n"
    "        if (buffer) {\n          handle_message(buffer);\n        }\n      });\n",
    "    client_->async_request(\n        nlohmann::json::to_msgpack(json),\n"
    "        [this, completion_handler = std::move(completion_handler)](auto&& error_code, auto&& buffer) {\n",
    "          if (!error_code) {\n            handle_message(buffer);\n          }\n\n"
    "          if (completion_handler) completion_handler();\n        });\n  }\n",
    HANDLE,
    STOP,
    DETACH,
    PRIVATE,
]

PARTS[CONSOLE_CLIENT] = [
    '#include "types.hpp"\n',
    "  console_user_server_client()\n      : dispatcher_client(),\n        uid_(uid) {\n  }\n",
    VERIFIED,
    CONNECTED,
    _received("          auto json = parse(*buffer);\n" + OPERATION + "          handle(ot);\n"),
    "      client_->request_received.connect([](auto, auto&&) {\n      });\n",
    "  void report() {\n    client_->async_request(\n        nlohmann::json::to_msgpack(json),\n"
    "        [](auto&&, auto&&) {});\n  }\n\n",
    HANDLE,
    STOP,
    DETACH,
    PRIVATE,
]

PARTS[SESSION_SERVER] = [
    '#include "types.hpp"\n',
    "  console_user_id_changed_receiver() : dispatcher_client() {\n",
    "          return result;\n        });\n",
    "    server_->peer_connected.connect([this](auto peer_id, const auto& peer_credentials) {\n"
    "      peer_credentials_[peer_id] = peer_credentials;\n    });\n",
    "    server_->received.connect([](auto, auto&&) {\n    });\n",
    "    server_->request_received.connect([this](auto peer_id, auto request_id, auto&& buffer) {\n",
    "        nlohmann::json json = nlohmann::json::from_msgpack(*buffer);\n        switch (json) {\n",
    "            auto uid = get_peer_uid(peer_id);\n        }\n    });\n  }\n",
    "  ~console_user_id_changed_receiver() override {\n  }\n",
    "private:\n  std::unique_ptr<pqrs::unix_domain_stream::server> server_;\n",
]

PARTS[SESSION_CLIENT] = [
    '#include "types.hpp"\n',
    "  console_user_id_changed_client()\n      : dispatcher_client() {\n  }\n",
    VERIFIED,
    CONNECTED,
    _received(
        "            auto json = nlohmann::json::from_msgpack(*buffer);\n            handle(json);\n"
    ),
    "      client_->request_received.connect([](auto, auto&&) {\n      });\n",
    "  ~console_user_id_changed_client() override {\n    detach_from_dispatcher([this] {\n"
    "    });\n  }\n",
    "  void deliver() {\n    client_->async_request(\n        nlohmann::json::to_msgpack(json),\n"
    "        [](auto&&, auto&&) {});\n  }\n\n",
    "  std::unique_ptr<pqrs::unix_domain_stream::client> client_;\n",
    "private:\n  state state_;\n",
]


def parents():
    """A fresh, admissible set of the eleven prepared parents."""
    return {path: "".join(parts).encode("utf-8") for path, parts in PARTS.items()}


def with_text(path, text):
    """The admissible parents with one of them replaced."""
    result = parents()
    result[path] = text.encode("utf-8")
    return result
