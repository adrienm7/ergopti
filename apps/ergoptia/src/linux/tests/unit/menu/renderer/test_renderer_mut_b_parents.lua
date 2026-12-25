--- tests/unit/menu/renderer/test_renderer_mut_b_parents.lua

--- ==============================================================================
--- MODULE: Shared Renderer Declared Parents on Linux
--- DESCRIPTION:
--- Runs the shared renderer contract of the same name under the Linux test
--- harness: _shared/tests/lua/menu_renderer/renderer_mut_b_parents.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.menu_renderer.renderer_mut_b_parents").register(helpers)
