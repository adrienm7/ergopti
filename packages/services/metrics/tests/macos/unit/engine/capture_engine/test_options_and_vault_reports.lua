--- tests/unit/metrics/engine/capture_engine/test_options_and_vault_reports.lua

--- ==============================================================================
--- MODULE: Metrics Options, Vault and Policy Observer
--- DESCRIPTION:
--- Without these, words an older version left in clear stay on the disk with no
--- trace in the log, a vault that cannot open looks opened, the transfer reads
--- metrics that are off as on, or the never-in-clear choice is applied reversed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

--- Replaces every module the options reach, over what the case overrides.
local function options_modules(seen, overrides)
	local modules = {
		["metrics.engine.privacy.text_cipher"] = {
			set_never_clear = function(value) seen.never_clear[#seen.never_clear + 1] = value end },
		["metrics.engine.privacy.text_migration"] = { is_running = function() return false end,
			start = function() return seen.migration end },
		["metrics.engine.privacy.vault"] = { keyring = function() return nil end, stop_waiting = function() end,
			open = function() if seen.vault_failure then error(seen.vault_failure, 0) end end },
		["metrics.adapters.transfer_host"] = { attach = function(ports) seen.ports = ports end,
			maintain = function() end },
		["metrics.adapters.saved_context"] = {
			scrub_stores = function(path) seen.scrubbed = path; return seen.scrub ~= false end },
		["metrics.adapters.private_copies"] = { remove_interrupted_write = function() end,
			set_off = function() end, remove_leftovers = function() end },
		["metrics.engine.apps.category_store"] = { FILE_NAME = "categories.json" },
	}
	for name, module in pairs(overrides or {}) do modules[name] = module end
	return modules
end

--- Runs a scenario over the replaced modules and the kept log lines.
local function with_options(w, scenario)
	local seen = { never_clear = {}, errors = {}, debug = {} }
	local logger = package.loaded["core.logger.engine.logger"]
	for level, lines in pairs({ error = seen.errors, debug = seen.debug }) do
		logger[level] = function(_, message, ...) lines[#lines + 1] = string.format(message, ...) end
	end
	local modules, names = options_modules(seen), {}
	for name in pairs(modules) do names[#names + 1] = name end
	helpers.with_stub_scope(names, function()
		for name, module in pairs(modules) do package.loaded[name] = module end
		scenario(seen, w)
	end)
end

helpers.describe("metrics options", function()
	World.it("keeps text out of the clear only when that is exactly what was asked", function(w)
		with_options(w, function(seen)
			for _, options in ipairs({ { never_clear = true }, { never_clear = "yes" }, {}, "none" }) do
				w.engine.set_options(options)
			end
			helpers.assert_eq(seen.never_clear, { true, false, false, false })
			helpers.assert_eq(seen.debug[1], "Options updated.")
			helpers.assert_eq(seen.errors, {}, "nothing went wrong")
		end)
	end)

	World.it("tells the transfer whether the metrics are on right now", function(w)
		with_options(w, function(seen)
			w.engine.set_options({})
			helpers.assert_true(rawequal(seen.ports.vault_opened, w.engine.vault_opened))
			helpers.assert_eq(seen.ports.is_enabled(), true)
			w.engine.stop()
			helpers.assert_eq(seen.ports.is_enabled(), false)
		end)
	end)

	World.it("tells the transfer where this Mac keeps its statistics", function(w)
		with_options(w, function(seen)
			package.loaded["metrics.engine.journal.log_manager"].local_paths = function(...) return { ... } end
			w.engine.set_options({})
			helpers.assert_eq(seen.ports.local_paths(), { w.state.LOG_DIR, w.state.CACHE_DIR })
		end)
	end)

	World.it("says so when the words an older version saved stay on the disk", function(w)
		with_options(w, function(seen)
			seen.scrub = false
			helpers.assert_eq(w.engine.set_options({}), true)
			helpers.assert_eq(seen.scrubbed, w.state.CACHE_DIR)
			helpers.assert_eq(seen.errors, { "The typed words an older version saved could not be removed." })
		end)
	end)

	World.it("says why the vault could not be opened", function(w)
		with_options(w, function(seen)
			seen.vault_failure = "keychain locked"
			helpers.assert_eq(w.engine.set_options({}), true)
			helpers.assert_eq(seen.errors, { "Metrics vault not opened: keychain locked" })
		end)
	end)

	World.it("reads the sealed rows again before sealing the older ones", function(w)
		with_options(w, function(seen)
			local reread = 0
			package.loaded["metrics.engine.journal.log_manager"].reread_sealed = function() reread = reread + 1 end
			seen.migration = true
			helpers.assert_eq(w.engine.vault_opened(), true)
			seen.migration = false
			helpers.assert_eq(w.engine.vault_opened(), false)
			helpers.assert_eq(reread, 2)
		end)
	end)
end)

helpers.describe("capture policy observer", function()
	World.it("refuses a subscriber it could never answer and names why", function(w)
		local function noop() return true end
		for index, subscriber in ipairs({ { nil, noop, noop }, { {}, nil, noop }, { {}, noop, nil } }) do
			local ok, failure = pcall(w.engine.bind_physical_configuration_observer, subscriber[1], 8,
				subscriber[2], subscriber[3])
			helpers.assert_eq(ok, false, tostring(index))
			helpers.assert_true(tostring(failure):find("Invalid physical configuration subscriber", 1, true) ~= nil,
				tostring(failure))
		end
	end)

	World.it("tells a second subscriber that the place is taken", function(w)
		helpers.with_stub_scope({ "shortcuts.adapters.physical_observation_clock" }, function()
			local at = 0
			package.loaded["shortcuts.adapters.physical_observation_clock"] = {
				now = function() at = at + 1; return at end }
			local function accept() return true end
			local owner = {}
			local bound, token = w.engine.bind_physical_configuration_observer(owner, 8, accept, accept)
			helpers.assert_eq(bound, true)
			helpers.assert_eq({ w.engine.bind_physical_configuration_observer({}, 8, accept, accept) },
				{ false, "Physical configuration subscriber already bound" })
			helpers.assert_eq(w.engine.unbind_physical_configuration_observer(owner, token), true)
		end)
	end)
end)
