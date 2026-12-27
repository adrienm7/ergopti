--- tests/unit/keyboard/engine/lifecycle_resources/test_bounded_waits.lua

--- ==============================================================================
--- MODULE: Remap Bridge Bounded Waits
--- DESCRIPTION:
--- What the bridge fixes once for its whole life: the defaults it publishes, how
--- long and how often it retries a lost lease, a layout and the guardian, and
--- the guardian states it shows. A retry series always ends.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

--- The delays of a list of timers, from one index on.
--- @param timers table
--- @param from integer
--- @return table delays
local function delays(timers, from)
	local found = {}
	for index = from, #timers do found[#found + 1] = timers[index].delay end
	return found
end





-- =============================
-- =============================
-- ======= 1/ The Facade =======
-- =============================
-- =============================

helpers.describe("the remap bridge's own facts", function()
	helpers.it("publishes the shared defaults", function()
		fixture.with_bridge(nil, function(engine)
			local Defaults = require("keyboard.engine.runtime.defaults")
			helpers.assert_eq(engine.DEFAULT_TAP_HOLD_TIMEOUT_MS, Defaults.tap_hold_timeout_ms)
			helpers.assert_eq(engine.DEFAULT_STICKY_TIMEOUT_MS, Defaults.sticky_timeout_ms)
			helpers.assert_eq(engine.DEFAULT_SIMULTANEOUS_THRESHOLD_MS, Defaults.simultaneous_threshold_ms)
			helpers.assert_eq(engine.DEFAULT_COMBO_SYMMETRIC, Defaults.combo_symmetric)
			helpers.assert_true(type(engine.DEFAULT_TAP_HOLD_TIMEOUT_MS) == "number", "the default must be a duration")
			helpers.assert_true(type(engine.DEFAULT_COMBO_SYMMETRIC) == "boolean", "the default must be a switch")
		end)
	end)

	helpers.it("writes every line under its own tag", function()
		fixture.with_running(nil, function(_, world)
			local own = 0
			for _, line in ipairs(world.log) do
				if line.tag == "karabiner" then own = own + 1 end
				helpers.assert_true(line.tag ~= "", line.text)
			end
			helpers.assert_true(own > 0)
		end)
	end)

	helpers.it("boots without the keycode classifier, whatever its load raised, but activates nothing", function()
		for _, failure in ipairs({ "syntax error", 5 }) do
			local preload = package.preload["metrics.adapters.kc_bridge"]
			local ok, detail = pcall(fixture.with_running, function()
				package.loaded["metrics.adapters.kc_bridge"] = nil
				package.preload["metrics.adapters.kc_bridge"] = function() error(failure, 0) end
			end, function(engine, world)
				helpers.assert_eq(world.logged("error", "classifier clear API is unavailable"), 1)
				local record, callback = fixture.recorder()
				engine.regenerate(callback)
				helpers.assert_eq({ #record, record[1][1] }, { 1, false })
				helpers.assert_eq(world.count("lease.resume_prepared"), 0, "the rules stay paused")
			end)
			package.preload["metrics.adapters.kc_bridge"] = preload
			helpers.assert_true(ok, tostring(detail))
		end
	end)

	helpers.it("shows the guardian's observed state, and says when it knows none", function()
		for status, shown in pairs({ ready = "ready", requires_approval = "requires_approval",
			unavailable = "unavailable", starting = "unknown" }) do
			fixture.with_running(function(world) world.guardian = status end, function(engine)
				helpers.assert_eq(engine.guardian_state(), shown)
			end)
		end
		fixture.with_bridge(function(world) world.settings.enabled = false end, function(engine, world)
			helpers.assert_eq(engine.guardian_state(), "unknown")
			world.boot()
			helpers.assert_eq(engine.guardian_state(), "not_used")
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ The Retries =======
-- ==============================
-- ==============================

helpers.describe("the remap bridge's retries", function()
	helpers.it("recover a lost lease after 1, 10 and 30 seconds, then stop", function()
		fixture.with_running(function(world) world.answer("generator.build_karabiner_json", nil, "no-rules") end,
			function(_, world)
				local first = #world.timers + 1
				fixture.lose_lease(world)
				for index = first, first + 5 do
					if world.timers[index] then world.timers[index].callback() end
				end
				helpers.assert_eq(delays(world.timers, first), { 1, 10, 30 })
				helpers.assert_eq(world.logged("error", "auto-recovery exhausted after 3 attempt(s)"), 1)
			end)
	end)

	helpers.it("ask three times for a recovery timer that is refused", function()
		fixture.with_running(nil, function(_, world)
			world.forget()
			world.answer("timer.after", nil)
			world.phase = "failed"
			world.publish_phase("failed", fixture.TOKEN)
			helpers.assert_eq(world.count("timer.after"), 3)
			helpers.assert_eq(world.logged("error", "after 3 scheduler attempt(s)"), 1)
		end)
	end)

	helpers.it("settle a layout, then retry it after 1, 10 and 30 seconds and give up", function()
		fixture.with_running(nil, function(_, world)
			world.raise("shortcuts.is_paused", "no-state")
			world.change_layout("Ergopti")
			for index = 1, 6 do
				if world.layout_timers[index] then world.layout_timers[index].callback() end
			end
			local settle = require("core.timing.engine.timings").sec("debounce", "layout_tis_settle_ms")
			helpers.assert_eq(delays(world.layout_timers, 1), { settle, 1, 10, 30 })
			helpers.assert_eq(world.logged("error", "layout refresh exhausted after 3 retry"), 1)
		end)
	end)

	helpers.it("give the guardian 2 seconds to answer, 40 to register, and poll it every 3", function()
		for _, case in ipairs({ { false, 2 }, { true, 40 } }) do
			fixture.with_running(function(world) world.answer("lease.guardian_registration_required", case[1]) end,
				function(engine, world)
					local first = #world.timers + 1
					local record = fixture.wait_for_guardian(engine, world)
					helpers.assert_eq(delays(world.timers, first), { case[2] })
					helpers.assert_eq(world.count("lease.register_guardian"), case[1] and 1 or 0)
					world.timers[first].callback()
					helpers.assert_eq(delays(world.timers, first), { case[2], 3 }, "an unanswered guardian is polled")
					world.on["lease.probe_guardian_status"] = function(on_done) on_done("ready"); return {} end
					world.on["lease.register_guardian"] = world.on["lease.probe_guardian_status"]
					world.timers[first + 1].callback()
					helpers.assert_eq(record, { { true, "resumed" } }, "a ready guardian lets the rules deploy")
				end)
		end
	end)
end)
