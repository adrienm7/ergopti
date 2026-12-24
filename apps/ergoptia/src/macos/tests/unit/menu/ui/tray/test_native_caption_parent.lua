--- tests/unit/menu/ui/tray/test_native_caption_parent.lua

--- ==============================================================================
--- MODULE: Shared Renderer Native Caption Parent on macOS
--- DESCRIPTION:
--- Runs the shared renderer contract under the macOS test harness:
--- _shared/tests/lua/menu_renderer/native_caption_parent_contract.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.menu_renderer.native_caption_parent_contract").register(helpers)
