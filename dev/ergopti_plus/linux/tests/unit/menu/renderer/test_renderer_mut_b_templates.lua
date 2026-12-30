--- tests/unit/menu/renderer/test_renderer_mut_b_templates.lua

--- ==============================================================================
--- MODULE: Shared Renderer Child Templates on Linux
--- DESCRIPTION:
--- Runs the shared renderer contract of the same name under the Linux test
--- harness: _shared/tests/lua/menu_renderer/renderer_mut_b_templates.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.menu_renderer.renderer_mut_b_templates").register(helpers)
