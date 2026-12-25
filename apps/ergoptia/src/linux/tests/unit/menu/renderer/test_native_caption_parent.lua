--- tests/unit/menu/structure/test_native_caption_parent.lua

--- ==============================================================================
--- MODULE: Shared Renderer Native Caption Parent on Linux
--- DESCRIPTION:
--- Runs the shared renderer contract under the Linux test harness:
--- _shared/tests/lua/menu_renderer/native_caption_parent_contract.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.menu_renderer.native_caption_parent_contract").register(helpers)
