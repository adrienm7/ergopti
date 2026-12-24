--- tests/unit/menu/ui/builder/test_state_sync_metrics_mut.lua

--- ==============================================================================
--- MODULE: Menu State Sync, Metrics
--- DESCRIPTION:
--- States the options sent to the typing metrics, their deferred start with
--- everything that can happen during the delay, their stop and their cipher.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.state_sync_transcript_mut")
local World = require("tests.support.menu.state_sync_world_mut")

local CIPHER = "metrics.engine.privacy.text_cipher"
local ARMED = "after 0.5 menu_state.keystats_start"
local TIMED = "info menu_state: Keystats engine start (deferred): 250.0 ms."
local DEMOTION = { feature = "metrics", key = "keystats_enabled", persisted = true, demoted = false }
local DEMOTED = World.demoted("metrics", "OFF", "the deferred keystats start was refused")

--- Gives the sync a metrics engine that is ON in the state and not running yet.
--- @param f table State sync fixture.
--- @param names table|nil Method names, the start surface by default.
local function with_metrics(f, names)
	f.deps.core_mods.keystats = f.owner("keystats", names or { "is_running", "start" })
	f.answers["keystats.is_running"] = false
	f.state.keystats_enabled = true
	return f.deps.core_mods.keystats
end





-- ===========================
-- ===========================
-- ======= 1/ Options ========
-- ===========================
-- ===========================

helpers.describe("menu state sync: metrics options", function()
	local METHODS = { "set_options", "set_disabled_apps", "set_private_filter_enabled", "set_secure_field_filter_enabled",
		"set_system_auth_filter_enabled" }

	helpers.it("sends each option its own state value", function()
		Fixture.with_state(function(f)
			f.deps.core_mods.keystats = f.owner("keystats", METHODS)
			f.state.keystats_encrypt, f.state.keystats_menubar_wpm = "e", "m"
			f.state.keystats_float_wpm, f.state.keystats_float_graph = "f", "g"
			f.state.keystats_disabled_apps = { "Terminal" }
			f.state.keystats_private_filter_enabled, f.state.keystats_secure_filter_enabled = "p", "s"
			f.state.keystats_system_auth_filter_enabled = "a"
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), {
				"keystats.set_options {encrypt=e float=f float_graph=g menubar=m}", "keystats.set_disabled_apps {1=Terminal}",
				"keystats.set_private_filter_enabled p", "keystats.set_secure_field_filter_enabled s",
				"keystats.set_system_auth_filter_enabled a" })
		end)
	end)

	helpers.it("excludes no application by default", function()
		Fixture.with_state(function(f)
			f.deps.core_mods.keystats = f.owner("keystats", { "set_disabled_apps" })
			f.sync()
			helpers.assert_eq(f.lines(), { "keystats.set_disabled_apps {}" })
		end)
	end)

	helpers.it("names each option that raises", function()
		Fixture.with_state(function(f)
			f.deps.core_mods.keystats = f.owner("keystats", METHODS)
			local expected = {}
			for index, method in ipairs(METHODS) do
				f.answers["keystats." .. method] = { raises = "boom" }
				expected[index] = World.failure("metrics", "keystats." .. method, "boom")
			end
			local _, report = f.sync()
			helpers.assert_eq(report.failures, expected)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Deferred Start ========
-- ==================================
-- ==================================

helpers.describe("menu state sync: deferred metrics start", function()
	helpers.it("prepares now, starts after the delay and times the start", function()
		Fixture.with_state(function(f)
			with_metrics(f, { "is_running", "prepare_start", "start" })
			local shortcuts = { is_paused = function() return false end }
			f.deps.core_mods.shortcuts_mod = shortcuts
			local received
			f.answers["keystats.start"] = function(owner) received = owner; return true end
			helpers.assert_eq({ f.module.metrics_start_pending(), f.module.keystats_start_ms() == nil }, { false, true })
			f.deps.core_mods.shortcuts_mod.pause_bindings = function() return true end
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "keystats.is_running", "keystats.prepare_start nil", ARMED })
			helpers.assert_eq(f.module.metrics_start_pending(), true)
			f.deps.core_mods.shortcuts_mod = nil
			f.deferred()
			local lines = f.lines()
			helpers.assert_eq({ lines[1], lines[2], lines[4], #lines },
				{ "keystats.is_running", "keystats.prepare_start <function>", TIMED, 4 })
			helpers.assert_true(rawequal(received, shortcuts))
			helpers.assert_eq({ f.module.metrics_start_pending(), f.module.keystats_start_ms() }, { false, 250 })
			helpers.assert_eq(f.state.keystats_enabled, true)
		end)
	end)

	helpers.it("waits for a preparation that is not ready, then resumes the start", function()
		Fixture.with_state(function(f)
			with_metrics(f, { "is_running", "prepare_start", "start" })
			local resume
			f.answers["keystats.prepare_start"] = function(callback) resume = callback; return resume == nil end
			f.sync()
			f.take()
			f.deferred()
			helpers.assert_eq(f.lines(), { "keystats.is_running", "keystats.prepare_start <function>" })
			helpers.assert_eq(f.module.metrics_start_pending(), true)
			f.answers["keystats.prepare_start"] = true
			resume()
			helpers.assert_eq(f.lines(), { "keystats.is_running", "keystats.prepare_start <function>", "keystats.start nil", TIMED })
			helpers.assert_eq(f.module.metrics_start_pending(), false)
		end)
	end)

	helpers.it("starts all the same when the preparation raises", function()
		Fixture.with_state(function(f)
			with_metrics(f, { "is_running", "prepare_start", "start" })
			f.answers["keystats.prepare_start"] = { raises = "no ioreg" }
			local committed, report = f.sync()
			helpers.assert_eq(committed, false)
			helpers.assert_eq(report.failures, { World.failure("metrics", "keystats.prepare_start", "no ioreg") })
			f.take()
			f.deferred()
			helpers.assert_eq(f.lines(), { "keystats.is_running", "keystats.prepare_start <function>",
				World.refused("metrics", "keystats.prepare_start", "no ioreg"), "keystats.start nil", TIMED })
		end)
	end)

	helpers.it("starts without a preparation step", function()
		Fixture.with_state(function(f)
			with_metrics(f)
			f.sync()
			helpers.assert_eq(f.lines(), { "keystats.is_running", ARMED })
			f.deferred()
			helpers.assert_eq(f.lines(), { "keystats.is_running", "keystats.start nil", TIMED })
		end)
	end)
end)

helpers.describe("menu state sync: deferred metrics start", function()
	helpers.it("shows Metrics off for the session when the start is refused", function()
		for _, case in ipairs({ { answer = false, detail = "false" }, { answer = 1, detail = "1" },
			{ answer = { raises = "boom" }, detail = "boom" } }) do
			Fixture.with_state(function(f)
				with_metrics(f)
				f.answers["keystats.start"] = case.answer
				local record
				f.deps.on_runtime_demotion = function(value) record = value; f.note("demotion noted") end
				local _, report = f.sync()
				f.take()
				f.deferred()
				helpers.assert_eq(f.lines(), { "keystats.is_running", "keystats.start nil",
					World.refused("metrics", "keystats.start", case.detail), DEMOTED, "demotion noted", TIMED })
				helpers.assert_eq(report.failures, { World.failure("metrics", "keystats.start", case.detail) })
				helpers.assert_eq(report.demotions, { DEMOTION })
				helpers.assert_eq(record, DEMOTION)
				helpers.assert_eq(f.state.keystats_enabled, false)
				helpers.assert_eq(f.module.metrics_start_pending(), false)
			end)
		end
	end)

	helpers.it("settles a refused start whose demotion cannot be recorded", function()
		for _, case in ipairs({ { lines = 5 },
			{ handler = function() error("disk", 0) end, lines = 6,
				line = "error menu_state: Deferred Metrics demotion could not be recorded: disk." } }) do
			Fixture.with_state(function(f)
				with_metrics(f)
				f.answers["keystats.start"] = false
				f.deps.on_runtime_demotion = case.handler
				f.sync()
				f.take()
				f.deferred()
				local lines = f.lines()
				helpers.assert_eq(#lines, case.lines)
				if case.line then helpers.assert_eq(lines[5], case.line) end
				helpers.assert_eq(lines[case.lines], TIMED)
				helpers.assert_eq(f.module.metrics_start_pending(), false)
			end)
		end
	end)

	helpers.it("starts nothing when Metrics was switched off or started during the delay", function()
		Fixture.with_state(function(f)
			with_metrics(f)
			f.sync()
			f.take()
			f.state.keystats_enabled = false
			f.deferred()
			helpers.assert_eq(f.lines(), {})
			helpers.assert_eq(f.module.metrics_start_pending(), false)
		end)
		for _, running in ipairs({ true, 1 }) do
			Fixture.with_state(function(f)
				with_metrics(f)
				f.sync()
				f.take()
				f.answers["keystats.is_running"] = running
				f.deferred()
				helpers.assert_eq(f.lines()[1], "keystats.is_running")
				helpers.assert_eq({ f.module.metrics_start_pending(), f.module.keystats_start_ms() == nil }, { false, true })
			end)
		end
	end)

	helpers.it("keeps the start pending while the engine offers none", function()
		Fixture.with_state(function(f)
			with_metrics(f, { "is_running" })
			f.sync()
			f.take()
			f.deferred()
			helpers.assert_eq(f.lines(), {})
			helpers.assert_eq(f.module.metrics_start_pending(), true)
		end)
	end)
end)

helpers.describe("menu state sync: deferred metrics start", function()
	helpers.it("drops the start of a sync a newer one replaced", function()
		Fixture.with_state(function(f)
			with_metrics(f)
			f.sync()
			local first = f.deferred
			f.sync()
			f.take()
			first()
			helpers.assert_eq(f.lines(), {})
			helpers.assert_eq(f.module.metrics_start_pending(), true)
			f.deferred()
			helpers.assert_eq(#f.lines(), 3, "the newer one starts")
			f.sync()
			f.state.keystats_enabled = false
			f.sync()
			helpers.assert_eq(f.module.metrics_start_pending(), false)
			f.state.keystats_enabled = true
			f.take()
			f.deferred()
			helpers.assert_eq(f.lines(), {}, "a sync that starts nothing cancels it too")
		end)
	end)

	helpers.it("keeps a pending start through a sync without a metrics engine", function()
		Fixture.with_state(function(f)
			local engine = with_metrics(f)
			f.sync()
			f.deps.core_mods.keystats = nil
			f.sync()
			helpers.assert_eq(f.module.metrics_start_pending(), true)
			f.deps.core_mods.keystats = engine
			f.take()
			f.deferred()
			helpers.assert_eq(#f.lines(), 3)
		end)
	end)

	helpers.it("starts once the schedule is confirmed when the delay fires at once", function()
		Fixture.with_state(function(f)
			with_metrics(f)
			f.fires_at_once = true
			f.sync()
			helpers.assert_eq(f.lines(), { "keystats.is_running", ARMED, "keystats.is_running", "keystats.start nil", TIMED })
			helpers.assert_eq(f.module.metrics_start_pending(), false)
		end)
	end)

	helpers.it("owes no start when the delay is refused", function()
		for _, at_once in ipairs({ true, false }) do
			Fixture.with_state(function(f)
				with_metrics(f)
				f.fires_at_once, f.schedule_answer = at_once, false
				f.sync()
				helpers.assert_eq(f.lines(), { "keystats.is_running", ARMED })
				helpers.assert_eq(f.module.metrics_start_pending(), false)
				f.deferred()
				helpers.assert_eq(f.lines(), {}, "a late callback is stale")
				f.schedule_answer, f.fires_at_once = true, false
				local refused = f.deferred
				f.sync()
				f.take()
				refused()
				helpers.assert_eq(f.lines(), {}, "and stays stale after the next sync")
			end)
		end
	end)
end)





-- ======================================
-- ======================================
-- ======= 3/ Running And Stopped =======
-- ======================================
-- ======================================

helpers.describe("menu state sync: metrics already running or off", function()
	helpers.it("keeps a started engine", function()
		Fixture.with_state(function(f)
			with_metrics(f, { "is_running", "start", "stop" })
			f.answers["keystats.is_running"] = true
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(),
				{ "keystats.is_running", "debug menu_state: Keystats already runs; the sync keeps the started engine." })
			helpers.assert_eq(f.module.metrics_start_pending(), false)
		end)
	end)

	helpers.it("starts nothing over an engine that cannot say whether it runs", function()
		for _, case in ipairs({ { names = { "start", "stop" }, detail = "unavailable" }, { answer = 1, detail = "1" },
			{ answer = { raises = "boom" }, detail = "boom" }, { answer = function() error(false, 0) end, detail = "false" } }) do
			Fixture.with_state(function(f)
				with_metrics(f, case.names or { "is_running", "start", "stop" })
				f.answers["keystats.is_running"] = case.answer
				local committed, report = f.sync()
				helpers.assert_eq(committed, false)
				helpers.assert_eq(report.failures, { World.failure("metrics", "keystats.is_running", case.detail) })
				local lines = f.lines()
				helpers.assert_eq(lines[#lines], World.refused("metrics", "keystats.is_running", case.detail))
				helpers.assert_eq(f.module.metrics_start_pending(), false)
			end)
		end
	end)

	helpers.it("stops the engine of a state that has Metrics off", function()
		Fixture.with_state(function(f)
			with_metrics(f, { "is_running", "start", "stop" })
			f.state.keystats_enabled = false
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "keystats.stop" })
			f.deps.core_mods.keystats.stop = nil
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), {})
		end)
	end)

	helpers.it("says that a refused stop left its cleanup pending", function()
		local pending = "error menu_state: Keystats is disabled, but native lifecycle cleanup remains pending."
		Fixture.with_state(function(f)
			with_metrics(f, { "stop" })
			f.state.keystats_enabled = false
			f.answers["keystats.stop"] = false
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "keystats.stop", pending })
			f.answers["keystats.stop"] = { raises = "boom" }
			local _, report = f.sync()
			helpers.assert_eq(report.failures, { World.failure("metrics", "keystats.stop", "boom") })
			helpers.assert_eq(f.lines(), { "keystats.stop", World.refused("metrics", "keystats.stop", "boom"), pending })
			f.answers["keystats.stop"] = function() error(true, 0) end
			f.sync()
			helpers.assert_eq(f.lines()[3], pending, "a raised true is no confirmation")
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 4/ Cipher ========
-- ==========================
-- ==========================

helpers.describe("menu state sync: metrics encryption", function()
	helpers.it("encrypts on an exact choice and forbids plain text unless refused", function()
		for _, case in ipairs({ { value = true, line = "cipher.set_enabled true true" },
			{ value = false, line = "cipher.set_enabled false false" }, { value = 1, line = "cipher.set_enabled false true" } }) do
			Fixture.with_state(function(f)
				f.state.keystats_encrypt = case.value
				helpers.assert_eq(f.sync(), true)
				helpers.assert_eq(f.take(), { case.line })
			end)
		end
	end)

	helpers.it("says that a refused choice is not published", function()
		local unpublished = "error menu_state: Configured encryption remains unpublished while a prior journal write is pending."
		Fixture.with_state(function(f)
			f.answers["cipher.set_enabled"] = false
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { unpublished })
			f.answers["cipher.set_enabled"] = { raises = "boom" }
			local _, report = f.sync()
			helpers.assert_eq(report.failures, { World.failure("metrics", "keystats.text_cipher.set_enabled", "boom") })
			helpers.assert_eq(f.lines(), { World.refused("metrics", "keystats.text_cipher.set_enabled", "boom"), unpublished })
			f.answers["cipher.set_enabled"] = function() error(true, 0) end
			f.sync()
			helpers.assert_eq(f.lines()[2], unpublished, "a raised true is no confirmation")
		end)
	end)

	helpers.it("skips a cipher that is missing or no cipher", function()
		for _, cipher in ipairs({ true, {} }) do
			Fixture.with_state(function(f)
				package.loaded[CIPHER] = cipher
				helpers.assert_eq(f.sync(), true)
				helpers.assert_eq(f.take(), {})
			end)
		end
		Fixture.with_state(function(f)
			local preload = package.preload[CIPHER]
			package.loaded[CIPHER] = nil
			package.preload[CIPHER] = function() error({ set_enabled = f.method("broken cipher") }, 0) end
			local ok, committed = pcall(f.sync)
			package.preload[CIPHER] = preload
			helpers.assert_eq({ ok, committed }, { true, true })
			helpers.assert_eq(f.take(), {})
		end)
	end)
end)
