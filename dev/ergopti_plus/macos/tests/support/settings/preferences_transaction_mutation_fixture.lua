--- tests/support/settings/preferences_transaction_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Preferences Transaction Mutation Fixture
--- DESCRIPTION:
--- A fresh preferences transaction over a recording logger, a scripted save
--- double and a bound live state.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = { "settings.ui.menu.preferences_transaction", "core.logger.engine.logger",
	"diagnostics.engine.operation_reporter", "core.text.engine.table_util" }

--- Runs a scenario against a fresh module over a recording logger.
--- @param scenario function fn(transaction, lines)
function M.with_module(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local lines = {}
		local logger = {}
		for _, level in ipairs({ "error", "warn", "info", "debug" }) do
			logger[level] = function(scope, text, ...)
				lines[#lines + 1] = { level, scope, string.format(text, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		scenario(require("settings.ui.menu.preferences_transaction"), lines)
	end)
end

--- A preferences double whose save result is scripted per call.
--- @param results table|nil Array of { committed, snapshot, runtime_snapshot }.
function M.preferences_double(results)
	local double = { calls = {}, results = results or {} }
	double.save = function(...)
		double.calls[#double.calls + 1] = table.pack(...)
		local result = table.remove(double.results, 1) or { true, { saved = true } }
		if result.raise then error(result.raise, 0) end
		return result[1], result[2], result[3]
	end
	return double
end

--- Binds a transaction over a live state table with recording options.
--- @param Module table Module under test.
--- @param overrides table|nil Option overrides.
--- @param preferences table|nil Preferences double.
function M.bind(Module, overrides, preferences)
	local world = { restored = {}, commits = {}, rollbacks = 0 }
	world.state = { a = 1, nested = { b = 2 } }
	world.preferences = preferences or M.preferences_double()
	local options = {
		state = world.state,
		initial_state = { a = 1, nested = { b = 2 } },
		initial_preferences = { pref = { x = 1 } },
		path = "/cfg/config.toml",
		hotfiles = { "h" },
		core_modules = { "c" },
		builder = { invalidate_cache = function() world.built = (world.built or 0) + 1 end },
		hot_counter = { invalidate_cache = function() world.counted = (world.counted or 0) + 1 end },
		restore_runtime = function(prefs) world.restored[#world.restored + 1] = prefs; return true end,
		on_commit = function(saved, runtime) world.commits[#world.commits + 1] = { saved, runtime } end,
		on_rollback = function() world.rollbacks = world.rollbacks + 1 end,
	}
	for key, value in pairs(overrides or {}) do
		if value == "nil" then options[key] = nil else options[key] = value end
	end
	world.options = options
	world.save, world.checkpoint = Module.bind(world.preferences, options)
	return world
end

return M
