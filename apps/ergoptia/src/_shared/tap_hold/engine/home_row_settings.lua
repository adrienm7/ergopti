--- _shared/tap_hold/engine/home_row_settings.lua

--- ==============================================================================
--- MODULE: Home Row Modifiers Settings (shared)
--- DESCRIPTION:
--- Reads the `[home_row]` table of tap_hold.toml over the shared board and
--- defaults (_shared/tap_hold/data/home_row.toml) and returns what the machine
--- (home_row.lua) runs on, in physical codes. windows/tap_hold/engine/
--- home_row_settings.ahk ports it.
---
--- FEATURES & RATIONALE:
--- 1. A value that cannot be read is reported and its default applies, so a
---    mistake in one field never switches the others off.
--- 2. The keys are a preset or a table of their own. A preset is stored by its
---    name, and no choice at all is the system's own order: a file copied to a
---    Mac keeps the shortcut finger, where Cmd is what Ctrl is elsewhere.
--- ==============================================================================

local M = {}

--- The top-level table of tap_hold.toml.
M.SECTION = "home_row"

--- The shared board and defaults, relative to _shared.
M.DATA_PATH = "tap_hold/data/home_row.toml"

local HANDS = { left = "left", right = "right" }
local ONE_SHOT_HANDS = { left = true, right = true, both = true }
local FIELDS = { enabled = "boolean", layer_one_shots = "boolean", opposite_hand = "boolean" }
local TABLES = { keys = true, hands = true, preset = true, one_shot_hand = true }





-- =============================
-- =============================
-- ======= 1/ The values =======
-- =============================
-- =============================

local function set_of(list)
	local set = {}
	for _, name in ipairs(list) do set[name] = true end
	return set
end

--- Lays the user's switches and times over the defaults.
local function read_values(stored, board, report)
	local values = {}
	for name, value in pairs(board.defaults) do values[name] = value end
	for name, value in pairs(stored) do
		local bounds = board.bounds[name]
		if FIELDS[name] then
			if type(value) == FIELDS[name] then values[name] = value else report({ M.SECTION, name }, "it must be true or false") end
		elseif bounds then
			if type(value) == "number" and value == math.floor(value) and value >= bounds[1] and value <= bounds[2] then
				values[name] = value
			else
				report({ M.SECTION, name }, string.format("it must be a whole number of ms from %d to %d", bounds[1], bounds[2]))
			end
		elseif not TABLES[name] then
			report({ M.SECTION, tostring(name) }, "no home row setting has this name")
		end
	end
	if stored.one_shot_hand ~= nil then
		if ONE_SHOT_HANDS[stored.one_shot_hand] then values.one_shot_hand = stored.one_shot_hand
		else report({ M.SECTION, "one_shot_hand" }, "it must be left, right or both") end
	end
	return values
end

--- The hand of each key: the shared board's, then the user's own changes.
local function read_hands(stored, board, is_table, report)
	local hands = {}
	for hand in pairs(HANDS) do
		for _, code in ipairs(board.hands[hand]) do hands[code] = hand end
	end
	if stored.hands == nil then return hands end
	if not is_table(stored.hands) then
		report({ M.SECTION, "hands" }, "it must be a table of keys")
		return hands
	end
	for code, hand in pairs(stored.hands) do
		if hands[code] == nil or HANDS[hand] == nil then
			report({ M.SECTION, "hands", tostring(code) }, "a key of the typing block is under left or right")
		else
			hands[code] = hand
		end
	end
	return hands
end





-- ===========================
-- ===========================
-- ======= 2/ The keys =======
-- ===========================
-- ===========================

--- What each home row key holds under a preset.
--- @param board table The decoded home_row.toml of _shared.
--- @param preset string A name of its [presets].
--- @return table keys { [code] = modifier }
function M.preset_keys(board, preset)
	local keys, order = {}, assert(board.presets[preset], "no home row preset is named " .. tostring(preset))
	for _, codes in pairs(board.fingers) do
		for index, code in ipairs(codes) do keys[code] = order[index] end
	end
	return keys
end

--- The modifier of each home row key: the user's own table, else a preset's.
--- @return table keys, string|nil preset Nil when the keys are the user's own.
local function read_keys(stored, board, system, is_table, report)
	local preset = stored.preset
	if preset ~= nil and board.presets[preset] == nil then
		report({ M.SECTION, "preset" }, "no order has this name")
		preset = nil
	end
	preset = preset or board.default_preset[system]
	if stored.keys == nil then return M.preset_keys(board, preset), preset end
	if not is_table(stored.keys) then
		report({ M.SECTION, "keys" }, "it must be a table of keys")
		return M.preset_keys(board, preset), preset
	end
	local allowed, known, keys = M.preset_keys(board, preset), set_of(board.modifiers.order), {}
	for code, modifier in pairs(stored.keys) do
		if allowed[code] == nil then
			report({ M.SECTION, "keys", tostring(code) }, "it is not a key of the home row")
		elseif modifier == "" then
			keys[code] = nil
		elseif not known[modifier] then
			report({ M.SECTION, "keys", code }, "it must hold ctrl, shift, alt or super")
		else
			keys[code] = modifier
		end
	end
	return keys, nil
end

--- Reads the home row settings of a decoded tap_hold.toml.
--- @param document table|nil Decoded file.
--- @param board table The decoded _shared home_row.toml.
--- @param system string "windows", "linux" or "macos", for the order it starts with.
--- @param is_table function is_table(value) -> boolean, false for an array.
--- @param report function report(path, detail) for a value left out.
--- @return table settings { enabled, layer_one_shots, one_shot_hand, opposite_hand,
---   hold_ms, prior_idle_ms, quick_tap_ms, preset = string|nil, keys = { [code] =
---   modifier }, hands = { [code] = hand } }
function M.read(document, board, system, is_table, report)
	assert(board.default_preset[system], "no home row order for the system " .. tostring(system))
	local stored = type(document) == "table" and document[M.SECTION] or nil
	if stored ~= nil and not is_table(stored) then
		report({ M.SECTION }, "it must be a table")
		stored = nil
	end
	stored = stored or {}
	local settings = read_values(stored, board, report)
	settings.hands = read_hands(stored, board, is_table, report)
	settings.keys, settings.preset = read_keys(stored, board, system, is_table, report)
	return settings
end





-- ==============================
-- ==============================
-- ======= 3/ The machine =======
-- ==============================
-- ==============================

--- The keys of typed text: those under a hand and Space, not Tab or CapsLock.
local function flow_of(settings, board)
	local flow, except = set_of(board.flow.also), set_of(board.flow.except)
	for code in pairs(settings.hands) do
		if not except[code] then flow[code] = true end
	end
	return flow
end

--- The keys that are one-shots on a layer.
local function one_shots_of(settings)
	local keys = {}
	if not settings.layer_one_shots then return keys end
	for code in pairs(settings.keys) do
		if settings.one_shot_hand == "both" or settings.hands[code] == settings.one_shot_hand then keys[code] = true end
	end
	return keys
end

--- What home_row.new takes, its keys named by the host.
--- @param settings table M.read's.
--- @param board table The decoded _shared home_row.toml.
--- @param native function native(code) -> any, the host's name of a physical
---   code, nil for a key this system's keyboards do not have.
--- @param lone_tap_ms number The shared lone tap time (lone_tap.lua).
--- @return table|nil machine Nil when nothing is on: the drivers then run as if
---   the feature did not exist.
function M.machine(settings, board, native, lone_tap_ms)
	if (not settings.enabled and not settings.layer_one_shots) or next(settings.keys) == nil then return nil end
	local function named(source)
		local out = {}
		for code, value in pairs(source) do
			local key = native(code)
			if key ~= nil then out[key] = value end
		end
		return out
	end
	return {
		keys = named(settings.keys), hands = named(settings.hands), flow = named(flow_of(settings, board)),
		modifiers = named(set_of(board.modifier_keys.codes)), one_shot = named(one_shots_of(settings)),
		escape = native("Escape"), tap_hold = settings.enabled, opposite_hand = settings.opposite_hand,
		hold_ms = settings.hold_ms, prior_idle_ms = settings.prior_idle_ms, quick_tap_ms = settings.quick_tap_ms,
		lone_tap_ms = lone_tap_ms,
	}
end

return M
