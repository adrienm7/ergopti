--- tests/unit/gestures/engine/engine/test_review_lifecycle_rollback.lua

--- ==============================================================================
--- MODULE: Gesture Lifecycle Calls Made While A Rollback Releases
--- DESCRIPTION:
--- A native stop() or an action cleanup may call back into the module while a
--- start or a resume is still rolling back. These tests pin the switch and pause
--- state such a call reads, and the state the outer call publishes afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.gestures.engine.engine.lifecycle_harness")

--- Wraps one native method so that `inside` runs during its next call only.
local function during_next(object, name, inside)
	local original = object[name]
	object[name] = function(...)
		object[name] = original
		inside()
		return original(...)
	end
end

--- Pauses a start while its primer starts, and runs `inside` while the paused
--- rollback stops that primer.
local function during_paused_rollback(inside, verify)
	H.run({}, function(gestures, ctx)
		ctx.ctl.hooks.primer_start = function()
			during_next(ctx.primers[1], "stop", function() inside(gestures) end)
			gestures.suspend()
		end
		helpers.assert_eq(gestures.start(), false)
		verify(gestures)
	end)
end





-- ========================================
-- ========================================
-- ======= 1/ Paused Start Rollback =======
-- ========================================
-- ========================================

helpers.describe("a call made while a paused start rolls back", function()
	helpers.it("still reads the switch on", function()
		local seen
		during_paused_rollback(function(gestures) seen = gestures.is_enabled() end, function()
			helpers.assert_eq(seen, true)
		end)
	end)

	helpers.it("stays paused even after a resume made meanwhile", function()
		during_paused_rollback(function(gestures)
			helpers.assert_eq(gestures.resume(), true)
		end, function(gestures)
			helpers.assert_eq(gestures.is_suspended(), true)
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ Switch And Recovery =======
-- ======================================
-- ======================================

helpers.describe("a call made while a switch or a resume settles owners", function()
	helpers.it("keeps a switch-on recorded while a paused switched-off resume cleans up", function()
		H.run({ primer_new = "nil" }, function(gestures, ctx)
			helpers.assert_eq(gestures.enable_all(), false)
			gestures.suspend()
			during_next(ctx.actions, "force_cleanup", function()
				helpers.assert_eq(gestures.set_enabled_under_suspension(true), true)
			end)
			helpers.assert_eq(gestures.resume(), true)
			helpers.assert_eq(gestures.is_enabled(), true)
		end)
	end)

	helpers.it("reads the switch on while its start releases owners left by a nested call", function()
		H.run({}, function(gestures, ctx)
			local seen
			during_next(package.loaded["gestures.engine.engine"], "stop", function()
				helpers.assert_eq(gestures.start(), true)
				ctx.ctl.primer_stop = "false"
				helpers.assert_eq(gestures.stop(), false)
				ctx.ctl.primer_stop = nil
				during_next(ctx.primers[#ctx.primers], "stop", function() seen = gestures.is_enabled() end)
			end)
			helpers.assert_eq(gestures.enable_all(), true)
			helpers.assert_eq(seen, true)
		end)
	end)
end)
