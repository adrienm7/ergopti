--- tests/unit/keyboard/combination_engine_fixture.lua

--- ==============================================================================
--- MODULE: Ordered Pair Engine Fixture
--- DESCRIPTION:
--- Builds the pair engine over the real tap-hold engine, with configured pairs
--- and the proofs a real owner would issue held in plain fields, so that a test
--- withdraws one proof and reads what the keyboard then sends. No device, no
--- timer and no configuration file is involved.
--- ==============================================================================

local Engine = require("tap_hold.engine.engine")

local M = {}

local PAIR_MODULE = "keyboard.engine.keys.combination_engine"
local SETTINGS_MODULE = "shortcuts.engine.key_combinations"
local AI_MODULE = "ai.engine.prediction.engine"
local HOLD_SECONDS = 0.3

M.GENERATION = 7
M.SOURCE = "kbd"
M.CODES = Engine.KEY_CODES

--- The usual tap-hold of the first key: Enter on a tap, Ctrl on a hold.
function M.caps_lock()
	return { tap_action = "enter", hold_modifier = "ctrl", time_activation_seconds = HOLD_SECONDS }
end

--- The receipt of an event read from a real keyboard.
function M.receipt(source, generation)
	return { ready = true, physical = true, source = source or M.SOURCE, generation = generation or M.GENERATION }
end

--- Output rows as "code:value" words, "pass" when the event goes out unchanged.
function M.text(rows)
	if rows == nil then return "pass" end
	local words = {}
	for _, row in ipairs(rows) do words[#words + 1] = row.code .. ":" .. row.value end
	return table.concat(words, " ")
end

--- Options a configured owner gives the pair engine; `state` holds the proofs.
function M.options(state, spec)
	local keys = spec.keys or { "caps_lock", "tab", "left_shift", "space", "escape", "delete" }
	local thresholds = {}
	for _, key in ipairs(keys) do thresholds[key] = 300 end
	local function proof(field)
		return function()
			if state[field] == nil then return nil end
			return function() return state[field] end
		end
	end
	return { keys = keys, thresholds = thresholds, tap_min_ms = 0, revision = 1, enabled = spec.enabled ~= false,
		taps = spec.taps, holds = spec.holds, chords = spec.chords, chord_settings = spec.chord_settings,
		capture = spec.capture or proof("runtime"), capture_action = spec.capture_action or proof("action"),
		capture_chord = proof("chord") }
end

--- The port that remembers the original press of a buffered or rolled key.
function M.buffered_ports(state)
	state.tokens, state.token_current = {}, true
	return {
		capture_buffered_input = function(_, code, at_ms)
			if state.on_capture then state.on_capture(code, at_ms) end
			local token = { code = code, at_ms = at_ms }
			state.tokens[#state.tokens + 1] = token
			return token
		end,
		buffered_input_current = function() return state.token_current end,
		buffered_input_view = function() return { source = M.SOURCE, physical_generation = M.GENERATION } end,
	}
end

--- The proofs a roll needs before its keys are replayed.
function M.roll_ports(state)
	state.roll_current, state.roll_sealed = true, true
	local function proof()
		return { current = function() return state.roll_current end, sealed = function() return state.roll_sealed end }
	end
	return { capture_runtime = proof, capture_tap = proof, current = function() return true end }
end

local Session = {}
Session.__index = Session

--- Sends one event and returns its output as text, its action and its frame.
function Session:send(key, value, at_ms, source, generation)
	local code = M.CODES[key] or key
	local rows, action, binding, frame = self.native:process(code, value, at_ms, M.receipt(source, generation))
	return M.text(rows), action, frame, binding
end

--- Sends one event and acknowledges its frame, as the hook does once written.
function Session:settle(key, value, at_ms, source, generation)
	local text, action, frame, binding = self:send(key, value, at_ms, source, generation)
	if frame then assert(frame.ack(true) == true, "the frame must be acknowledged") end
	return text, action, frame, binding
end

--- Builds a session.
--- @param spec table Pairs, tap-holds and ports, see the fields read below;
---   `engine` holds further options of the tap-hold engine.
--- @return table session
function M.new(spec)
	local state = setmetatable({ runtime = true, action = true, chord = true }, Session)
	local engine = { keys = spec.tap_holds or { caps_lock = M.caps_lock() }, roll_keys = spec.roll_keys,
		nav_layer = spec.nav_layer, tap_min_ms = 0, lone_tap_max_ms = 0, one_shot_timeout_ms = 1000 }
	for name, value in pairs(spec.engine or {}) do engine[name] = value end
	state.base = Engine.new(engine)
	state.options = M.options(state, spec)
	state.buffered = spec.buffered and M.buffered_ports(state) or nil
	state.rolls = spec.roll and M.roll_ports(state) or nil
	state.module = spec.module or require(PAIR_MODULE)
	state.native = state.module.new(state.base, state.options, state.buffered, spec.projection, state.rolls)
	return state
end

--- Runs `body` with the AI switch under the test's control.
function M.with_ai(enabled, body)
	local previous = package.loaded[AI_MODULE]
	local switch = { enabled = enabled }
	package.loaded[AI_MODULE] = { is_enabled = function() return switch.enabled end }
	local ok, failure = pcall(body, switch)
	package.loaded[AI_MODULE] = previous
	if not ok then error(failure, 0) end
end

--- Runs `body` with a pair engine whose simultaneous settings are the test's to
--- withdraw. Only the owner that read a configuration file issues that proof.
function M.with_chord_settings(body)
	local helpers = require("tests.helpers")
	local previous = package.loaded[SETTINGS_MODULE]
	local settings = { current = true }
	local owner = { buffered_settings_current = function() return settings.current end }
	local module = helpers.load_module_with_dependency(PAIR_MODULE, SETTINGS_MODULE, owner)
	package.loaded[SETTINGS_MODULE] = owner
	local ok, failure = pcall(body, module, settings)
	package.loaded[SETTINGS_MODULE] = previous
	if not ok then error(failure, 0) end
end

return M
