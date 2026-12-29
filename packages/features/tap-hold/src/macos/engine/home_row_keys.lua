--- tap_hold/engine/home_row_keys.lua

--- ==============================================================================
--- MODULE: Home Row Modifiers of the Configuration (macOS)
--- DESCRIPTION:
--- Reads the `[home_row]` table of tap_hold.toml for the Karabiner state and names
--- its keys by their Karabiner key codes, as home_row_rules.lua takes them.
--- ==============================================================================

local Codec = require("core.text.engine.toml_codec")
local Events = require("tap_hold.engine.home_row_events")
local Json = require("core.text.engine.json")
local Outdated = require("settings.engine.migration.outdated")
local Settings = require("tap_hold.engine.home_row_settings")
local SharedFile = require("core.fs.adapters.shared_file")

local M = {}

local function read_board()
	return Codec.decode(SharedFile.read(Settings.DATA_PATH))
end

--- Reads the settings, defaults included.
--- @param document table|nil Decoded tap_hold.toml.
--- @param shapes table|nil The decoder's own record of arrays.
--- @param path string|nil For the messages.
--- @return table settings home_row_settings.read's.
function M.read(document, shapes, path)
	return Settings.read(document, read_board(), "macos",
		function(value) return type(value) == "table" and not (shapes and shapes.arrays and shapes.arrays[value]) end,
		function(at, detail) Outdated.report_in_file(path, at, detail) end)
end

--- What the rules are built from.
--- @param settings table|nil M.read's; nil for a state that has none.
--- @param lone_tap_ms number|nil How long a modifier pressed alone still taps.
--- @return table|nil machine home_row_settings.machine's in Karabiner key codes, with
---   `codes`, the keys that wait behind a letter. Nil when nothing is on.
function M.machine(settings, lone_tap_ms)
	if settings == nil or (not settings.enabled and not settings.layer_one_shots) then return nil end
	local board, keys = read_board(), Json.decode(SharedFile.read("layouts/data/keycodes/physical_keys.json")).keys
	local function native(code)
		local karabiner = keys[code] and keys[code].karabiner
		return karabiner and karabiner.key_code or nil
	end
	local machine = Settings.machine(settings, board, native, lone_tap_ms or 0)
	if machine == nil then return nil end
	local groups, never = {}, {}
	for _, group in ipairs(board.held_back.groups) do groups[group] = true end
	for _, list in ipairs({ board.held_back.except, board.modifier_keys.codes }) do
		for _, code in ipairs(list) do never[code] = true end
	end
	machine.codes = {}
	for code, key in pairs(keys) do
		if groups[key.group] and not never[code] and native(code) then machine.codes[native(code)] = true end
	end
	return machine
end

--- Lets go of the modifiers the rules keep as a number and forgets the armed
--- one-shots: the session locks or sleeps, and they would act on the password. A
--- modifier Karabiner holds as a key goes up with the finger, which Karabiner sees
--- on the lock screen too: it has no command to release one.
--- @param settings table|nil M.read's.
--- @param set function set(name, value), writing one Karabiner variable.
function M.let_go(settings, set)
	if settings == nil or (not settings.enabled and not settings.layer_one_shots) then return end
	local names = { "nested", "armed" }
	for _, modifier in ipairs(Events.MODIFIERS) do names[#names + 1] = "armed_" .. modifier.id end
	for _, name in ipairs(names) do set(Events.name(name), 0) end
end

--- Lets go when the session locks or sleeps while Ergoptia drives Karabiner.
--- @param event any The caffeinate event heard.
--- @param watcher table hs.caffeinate.watcher, whose fields name the events.
--- @param state table The bridge's state: `enabled` and `home_row`.
--- @param set function As let_go's.
function M.on_session_event(event, watcher, state, set)
	if event ~= watcher.screensDidLock and event ~= watcher.systemWillSleep then return end
	if state.enabled == true then M.let_go(state.home_row, set) end
end

return M
