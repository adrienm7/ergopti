--- tests/unit/shortcuts/engine/script_control/reentry/test_duplicate_native_events.lua

--- ==============================================================================
--- MODULE: Script Control Duplicate Native Events
--- DESCRIPTION:
--- A transition timer that fires again, or a remapper that answers twice while
--- the pause is still being carried out, changes nothing: one transition
--- settles once, and a late copy of it never calls the remapper back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

--- The native transition timer the last request armed.
local function transition_timer()
	for index = #hs.timer.__timers, 1, -1 do
		local timer = hs.timer.__timers[index]
		if timer.delay == 0 then return timer end
	end
	error("no transition timer was armed")
end

--- Runs `body` the first time the named operation is called.
local function once(desk, name, body)
	desk.hooks[name] = function()
		desk.hooks[name] = nil
		body()
	end
end

--- How many settled-transition records the log holds.
local function settled_records(desk)
	local n = 0
	for _, record in ipairs(desk.logs) do
		if record.text:find("transaction settled", 1, true) then n = n + 1 end
	end
	return n
end

helpers.describe("script control: duplicate native events", function()
	helpers.it("asks the remapper nothing when a finished timer fires again", function()
		Desk.run(function(desk)
			desk.start()
			desk.sc.pause_all()
			local timer = transition_timer()
			desk.turn()
			desk.answer(true, "paused")
			timer.fn()
			helpers.assert_eq(desk.count("remapper.pause"), 1)
			helpers.assert_eq(desk.sc.is_paused(), true)
		end)
	end)

	helpers.it("settles once when the timer fires again in the middle of the pause", function()
		Desk.run(function(desk)
			desk.start()
			desk.sync_callback = { ok = true, reason = "paused" }
			desk.sc.pause_all()
			local timer = transition_timer()
			once(desk, "keymap.pause", function() timer.fn() end)
			desk.turn()
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(settled_records(desk), 1, "one transition, one settled record")
		end)
	end)

	helpers.it("does not re-pause the remapper when the late copy of a resume fails", function()
		Desk.run(function(desk)
			desk.start()
			desk.pause()
			desk.sync_callback = { ok = true, reason = "resumed" }
			desk.sc.resume_all()
			local timer = transition_timer()
			once(desk, "keymap.resume", function()
				timer.fn()
				desk.fail["keymap.resume"] = "false"
			end)
			desk.turn()
			helpers.assert_eq(desk.count("remapper.pause"), 1, "only the pause asked for it")
		end)
	end)

	helpers.it("does not resume the remapper when the late copy of a pause fails", function()
		Desk.run(function(desk)
			desk.start()
			desk.sync_callback = { ok = true, reason = "paused" }
			desk.sc.pause_all()
			local timer = transition_timer()
			once(desk, "keymap.pause", function()
				timer.fn()
				desk.fail["keymap.pause"] = "false"
			end)
			desk.turn()
			helpers.assert_eq(desk.count("remapper.resume"), 0)
		end)
	end)

	helpers.it("ignores a second answer arriving while the pause is carried out", function()
		Desk.run(function(desk)
			desk.start()
			desk.sc.pause_all()
			desk.turn()
			once(desk, "keymap.pause", function() desk.answer(false, "second answer") end)
			desk.answer(true, "paused")
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(desk.shown(), "script_control.paused/warning", "no refusal is shown")
			helpers.assert_true(desk.fence ~= nil, "synthetic input stays closed")
		end)
	end)
end)
