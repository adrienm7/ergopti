--- tests/unit/platform/input/keyboard_hook/state/test_recovered_state.lua

--- ==============================================================================
--- MODULE: The Hook's Own State After A Lost Queue
--- DESCRIPTION:
--- Two keyboards, an engine and a capture without the grab each come back from a
--- lost queue with what is really held: a modifier read once, a key known as
--- forwarded, no key taken for good, and a refusal that ends the capture.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, S, SHIFT = 30, 31, 42
local LOST, REPORT = { Dispatch.EV_SYN, 3, 0 }, { Dispatch.EV_SYN, 0, 0 }

--- Loses and recovers the first keyboard's queue while `down` is really held.
--- @param down table Slot to the list of its codes.
local function recover(s, down)
	for slot, codes in pairs(down) do
		s.device.down[slot] = {}
		for _, code in ipairs(codes) do s.device.down[slot][code] = true end
	end
	s.captures = {}
	s.keyboard(LOST, REPORT)
end

helpers.describe("keyboard hook: recovering beside another keyboard", function()
	helpers.it("reads a modifier both hold once, and each letter", function()
		Dispatch.session({ keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, function(s)
			recover(s, { [Dispatch.KEYBOARD_SLOT] = { SHIFT, A }, [Dispatch.SECOND_SLOT] = { SHIFT, S } })
			assert_eq(s.captures, { "42:1", "30:1", "31:1" })
			assert_eq(s.hook.held_forwarded_keys(), { A, S })
			assert_eq(s.hook.held_text_modifier_codes(), { SHIFT })
			assert_eq(s.hook.isRunning(), true)
		end)
	end)

	helpers.it("reads the modifier before every letter, then the letters in order", function()
		for _, modifier in ipairs({ SHIFT, 54, 100 }) do
			Dispatch.session(nil, function(s)
				local down, expected = { modifier }, { modifier .. ":1" }
				for code = 16, 25 do down[#down + 1] = code; expected[#expected + 1] = code .. ":1" end
				for code = 44, 50 do down[#down + 1] = code; expected[#expected + 1] = code .. ":1" end
				recover(s, { [Dispatch.KEYBOARD_SLOT] = down })
				assert_eq(s.captures, expected, "modifier " .. modifier)
			end)
		end
	end)

	helpers.it("times a key both hold from the first keyboard on, whichever key it is", function()
		for code = 16, 25 do
			Dispatch.session({ keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, function(s)
				-- Time passes between two readings of the clock.
				require("core.logger.engine.monotonic").now_ms = function() s.now = s.now + 1; return s.now end
				recover(s, { [Dispatch.KEYBOARD_SLOT] = { code }, [Dispatch.SECOND_SLOT] = { code } })
				require("core.logger.engine.monotonic").now_ms = function() return s.now end
				s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, code, 0 })
				s.type({ code, 0 })
				local held = {}
				for _, hold in ipairs(s.holds) do held[hold[3]] = hold[2] end
				assert_eq({ #s.holds, held[Dispatch.KEYBOARD] - held[Dispatch.SECOND] }, { 2, 1 }, "key " .. code)
			end)
		end
	end)

	-- The held keys come from a table without an order of its own, so each round
	-- holds another run of keys: one of them alone could be read in order by luck.
	helpers.it("reads them in order whichever keys are held", function()
		Dispatch.session(nil, function(s)
			for first = 2, 28 do
				for last = first + 3, 28 do
					local down, expected = { SHIFT }, { SHIFT .. ":1" }
					for code = first, last do down[#down + 1] = code; expected[#expected + 1] = code .. ":1" end
					recover(s, { [Dispatch.KEYBOARD_SLOT] = down })
					assert_eq(s.captures, expected, ("keys %d to %d"):format(first, last))
				end
			end
		end)
	end)
end)

helpers.describe("keyboard hook: recovering without the grab", function()
	helpers.it("knows the held modifier, and forwards nothing", function()
		Dispatch.session({ observe = true }, function(s)
			recover(s, { [Dispatch.KEYBOARD_SLOT] = { SHIFT, S } })
			assert_eq({ s.wire, s.hook.held_forwarded_keys(), s.hook.held_text_modifiers() }, { {}, {}, { "shift" } })
			s.type({ A, 1 })
			assert_eq(s.first(s.chars), { "A" })
		end)
	end)

	helpers.it("ends when the held keys changed while they were read", function()
		Dispatch.session({ observe = true }, function(s)
			s.on.reader.pressed_keys_current = function() return false end
			recover(s, { [Dispatch.KEYBOARD_SLOT] = { SHIFT } })
			assert_eq(s.hook.isRunning(), false)
			helpers.assert_contains(s.hook.last_stop().detail, "held source query revoked")
		end)
	end)
end)

helpers.describe("keyboard hook: recovering an engine", function()
	local function taking(extra)
		local answers = { process = function(_, code) return code == A and {} or nil end, handles = function(_, code) return code == A end }
		for name, answer in pairs(extra or {}) do answers[name] = answer end
		return Engines.new(answers)
	end

	helpers.it("frees a key the engine had taken and that went up unseen", function()
		Dispatch.session({ engine = taking() }, function(s)
			s.type({ A, 1 })
			recover(s, { [Dispatch.KEYBOARD_SLOT] = {} })
			assert_eq(s.hook.set_remapper(nil), true)
			s.type({ A, 1 }, { A, 0 })
			assert_eq(s.wire, { "30:1", "30:0" }, "its next press is typed")
		end)
	end)

	helpers.it("ends when the engine cannot let its keys go", function()
		local refuse = false
		Dispatch.session({ engine = taking({ ack_retirement = function() return not refuse end }) }, function(s)
			refuse = true
			recover(s, { [Dispatch.KEYBOARD_SLOT] = {} })
			assert_eq(s.hook.isRunning(), false)
			refuse = false
		end)
	end)
end)

helpers.describe("keyboard hook: arming from an action", function()
	--- What both arms answer, from outside any callback.
	local function answers(hook)
		return { { hook.arm_action_one_shot() }, { hook.arm_action_sticky({ SHIFT }) } }
	end

	helpers.it("says that no engine works without the grab, or once stopped", function()
		for _, observe in ipairs({ true, false }) do
			Dispatch.session({ engine = Engines.new({}), observe = observe }, function(s)
				s.type({ S, 1 })
				if not observe then s.hook.stop() end
				for _, answer in ipairs(answers(s.hook)) do assert_eq(answer, { false, "no tap-hold engine is installed" }) end
			end)
		end
	end)

	helpers.it("says that the engine's time is unknown before the first key", function()
		Dispatch.session({ engine = Engines.new({}) }, function(s)
			for _, answer in ipairs(answers(s.hook)) do
				assert_eq(answer, { false, "no keyboard event has set the engine clock yet" })
			end
		end)
	end)

	helpers.it("times a press by its kernel stamp, however small", function()
		local at
		Dispatch.session({ engine = Engines.new({ process = function(_, _, _, at_ms) at = at_ms end }) }, function(s)
			s.type({ S, 1, 1 })
			assert_eq(at, 0.001)
			s.type({ S, 0, 0 })
			assert_eq(at, s.now, "an unstamped one is timed when it is read")
		end)
	end)
end)
