--- tests/unit/gestures/engine/config/test_manager_switch_without_writer.lua

--- ==============================================================================
--- MODULE: The Master Switch Without a Configuration Writer
--- DESCRIPTION:
--- A broken install can lack the TOML writer. Switching gestures on or off with
--- persistence then refuses, instead of raising with the configuration owner and
--- the click fence still held, which blocked every later click hold
--- (gesture-switch-without-writer).
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local WRITER = "core.text.engine.toml_codec.writer"

--- Runs a case on a persisting manager whose writer cannot be loaded.
--- @param body function(world)
local function without_writer(body)
	local saved = package.preload[WRITER]
	package.preload[WRITER] = function() error("controlled load failure") end
	package.loaded[WRITER] = nil
	local ok, err = pcall(World.run,
		{ init = { persist = true, config_path = os.tmpname() } }, body)
	package.preload[WRITER] = saved
	if not ok then error(err, 0) end
end

helpers.describe("master switch without a writer (gesture-switch-without-writer)", function()
	helpers.it("refuses, says why, and leaves bindings free to change", function()
		without_writer(function(world)
			local called, answer = pcall(world.M.set_enabled, true)
			helpers.assert_eq(called, true, tostring(answer))
			helpers.assert_eq(answer, false)
			helpers.assert_eq(world.M.is_enabled(), false)
			helpers.assert_eq(World.count(world, "error", "no configuration writer"), 1)
			helpers.assert_eq(world.M.disable(), true, "no owner was left holding the configuration")
		end)
	end)
end)

return true
