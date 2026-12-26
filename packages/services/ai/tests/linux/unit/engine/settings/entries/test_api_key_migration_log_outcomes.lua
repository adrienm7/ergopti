--- tests/unit/ai/engine/settings/entries/test_api_key_migration_log_outcomes.lua

--- ==============================================================================
--- MODULE: API Key Migration Log Outcomes
--- DESCRIPTION:
--- What the migration tells the log, under which module name: a field report
--- reads these lines to learn whether a plaintext key is left and why nothing
--- was started.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")

local MODULE = "ai.engine.settings.api_key_migration"
local LOGGER = "core.logger.engine.shim"

--- Runs a body over a fresh migration whose log lines are kept with their module.
--- @param body function Receives (migration, lines).
local function with_log(body)
	local lines = {}
	local saved = package.loaded[LOGGER]
	package.loaded[LOGGER] = setmetatable({}, { __index = function(_, level)
		return function(module, message, ...)
			lines[#lines + 1] = { level = level, module = module, text = message:format(...) }
		end
	end })
	local loaded, migration = pcall(helpers.fresh_module, MODULE)
	package.loaded[LOGGER] = saved
	if not loaded then error(migration, 0) end
	body(migration, lines)
end

--- Ports whose timer keeps the attempt until the case fires it.
--- @return table ports, table timers
local function ports_without_keys()
	local timers = {}
	local ports = {
		entries = { plaintext_keys = function() return {} end },
		store = {},
		scheduler = {
			after = function(_, fire) timers[#timers + 1] = fire; return fire end,
			cancel = function() return true end,
		},
		timings = { probe_ms = 1, store_ms = 1,
			retry_ms = Timings.ms("llm", "api_key_migration_retry_ms"),
			retry_max_ms = Timings.ms("llm", "api_key_migration_retry_max_ms") },
	}
	return ports, timers
end

helpers.describe("api_key_migration: what the log says", function()
	helpers.it("records its initialization and that no plaintext key is left", function()
		with_log(function(migration, lines)
			local ports, timers = ports_without_keys()
			migration.init(ports)
			migration.start()
			timers[1]()
			helpers.assert_eq(lines, {
				{ level = "debug", module = MODULE, text = "API key migration initialized." },
				{ level = "debug", module = MODULE, text = "No plaintext API key is left to move." },
			})
		end)
	end)

	helpers.it("reports a second owner as an error", function()
		with_log(function(migration, lines)
			local ports = ports_without_keys()
			migration.init(ports)
			helpers.assert_eq(migration.init(ports), false)
			helpers.assert_eq(lines[#lines], { level = "error", module = MODULE,
				text = "init(): the API key migration is already initialized — second owner refused." })
		end)
	end)
end)
