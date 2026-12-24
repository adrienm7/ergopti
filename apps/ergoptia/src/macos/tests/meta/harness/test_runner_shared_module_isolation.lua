--- tests/meta/harness/test_runner_shared_module_isolation.lua

--- ==============================================================================
--- MODULE: Runner Shared-Module Isolation Regression
--- DESCRIPTION:
--- Reproduces the cross-file poison left by a permissive shared-module stub and
--- proves the runner reloads the real shared catalogue before the next test.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolation = require("tests.support.module_isolation")

local helper_source = assert(package.searchpath("tests.helpers", package.path))
	:gsub("\\", "/")
local driver_root = helper_source:match("^(.*)/tests/helpers/init%.lua$")
local drivers_root = driver_root and driver_root:match("^(.*)/[^/]+$")
local shared_lua = drivers_root and (drivers_root .. "/_shared")

helpers.describe("tests/run.lua isolates shared and platform modules", function()
	helpers.it("replaces a leaked shared terminator stub with the real catalogue", function()
		local helpers_identity = package.loaded["tests.helpers"]
		package.loaded["layouts.engine.layers.terminators"] = setmetatable({}, {
			__index = function() return function() end end,
		})
		package.loaded["layouts.engine.utils"] = { poisoned = true }
		package.loaded["keyboard.adapters.karabiner.ke_paths"] = { poisoned = true }
		package.loaded["hotstrings.engine.expander.terminators"] = nil

		Isolation.purge(driver_root, shared_lua)

		helpers.assert_nil(package.loaded["layouts.engine.layers.terminators"])
		helpers.assert_nil(package.loaded["layouts.engine.utils"])
		helpers.assert_nil(package.loaded["keyboard.adapters.karabiner.ke_paths"])
		helpers.assert_eq(package.loaded["tests.helpers"], helpers_identity,
			"test infrastructure must survive the production-module purge")

		local terminators = require("hotstrings.engine.expander.terminators")
		helpers.assert_eq(type(terminators.TERMINATOR_DEFS), "table",
			"the next file must receive the real shared terminator catalogue")
	end)

	helpers.it("(module-isolation) a test helper starts again for each file, the runner's own stays", function()
		-- A helper that stayed loaded kept the production modules it had required:
		-- the next file no longer loaded them before it installed its doubles.
		local name = "tests.support.settings.script_chord_sequence"
		local previous = package.loaded[name]
		package.loaded[name] = nil
		local drop = Isolation.capture_test_library(driver_root, shared_lua)
		local first = require(name)
		drop()
		local dropped = package.loaded[name] == nil
		local second = require(name)
		local kept = package.loaded["tests.helpers"]
		package.loaded[name] = previous
		helpers.assert_true(dropped, "the helper of the previous file is forgotten")
		helpers.assert_true(not rawequal(first, second), "the next file loads its own")
		helpers.assert_true(rawequal(kept, helpers), "the assertion counters stay")
	end)

	helpers.it("points every hs.* entry at the fresh stub, never a previous file's double", function()
		local double = { new = function() return "previous file's double" end }
		package.loaded["hs.task"] = double
		package.loaded["hs.no_such_member"] = { poisoned = true }

		Isolation.purge(driver_root, shared_lua)

		helpers.assert_true(package.loaded["hs.task"] ~= double, "the double must not survive")
		helpers.assert_true(rawequal(package.loaded["hs.task"], hs.task),
			"require(\"hs.task\") must return the fresh stub's member")
		helpers.assert_nil(package.loaded["hs.no_such_member"])
	end)

	for _, module_name in ipairs({ "layouts.engine.layers.terminators", "layouts.engine.layers.terminators_catalogue" }) do
		helpers.it("reloads a real catalogue after a boolean cache leak in " .. module_name, function()
			Isolation.purge(driver_root, shared_lua)
			local helpers_identity = package.loaded["tests.helpers"]
			package.loaded[module_name] = true

			-- The leak must be harmful before the purge proves anything: either the
			-- catalogue load fails on the boolean, or the pass-through shim hands
			-- the boolean itself to every consumer instead of a catalogue.
			local loaded, result = pcall(require, "hotstrings.engine.expander.terminators")
			helpers.assert_true(not loaded or type(result) ~= "table",
				"the leaked boolean must reproduce the original catalogue failure")
			if not loaded then
				helpers.assert_true(tostring(result):find("boolean", 1, true) ~= nil)
			end

			Isolation.purge(driver_root, shared_lua)
			helpers.assert_nil(package.loaded[module_name])
			helpers.assert_eq(package.loaded["tests.helpers"], helpers_identity)
			local terminators = require("hotstrings.engine.expander.terminators")
			helpers.assert_eq(type(terminators), "table")
			helpers.assert_eq(type(terminators.TERMINATOR_DEFS), "table")
			helpers.assert_true(#terminators.TERMINATOR_DEFS > 0)
		end)
	end
end)
