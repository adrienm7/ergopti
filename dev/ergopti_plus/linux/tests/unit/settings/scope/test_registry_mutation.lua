--- tests/unit/settings/scope/test_registry_mutation.lua

--- ==============================================================================
--- MODULE: Scope Owner Registry Details
--- DESCRIPTION:
--- The admission messages, the order of many names, the log line of a raising
--- probe and the literal-true reading of a probe's answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.settings.module_doubles")

-- Enough names, inserted out of order, that a hash walk cannot come out sorted.
local NAMES = { "m", "c", "z", "a", "k", "t", "b", "y", "f", "p", "e", "x" }
local SORTED = { "a", "b", "c", "e", "f", "k", "m", "p", "t", "x", "y", "z" }

--- Runs body with an empty registry of its own.
--- @param body function Receives (registry, logger).
local function with_registry(body)
	local logger = Doubles.logger()
	Doubles.with({ ["core.logger.engine.shim"] = logger, ["settings.engine.scope.registry"] = false }, function()
		body(require("settings.engine.scope.registry"), logger)
	end)
end

helpers.describe("scope owner registry details", function()
	helpers.it("names what a refused registration lacks and keeps nothing of it", function()
		with_registry(function(Registry)
			local probe = function() return true end
			helpers.assert_eq(Doubles.refusal(Registry.register, "", probe), "a scope probe needs a name")
			helpers.assert_eq(Doubles.refusal(Registry.register, 7, probe), "a scope probe needs a name")
			helpers.assert_eq(Doubles.refusal(Registry.register, "scope", "probe"), "a scope probe needs a function")
			helpers.assert_eq(Registry.names(), {})
			helpers.assert_eq(Registry.pending_names(), {})
		end)
	end)

	helpers.it("sorts every name whether pending or not", function()
		with_registry(function(Registry)
			for _, name in ipairs(NAMES) do Registry.register(name, function() return true end) end
			Registry.register("idle", function() return false end)
			helpers.assert_eq(Registry.pending_names(), SORTED)
			local all = { "a", "b", "c", "e", "f", "idle", "k", "m", "p", "t", "x", "y", "z" }
			helpers.assert_eq(Registry.names(), all)
			helpers.assert_eq(Registry.pending(), true)
			Registry._reset_for_test()
			helpers.assert_eq(Registry.names(), {})
			helpers.assert_eq(Registry.pending(), false)
		end)
	end)

	helpers.it("counts one pending scope and only a literal true", function()
		with_registry(function(Registry)
			Registry.register("loose", function() return "pending" end)
			helpers.assert_eq(Registry.pending_names(), {})
			Registry.register("one", function() return true end)
			helpers.assert_eq(Registry.pending(), true)
			helpers.assert_eq(Registry.pending_names(), { "one" })
		end)
	end)

	helpers.it("logs a raising probe and still reports the others", function()
		with_registry(function(Registry, logger)
			Registry.register("broken", function() error("boom", 0) end)
			Registry.register("live", function() return true end)
			helpers.assert_eq(Registry.pending_names(), { "live" })
			helpers.assert_eq(logger.lines, {
				"error settings.engine.scope.registry: The pending probe of scope 'broken' raised: boom." })
		end)
	end)
end)
