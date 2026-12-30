--- tests/unit/platform/input/synthetic_input/test_one_shot_shift_nested.lua

--- ==============================================================================
--- MODULE: One-shot Shift Nested Press Tests
--- DESCRIPTION:
--- The clock and the live magic key are read while a press is decided. When the
--- same key is claimed during such a read, the press that was being decided is
--- held back like any repeat of the claimed one, so the character is typed once.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "keyboard.adapters.one_shot_shift", "keyboard.engine.capsword_output",
	"platform.input.synthetic_input" }
local PERIOD, SHIFT = 47, 2
local EVENTS = { rawFlagMasks = { shift = SHIFT }, properties = { keyboardEventAutorepeat = 8 } }

--- A physical key-down of the period key.
local function period_event()
	return {
		getFlags = function() return {} end,
		rawFlags = function() return 0 end,
		getCharacters = function() return "." end,
		getProperty = function() return 0 end,
	}
end

--- Builds an adapter whose port `name` runs `during(adapter)` at its first read.
local function pressing_during(name, during)
	local emitted, consumed = {}, nil
	helpers.with_stub_scope(MODULES, function()
		package.loaded["keyboard.engine.capsword_output"] = { report = function() end }
		package.loaded["platform.input.synthetic_input"] = {}
		local adapter
		local armed = false
		local answers = { now = 10, magic = "★" }
		local deps = {
			data = { results = { { char = ".", result = " :" } }, magic_key_result = "!" }, event = EVENTS,
			translate = function(_, flags) return (flags & SHIFT) ~= 0 and ":" or "." end,
			emit = function(text) emitted[#emitted + 1] = text; return true end,
		}
		for port, answer in pairs(answers) do
			deps[port] = function()
				if armed and port == name then armed = false; during(adapter) end
				return answer
			end
		end
		adapter = helpers.load_with_stubs("keyboard.adapters.one_shot_shift", { eventtap = { event = EVENTS } }).new(deps)
		adapter.arm(2)
		armed = true
		consumed = adapter.key_down(period_event(), PERIOD)
		adapter.finish(true)
	end)
	return consumed, emitted
end

helpers.describe("one-shot Shift: a press claimed while it is decided (one-shot-nested)", function()
	for _, name in ipairs({ "now", "magic" }) do
		helpers.it("holds the press back when its key was claimed during the read of " .. name, function()
			local inner
			local consumed, emitted = pressing_during(name, function(adapter)
				inner = adapter.key_down(period_event(), PERIOD)
				adapter.finish(true)
			end)
			helpers.assert_eq({ inner, consumed }, { true, true }, "neither press reaches the application")
			helpers.assert_eq(emitted, { " :" }, "the result is typed once")
		end)
	end
end)
