--- tests/unit/metrics/engine/capture_engine/test_engine_writer_answers.lua

--- ==============================================================================
--- MODULE: Capture Engine Writer Answers
--- DESCRIPTION:
--- What the public writers and the physical tap record, refuse and report:
--- corrections, synthetic text, accepted predictions, options, the vault and
--- the typing metrics window.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")
local World = require("tests.unit.metrics.engine.capture_engine.world")

local BACKSPACE = 51

--- Records every message of one logger level.
local function record(level)
	local lines = {}
	package.loaded["core.logger.engine.logger"][level] = function(_, message, ...)
		lines[#lines + 1] = string.format(message, ...)
	end
	return lines
end

--- Runs a scenario with replaced modules, restored afterwards.
local function with_modules(modules, scenario)
	local names = {}
	for name in pairs(modules) do names[#names + 1] = name end
	helpers.with_stub_scope(names, function()
		for name, module in pairs(modules) do package.loaded[name] = module end
		scenario()
	end)
end

helpers.describe("capture engine: recorded rows", function()
	World.it("keeps the correction of a single erased letter", function(w)
		w.type("a")
		w.key(BACKSPACE, "\8")
		helpers.assert_eq(w.state.buffer_text, "")
		helpers.assert_eq(w.state.rich_chunks[2], { type = "correction", text = "a" })
	end)

	World.it("gives synthetic characters no typing delay", function(w)
		local queued
		package.loaded["metrics.engine.journal.log_manager"].defer_typing_builder = function(builder)
			queued = builder()
			return true
		end
		w.wait(250)
		helpers.assert_eq(w.engine.notify_synthetic("ab", "hotstring", 0), true)
		helpers.assert_eq({ queued.buffer_events[1][2], queued.buffer_events[2][2] }, { 0, 0 })
	end)

	World.it("does not wake an idle live speed for a synthetic erasure", function(w)
		for _, chars in ipairs({ "a", "b", "c" }) do w.type(chars); w.wait(100) end
		w.wait(Timings.ms("keystats", "wpm_idle_reset_ms"))
		package.loaded["metrics.engine.journal.log_manager"].defer_typing_builder = function(builder)
			builder()
			return true
		end
		helpers.assert_eq(w.engine.notify_synthetic("", "hotstring", 1), true)
		helpers.assert_eq(w.engine.get_live_stats().wpm, 0)
	end)

	World.it("refuses synthetic text that is not a string and says why", function(w)
		local errors = record("error")
		helpers.assert_eq(w.engine.notify_synthetic(42, "hotstring", 0), false)
		helpers.assert_eq(errors, { "notify_synthetic(): text must be a string or nil." })
	end)

	World.it("stores an accepted prediction under its application and first choice", function(w)
		local entry
		package.loaded["metrics.engine.journal.log_manager"].defer_entry_builder = function(builder)
			entry = builder()
			return true
		end
		helpers.assert_eq(w.engine.log_llm_accepted("abc", "Mail", { "abc" }), true)
		helpers.assert_eq({ entry.app, entry.chosen_index, entry.net_saved_chars }, { "Mail", 1, 3 })
	end)

	World.it("starts the first delay anew after an action emitted while it was off", function(w)
		helpers.assert_eq(w.engine.stop(), true)
		local epoch = {}
		w.synthetic.current_action_epoch = function() return epoch, 50000 end
		helpers.assert_eq(w.engine.start({ is_paused = function() return false end }), true)
		for _, timer in ipairs(w.hs.timer.__timers) do
			if timer.delay == 0 and timer.running then timer:fire() end
		end
		w.type("a")
		helpers.assert_eq(w.state.buffer_events[1][2], 0)
	end)
end)

helpers.describe("capture engine: options and filters", function()
	--- The modules the options writer reaches, with the vault state listener.
	local function options_modules(calls)
		return {
			["metrics.engine.privacy.text_cipher"] = { set_never_clear = function() end },
			["metrics.engine.privacy.text_migration"] = {
				is_running = function() return false end,
				start = function() calls.sealed = (calls.sealed or 0) + 1; return true end,
			},
			["metrics.engine.privacy.vault"] = {
				keyring = function() return nil end,
				open = function(_, _, listener) calls.listener = listener end,
				stop_waiting = function() end,
			},
			["metrics.adapters.transfer_host"] = { attach = function() end, maintain = function() end },
			["metrics.adapters.private_copies"] = { remove_interrupted_write = function() end },
			["metrics.engine.apps.category_store"] = { FILE_NAME = "categories.json" },
		}
	end

	World.it("answers the recorded options and seals once the vault opens", function(w)
		local calls = {}
		with_modules(options_modules(calls), function()
			package.loaded["metrics.engine.journal.log_manager"].reread_sealed = function() end
			helpers.assert_eq(w.engine.set_options({ never_clear = true }), true)
			helpers.assert_eq(w.engine.configuration_snapshot().options, { never_clear = true })
			calls.listener("locked")
			helpers.assert_eq(calls.sealed, nil)
			calls.listener("unlocked")
			helpers.assert_eq(calls.sealed, 1)
		end)
	end)

	World.it("names what is wrong with an incomplete configuration", function(w)
		local ok, failure = pcall(w.engine.apply_configuration, { options = {} })
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(failure):find("invalid metrics configuration", 1, true) ~= nil,
			tostring(failure))
	end)

	World.it("reports the secure field filter as on or off", function(w)
		local lines = record("debug")
		w.engine.set_secure_field_filter_enabled(true)
		w.engine.set_secure_field_filter_enabled(false)
		helpers.assert_eq(lines, { "Secure field filter: on.", "Secure field filter: off." })
	end)

	World.it("keeps a filter writer owned until it has returned", function(w)
		with_modules({ ["shortcuts.adapters.physical_observation_clock"] = {
			now = (function() local at = 0; return function() at = at + 1; return at end end)(),
		} }, function()
			local owner, scope, records, order = {}, nil, 0, {}
			local ok, token
			ok, token, scope = w.engine.bind_physical_configuration_observer(owner, 8, function(_, identity)
				records = records + 1
				if records == 2 then
					scope.on_retired(owner, identity, function() order[#order + 1] = "retired" end)
					scope.detach(owner, identity)
				end
				return true
			end, function() end)
			helpers.assert_eq({ ok, type(token) }, { true, "table" })
			package.loaded["core.logger.engine.logger"].debug = function() order[#order + 1] = "written" end
			w.engine.set_disabled_apps({})
			helpers.assert_eq(order, { "written", "retired" })
		end)
	end)
end)

helpers.describe("capture engine: metrics window", function()
	World.it("tells the user when the window cannot be loaded", function(w)
		local errors, alerts = record("error"), 0
		package.loaded["core.ui.engine.dialog_util"].block_alert = function() alerts = alerts + 1 end
		with_modules({ ["metrics.ui.metrics_typing"] = false }, function()
			package.loaded["metrics.ui.metrics_typing"] = nil
			local previous = package.preload["metrics.ui.metrics_typing"]
			package.preload["metrics.ui.metrics_typing"] = function() error("unavailable") end
			local ok, failure = pcall(w.engine.show_metrics)
			package.preload["metrics.ui.metrics_typing"] = previous
			helpers.assert_true(ok, tostring(failure))
		end)
		helpers.assert_eq(alerts, 1)
		helpers.assert_eq(#errors, 1)
		helpers.assert_true(errors[1]:find("Failed to load metrics UI", 1, true) ~= nil, errors[1])
	end)
end)
