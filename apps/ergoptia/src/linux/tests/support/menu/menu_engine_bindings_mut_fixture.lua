--- tests/support/menu/menu_engine_bindings_mut_fixture.lua

--- ==============================================================================
--- MODULE: Menu Engine Bindings (Linux) Fixtures
--- DESCRIPTION:
--- Doubles shared by the menu engine bindings mutation tests.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")

local DRIVER = helpers.driver_root()

-- Paths.shared answers through the driver's parent, unnormalised.
local SHARED = DRIVER .. "/../_shared"

--- Loads the manifest renderer binding against a recording shared renderer.
--- @param refusal string|nil Reason the shared renderer refuses with.
--- @return table|nil instance, table seen, table lines
local function bind_renderer(refusal)
	local seen = { instance = { name = "bound" } }
	local logger, lines = doubles.logger()
	local Renderer = { new = function(opts)
		seen.opts = opts
		if refusal then return nil, refusal end
		return seen.instance
	end }
	local result = doubles.with_modules({
		["menu.engine.renderer"] = Renderer,
		["core.logger.engine.shim"] = logger,
	}, function() return { helpers.fresh_module("menu.engine.manifest_menu") } end)
	return result[1], seen, lines
end

local M = {}
M.DRIVER = DRIVER
M.SHARED = SHARED
M.bind_renderer = bind_renderer

return M
