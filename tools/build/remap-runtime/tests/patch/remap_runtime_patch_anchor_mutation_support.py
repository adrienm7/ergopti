# tools/build/remap-runtime/tests/patch/remap_runtime_patch_anchor_mutation_support.py
"""Reduced upstream originals: only the spans the namespace patch anchors on.

Cut from the public-domain (Unlicense) upstream checkout at the pinned commit, so
that every transformation finds its anchor exactly as often as in the real file.
Segments are joined by a neutral separator. The whole files are not vendored.
Each file is named by its last folder and file name, joined by a colon. Upstream's
own relative layout is spelled with placeholders: it is not a path of this
repository.
"""

SEPARATOR = "\n// --\n"

SEGMENTS = {
    "console_user_server:components_manager.hpp": (
        r"""#pragma once
""",
        r"""#include "application_launcher.hpp"
""",
        r"""#include "services_utility.hpp"
""",
        r"""#include <pqrs/dispatcher.hpp>
""",
        r"""public:
""",
        r"""        settings_window_guidance_manager_dispatcher_time_source_(std::make_shared<pqrs::dispatcher::hardware_time_source>()),
        settings_window_guidance_manager_dispatcher_(std::make_shared<pqrs::dispatcher::dispatcher>(settings_window_guidance_manager_dispatcher_time_source_)),
        settings_window_guidance_manager_(std::make_shared<settings_window_guidance_manager>(settings_window_guidance_manager_dispatcher_,
                                                                                             settings_window_guidance_manager::make_default_guidance_context_maker())),
""",
        r"""        if (core_configuration->get_machine_specific().get_entry().get_enable_multitouch_extension()) {
          services_utility::register_multitouch_extension_agent();
        } else {
          services_utility::unregister_multitouch_extension_agent();
        }

""",
        r"""      settings_window_guidance_manager_->async_update_console_user_server_karabiner_json_permission_error(
          load_state == core_configuration::core_configuration::load_state::permission_error);

""",
        r"""      settings_window_guidance_manager_dispatcher_ = nullptr;
      settings_window_guidance_manager_dispatcher_time_source_ = nullptr;
""",
        r"""  void async_start() {
    enqueue_to_dispatcher([this] {
      console_user_id_changed_client_->async_start();
      session_monitor_->async_start(std::chrono::milliseconds(1000));
      configuration_monitor_->async_start();
      settings_window_guidance_manager_->async_start();
      receiver_ = std::make_unique<receiver>(settings_window_guidance_manager_,
                                             software_function_handler_,
                                             weak_update_check_scheduler_);
    });
  }""",
        r"""  // settings_window_guidance_manager internally calls services_utility::core_daemons_enabled() and similar functions.
  // These are expensive operations that launch processes, and using the same dispatcher as receiver would block receiver processing.
  // Therefore, a dedicated dispatcher is required for settings_window_guidance_manager.
  std::shared_ptr<pqrs::dispatcher::hardware_time_source> settings_window_guidance_manager_dispatcher_time_source_;
  std::shared_ptr<pqrs::dispatcher::dispatcher> settings_window_guidance_manager_dispatcher_;
""",
    ),
    "console_user_server:runtime.h": (
        r"""#pragma once
""",
        r"""typedef void (*console_user_server_terminated_callback)(void);

""",
    ),
    "console_user_server:ui_bridge.h": (
        r"""#pragma once
""",
        r"""void console_user_server_launch_settings(void);
void console_user_server_launch_event_viewer(void);
void console_user_server_check_for_updates(bool include_beta_versions);
void console_user_server_restart(void);
void console_user_server_quit(void);
""",
    ),
    "ConsoleUserServer:project.yml": (
        r"""name: Karabiner-Console-User-Server
""",
        r"""  Karabiner-Console-User-Server:
    settings:
""",
        r"""PRODUCT_BUNDLE_IDENTIFIER: org.pqrs.Karabiner-Console-User-Server""",
        r"""      - path: swift
""",
        r"""      - path: @UP@@UP@@APPS@/share/swift/KarabinerAppHelper.swift
""",
        r"""      - path: @UP@@UP@@APPS@/share/swift/Views/MouseInsideModifier.swift
      - path: @UP@@UP@@APPS@/share/swift/Views/Color+Extensions.swift
      - path: @UP@@UP@@APPS@/share/swift/Views/View+Extensions.swift
      - path: @UP@@UP@@APPS@/share/swift/NSImage+Extensions.swift
""",
        r"""          - '*.plist.in'
""",
    ),
    "src:runtime.cpp": (
        r"""#include "console_user_server/update_check_scheduler.hpp"
""",
        r"""#include "services_utility.hpp"
#include "update_utility.hpp"
""",
        r"""#include <utility>
""",
        r"""std::shared_ptr<krbn::console_user_server::update_check_scheduler> update_check_scheduler_instance;
bool started = false;
""",
        r"""void console_user_server_start(console_user_server_terminated_callback callback) {
""",
        r"""  // Keep update_check_scheduler outside components_manager because managing
  // update_check_scheduler in components_manager would reset the schedule every time the system sleeps.
  update_check_scheduler_instance = std::make_shared<krbn::console_user_server::update_check_scheduler>();
""",
        r"""  //
  // Activate driver
  //

  system("/Applications/.Karabiner-VirtualHIDDevice-Manager.app/Contents/MacOS/Karabiner-VirtualHIDDevice-Manager forceActivate &");

  //
  // Register services
  //

  krbn::services_utility::bootout_old_agents();
  // Register services when console_user_server starts to avoid missing registrations,
  // for example when new services are added in an update.
  krbn::services_utility::register_core_daemons();
  krbn::services_utility::register_core_agents();

""",
        r"""krbn::process_lifecycle_manager::initialize_shared_instance(""",
        r"""[ui_bridge = ui_bridge_instance,
               update_check_scheduler = update_check_scheduler_instance] {""",
        r"""std::make_unique<krbn::console_user_server::components_manager>(ui_bridge,
                                                                                       update_check_scheduler);""",
        r"""      });
  krbn::process_lifecycle_manager::async_start();
}
""",
        r"""bool console_user_server_async_request_termination(void) {
  return krbn::process_lifecycle_manager::async_request_termination();
}""",
        r"""void console_user_server_finalize(void) {
  if (!started) {
    return;
  }
""",
        r"""  //
  // Cleanup
  //
""",
        r"""  auto update_check_scheduler = std::move(update_check_scheduler_instance);
""",
        r"""  update_check_scheduler = nullptr;

""",
        r"""  started = false;
}
""",
        r"""
void console_user_server_launch_settings(void) {
  krbn::application_launcher::launch_settings();
}

void console_user_server_launch_event_viewer(void) {
  krbn::application_launcher::launch_event_viewer();
}

void console_user_server_check_for_updates(bool include_beta_versions) {
  if (include_beta_versions) {
    krbn::update_utility::check_for_updates_with_beta_version();
  } else {
    krbn::update_utility::check_for_updates_stable_only();
  }
}

void console_user_server_restart(void) {
  krbn::services_utility::restart_console_user_server_agent();
}

void console_user_server_quit(void) {
  krbn::application_launcher::killall_settings();
  krbn::services_utility::unregister_all_agents();
}
""",
    ),
    "swift:KarabinerConsoleUserServerApp.swift": (
        r"""import SwiftUI

@main
struct KarabinerConsoleUserServerApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
  @ObservedObject private var state = ConsoleUserServerUIState.shared

  private let version =
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

  private var quitLabel: some View {
    Label("Quit Karabiner-Elements", systemImage: "xmark.rectangle")
      .labelStyle(.titleAndIcon)
  }

  var body: some Scene {
    MenuBarExtra(
      isInserted: Binding(
        // Keep the menu bar extra inserted while the configuration is loading.
        // If MenuBarExtra is initially created with isInserted == false and inserted only after
        // the asynchronous configuration load completes, macOS does not persist its position
        // after the user Command-drags it in the menu bar.
        get: { !state.configurationLoaded || state.menuVisible },
        set: { _ in }
      ),
      content: {
        Text("Karabiner-Elements \(version)")

        Divider()

        Label("Profiles", systemImage: "person.3")
          .labelStyle(.titleAndIcon)

        ForEach(state.profiles) { profile in
          Button(
            action: {
              state.selectProfile(profile)
            },
            label: {
              if profile.selected {
                Label(profile.name, systemImage: "checkmark")
                  .labelStyle(.titleAndIcon)
              } else {
                Label(profile.name, image: "clear")
                  .labelStyle(.titleAndIcon)
              }
            }
          )
        }

        Divider()

        Button(
          action: {
            console_user_server_launch_settings()
          },
          label: {
            Label("Settings…", systemImage: "gear")
              .labelStyle(.titleAndIcon)
          }
        )

        if state.menuSettings.enableMultitouchExtension {
          Button(
            action: {
              KarabinerAppHelper.shared.openMultitouchExtensionSettings()
            },
            label: {
              Label(
                "Multitouch Extension Settings…",
                systemImage: "rectangle.and.hand.point.up.left.filled"
              )
              .labelStyle(.titleAndIcon)
            }
          )
        }

        Button(
          action: {
            console_user_server_check_for_updates(false)
          },
          label: {
            Label("Check for updates…", systemImage: "network")
              .labelStyle(.titleAndIcon)
          }
        )

        if state.menuSettings.showAdditionalMenuItems {
          Button(
            action: {
              console_user_server_check_for_updates(true)
            },
            label: {
              Label("Check for beta updates…", systemImage: "hare")
                .labelStyle(.titleAndIcon)
            }
          )
        }

        Button(
          action: {
            console_user_server_launch_event_viewer()
          },
          label: {
            Label("Launch EventViewer…", systemImage: "magnifyingglass")
              .labelStyle(.titleAndIcon)
          }
        )

        Divider()

        Button(
          action: {
            console_user_server_restart()
          },
          label: {
            Label("Restart Karabiner-Elements", systemImage: "arrow.clockwise")
              .labelStyle(.titleAndIcon)
          }
        )

        Menu(
          content: {
            Text("Are you sure you want to quit?")

            Divider()

            Button(
              action: {
                console_user_server_quit()
              },
              label: {
                quitLabel
              }
            )
          },
          label: {
            quitLabel
          }
        )
      },
      label: {
        HStack(spacing: 8.0) {
          if state.menuSettings.showIcon {
            Image("menu")
              .environment(\.displayScale, 2.0)
          }
          if state.menuSettings.showProfileName {
            Text(state.selectedProfileName)
          }
        }
      }
    )

    Settings {}
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_: Notification) {
    console_user_server_start(completePendingApplicationTermination)
    ConsoleUserServerUIState.shared.start()
    _ = NotificationWindowManager.shared
  }

  func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
    // Keep AppKit running until the asynchronous C++ component cleanup finishes.
    requestApplicationTermination {
      console_user_server_async_request_termination()
    }
  }

  func applicationWillTerminate(_: Notification) {
    console_user_server_finalize()
  }
}
""",
    ),
    "agent:permission_checker.hpp": (
        r"""#pragma once
""",
        r"""#include <pqrs/dispatcher.hpp>
""",
        r"""public:
""",
        r"""  static constexpr const char* karabiner_core_service_bundle_path = "/Library/Application Support/org.pqrs/Karabiner-Elements/Karabiner-Core-Service.app";

  static std::optional<core_service_permission_check_result> make_bundle_permission_check_result() {
""",
        r"""        karabiner_core_service_bundle_path,""",
    ),
    "daemon:receiver.hpp": (
        r"""#pragma once
""",
        r"""#include "application_launcher.hpp"
""",
        r"""#include <pqrs/dispatcher.hpp>
""",
        r"""public:
""",
        r"""          application_launcher::launch_app_icon_switcher();
""",
    ),
    "main:agent.hpp": (
        r"""#pragma once
""",
        r"""#include "services_utility.hpp"
""",
        r"""  //
  // If the Karabiner-Console-User-Server LaunchAgent plist is renamed in an update,
  // the agent will not start automatically until it is registered again.
  //

  services_utility::register_core_agents();

""",
    ),
    "main:daemon.hpp": (
        r"""#pragma once
""",
        r"""#include "services_utility.hpp"
""",
        r""""/var/log/karabiner/core_service.log""" '"',
        r"""  //
  // Run repair.sh
  //

  system("/bin/bash '/Library/Application Support/org.pqrs/Karabiner-Elements/repair.sh'");

  //
  // Check Karabiner-Elements.app exists
  //

  auto settings_application_url = pqrs::osx::workspace::find_application_url_by_bundle_identifier("org.pqrs.Karabiner-Elements.Settings");
  logger::get_logger()->info("Karabiner-Elements.app path: {0}", settings_application_url);

""",
        r"""  //
  // Cleanup
  //
""",
    ),
    "CoreService:project.yml": (
        r"""name: Karabiner-Core-Service
""",
        r"""  Karabiner-Core-Service:
    settings:
""",
        r"""PRODUCT_BUNDLE_IDENTIFIER: org.pqrs.Karabiner-Core-Service""",
        r"""          - '*.plist.in'
""",
    ),
    "cli:project.yml": (
        r"""name: karabiner_cli
""",
        r"""  karabiner_cli:
    settings:
""",
    ),
    "share:constants.hpp": (
        r"""#pragma once
""",
        r"""public:
""",
        r"""/Library/Application Support/org.pqrs/tmp""",
        r"""/Library/Application Support/org.pqrs/tmp""",
        r"""karabiner_core_service_daemon.sock""",
        r"""length is 76.""",
        r"""karabiner_core_service_daemon.sock""",
        r"""/Library/Application Support/org.pqrs/tmp""",
        r"""karabiner_console_user_id_changed_receiver.sock""",
        r"""length is 89.""",
        r"""karabiner_console_user_id_changed_receiver.sock""",
        r"""/Library/Application Support/org.pqrs/tmp/user/501/karabiner_console_user_server.sock" length is 85.""",
        r"""karabiner_console_user_server.sock""",
        r""""karabiner_machine_identifier.json""" '"',
        r"""/Library/Application Support/org.pqrs/config""",
        r""""karabiner_app_icon.json""" '"',
        r""""karabiner.json""" '"',
        r""""karabiner_environment""" '"',
        r"""directory /= "karabiner";""",
        r"""directory /= "karabiner";""",
        r""""karabiner.json""" '"',
    ),
}

PLACEHOLDERS = {"@UP@": "../", "@APPS@": "apps"}


def _original(parts):
    text = SEPARATOR.join(parts)
    for placeholder, value in PLACEHOLDERS.items():
        text = text.replace(placeholder, value)
    return text.encode("utf-8")


ORIGINALS = {name: _original(parts) for name, parts in SEGMENTS.items()}
