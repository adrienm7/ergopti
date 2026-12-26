--- tests/unit/gestures/engine/engine/test_lifecycle_switch.lua

--- ==============================================================================
--- MODULE: Gesture Feature Switch and Pause
--- DESCRIPTION:
--- Turning gestures on and off and pausing them: what each step requires before
--- it commits, what it releases, and what it says when a step is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.gestures.engine.engine.lifecycle_harness")

local REFUSALS = { "refuse", "throw" }

local function running(scenario)
	H.run({}, function(gestures, ctx)
		helpers.assert_eq(gestures.enable_all(), true)
		H.clear(ctx)
		scenario(gestures, ctx)
	end)
end

--- A switch turned on during a pause, so the runtime waits for the resume.
local function waiting_for_resume(scenario)
	H.run({}, function(gestures, ctx)
		gestures.suspend()
		helpers.assert_eq(gestures.set_enabled_under_suspension(true), true)
		H.clear(ctx)
		scenario(gestures, ctx)
	end)
end





-- ===============================
-- ===============================
-- ======= 1/ Switching On =======
-- ===============================
-- ===============================

helpers.describe("switching gestures on", function()
	helpers.it("acquires the runtime, then only re-admits actions while it is live", function()
		running(function(gestures, ctx)
			helpers.assert_eq(gestures.enable_all(), true)
			helpers.assert_eq(H.traced(ctx, "actions.resume:gestures"), 1)
			helpers.assert_eq(H.traced(ctx, "engine.stop"), 0)
			helpers.assert_eq(#ctx.primers, 1)
			helpers.assert_eq(H.logged(ctx, "debug", "All gestures enabled."), 1)
		end)
	end)

	for _, mode in ipairs(REFUSALS) do
		helpers.it("is refused while live action cleanup is pending (" .. mode .. ")", function()
			running(function(gestures, ctx)
				ctx.ctl.resume = mode
				helpers.assert_eq(gestures.enable_all(), false)
				helpers.assert_eq(H.logged(ctx, "error",
					"Gesture enable refused while action cleanup remains pending: "), 1)
				helpers.assert_eq(H.logged(ctx, "debug", "All gestures enabled."), 0)
			end)
		end)
	end

	helpers.it("publishes only the switch where there is no touch library", function()
		H.run({ touch = "none" }, function(gestures, ctx)
			helpers.assert_eq(gestures.enable_all(), true)
			helpers.assert_eq(gestures.is_enabled(), true)
			helpers.assert_eq(H.traced(ctx, "engine.stop"), 0)
			helpers.assert_eq(#ctx.primers, 0)
		end)
	end)

	helpers.it("is refused while earlier owners cannot be released", function()
		running(function(gestures, ctx)
			ctx.ctl.primer_stop = "false"
			gestures.stop()
			H.clear(ctx)
			helpers.assert_eq(gestures.enable_all(), false)
			helpers.assert_eq(gestures.is_enabled(), false)
			helpers.assert_eq(H.logged(ctx, "error",
				"Gesture enable cannot rebuild while native rollback debt remains."), 1)
			helpers.assert_eq(#ctx.primers, 1)
		end)
	end)

	for _, mode in ipairs({ false, "refuse", "throw" }) do
		helpers.it("stays off after a failed start, cleanup " .. tostring(mode), function()
			H.run({ primer_start = "false" }, function(gestures, ctx)
				local stopped = 0
				ctx.ctl.hooks.resume_after_cleanup = function() ctx.ctl.cleanup = mode or nil end
				helpers.assert_eq(gestures.enable_all(), false)
				helpers.assert_eq(gestures.is_enabled(), false)
				helpers.assert_eq(H.logged(ctx, "error", "Gesture enable restart cleanup remains pending: "),
					mode and 1 or 0)
				ctx.ctl.cleanup, ctx.ctl.primer_start = nil, nil
				H.clear(ctx)
				stopped = H.traced(ctx, "engine.cancel")
				helpers.assert_eq(gestures.disable_all(), true)
				helpers.assert_eq(H.traced(ctx, "engine.cancel"), stopped,
					"a failed start is settled by releasing it, not by canceling a gesture")
				helpers.assert_eq(H.traced(ctx, "engine.stop"), 1)
			end)
		end)
	end
end)

helpers.describe("switching gestures on, further cases", function()
	for _, mode in ipairs({ false, "refuse", "throw" }) do
		helpers.it("is refused under a pause, cleanup " .. tostring(mode), function()
			H.run({}, function(gestures, ctx)
				gestures.suspend()
				ctx.ctl.cleanup = mode or nil
				H.clear(ctx)
				helpers.assert_eq(gestures.enable_all(), false)
				helpers.assert_eq(gestures.is_enabled(), false)
				helpers.assert_eq(H.traced(ctx, "actions.force_cleanup:gestures"), 1)
				helpers.assert_eq(H.logged(ctx, "error",
					"Gesture enable refused and cleanup behind global pause remains pending: "), mode and 1 or 0)
				helpers.assert_eq(H.logged(ctx, "warn",
					"Gesture enable refused while ScriptControl suspension is active."), mode and 0 or 1)
			end)
		end)
	end
end)





-- ================================
-- ================================
-- ======= 2/ Switching Off =======
-- ================================
-- ================================

helpers.describe("switching gestures off", function()
	helpers.it("cancels the gesture, releases the clicks, then the whole runtime", function()
		running(function(gestures, ctx)
			helpers.assert_eq(gestures.disable_all(), true)
			helpers.assert_eq(ctx.trace[1], "engine.cancel")
			helpers.assert_eq(ctx.trace[2], "actions.force_cleanup:gestures")
			helpers.assert_eq(H.traced(ctx, "engine.stop"), 1)
			helpers.assert_eq(gestures.is_enabled(), false)
			helpers.assert_eq(ctx.primers[1].running, false)
			helpers.assert_eq(H.logged(ctx, "info", "Gestures disabled; no native gesture owner remains."), 1)
		end)
	end)

	helpers.it("releases nothing when nothing was acquired", function()
		H.run({}, function(gestures, ctx)
			helpers.assert_eq(gestures.disable_all(), true)
			helpers.assert_eq(H.traced(ctx, "engine.stop"), 0)
		end)
	end)

	for _, key in ipairs({ "cancel_gesture", "cleanup" }) do
		for _, mode in ipairs(REFUSALS) do
			helpers.it("keeps the feature when " .. key .. " answers " .. mode, function()
				running(function(gestures, ctx)
					ctx.ctl[key] = mode
					helpers.assert_eq(gestures.disable_all(), false)
					helpers.assert_eq(gestures.is_enabled(), true)
					helpers.assert_eq(H.traced(ctx, "engine.stop"), 0)
					helpers.assert_eq(H.logged(ctx, "error",
						"Gesture disable cleanup refused; feature state preserved."), 1)
				end)
			end)
		end
	end

	local debts = {
		["primer"] = { "primer_stop", "false", function(ctx) return ctx.primers[1].running end },
		["wake watcher"] = { "wake_stop", "false", function(ctx) return ctx.wakes[1].running end },
		["timer"] = { "cancel_timer", "refuse", function(ctx) return ctx.timers[1].active end },
		["touch watcher"] = { "watcher_stop", "stuck", function(ctx) return ctx.watchers[1].running_state end },
	}
	for name, debt in pairs(debts) do
		helpers.it("retries the " .. name .. " a first switch-off could not release", function()
			running(function(gestures, ctx)
				ctx.ctl[debt[1]] = debt[2]
				helpers.assert_eq(gestures.disable_all(), false)
				helpers.assert_eq(gestures.is_enabled(), true)
				ctx.ctl[debt[1]] = nil
				helpers.assert_eq(gestures.disable_all(), true)
				helpers.assert_eq(debt[3](ctx), false)
			end)
		end)
	end
end)





-- ===================================
-- ===================================
-- ======= 3/ Pause and Resume =======
-- ===================================
-- ===================================

helpers.describe("pausing gestures", function()
	helpers.it("cancels and releases, keeping the feature switch", function()
		running(function(gestures, ctx)
			helpers.assert_eq(gestures.suspend(), true)
			helpers.assert_eq(ctx.trace, { "engine.cancel", "actions.force_cleanup:gestures" })
			helpers.assert_eq(gestures.is_enabled(), true)
			helpers.assert_eq(gestures.is_suspended(), true)
			helpers.assert_eq(H.logged(ctx, "debug", "Gestures suspended (feature flag preserved)."), 1)
		end)
	end)

	for _, key in ipairs({ "cancel_gesture", "cleanup" }) do
		for _, mode in ipairs(REFUSALS) do
			helpers.it("holds the fence when " .. key .. " answers " .. mode, function()
				running(function(gestures, ctx)
					ctx.ctl[key] = mode
					helpers.assert_eq(gestures.suspend(), false)
					helpers.assert_eq(gestures.is_suspended(), true)
					helpers.assert_eq(H.logged(ctx, "error",
						"Gesture suspend cleanup refused; logical fence retained."), 1)
					helpers.assert_eq(H.logged(ctx, "debug", "Gestures suspended"), 0)
				end)
			end)
		end
	end

	helpers.it("resumes a live runtime without rebuilding it", function()
		running(function(gestures, ctx)
			gestures.suspend()
			H.clear(ctx)
			helpers.assert_eq(gestures.resume(), true)
			helpers.assert_eq(gestures.is_suspended(), false)
			helpers.assert_eq(ctx.trace, { "actions.resume:gestures" })
			helpers.assert_eq(H.logged(ctx, "debug", "Gestures resumed."), 1)
		end)
	end)

	for _, mode in ipairs(REFUSALS) do
		helpers.it("stays paused while actions cannot resume (" .. mode .. ")", function()
			running(function(gestures, ctx)
				gestures.suspend()
				ctx.ctl.resume = mode
				H.clear(ctx)
				helpers.assert_eq(gestures.resume(), false)
				helpers.assert_eq(gestures.is_suspended(), true)
				helpers.assert_eq(H.logged(ctx, "error",
					"Gesture resume refused while action cleanup remains pending: "), 1)
			end)
		end)
	end

	helpers.it("resumes a switched-off feature without admitting actions", function()
		H.run({}, function(gestures, ctx)
			gestures.suspend()
			H.clear(ctx)
			helpers.assert_eq(gestures.resume(), true)
			helpers.assert_eq(gestures.is_suspended(), false)
			helpers.assert_eq(ctx.trace, { "actions.force_cleanup:gestures" })
			helpers.assert_eq(H.logged(ctx, "debug", "kept the disabled action scope fenced"), 1)
		end)
	end)

	for _, mode in ipairs(REFUSALS) do
		helpers.it("stays paused and off while cleanup cannot settle (" .. mode .. ")", function()
			H.run({}, function(gestures, ctx)
				gestures.suspend()
				ctx.ctl.cleanup = mode
				helpers.assert_eq(gestures.resume(), false)
				helpers.assert_eq(gestures.is_suspended(), true)
				helpers.assert_eq(H.logged(ctx, "error", "Gesture cleanup-only resume remains pending: "), 1)
			end)
		end)
	end
end)

helpers.describe("pausing gestures, further cases", function()
	helpers.it("stays paused and off while a failed start keeps debt, then settles", function()
		H.run({ primer_start = "false" }, function(gestures, ctx)
			helpers.assert_eq(gestures.enable_all(), false)
			gestures.suspend()
			ctx.ctl.engine_stop = "refuse"
			H.clear(ctx)
			helpers.assert_eq(gestures.resume(), false)
			helpers.assert_eq(gestures.is_suspended(), true)
			helpers.assert_eq(H.logged(ctx, "error",
				"Gesture OFF resume cannot settle interrupted startup rollback debt."), 1)
			ctx.ctl.engine_stop = nil
			helpers.assert_eq(gestures.resume(), true)
			helpers.assert_eq(gestures.is_suspended(), false)
			helpers.assert_eq(gestures.is_enabled(), false)
		end)
	end)
end)





-- =======================================
-- =======================================
-- ======= 4/ Rebuilding on Resume =======
-- =======================================
-- =======================================

helpers.describe("a resume that has to rebuild the runtime", function()
	helpers.it("starts what was switched on during the pause", function()
		waiting_for_resume(function(gestures, ctx)
			helpers.assert_eq(#ctx.primers, 0)
			helpers.assert_eq(gestures.resume(), true)
			helpers.assert_eq(gestures.is_suspended(), false)
			helpers.assert_eq(#ctx.primers, 1)
			helpers.assert_eq(H.logged(ctx, "debug",
				"Gestures resumed by rebuilding the required native runtime."), 1)
			gestures.suspend()
			helpers.assert_eq(gestures.resume(), true)
			helpers.assert_eq(#ctx.primers, 1, "a committed start leaves nothing to rebuild")
		end)
	end)

	helpers.it("stays paused while the earlier owners resist", function()
		waiting_for_resume(function(gestures, ctx)
			local engine = package.loaded["gestures.engine.engine"]
			engine.stop = function() return false end
			helpers.assert_eq(gestures.resume(), false)
			helpers.assert_eq(gestures.is_suspended(), true)
			helpers.assert_eq(gestures.is_enabled(), true)
			helpers.assert_eq(#ctx.primers, 0)
			helpers.assert_eq(H.logged(ctx, "error",
				"Gesture resume cannot rebuild while native cleanup remains pending."), 1)
		end)
	end)

	for _, mode in ipairs({ false, "refuse", "throw" }) do
		helpers.it("keeps the pause and the intent when the start fails, cleanup " .. tostring(mode), function()
			waiting_for_resume(function(gestures, ctx)
				ctx.ctl.primer_start = "false"
				ctx.ctl.hooks.resume_after_cleanup = function() ctx.ctl.cleanup = mode or nil end
				helpers.assert_eq(gestures.resume(), false)
				helpers.assert_eq(gestures.is_enabled(), true)
				helpers.assert_eq(gestures.is_suspended(), true)
				helpers.assert_eq(H.logged(ctx, "error",
					"Gesture resume restart refusal left action cleanup debt: "), mode and 1 or 0)
				ctx.ctl.cleanup, ctx.ctl.primer_start = nil, nil
				helpers.assert_eq(gestures.resume(), true)
				helpers.assert_true(ctx.primers[#ctx.primers].running)
			end)
		end)
	end
end)





-- ===========================================
-- ===========================================
-- ======= 5/ Switching During a Pause =======
-- ===========================================
-- ===========================================

helpers.describe("the switch used while paused", function()
	for _, bad in ipairs({ { value = nil }, { value = "on" }, { value = 1 } }) do
		helpers.it("refuses the posture " .. tostring(bad.value), function()
			H.run({}, function(gestures, ctx)
				gestures.suspend()
				helpers.assert_eq(gestures.set_enabled_under_suspension(bad.value), false)
				helpers.assert_eq(gestures.is_enabled(), false)
				helpers.assert_eq(H.logged(ctx, "error", "refused: the posture must be a boolean."), 1)
			end)
		end)
	end

	helpers.it("refuses without a pause", function()
		H.run({}, function(gestures, ctx)
			helpers.assert_eq(gestures.set_enabled_under_suspension(true), false)
			helpers.assert_eq(gestures.is_enabled(), false)
			helpers.assert_eq(H.logged(ctx, "error", "refused: no suspension is active."), 1)
		end)
	end)

	helpers.it("records ON and says it starts on resume", function()
		H.run({}, function(gestures, ctx)
			gestures.suspend()
			helpers.assert_eq(gestures.set_enabled_under_suspension(true), true)
			helpers.assert_eq(gestures.is_enabled(), true)
			helpers.assert_eq(#ctx.primers, 0)
			helpers.assert_eq(H.logged(ctx, "info",
				"Gestures switched on during the pause; they start on resume."), 1)
		end)
	end)

	helpers.it("leaves a live runtime in place when told ON again", function()
		running(function(gestures, ctx)
			gestures.suspend()
			helpers.assert_eq(gestures.set_enabled_under_suspension(true), true)
			H.clear(ctx)
			helpers.assert_eq(gestures.resume(), true)
			helpers.assert_eq(#ctx.primers, 1)
			helpers.assert_eq(H.traced(ctx, "engine.stop"), 0)
		end)
	end)

	helpers.it("releases the runtime at once on OFF, and reports a refusal", function()
		running(function(gestures, ctx)
			gestures.suspend()
			ctx.ctl.cleanup = "refuse"
			helpers.assert_eq(gestures.set_enabled_under_suspension(false), false)
			ctx.ctl.cleanup = nil
			helpers.assert_eq(gestures.set_enabled_under_suspension(false), true)
			helpers.assert_eq(gestures.is_enabled(), false)
			helpers.assert_eq(ctx.primers[1].running, false)
		end)
	end)
end)
