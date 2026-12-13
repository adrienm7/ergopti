<!-- static/ergopti_plus/docs/architecture.md -->
<!-- AUTO-GENERATED — do not edit by hand. Run: npm run gen:diagram -->

# Architecture Overview

> Generated from port specs, domain specs, and adapter file listings.

The diagram below shows the three-layer hexagonal architecture:
**Ports** (shared contracts) → **Adapters** (driver-specific implementations) → **Domain** (pure business logic).

```mermaid
graph TD

    subgraph Ports["Ports — shared contracts"]
        P_AppLauncher["AppLauncher"]
        P_Clipboard["Clipboard"]
        P_Crypto["Crypto"]
        P_FileSystem["FileSystem"]
        P_GraphicsRenderer["GraphicsRenderer"]
        P_HotkeyRegistrar["HotkeyRegistrar"]
        P_HttpClient["HttpClient"]
        P_KeyState["KeyState"]
        P_KeyboardHook["KeyboardHook"]
        P_MouseControl["MouseControl"]
        P_NetworkInfo["NetworkInfo"]
        P_Notifier["Notifier"]
        P_ProcessLifecycle["ProcessLifecycle"]
        P_SecureFieldDetector["SecureFieldDetector"]
        P_Storage["Storage"]
        P_TextSender["TextSender"]
        P_TimerScheduler["TimerScheduler"]
        P_TooltipRenderer["TooltipRenderer"]
        P_TrayMenu["TrayMenu"]
        P_WindowInfo["WindowInfo"]
        P_WindowManager["WindowManager"]
    end

    subgraph MACOS_Adapters["macOS (Hammerspoon) Adapters — macos/adapters/"]
        MACOS_accessibility_copies["AccessibilityCopies.lua"]
        MACOS_accessibility_permission["AccessibilityPermission.lua"]
        MACOS_apple_shortcuts["AppleShortcuts.lua"]
        MACOS_apple_shortcuts_cli["AppleShortcutsCli.lua"]
        MACOS_apple_shortcuts_native["AppleShortcutsNative.lua"]
        MACOS_auto_click_native["AutoClickNative.lua"]
        MACOS_boot_fatal["BootFatal.lua"]
        MACOS_boot_journal["BootJournal.lua"]
        MACOS_clipboard["Clipboard.lua"]
        MACOS_clipboard_telemetry["ClipboardTelemetry.lua"]
        MACOS_event_provenance["EventProvenance.lua"]
        MACOS_field_check_ports["FieldCheckPorts.lua"]
        MACOS_field_probe_ports["FieldProbePorts.lua"]
        MACOS_field_run_ports["FieldRunPorts.lua"]
        MACOS_file_panel["FilePanel.lua"]
        MACOS_file_system["FileSystem.lua"]
        MACOS_foreign_ledger_snapshot["ForeignLedgerSnapshot.lua"]
        MACOS_front_application["FrontApplication.lua"]
        MACOS_graphics_renderer["GraphicsRenderer.lua"]
        MACOS_http_client["HttpClient.lua"]
        MACOS_info["Info.lua"]
        MACOS_input_source_broker["InputSourceBroker.lua"]
        MACOS_input_source_selector["InputSourceSelector.lua"]
        MACOS_installed_physical_source["InstalledPhysicalSource.lua"]
        MACOS_json_codec["JsonCodec.lua"]
        MACOS_kc_bridge["KcBridge.lua"]
        MACOS_keyboard_layout_files["KeyboardLayoutFiles.lua"]
        MACOS_keyboard_source_probe["KeyboardSourceProbe.lua"]
        MACOS_launcher["Launcher.lua"]
        MACOS_ledger_append["LedgerAppend.lua"]
        MACOS_legacy_folder_migration["LegacyFolderMigration.lua"]
        MACOS_lifecycle["Lifecycle.lua"]
        MACOS_log_export_files["LogExportFiles.lua"]
        MACOS_log_transport["LogTransport.lua"]
        MACOS_managed_http_worker["ManagedHttpWorker.lua"]
        MACOS_managed_ollama_bootstrap["ManagedOllamaBootstrap.lua"]
        MACOS_managed_ollama_daemon["ManagedOllamaDaemon.lua"]
        MACOS_managed_ollama_hint["ManagedOllamaHint.lua"]
        MACOS_managed_ollama_pull["ManagedOllamaPull.lua"]
        MACOS_menu["Menu.lua"]
        MACOS_menu_font["MenuFont.lua"]
        MACOS_metadata_command_stats["MetadataCommandStats.lua"]
        MACOS_mouse_control["MouseControl.lua"]
        MACOS_native_app_switcher["NativeAppSwitcher.lua"]
        MACOS_native_app_switcher_action["NativeAppSwitcherAction.lua"]
        MACOS_native_bootstrap_pty["NativeBootstrapPty.lua"]
        MACOS_native_python_probe["NativePythonProbe.lua"]
        MACOS_network_watcher["NetworkWatcher.lua"]
        MACOS_one_shot_shift["OneShotShift.lua"]
        MACOS_own_window["OwnWindow.lua"]
        MACOS_owned_program_runner["OwnedProgramRunner.lua"]
        MACOS_physical_context_probe["PhysicalContextProbe.lua"]
        MACOS_physical_history_context["PhysicalHistoryContext.lua"]
        MACOS_physical_lifecycle_event["PhysicalLifecycleEvent.lua"]
        MACOS_physical_observation_clock["PhysicalObservationClock.lua"]
        MACOS_physical_shortcut_hook["PhysicalShortcutHook.lua"]
        MACOS_prediction_tooltip_port["PredictionTooltipPort.lua"]
        MACOS_privacy_settings["PrivacySettings.lua"]
        MACOS_program_providers["ProgramProviders.lua"]
        MACOS_progress_banner["ProgressBanner.lua"]
        MACOS_python_interpreter["PythonInterpreter.lua"]
        MACOS_reload_breadcrumb["ReloadBreadcrumb.lua"]
        MACOS_runtime_capture_port["RuntimeCapturePort.lua"]
        MACOS_runtime_host["RuntimeHost.lua"]
        MACOS_runtime_owner_ports["RuntimeOwnerPorts.lua"]
        MACOS_screen_text_native["ScreenTextNative.lua"]
        MACOS_shell_runner["ShellRunner.lua"]
        MACOS_storage["Storage.lua"]
        MACOS_styled_title["StyledTitle.lua"]
        MACOS_system_accessibility["SystemAccessibility.lua"]
        MACOS_system_curl["SystemCurl.lua"]
        MACOS_system_switcher_input["SystemSwitcherInput.lua"]
        MACOS_system_switcher_runtime["SystemSwitcherRuntime.lua"]
        MACOS_system_switcher_sampler["SystemSwitcherSampler.lua"]
        MACOS_task_environment["TaskEnvironment.lua"]
        MACOS_task_lifecycle["TaskLifecycle.lua"]
        MACOS_task_output_turn["TaskOutputTurn.lua"]
        MACOS_tcc_grant["TccGrant.lua"]
        MACOS_template_desktop["TemplateDesktop.lua"]
        MACOS_toml_cache["TomlCache.lua"]
        MACOS_tooltip_renderer["TooltipRenderer.lua"]
        MACOS_topology_watcher["TopologyWatcher.lua"]
        MACOS_unicode_carrier["UnicodeCarrier.lua"]
        MACOS_update_launcher["UpdateLauncher.lua"]
        MACOS_webview_channel["WebviewChannel.lua"]
        MACOS_webview_result["WebviewResult.lua"]
        MACOS_write_lock_path["WriteLockPath.lua"]
    end

    subgraph WINDOWS_Adapters["Windows (AutoHotkey) Adapters — windows/adapters/"]
        WINDOWS_automation["Automation.ahk"]
        WINDOWS_bundled_apps_native["BundledAppsNative.ahk"]
        WINDOWS_choice_question["ChoiceQuestion.ahk"]
        WINDOWS_clipboard["Clipboard.ahk"]
        WINDOWS_console_window["ConsoleWindow.ahk"]
        WINDOWS_control["Control.ahk"]
        WINDOWS_crash_report_worker["CrashReportWorker.ahk"]
        WINDOWS_editor_replace["EditorReplace.ahk"]
        WINDOWS_failure_host["FailureHost.ahk"]
        WINDOWS_file_publication["FilePublication.ahk"]
        WINDOWS_file_system["FileSystem.ahk"]
        WINDOWS_graphics_renderer["GraphicsRenderer.ahk"]
        WINDOWS_http_client["HttpClient.ahk"]
        WINDOWS_info["Info.ahk"]
        WINDOWS_keyboard_layout_install["KeyboardLayoutInstall.ahk"]
        WINDOWS_keyboard_layout_switch["KeyboardLayoutSwitch.ahk"]
        WINDOWS_launcher["Launcher.ahk"]
        WINDOWS_lifecycle["Lifecycle.ahk"]
        WINDOWS_log_export_files["LogExportFiles.ahk"]
        WINDOWS_menu["Menu.ahk"]
        WINDOWS_menu_font["MenuFont.ahk"]
        WINDOWS_mouse_control["MouseControl.ahk"]
        WINDOWS_native_folder_picker["NativeFolderPicker.ahk"]
        WINDOWS_native_number["NativeNumber.ahk"]
        WINDOWS_native_text["NativeText.ahk"]
        WINDOWS_nav_event_owner["NavEventOwner.ahk"]
        WINDOWS_notice_banner["NoticeBanner.ahk"]
        WINDOWS_notify_icon["NotifyIcon.ahk"]
        WINDOWS_ollama_identity["OllamaIdentity.ahk"]
        WINDOWS_ports["Ports.ahk"]
        WINDOWS_program_providers["ProgramProviders.ahk"]
        WINDOWS_proxy_override["ProxyOverride.ahk"]
        WINDOWS_raw_touchpad["RawTouchpad.ahk"]
        WINDOWS_registry_notify["RegistryNotify.ahk"]
        WINDOWS_remap["Remap.ahk"]
        WINDOWS_screen_brightness["ScreenBrightness.ahk"]
        WINDOWS_screenshots["Screenshots.ahk"]
        WINDOWS_shell_runner["ShellRunner.ahk"]
        WINDOWS_sqlite_copy_on_write["SqliteCopyOnWrite.ahk"]
        WINDOWS_sqlite_native["SqliteNative.ahk"]
        WINDOWS_startup_click["StartupClick.ahk"]
        WINDOWS_startup_commands["StartupCommands.ahk"]
        WINDOWS_storage["Storage.ahk"]
        WINDOWS_system_programs["SystemPrograms.ahk"]
        WINDOWS_template_desktop["TemplateDesktop.ahk"]
        WINDOWS_terminal_output_custody["TerminalOutputCustody.ahk"]
        WINDOWS_terminal_output_preview["TerminalOutputPreview.ahk"]
        WINDOWS_terminal_output_sendinput["TerminalOutputSendinput.ahk"]
        WINDOWS_tooltip_renderer["TooltipRenderer.ahk"]
        WINDOWS_touchpad_hid["TouchpadHid.ahk"]
        WINDOWS_touchpad_registry["TouchpadRegistry.ahk"]
        WINDOWS_uia_worker["UiaWorker.ahk"]
        WINDOWS_updater_curl_capture["UpdaterCurlCapture.ahk"]
        WINDOWS_user_hotstrings_native["UserHotstringsNative.ahk"]
        WINDOWS_virtual_desktops["VirtualDesktops.ahk"]
        WINDOWS_webview_profiles["WebviewProfiles.ahk"]
        WINDOWS_window_cycle["WindowCycle.ahk"]
    end

    subgraph Domain["Domain — shared business logic"]
        D_Expander["Expander"]
        D_GestureRecognizer["GestureRecognizer"]
        D_HotstringMatcher["HotstringMatcher"]
        D_Registry["Registry"]
        D_Terminators["Terminators"]
    end

    %% Port implementations: macOS (Hammerspoon)
    P_Clipboard -->|implements| MACOS_clipboard
    P_FileSystem -->|implements| MACOS_file_system
    P_GraphicsRenderer -->|implements| MACOS_graphics_renderer
    P_HttpClient -->|implements| MACOS_http_client
    P_MouseControl -->|implements| MACOS_mouse_control
    P_Storage -->|implements| MACOS_storage
    P_TooltipRenderer -->|implements| MACOS_tooltip_renderer

    %% Port implementations: Windows (AutoHotkey)
    P_Clipboard -->|implements| WINDOWS_clipboard
    P_FileSystem -->|implements| WINDOWS_file_system
    P_GraphicsRenderer -->|implements| WINDOWS_graphics_renderer
    P_HttpClient -->|implements| WINDOWS_http_client
    P_MouseControl -->|implements| WINDOWS_mouse_control
    P_Storage -->|implements| WINDOWS_storage
    P_TooltipRenderer -->|implements| WINDOWS_tooltip_renderer

    %% Key domain relationships
    D_Expander -->|uses| D_Registry
    D_HotstringMatcher -->|uses| D_Registry
    D_Expander -->|uses| D_Terminators
    D_HotstringMatcher -->|uses| D_Terminators
```
