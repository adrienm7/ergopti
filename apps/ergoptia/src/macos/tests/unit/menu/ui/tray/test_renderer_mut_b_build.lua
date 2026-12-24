--- tests/unit/menu/ui/tray/test_renderer_mut_b_build.lua

--- ==============================================================================
--- MODULE: Shared Renderer Menu Build on macOS
--- DESCRIPTION:
--- Runs the shared renderer contract of the same name under the macOS test
--- harness: _shared/tests/lua/menu_renderer/renderer_mut_b_build.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.menu_renderer.renderer_mut_b_build").register(helpers)
