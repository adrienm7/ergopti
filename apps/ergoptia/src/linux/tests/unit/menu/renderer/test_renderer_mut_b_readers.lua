--- tests/unit/menu/renderer/test_renderer_mut_b_readers.lua

--- ==============================================================================
--- MODULE: Shared Renderer Declaration Readers on Linux
--- DESCRIPTION:
--- Runs the shared renderer contract of the same name under the Linux test
--- harness: _shared/tests/lua/menu_renderer/renderer_mut_b_readers.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.menu_renderer.renderer_mut_b_readers").register(helpers)
