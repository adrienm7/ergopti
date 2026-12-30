--- tests/unit/platform/input/keyboard_hook/ends/test_after_a_retired_capture.lua

--- ==============================================================================
--- MODULE: What A Retired Capture Leaves To The Next One
--- DESCRIPTION:
--- A refused change of keymap retires the capture, and the supervisor starts it
--- again. The new capture owes nothing of the old one's presses, and a CapsWord
--- session hears that its Caps Lock is gone.
---
--- ROOT CAUSE ENCODED:
--- The keys the engine had swallowed stayed so in the next capture, which lost
--- the first press of each, and a CapsWord session went on without its lock. Both
--- cases named so are RED on that code. Then the session heard of it, but the
--- desktop kept the Caps Lock the session had locked: every later letter came out
--- in capitals.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engine = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, S, B, CAPS_LOCK = 30, 31, 48, 58

--- The keymap changes under its own refresh, which retires the capture.
local function retire(s)
	s.map = 1
	s.hook.refresh_capture("qwerty", function() s.map = 2; return true end, function() return s.map == 1 end)
	assert_eq({ s.hook.isRunning(), s.hook.last_stop().reason }, { false, "capture_retired" })
end

--- Starts the hook again on an output of its own.
--- @return table written The keys written from now on.
local function restart(s)
	local written = {}
	s.device.down = {}
	s.start.onEmitRaw = function(code, value) written[#written + 1] = code .. ":" .. value; return true end
	s.start.outputBroker = require("platform.input.modifier_broker").controlled()
	assert_eq(s.hook.start(s.start), true)
	return written
end

helpers.describe("keyboard hook: after a retired capture", function()
	helpers.it("types the first press of a key the engine had swallowed", function()
		local engine = Engine.new({ process = function(_, code) if code == A then return {} end end },
			{ has_combinations = false })
		Dispatch.session({ engine = engine }, function(s)
			s.type({ A, 1 })
			s.hook.set_remapper(nil)
			retire(s)
			local written = restart(s)
			s.type({ A, 1 }, { A, 0 })
			assert_eq(written, { "30:1", "30:0" })
		end)
	end)

	--- Retires the capture of a session that locked Caps Lock.
	--- @param forgets boolean Whether the refresh starts the layout's state again.
	--- @param emit_unlock function Answers for the key that unlocks.
	--- @param check function Receives (session, desktop's Caps Lock, what the session was told).
	local function retire_locked(forgets, emit_unlock, check)
		Dispatch.session({}, function(s)
			local captured, desktop, lost, written = false, false, {}, 0
			s.on.layout.caps_locked = function() return captured end
			s.on.layout.process = function(base, code, value)
				if code == CAPS_LOCK and value == 1 then captured = not captured end
				return base(code, value)
			end
			local function emit()
				written = written + 1
				if written > 1 then
					local ok, outcome = emit_unlock(s)
					if ok ~= true then return ok, outcome end
				end
				desktop = not desktop
				return true
			end
			assert_eq(s.hook.lock_caps_for_word(emit, function(reason) lost[#lost + 1] = reason end), true)
			assert_eq(desktop, true)
			if forgets then captured = false end
			retire(s)
			check(s, desktop, lost)
		end)
	end

	helpers.it("unlocks the Caps Lock of a CapsWord session before its keyboard goes", function()
		for _, forgets in ipairs({ false, true }) do
			local open
			retire_locked(forgets, function(s) open = s.writer.is_open(); return true end, function(s, desktop, lost)
				assert_eq({ desktop, open }, { false, true }, "forgets " .. tostring(forgets))
				assert_eq({ s.hook.caps_word_lock_held(), lost }, { false, { "keyboard capture retired" } })
			end)
		end
	end)

	helpers.it("tells a CapsWord session once that its Caps Lock is gone, though the unlock was refused", function()
		retire_locked(false, function() return false, { kind = "refused" } end, function(s, _, lost)
			assert_eq({ s.hook.caps_word_lock_held(), lost }, { false, { "keyboard capture retired" } })
		end)
	end)
end)

helpers.describe("keyboard hook: what waited when the capture ended", function()
	helpers.it("repeats a taken press as its new consumer asked", function()
		local presses, repeats = 0, 0
		Dispatch.session({ start = { onConsume = function(detail)
			if detail.code ~= A then return nil end
			presses = presses + 1
			return { consume = true, hold_code = presses == 1 and S or nil,
				repeat_callback = function() repeats = repeats + 1; return true end }
		end } }, function(s)
			s.type({ A, 1 })
			retire(s)
			local written = restart(s)
			s.type({ A, 1 }, { A, 2 }, { A, 2 }, { A, 0 }, { B, 1 }, { B, 0 })
			assert_eq({ repeats, written }, { 2, { "48:1", "48:0" } })
		end)
	end)

	helpers.it("hands the layout nothing of a key that waited when the capture was stopped", function()
		Dispatch.session({ start = { onConsume = function(detail)
			return detail.code == B and { consume = true, repeat_callback = function() return true end } or nil
		end } }, function(s)
			s.hook.set_home_row(Dispatch.HOME_ROW)
			s.type({ B, 1 }, { A, 1 }, { B, 0 })
			s.hook.emergency_stop("unit")
			s.captures = {}
			s.hook.set_home_row(nil)
			assert_eq(s.captures, { "30:1" })
		end)
	end)
end)
