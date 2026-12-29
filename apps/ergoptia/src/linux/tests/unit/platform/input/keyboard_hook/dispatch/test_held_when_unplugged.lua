--- tests/unit/platform/input/keyboard_hook/dispatch/test_held_when_unplugged.lua

--- ==============================================================================
--- MODULE: A Taken Press Ends With Its Keyboard
--- DESCRIPTION:
--- A consumer may hold a key on the wire in a press's place, or take Caps Lock as
--- a modifier of its own. A keyboard that leaves can never lift them: they end as
--- it leaves, whether its reading failed or it is no longer listed.
---
--- ROOT CAUSE ENCODED:
--- The keys of a departed keyboard were dropped without telling who had taken
--- them. The modifier stayed held for every other keyboard until the same key
--- was pressed and lifted again. Each case below is RED on that code.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")

local assert_eq = helpers.assert_eq
local J, E, S, CAPS_LOCK = 36, 18, 31, 58
local FIRST, SECOND = Dispatch.KEYBOARD, Dispatch.SECOND

--- Runs a session with two keyboards, where J is held as E and Caps Lock as a modifier.
local function taken(body)
	local told = {}
	local function owned(hold)
		return { consume = true, hold_code = hold, repeat_callback = function() return true end,
			release_callback = function(detail) told[#told + 1] = detail.code end }
	end
	Dispatch.session({ keyboards = { FIRST, SECOND }, start = {
		onConsume = function(detail) return detail.code == J and owned(E) or nil end,
		onHeldModifierKey = function(detail) return detail.code == CAPS_LOCK and owned() or nil end,
	} }, function(s) body(s, told) end)
end

local DEPARTURES = {
	["its reading failed"] = function(s) s.queue(Dispatch.KEYBOARD_SLOT, { fatal = "unplugged" }); s.hook.pump() end,
	["it is no longer listed"] = function(s)
		s.keyboards = { SECOND }
		for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end
	end,
}

helpers.describe("keyboard hook: a keyboard that leaves with a taken key down", function()
	helpers.it("ends the press for its owner, once", function()
		for name, leaves in pairs(DEPARTURES) do
			for key, wire in pairs({ [J] = { "18:1", "18:0" }, [CAPS_LOCK] = {} }) do
				taken(function(s, told)
					s.type({ key, 1 })
					leaves(s)
					assert_eq({ told, s.wire, s.hook.isRunning() }, { { key }, wire, true }, name .. ", key " .. key)
				end)
			end
		end
	end)

	helpers.it("leaves alone what is held on the other one", function()
		for name, leaves in pairs(DEPARTURES) do
			taken(function(s, told)
				s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, J, 1 })
				s.hook.pump()
				leaves(s)
				assert_eq({ told, s.hook.held_forwarded_keys() }, { {}, { E } }, name)
				s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, J, 0 }, { Dispatch.EV_KEY, S, 1 })
				s.hook.pump()
				assert_eq({ told, s.wire }, { { J }, { "18:1", "18:0", "31:1" } }, name)
			end)
		end
	end)

	helpers.it("is over for the capture that its owner ends or starts again", function()
		for name, again in pairs({ ended = false, ["started again"] = true }) do
			local session
			Dispatch.session({ keyboards = { FIRST, SECOND }, start = { onHeldModifierKey = function(detail)
				return detail.code == CAPS_LOCK and { consume = true, repeat_callback = function() return true end,
					release_callback = function()
						session.hook.stop()
						if again then session.keyboards = { SECOND }; session.hook.start(session.start) end
					end } or nil
			end } }, function(s)
				session = s
				s.type({ CAPS_LOCK, 1 })
				DEPARTURES["its reading failed"](s)
				assert_eq({ s.hook.isRunning(), s.hook.isRecovering() }, { again, false }, name)
			end)
		end
	end)

	helpers.it("names the output's failure when the key in its place cannot go up", function()
		taken(function(s, told)
			s.type({ J, 1 })
			s.refuse = function() return true end
			DEPARTURES["its reading failed"](s)
			assert_eq({ told, s.hook.isRunning() }, { {}, false })
		end)
	end)
end)
