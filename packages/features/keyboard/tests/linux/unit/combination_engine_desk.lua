--- tests/unit/keyboard/combination_engine_desk.lua

--- ==============================================================================
--- MODULE: Desk For The Pair Engine's Tests
--- DESCRIPTION:
--- The pair engine over the real tap-hold engine, with a hook stand-in whose
--- answers a test changes: which window is in front, which keys are still down,
--- whether the settings and the generation are still the ones captured.
---
--- FEATURES & RATIONALE:
--- 1. Every kept press is a token of its own, so a test tells whose window a row
---    leaves for.
--- 2. The stand-in answers only what it is asked with the right owner, key and
---    time, as the hook does.
--- ==============================================================================

local M = {}

local Engine = require("tap_hold.engine.engine")

local OWNER = "shortcuts.engine.key_combinations"
local PAIRS = "keyboard.engine.keys.combination_engine"

M.CAPS, M.TAB, M.SHIFT, M.ALT, M.SPACE, M.WIN, M.RCTRL = 58, 15, 42, 56, 57, 125, 97
M.CTRL, M.ENTER, M.A, M.B = 29, 28, 30, 48
M.THRESHOLD = 100
M.GENERATION = 7

-- Space is typed or holds Ctrl, decided by the keys struck over it; Win and Left
-- Alt run an action at their press.
M.UNDECIDED = { roll_keys = { "space" }, keys = {
	space = { tap_action = "", hold_modifier = "ctrl", time_activation_seconds = 0.05 },
	win = { tap_action = "run_program", time_activation_seconds = 0.3 },
} }

local KEYS = { "caps_lock", "tab", "left_shift", "left_alt", "space", "win", "right_ctrl" }

--- @param over table|nil Fields to replace.
--- @return table receipt What the hook knows of the event.
function M.receipt(over)
	local receipt = { ready = true, physical = true, source = "laptop", generation = M.GENERATION }
	for field, value in pairs(over or {}) do receipt[field] = value end
	return receipt
end

--- "42:1 42:0": the rows in the order they leave.
function M.spell(rows)
	local text = {}
	for _, row in ipairs(rows or {}) do text[#text + 1] = row.code .. ":" .. row.value end
	return table.concat(text, " ")
end

--- What the settings answer, live: a changed document refuses every guard.
local function selected_options(desk, over)
	local thresholds = {}
	for _, key in ipairs(KEYS) do thresholds[key] = 300 end
	local function live(name) return function() return desk[name] end end
	local options = { keys = KEYS, thresholds = thresholds, tap_min_ms = 0, revision = 1, enabled = true, taps = {}, holds = {},
		chords = { caps_lock_then_tab = "copy" }, chord_settings = { simultaneous_threshold_ms = M.THRESHOLD, combo_symmetric = false },
		capture = function() return desk.runtime and live("runtime") or nil end,
		capture_action = function(binding, action)
			desk.asked[#desk.asked + 1] = binding .. "=" .. action
			return live("action")
		end,
		capture_chord = function(binding, action)
			desk.asked[#desk.asked + 1] = binding .. "=" .. action
			return live("chord")
		end }
	for field, value in pairs(over or {}) do options[field] = value ~= false and value or nil end
	return options
end

--- The hook's ports: one token per kept press, current while its window is in
--- front, and held while its key is down.
local function buffered_ports(desk, setup)
	return {
		capture_buffered_input = function(owner, code, at_ms)
			local known = desk.native.buffered_request_current(owner, code, at_ms)
			desk.known[#desk.known + 1] = known
			if desk.on_capture then desk.on_capture(code, at_ms) end
			-- The hook keeps only the press it is giving, never one gone by.
			local live = desk.event
			if not (known or setup.altered) or desk.no_token == code or not live or live.code ~= code or live.at_ms ~= at_ms then return nil end
			local token = { code = code, at_ms = at_ms, window = desk.window }
			desk.tokens[#desk.tokens + 1] = token
			return token
		end,
		buffered_input_current = function(token, held)
			desk.checks = desk.checks + 1
			if desk.on_check then desk.on_check(token, held) end
			if desk.vouches then return true end
			return token.window == desk.window and not (held and desk.up[token.code])
		end,
		buffered_input_view = function() return desk.view end,
	}
end

--- The manager's ports: proofs that the running configuration is still the one
--- the key was struck under.
local function roll_ports(desk)
	local function proof(name)
		return { current = function()
			if desk.on_proof then desk.on_proof(name) end
			return desk[name]
		end, sealed = function() return desk[name .. "_sealed"] end }
	end
	return {
		capture_runtime = function() desk.proofs = desk.proofs + 1; return proof("roll") end,
		capture_tap = function(binding, action)
			desk.asked[#desk.asked + 1] = binding .. "=" .. action
			return proof("tap")
		end,
		current = function()
			if desk.on_manager then desk.on_manager() end
			return desk.manager
		end,
	}
end

--- Lets a test change what the tap-hold engine answers: `desk.journal(steps)`
--- the steps of a decided key, `desk.due(rows)` what its clock brings, and
--- `desk.during(code)` acts while the engine decides, and `desk.capture` is what
--- the engine asks to keep a press.
local function alter(desk)
	local base, replaying = desk.base, false
	function base.process(engine, ...)
		-- The engine gives itself the keys it held back: only its answer changes.
		if replaying then return Engine.process(engine, ...) end
		if desk.during then desk.during(...) end
		replaying = true
		local rows, tap, binding, journal = Engine.process(engine, ...)
		replaying = false
		if desk.journal then journal = desk.journal(journal, rows) end
		return rows, tap, binding, journal
	end
	function base.set_roll_origin_capture(engine, capture, current)
		desk.capture = capture
		return Engine.set_roll_origin_capture(engine, capture, current)
	end
	function base.tick(engine, at_ms)
		local due = Engine.tick(engine, at_ms)
		return desk.due and desk.due(due) or due
	end
end

--- Runs a body on a fresh pair engine.
--- @param setup table { engine?, options?, rolls? (true installs the roll ports), altered? (see alter), before?(desk) }
--- @param body function (desk)
function M.with(setup, body)
	local desk = { window = "editor", up = {}, tokens = {}, known = {}, asked = {}, checks = 0, proofs = 0, settings = true,
		view = { source = "laptop", physical_generation = M.GENERATION }, runtime = true, action = true, chord = true, manager = true, roll = true, roll_sealed = true, tap = true, tap_sealed = true }
	local loaded_owner, loaded_pairs = package.loaded[OWNER], package.loaded[PAIRS]
	-- The pair engine keeps the settings owner's own observer at load.
	package.loaded[OWNER] = { buffered_settings_current = function(options)
		return options == desk.options and desk.settings
	end }
	package.loaded[PAIRS] = nil
	local ok, failure = pcall(function()
		desk.native = require(PAIRS)
		local engine = { keys = { caps_lock = { tap_action = "enter", hold_modifier = "ctrl", time_activation_seconds = 0.3 } },
			tap_min_ms = 0, lone_tap_max_ms = 0, one_shot_timeout_ms = 1000 }
		for field, value in pairs(setup.engine or {}) do engine[field] = value end
		desk.base = Engine.new(engine)
		desk.options = selected_options(desk, setup.options)
		desk.buffered = buffered_ports(desk, setup)
		desk.rolls = setup.rolls and roll_ports(desk) or nil
		if setup.altered then alter(desk) end
		if setup.before then setup.before(desk) end
		desk.pairs = desk.native.new(desk.base, desk.options, desk.buffered, nil, desk.rolls)
		--- @return table answer { rows, action, binding, frame, text }
		function desk.key(code, value, at_ms, receipt)
			desk.event, desk.up[code] = { code = code, at_ms = at_ms }, value == 0 or nil
			local rows, action, binding, frame = desk.pairs:process(code, value, at_ms, receipt or M.receipt())
			desk.event = nil
			return { rows = rows, text = rows and M.spell(rows) or "pass", action = action, binding = binding, frame = frame }
		end
		body(desk)
	end)
	package.loaded[OWNER], package.loaded[PAIRS] = loaded_owner, loaded_pairs
	if not ok then error(failure, 0) end
end

return M
