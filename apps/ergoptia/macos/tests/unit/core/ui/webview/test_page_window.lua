--- tests/unit/core/ui/webview/test_page_window.lua

--- ==============================================================================
--- MODULE: Test Page Window
--- DESCRIPTION:
--- The shared page window contract on the macOS session window.
--- ==============================================================================

require("tests.lua.core.page_window_contract").register(require("tests.helpers"), { "app_id", "bridge", "receiver", "name", "builder", "logger", "geometry" })
