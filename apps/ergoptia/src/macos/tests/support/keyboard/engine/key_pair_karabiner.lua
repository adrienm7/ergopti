--- tests/support/keyboard/engine/key_pair_karabiner.lua

--- ==============================================================================
--- MODULE: Key Pair Corpus In The Karabiner Model
--- DESCRIPTION:
--- Plays the shared cases of the ordered key pairs (tap_hold/key_pairs) on a
--- running model of a whole macOS rule file, and reads which pair it took.
---
--- FEATURES & RATIONALE:
--- 1. Every instant and threshold of the corpus is multiplied so that its tap
---    minimum is the shipped one, which no setting changes: what comes before or
---    after what stays the same.
--- 2. Karabiner sees no key repeat, no pointer and no retirement: a case with one
---    of those steps is not played.
--- ==============================================================================

local helpers = require("tests.helpers")
local KarabinerModel = require("tests.support.karabiner_model")
local SourceFile = require("tests.support.source_file")
local Json = require("core.text.engine.json")

local M = {}

M.corpus = assert(Json.decode(SourceFile.read(helpers.shared("tests/corpus/tap_hold/key_pairs/owner_vectors.json"))))

-- The corpus's keys on a Mac: its three catalogue keys, and one of none.
local KEYS = { a = "left_option", b = "spacebar", c = "right_shift", zz = "j" }
local PAIRS = { a_then_b = "lopt_space", c_then_b = "rshift_space", a_then_c = "lopt_rshift" }
-- One digit per pair: what its tap types here.
local TAPS = { a_then_b = "1", c_then_b = "2" }
local HOLD_FLAG = { ctrl = "left_control" }
local PLAYED = { down = true, up = true }
local TIMEOUT = "basic.to_if_alone_timeout_milliseconds"
local START_MS = 100000
-- What macOS answers otherwise, and why. An entry that stops being true fails.
M.DIFFERENT = {
	tap_held_100_ms_taps = "Karabiner's limit is excluded: a release at that very millisecond is no tap",
	disturbed_by_the_first_key_released_drops_the_tap = "a key-up ends no pending tap in Karabiner, only a key-down does",
}

local function options_of(case)
	local options = {}
	for name, value in pairs(M.corpus.options) do options[name] = value end
	for name, value in pairs(case.options or {}) do options[name] = value end
	return options
end

local function scale_of(options) return KarabinerModel.TAP_MS / options.tap_min_ms end

--- Whether every step of a case is an event Karabiner sees.
--- @param case table One case of the corpus.
--- @return boolean
function M.playable(case)
	for _, step in ipairs(case.steps) do
		if not PLAYED[step[1]] or (step[5] or {}).blocked_first then return false end
	end
	return true
end

--- Lays a case's pairs on the recommended settings: its keys keep no tap and no
--- hold of their own, and no other pair is left.
--- @param case table As M.playable's.
--- @param state table The settings, changed in place.
function M.configure(case, state)
	local options = options_of(case)
	for key, threshold in pairs(options.thresholds) do
		assert(state.tap_hold_config[KEYS[key]], KEYS[key] .. " is no tap-hold key")
		state.tap_hold_config[KEYS[key]] = { tap = "none", hold = "none", timeout_ms = threshold * scale_of(options) }
	end
	state.key_combinations_enabled = options.enabled
	state.mod_combos_config = {}
	for pair, id in pairs(PAIRS) do
		state.mod_combos_config[id] = { combo = "none", tap = options.taps[pair] and "tap_" .. TAPS[pair] or "none",
			hold = options.holds[pair] or "none" }
	end
end

--- What a case's steps do to the pairs, spelled as M.replay spells it.
--- @param case table As M.playable's.
--- @return string steps
function M.expected(case)
	local steps, holds = {}, options_of(case).holds
	local held = {}
	for index, step in ipairs(case.steps) do
		local seen = {}
		for kind, pair in step[4]:gmatch("(%S+):(%S+)") do
			if kind == "take_hold" then held[HOLD_FLAG[holds[pair]]] = true
			elseif kind == "release_hold" then held[HOLD_FLAG[holds[pair]]] = nil
			elseif kind == "tap" then seen[#seen + 1] = TAPS[pair] end
		end
		if next(held) then table.insert(seen, 1, (next(held))) end
		steps[index] = table.concat(seen, "+")
	end
	return table.concat(steps, " | ")
end

--- Plays a case.
--- @param case table As M.playable's.
--- @param engine table A model of the whole file, M.configure's settings in it.
--- @return string steps The pair's modifier held after each step, and what its tap typed during it.
function M.replay(case, engine)
	engine:advance(START_MS)
	local start, scale, read, steps = engine.now, scale_of(options_of(case)), 0, {}
	local down = {}
	for index, step in ipairs(case.steps) do
		local code = KEYS[step[2]]
		engine:advance(start + step[3] * scale - engine.now)
		if step[1] == "down" then
			local manipulator = engine:down(code)
			down[code] = { at = engine.now, limit = manipulator and (manipulator.parameters or {})[TIMEOUT] or math.huge }
		else
			engine:up(code, engine.now - down[code].at < down[code].limit)
		end
		local seen, emissions = {}, engine:emissions()
		if engine:pressed()[HOLD_FLAG.ctrl] then seen[1] = HOLD_FLAG.ctrl end
		for at = read + 1, #emissions do
			local key = emissions[at].key_code
			if key == TAPS.a_then_b or key == TAPS.c_then_b then seen[#seen + 1] = key end
		end
		read, steps[index] = #emissions, table.concat(seen, "+")
	end
	return table.concat(steps, " | ")
end

return M
