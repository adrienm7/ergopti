--- tests/unit/platform/input/keyboard_hook/state/test_plain_engine_upkeep.lua

--- ==============================================================================
--- MODULE: Tap-Holds Without Key Combinations Survive The Capture's Upkeep
--- DESCRIPTION:
--- An engine with key combinations carries a private owner the hook renews when
--- it reads the keyboard again. The plain engine, installed when no pair and no
--- roll is configured, never had one: asking for its owner refused every
--- recovery, so a dialog, a lost queue or a changed keymap gave the keyboard
--- back to the desktop.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.core.input_owner_fixture")

local A, CAPS, DOWN, UP = 30, 58, 1, 0
local EV_SYN, SYN_DROPPED, SYN_REPORT = 0, 3, 0

--- A capture double whose keymap can be replaced, as the live one.
--- @return table capture, function load_map
local function replaceable_keymap()
	local map = {}
	return {
		is_ready = function() return true end,
		reset_state = function() return true end,
		modifier_role = function(code) return require("platform.input.evdev_codes").MODIFIER_OF[code] end,
		caps_locked = function() return false end,
		restore_compose = function() return true end,
		peek_text = function() return nil end,
		process = function() return nil end,
		inverse_table = function() return {}, {}, map end,
		inverse_current = function(held) return rawequal(held, map) end,
	}, function() map = {} end
end

-- Both kinds of engine: { name, install(s) }.
local ENGINES = {
	{ "with key combinations", function() end },
	{ "without them", function(s) assert(s.hook.set_remapper(s.base, function() end)) end },
}

--- Checks that CapsLock is still Ctrl through the engine.
local function assert_engine_works(s, message)
	helpers.assert_true(s.hook.isRunning(), message .. ": " .. tostring((s.hook.last_stop() or {}).detail))
	for index = #s.rows, 1, -1 do s.rows[index] = nil end
	s.edge("a", CAPS, DOWN, 1000)
	s.edge("a", A, DOWN, 1400)
	s.edge("a", A, UP, 1410)
	s.edge("a", CAPS, UP, 1500)
	helpers.assert_eq(s.rows, { { 29, 1 }, { A, 1 }, { A, 0 }, { 29, 0 } }, message)
end

--- Runs a case for each engine, with and without a capture publisher.
local function for_each_engine(options, body)
	for _, engine in ipairs(ENGINES) do
		for _, managed in ipairs({ true, false }) do
			local selected = { on_capture_reacquired = managed and function() return true end or nil }
			for name, value in pairs(options()) do selected[name] = value end
			Session.with_session(selected, function(s)
				engine[2](s)
				body(s, engine[1] .. (managed and "" or ", unmanaged"))
			end)
		end
	end
end

helpers.describe("keyboard hook: an engine without key combinations", function()

	helpers.it("(plain-engine-recovery) keeps the keyboard after a lost queue", function()
		for_each_engine(function() return { position_bits = true } end, function(s, message)
			s.event("a", EV_SYN, SYN_DROPPED, 0, 10)
			s.event("a", EV_SYN, SYN_REPORT, 0, 20)
			assert_engine_works(s, message)
		end)
	end)

	helpers.it("(plain-engine-recovery) takes the keyboard back after a dialog", function()
		for_each_engine(function() return { position_bits = true } end, function(s, message)
			helpers.assert_eq(s.hook.while_released(function() return "answer" end), "answer")
			assert_engine_works(s, message)
		end)
	end)

	helpers.it("(plain-engine-recovery) keeps the keyboard when the keymap changes", function()
		local load_map
		for_each_engine(function()
			local capture
			capture, load_map = replaceable_keymap()
			return { capture = capture }
		end, function(s, message)
			local applied = s.hook.refresh_capture("azerty", function()
				load_map()
				return s.hook.set_layout("azerty")
			end, function() return true end)
			helpers.assert_eq(applied, true, message .. ": the new keymap is applied")
			assert_engine_works(s, message)
		end)
	end)

end)
