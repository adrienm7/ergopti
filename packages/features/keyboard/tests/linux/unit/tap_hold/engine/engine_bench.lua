--- tests/unit/keyboard/tap_hold/engine/engine_bench.lua

--- ==============================================================================
--- MODULE: Tap-Hold Engine Bench
--- DESCRIPTION:
--- An engine on a small layout of its own, the ports a test hands it, and what
--- several engine tests read of its answers.
--- ==============================================================================

local Engine = require("tap_hold.engine.engine")
local Fixture = require("tests.lua.keyboard.tap_hold_engine_fixture")

local M = { UP = Fixture.UP, DOWN = Fixture.DOWN, REPEAT = Fixture.REPEAT, spell = Fixture.spell, send = Fixture.send }

local TEXT = { [30] = "a", [48] = "b", [46] = "c", [57] = " " }
local PLAN = {
	A = { { keycode = 30, mods = { "shift" } } },
	B = { { keycode = 48, mods = { "shift" } } },
	["-"] = { { keycode = 12, mods = {} } },
}

--- An engine on `keys`, with `over`'s options replaced.
function M.engine(keys, over)
	local options = { keys = keys or {}, tap_min_ms = 50, lone_tap_max_ms = 0, one_shot_timeout_ms = 2000,
		key_text = function(code) return TEXT[code] end, plan_text = function(text) return PLAN[text] end,
		one_shot_result = function(text) if text == " " then return "-" end end }
	for name, value in pairs(over or {}) do options[name] = value end
	return Engine.new(options)
end

--- The hook's capture of the window a key is struck in: one token per key,
--- current until `port.current_now` says otherwise.
function M.capture(engine)
	local port = { tokens = {}, current_now = function() return true end }
	local installed = engine:set_roll_origin_capture(function(code, at_ms)
		local token = { code = code, at_ms = at_ms }
		port.tokens[#port.tokens + 1] = token
		return token
	end, function(token) return port.current_now(token) end)
	assert(installed, "the capture is refused")
	return port
end

--- The receipt of an event of the keyboard `name`.
function M.from(name)
	return { source = name, generation = 1, source_owner = name .. " keyboard", source_current = true }
end

--- "rows > tap/binding @code" per step of a journal.
function M.steps(journal)
	local out = {}
	for _, step in ipairs(journal or {}) do
		out[#out + 1] = M.spell(step.rows) .. (step.tap and " > " .. tostring(step.tap) .. "/" .. tostring(step.binding) or "")
			.. " @" .. tostring(step.origin and step.origin.code)
	end
	return out
end

return M
