--- tests/unit/gestures/engine/engine/test_recognizer_commit.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — Swipes Committed At The Lift
--- DESCRIPTION:
--- The slot a finished swipe resolves to (its own, its dominant direction, the
--- horizontal axis slot), the sign handed to an axis action, incremental counts,
--- and every verdict a dispatcher can give.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand = Rig.hand
local eq = helpers.assert_eq

--- Swipes a hand inside the stability window, so only the lift can fire.
local function swipe(r, fingers, dx, dy, at)
	at = at or 10
	r.frame(at, hand(fingers))
	r.frame(at + 0.015625, hand(fingers, dx, dy))
	r.lift(at + 0.03125)
end

local function run(options, fingers, dx, dy, check)
	Rig.with(options, function(r)
		swipe(r, fingers, dx, dy)
		check(r)
	end)
end

local ALL = {}
for _, d in ipairs({ "left", "right", "up", "down", "left_up", "right_up", "left_down", "right_down" }) do
	ALL["swipe_3_" .. d] = d
end

helpers.describe("gestures recognizer: swipe directions", function()

	for dir, travel in pairs({ right = { 10, 0 }, left = { -10, 0 }, down = { 0, 10 }, up = { 0, -10 },
		right_down = { 10, 10 }, right_up = { 10, -10 }, left_down = { -10, 10 }, left_up = { -10, -10 } }) do
		helpers.it("a " .. dir .. " swipe runs its slot and signs the axis action", function()
			local forward = ({ right = true, down = true, right_down = true, right_up = true })[dir] == true
			run({ ga = ALL, single = function() return false end }, 3, travel[1], travel[2], function(r)
				eq(#r.fired, 2)
				eq(r.fired[1][3], "swipe_3_" .. dir)
				eq(r.fired[2][1], "axis")
				eq(r.fired[2][2], dir)
				eq(r.fired[2][3], forward)
			end)
		end)
	end

	helpers.it("says what it resolved and what it fired", function()
		run({ ga = ALL }, 3, 10, 0, function(r)
			eq(r.logged("debug", "commitGesture: computeDir → horiz (lockedDir=horiz)"), 1)
			eq(r.logged("debug", "commitGesture: slotForDir(3, horiz, 10.00, 0.00) → swipe_3_right"), 1)
			eq(r.logged("debug", "commitGesture: slot=swipe_3_right action=right mode=x1 sensitivity=20.00"), 1)
			eq(r.logged("info", "commitGesture x1: dir=horiz slot=swipe_3_right sd=10.00 sign=1 "
				.. "prevLiveSlot=nil prevLiveSign=nil SWIPE_MIN=1.50"), 1)
			eq(r.logged("debug", "Gesture dispatched: slot=swipe_3_right action=right."), 1)
			eq(r.logged("info", "COMMIT X1 FIRE slot=swipe_3_right action=right sign=1 sd=10.00 "
				.. "(prevLiveSlot=nil prevLiveSign=nil)"), 1)
			eq(r.logged("debug", "rejected"), 0)
		end)
	end)

	helpers.it("signs a leftward swipe negative", function()
		run({ ga = ALL }, 3, -10, 0, function(r)
			eq(r.logged("info", "sd=-10.00 sign=-1"), 1)
		end)
	end)

	helpers.it("reads a configured sensitivity before the manifest default", function()
		run({ ga = ALL, sensitivities = { swipe_3_right = 7 } }, 3, 10, 0, function(r)
			eq(r.logged("debug", "mode=x1 sensitivity=7.00"), 1)
			eq(#r.defaults_read, 0)
		end)
		run({ ga = ALL }, 3, 10, 0, function(r)
			eq(r.defaults_read[1], "gestures.sensitivities.swipe_3_right")
		end)
	end)

	helpers.it("drops a swipe that left the axis it locked on", function()
		Rig.with({ ga = ALL }, function(r)
			r.frame(10, hand(3))
			r.frame(10.015625, hand(3, 2, 0))
			r.frame(10.03125, hand(3, 2, 20))
			r.lift(10.046875)
			eq(#r.fired, 0)
			eq(r.logged("debug", "commitGesture: dir=vert does not match gesture lockedDir=horiz — skipping commit"), 1)
		end)
	end)

	helpers.it("says when the direction locks, once", function()
		run({}, 3, 10, 0, function(r)
			eq(r.logged("info", "LOCKED DIR=horiz (dx=10.00 dy=0.00 maxFingers=3)"), 1)
		end)
		run({}, 3, 1, 0, function(r) eq(r.logged("info", "LOCKED DIR="), 0) end)
	end)

end)

helpers.describe("gestures recognizer: unbound slots", function()

	local function skipped(slot, action)
		return "commitGesture: slot=" .. slot .. " action=" .. action .. " — skip"
	end

	for label, case in pairs({
		horizontal = { 10, 0, "swipe_3_right" },
		vertical = { 0, -10, "swipe_3_up" },
		diagonal = { 10, 10, "swipe_3_right_down" },
	}) do
		helpers.it("an unbound " .. label .. " swipe says which slot is empty", function()
			run({}, 3, case[1], case[2], function(r)
				eq(#r.fired, 0)
				eq(r.logged("debug", skipped(case[3], "none")), 1)
				eq(r.logged("debug", "answers"), 0)
			end)
		end)
	end

	helpers.it("a two-finger diagonal has no axis slot to fall back on", function()
		run({}, 2, -10, 10, function(r)
			eq(#r.fired, 0)
			eq(r.logged("debug", skipped("swipe_2_left_down", "none")), 1)
		end)
	end)

	helpers.it("a slot with no binding at all is skipped", function()
		Rig.with({}, function(r)
			r.state.ga.swipe_3_up = nil
			swipe(r, 3, 0, -10)
			eq(#r.fired, 0)
			eq(r.logged("debug", "commitGesture: action missing for slot swipe_3_up — skip"), 1)
		end)
	end)

	for _, case in ipairs({
		{ 10, 10, "right", "a 45 degree tie goes horizontal" },
		{ 8, 10, "down", "a mostly vertical diagonal goes vertical" },
	}) do
		helpers.it("an unbound diagonal: " .. case[4], function()
			run({ ga = { swipe_3_right = "right", swipe_3_down = "down" } }, 3, case[1], case[2], function(r)
				eq(r.actions_fired(), case[3])
				eq(r.logged("debug", "swipe_3_right_down is unbound: its dominant direction swipe_3_"
					.. case[3] .. " answers."), 2)
				eq(r.logged("info", "slot=swipe_3_" .. case[3] .. " sd=10.00"), 1)
			end)
		end)
	end

	helpers.it("a bound diagonal keeps its own slot", function()
		run({ ga = { swipe_3_right = "right", swipe_3_right_down = "diag" } }, 3, 10, 10, function(r)
			eq(r.actions_fired(), "diag")
			eq(r.logged("debug", "answers"), 0)
		end)
	end)

	for fingers, axis in pairs({ [3] = 3, [4] = 4, [5] = 5, [6] = 5 }) do
		helpers.it(fingers .. " fingers fall back on the axis slot of " .. axis, function()
			local slot = "swipe_" .. axis .. "_horiz"
			run({ ga = { [slot] = "axis" } }, fingers, -10, 0, function(r)
				eq(r.actions_fired(), "axis")
				eq(r.fired[1][3], slot)
				eq(r.logged("debug", "swipe_" .. fingers .. "_left is unbound: the horizontal axis slot "
					.. slot .. " answers."), 2, "said while moving and at the lift")
			end)
		end)
	end

end)

helpers.describe("gestures recognizer: dispatch verdicts", function()

	local function refuse() return false end

	helpers.it("an accepted axis action counts as fired", function()
		run({ ga = ALL, single = refuse }, 3, 10, 0, function(r)
			eq(r.logged("debug", "Gesture dispatched: slot=swipe_3_right action=right."), 1)
			eq(r.logged("info", "COMMIT X1 FIRE"), 1)
			eq(r.logged("warn", "refused"), 0)
		end)
	end)

	helpers.it("both refusals are warned and nothing is counted", function()
		run({ ga = ALL, single = refuse, axis = refuse }, 3, 10, 0, function(r)
			eq(r.logged("warn", "Gesture action dispatch refused (slot=swipe_3_right, action=right, "
				.. "single=false, axis=false)."), 1)
			eq(r.logged("info", "COMMIT X1 FIRE"), 0)
			eq(r.logged("debug", "Gesture dispatched"), 0)
		end)
	end)

	helpers.it("an invalid single verdict never reaches the axis dispatcher", function()
		run({ ga = ALL, single = function() return "yes" end }, 3, 10, 0, function(r)
			eq(#r.fired, 1)
			eq(r.logged("error", "Gesture action 'right' execute_single returned an invalid verdict: yes."), 1)
			eq(r.logged("info", "COMMIT X1 FIRE"), 0)
		end)
	end)

	helpers.it("an invalid axis verdict is not a refusal", function()
		run({ ga = ALL, single = refuse, axis = function() return 1 end }, 3, 10, 0, function(r)
			eq(r.logged("error", "Gesture action 'right' execute_axis returned an invalid verdict: 1."), 1)
			eq(r.logged("warn", "refused"), 0)
			eq(r.logged("info", "COMMIT X1 FIRE"), 0)
		end)
	end)

	helpers.it("a swipe macOS uses is left to macOS", function()
		local asked = {}
		run({ ga = ALL, system_held = function(slot) asked[#asked + 1] = slot; return true end }, 3, 10, 0,
			function(r)
				eq(#r.fired, 0)
				eq(asked[1], "swipe_3_right")
				eq(r.logged("debug", "Gesture swipe_3_right -> right held back: macOS uses this gesture."), 1)
			end)
	end)

	helpers.it("an AI swipe stays quiet while the AI is off", function()
		run({ ga = { swipe_3_right = "llm_ask" } }, 3, 10, 0, function(r)
			eq(#r.fired, 0)
			eq(r.logged("debug", "Gesture swipe_3_right -> llm_ask held back: the AI is off."), 1)
		end)
	end)

end)

helpers.describe("gestures recognizer: incremental counts at the lift", function()

	local function options(extra)
		local o = { ga = { swipe_3_right = "step" }, modes = { swipe_3_right = "incremental" },
			sensitivities = { swipe_3_right = 10 } }
		for k, v in pairs(extra or {}) do o[k] = v end
		return o
	end

	helpers.it("fires one action per step travelled", function()
		run(options(), 3, 15, 0, function(r)
			eq(r.actions_fired(), "step,step")
			eq(r.logged("info", "commitGesture INCREMENTAL: sd=15.00 targetSteps=2 prevSteps=0 diff=2"), 1)
			eq(r.logged("info", "COMMIT INCREMENTAL FIRE slot=swipe_3_right action=step requested=2 fired=2"), 1)
			eq(r.logged("info", "COMMIT X1"), 0)
		end)
	end)

	helpers.it("stops at the first refusal and reports what ran", function()
		local calls = 0
		run(options({ single = function() calls = calls + 1; return calls < 2 end,
			axis = function() return false end }), 3, 25, 0, function(r)
			eq(r.logged("info", "requested=3 fired=1"), 1)
		end)
	end)

	helpers.it("reports no fire when nothing is accepted", function()
		run(options({ single = function() return false end, axis = function() return false end }), 3, 15, 0,
			function(r) eq(r.logged("info", "COMMIT INCREMENTAL FIRE"), 0) end)
	end)

	helpers.it("accepts a hundred actions in one frame", function()
		run(options({ sensitivities = { swipe_3_right = 1 } }), 3, 100, 0, function(r)
			eq(#r.fired, 100)
			eq(r.logged("error", "incremental actions"), 0)
		end)
	end)

	helpers.it("refuses a hundred and one, and treats the lift as an aborted gesture", function()
		Rig.with(options({ sensitivities = { swipe_3_right = 1 } }), function(r)
			swipe(r, 3, 101, 0)
			eq(#r.fired, 0)
			eq(r.logged("error", "Gesture 'swipe_3_right' requested 101 incremental actions in one frame; "
				.. "gesture aborted."), 1)
			eq(r.logged("info", "commitGesture INCREMENTAL"), 0)
			swipe(r, 3, 15, 0, 10.0625)
			eq(#r.fired, 0, "the aborted pair arms the scroll guard")
			eq(r.logged("debug", "rejected by scroll guard"), 1)
		end)
	end)

	helpers.it("projects a diagonal on its own axis", function()
		for _, case in ipairs({ { "swipe_3_right_up", 10, -10, true }, { "swipe_3_left_down", -10, 10, false } }) do
			run({ ga = { [case[1]] = "d" }, modes = { [case[1]] = "incremental" },
				sensitivities = { [case[1]] = 10 }, single = function() return false end }, 3, case[2], case[3],
				function(r)
					eq(r.logged("info", "targetSteps=2 prevSteps=0 diff=2"), 1)
					eq(r.fired[2][3], case[4])
				end)
		end
	end)

end)
