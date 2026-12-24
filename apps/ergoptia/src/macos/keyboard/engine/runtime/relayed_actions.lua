--- keyboard/engine/runtime/relayed_actions.lua

--- ==============================================================================
--- MODULE: Relayed Actions (Karabiner to Hammerspoon)
--- DESCRIPTION:
--- Lets a key of a keyboard set apart run the shared actions Karabiner has no
--- keys for (play/pause, a screenshot): the rule types the action's number on a
--- key no keyboard has, and Hammerspoon reads it and runs the action.
---
--- FEATURES & RATIONALE:
--- 1. A number is three presses of F17, each one digit: which modifiers it
---    carries. F17 is already the app's own signal key (watchers.lua), one that
---    typing, metrics and predictions leave out. A digit carries two modifiers
---    or more, so it is never one of the four window signals.
--- 2. No shell command and no file: the presses arrive in order, at the pace of
---    any other key, and nothing is started for them.
--- 3. The numbers hold for one deployment: the rules are built and read by the
---    same process, from the same list.
--- 4. The hotkeys exist only while a keyboard set apart runs such an action.
--- ==============================================================================

local M = {}

local Keycodes = require("platform.input.keycodes")
local Logger = require("core.logger.engine.logger")
local Timings = require("core.timing.engine.timings")

local LOG = "karabiner.relayed_actions"
local SIGNAL_KEY = Keycodes.to_name(Keycodes.F17_CYCLE_WINDOWS)
-- The digits of one number: 11 ^ 3 of them outnumber the catalogue four times.
local DIGITS = 3
-- What the registrar and Karabiner call each modifier.
local MODIFIERS = { { "ctrl", "left_control" }, { "alt", "left_option" }, { "shift", "left_shift" }, { "cmd", "left_command" } }

-- Each digit's modifiers, on either side: every set of two or more.
local SYMBOLS = {}
for bits = 0, 2 ^ #MODIFIERS - 1 do
	local chord, flags = {}, {}
	for index, names in ipairs(MODIFIERS) do
		if math.floor(bits / 2 ^ (index - 1)) % 2 == 1 then chord[#chord + 1], flags[#flags + 1] = names[1], names[2] end
	end
	if #flags >= 2 then
		chord[#chord + 1] = SIGNAL_KEY
		SYMBOLS[#SYMBOLS + 1] = { chord = table.concat(chord, "+"), flags = flags }
	end
end
local BASE = #SYMBOLS

-- The gestures' actions: what can run, and how (M.provide). They reach back into
-- the remap engine, so this module is handed them instead of loading them.
local _actions = nil

-- The hotkeys held, and the digits read so far with the time of the last one.
local _handles = nil
local _read = { value = 0, count = 0, at = nil }




-- ============================
-- ============================
-- ======= 1/ Numbers =========
-- ============================
-- ============================

--- Hands over the way to the actions, before the rules are built. It is taken only
--- once a key names an action the remap catalogue lacks.
--- @param actions function () -> gestures/engine/actions.lua.
function M.provide(actions) _actions = actions end

--- The actions a number names, in the order of their ids: every one this
--- driver runs that takes no value.
--- @return table ids
local function numbered()
	local ids = {}
	for _, choice in ipairs(_actions().get_hotstring_action_choices()) do ids[#ids + 1] = choice.value end
	table.sort(ids)
	if #ids > BASE ^ DIGITS then error("more relayed actions than numbers", 0) end
	return ids
end

--- What Karabiner types for a number, the most significant digit first.
--- @param number integer From 0.
--- @return table events
local function events_of(number)
	local events = {}
	for position = DIGITS, 1, -1 do
		events[position] = { key_code = SIGNAL_KEY, modifiers = SYMBOLS[number % BASE + 1].flags, ["repeat"] = false }
		number = math.floor(number / BASE)
	end
	return events
end

--- The remap catalogue's index completed by the relayed actions, as entries of
--- its own shape. An id the catalogue has keeps its keys, and the shared actions
--- are read only for one it lacks.
--- @param action_index table Action id -> definition.
--- @return table index
function M.complete(action_index)
	local relayed
	return setmetatable({}, { __index = function(_, id)
		local own = action_index[id]
		if own ~= nil then return own end
		if relayed == nil then
			relayed = {}
			for number, name in ipairs(numbered()) do
				relayed[name] = { id = name, label = name, exact_modifiers = true, karabiner_to = events_of(number - 1) }
			end
		end
		return relayed[id]
	end })
end

--- Whether any key set apart runs a relayed action. The shared actions are read
--- only when one of them names something the remap catalogue lacks.
--- @param keyboards table|nil tap_hold/engine/keyboards_apart.lua's.
--- @param catalogue table The remap catalogue's actions.
--- @return boolean
function M.wanted(keyboards, catalogue)
	local known, unknown = {}, {}
	for _, action in ipairs(catalogue) do known[action.id] = true end
	for _, keyboard in pairs(keyboards or {}) do
		for _, chord in ipairs(keyboard.chords) do unknown[chord.tap] = not known[chord.tap] or nil end
		for _, binding in pairs(keyboard.keys) do
			for _, value in pairs(binding) do
				if type(value) == "string" then unknown[value] = not known[value] or nil end
			end
		end
	end
	if next(unknown) == nil then return false end
	for _, id in ipairs(numbered()) do
		if unknown[id] then return true end
	end
	return false
end





-- ============================
-- ============================
-- ======= 2/ Reading =========
-- ============================
-- ============================

--- Takes one digit. A digit that comes late starts a new number: the one before
--- it was cut short, or somebody typed the chord.
--- @param digit integer From 0.
local function read_digit(digit)
	local now = require("core.events.timer_scheduler").now()
	if _read.at == nil or now - _read.at > Timings.sec("tap_hold", "relayed_action_digit_ms") then
		_read.value, _read.count = 0, 0
	end
	_read.value, _read.count, _read.at = _read.value * BASE + digit, _read.count + 1, now
	if _read.count < DIGITS then return true end
	_read.at = nil
	local id = numbered()[_read.value + 1]
	if id == nil then
		Logger.warn(LOG, "No action has the number %d: nothing runs.", _read.value)
		return false
	end
	return _actions().execute_single(id)
end

--- Releases every hotkey held.
--- @return boolean settled False while one refuses to go; it is asked again.
function M.stop()
	if _handles == nil then return true end
	local Registrar = require("platform.input.hotkey_registrar")
	for index = #_handles, 1, -1 do
		if Registrar.unbind(_handles[index]) == true then table.remove(_handles, index) end
	end
	if #_handles > 0 then return false end
	_handles = nil
	return true
end

--- Holds the hotkeys while they are wanted, and only then.
--- @param wanted boolean M.wanted()'s answer.
--- @return boolean settled
function M.sync(wanted)
	if not wanted then return M.stop() end
	if _handles ~= nil and #_handles == BASE then return true end
	if not M.stop() then return false end
	Logger.trace(LOG, "Registering the keys that relay actions…")
	local Registrar = require("platform.input.hotkey_registrar")
	_handles, _read.at = {}, nil
	for index, symbol in ipairs(SYMBOLS) do
		local handle = Registrar.bind(symbol.chord, function() return read_digit(index - 1) end)
		if handle == nil then
			Logger.error(LOG, "%s could not be bound: the actions relayed from Karabiner do not run.", symbol.chord)
			M.stop()
			return false
		end
		_handles[index] = handle
	end
	Logger.done(LOG, "The keys that relay actions are registered.")
	return true
end

return M
