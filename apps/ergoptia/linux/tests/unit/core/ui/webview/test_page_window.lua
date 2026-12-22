--- tests/unit/core/ui/webview/test_page_window.lua

--- ==============================================================================
--- MODULE: Test Page Window
--- DESCRIPTION:
--- The shared page window contract on the Linux session window.
--- ==============================================================================

require("tests.lua.core.page_window_contract").register(require("tests.helpers"), { "app_id", "receiver", "name", "manager" })
