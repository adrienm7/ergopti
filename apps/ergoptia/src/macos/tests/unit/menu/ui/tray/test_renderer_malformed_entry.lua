--- tests/unit/menu/ui/tray/test_renderer_malformed_entry.lua

--- ==============================================================================
--- MODULE: Shared Renderer Malformed Entries on macOS
--- DESCRIPTION:
--- Runs the shared renderer contract under the macOS test harness:
--- _shared/tests/lua/menu_renderer/renderer_malformed_entry_contract.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.menu_renderer.renderer_malformed_entry_contract").register(helpers)
