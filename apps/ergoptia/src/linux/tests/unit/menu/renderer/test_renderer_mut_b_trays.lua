--- tests/unit/menu/renderer/test_renderer_mut_b_trays.lua

--- ==============================================================================
--- MODULE: Shared Renderer Tray Shapes on Linux
--- DESCRIPTION:
--- Runs the shared renderer contract of the same name under the Linux test
--- harness: _shared/tests/lua/menu_renderer/renderer_mut_b_trays.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.menu_renderer.renderer_mut_b_trays").register(helpers)
