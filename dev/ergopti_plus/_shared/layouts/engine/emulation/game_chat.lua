--- _shared/layouts/engine/emulation/game_chat.lua

--- ==============================================================================
--- MODULE: Game Chat (Shared)
--- DESCRIPTION:
--- Game mode and chat mode (maintainer decision of 2026-12-07). In a game listed
--- in layout.game_keys_apps the keyboard is plain QWERTY at its physical places,
--- Ergopti off (game mode), until the game's chat key opens its chat: Ergopti
--- then types (chat mode) until Enter sends or Escape cancels, or the focus
--- moves. macOS and Linux run this module; Windows runs its twin in
--- modules/keymap/keylayout/game_chat.ahk, and both replay
--- _shared/tests/corpus/layouts/game_chat_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. One source for the settings: layout.game_chat_default_keys (the chat keys
---    of a game without its own), layout.game_chat_keys (game identity to its
---    chat keys) and layout.game_chat_resync_key, each a W3C code of the
---    physical-key registry from the vocabulary of _shared/layouts/data/game_keys.json.
--- 2. One state machine: focus, key and resync events in, the mode that governs
---    the event out. The key that changes the mode belongs to the mode it was
---    pressed in (the chat key reaches the game as QWERTY, the Enter that sends
---    is typed by Ergopti), and so does its release.
--- 3. One gate for what runs: Ergopti types and remaps outside game mode only,
---    and the hotstrings also stay off in hotstrings.disabled_apps.
--- ==============================================================================

local ConfigKeys = require("settings.engine.keys")
local TextUtils = require("core.text.engine.utils_core")
local Logger = require("core.logger.engine.shim")
local GameKeys = require("layouts.engine.emulation.game_keys")
local Names = require("layouts.engine.emulation.game_keys_data")

local M = {}

local LOG = "layouts.game_chat"
local KEY = ConfigKeys.KEY
local LEAF = ConfigKeys.LEAF

if type(Names.chat_states) ~= "table" or type(Names.chat_keys) ~= "table" then
	error("game_keys_data has no chat vocabulary: run npm run codegen:game-keys")
end

M.NONE = Names.chat_states.NONE
M.GAME = Names.chat_states.GAME
M.CHAT = Names.chat_states.CHAT

-- The keys a chat key may name, { code, label } in the prompt's order.
M.KEYS = Names.chat_keys
M.SEND = Names.chat_send
M.CANCEL = Names.chat_cancel

local LABEL_OF, CODE_OF_TYPED = {}, {}
for _, pair in ipairs(M.KEYS) do
	LABEL_OF[pair[1]] = pair[2]
	CODE_OF_TYPED[pair[2]:lower()] = pair[1]
	CODE_OF_TYPED[pair[1]:lower()] = pair[1]
end
local SEND, CANCEL = {}, {}
for _, code in ipairs(M.SEND) do SEND[code] = true end
for _, code in ipairs(M.CANCEL) do CANCEL[code] = true end

--- Whether a code is one a chat key or the resync key may name.
--- @param code any
--- @return boolean
function M.valid_key(code)
	return type(code) == "string" and LABEL_OF[code] ~= nil
end

--- Whether a value is a non-empty list of distinct chat-key codes.
--- @param value any
--- @return boolean
function M.valid_keys(value)
	if type(value) ~= "table" or #value == 0 then return false end
	local seen = {}
	for index, code in pairs(value) do
		if type(index) ~= "number" or not M.valid_key(code) or seen[code] then return false end
		seen[code] = true
	end
	return true
end

--- The label a person reads for a code ("T", "/", "Enter").
--- @param code string
--- @return string
function M.label(code)
	if LABEL_OF[code] == nil then error("Not a chat key: " .. tostring(code)) end
	return LABEL_OF[code]
end

--- The chat keys as a person reads and types them: "Enter, T".
--- @param codes table
--- @return string
function M.format(codes)
	local labels = {}
	for _, code in ipairs(codes) do labels[#labels + 1] = M.label(code) end
	return table.concat(labels, ", ")
end

--- The chat keys a person typed: labels or codes, any case, separated by
--- commas or spaces (a lone "," is the Comma key).
--- @param text string
--- @return table|nil codes nil when a token names no chat key or none is given.
--- @return string|nil bad The first token that names no chat key ("" for none given).
function M.parse(text)
	if type(text) ~= "string" then return nil, "" end
	local codes, seen = {}, {}
	local function add(token)
		local code = CODE_OF_TYPED[token:lower()]
		if code == nil then return false end
		if not seen[code] then
			seen[code] = true
			codes[#codes + 1] = code
		end
		return true
	end
	-- A comma between two separators is the Comma key; any other is a separator.
	local padded = " " .. text:gsub("[\t\r\n]", " ") .. " "
	padded = padded:gsub(" , ", " \1 ")
	for token in padded:gsub(",", " "):gmatch("%S+") do
		if not add(token == "\1" and "," or token) then return nil, token end
	end
	if #codes == 0 then return nil, "" end
	return codes
end

--- Reads one leaf of codes, reported and dropped when outdated.
local function read_codes(value, segments, report)
	if value == nil then return nil end
	if M.valid_keys(value) then return value end
	if report then report(segments, "the value is not a list of chat keys") end
	return nil
end

--- Resolves the chat settings of one parsed configuration, without effects.
--- @param config table Parsed config.toml.
--- @param default_for function (path) -> the manifest default.
--- @param report function|nil (segments, detail) Called for an outdated leaf.
--- @return table settings { default_keys, apps = identity -> codes, resync_key }
function M.resolve(config, default_for, report)
	if type(config) ~= "table" then error("The game chat needs a parsed configuration.") end
	if type(default_for) ~= "function" then error("The game chat needs the manifest defaults.") end
	local layout = type(config.layout) == "table" and config.layout or {}
	local default_keys = read_codes(layout[LEAF.GAME_CHAT_DEFAULT_KEYS], { "layout", LEAF.GAME_CHAT_DEFAULT_KEYS }, report)
		or default_for(KEY.LAYOUT_GAME_CHAT_DEFAULT_KEYS)
	if not M.valid_keys(default_keys) then error("The manifest default of layout.game_chat_default_keys is invalid.") end
	local apps = layout[LEAF.GAME_CHAT_KEYS]
	if apps ~= nil then
		local valid = type(apps) == "table"
		if valid then
			for app, codes in pairs(apps) do
				if type(app) ~= "string" or app == "" or not M.valid_keys(codes) then valid = false end
			end
		end
		if not valid then
			if report then report({ "layout", LEAF.GAME_CHAT_KEYS }, "the table holds something other than games to chat keys") end
			apps = nil
		end
	end
	local resync = layout[LEAF.GAME_CHAT_RESYNC_KEY]
	if resync ~= nil and not M.valid_key(resync) then
		if report then report({ "layout", LEAF.GAME_CHAT_RESYNC_KEY }, "the value is not a chat key") end
		resync = nil
	end
	resync = resync or default_for(KEY.LAYOUT_GAME_CHAT_RESYNC_KEY)
	if not M.valid_key(resync) then error("The manifest default of layout.game_chat_resync_key is invalid.") end
	local copy = {}
	for app, codes in pairs(apps or default_for(KEY.LAYOUT_GAME_CHAT_KEYS)) do
		local list = {}
		for i, code in ipairs(codes) do list[i] = code end
		copy[app] = list
	end
	local defaults = {}
	for i, code in ipairs(default_keys) do defaults[i] = code end
	return { default_keys = defaults, apps = copy, resync_key = resync }
end

--- The stored entry of a game, whatever case it was written in on an OS whose
--- identities ignore case.
local function stored_entry(settings, platform, key)
	if settings.apps[key] ~= nil then return key, settings.apps[key] end
	if platform == "macos" then return nil, nil end
	for app, codes in pairs(settings.apps) do
		if app:lower() == key then return app, codes end
	end
	return nil, nil
end

--- The chat keys of a game.
--- @param settings table M.resolve's result.
--- @param platform string "windows", "macos" or "linux".
--- @param app string|nil The game's identity.
--- @return table codes
--- @return boolean own True when the game has its own keys.
function M.keys_for(settings, platform, app)
	local key = GameKeys.app_key(platform, app)
	if key ~= nil then
		local _, codes = stored_entry(settings, platform, key)
		if codes ~= nil then return codes, true end
	end
	return settings.default_keys, false
end

--- The leaves a chat-key edit writes: the game table with that game's own
--- keys (nil: it uses the default keys again).
--- @param settings table M.resolve's result.
--- @param platform string
--- @param app string
--- @param codes table|nil
--- @return table|nil values path -> value; nil for a refused edit (logged).
function M.write_values(settings, platform, app, codes)
	local key = GameKeys.app_key(platform, app)
	if key == nil or (codes ~= nil and not M.valid_keys(codes)) then
		Logger.error(LOG, "Refused chat keys for %s.", tostring(app))
		return nil
	end
	local stored = stored_entry(settings, platform, key)
	local apps = {}
	for name, value in pairs(settings.apps) do
		if name ~= stored then apps[name] = value end
	end
	if codes ~= nil then apps[key] = codes end
	return { [KEY.LAYOUT_GAME_CHAT_KEYS] = apps }
end

--- Whether an application is listed in an array of identities, case ignored
--- off macOS (hotstrings.disabled_apps and its siblings).
--- @param list table|nil
--- @param platform string
--- @param app string|nil
--- @return boolean
function M.app_listed(list, platform, app)
	local key = GameKeys.app_key(platform, app)
	if key == nil or type(list) ~= "table" then return false end
	for _, entry in ipairs(list) do
		if type(entry) == "string" then
			local stored = GameKeys.app_key(platform, entry)
			if stored == key then return true end
		end
	end
	return false
end

--- A new state machine: no game in front.
--- @return table machine { state, app, keys, held = code -> mode of its press }
function M.new()
	return { state = M.NONE, app = nil, keys = {}, held = {} }
end

local function set_state(machine, state)
	if machine.state == state then return false end
	Logger.debug(LOG, "Game chat: %s -> %s (%s).", machine.state, state, tostring(machine.app))
	machine.state = state
	return true
end

--- The application in front changed (or its settings did): a game starts in
--- game mode, anything else is no game.
--- @param machine table
--- @param app string|nil Its identity.
--- @param game boolean Whether it is a listed game.
--- @param keys table|nil Its chat keys (M.keys_for), required for a game.
--- @return boolean changed
function M.focus(machine, app, game, keys)
	if game == true and not M.valid_keys(keys) then error("A game needs its chat keys.") end
	local same = machine.app == app and (machine.state ~= M.NONE) == (game == true)
	machine.app = app
	machine.keys = {}
	if game == true then
		for _, code in ipairs(keys) do machine.keys[code] = true end
	end
	if same then return false end
	return set_state(machine, game == true and M.GAME or M.NONE)
end

--- One key event.
--- @param machine table
--- @param code string|nil The key's W3C code (nil: a key outside the vocabulary).
--- @param down boolean A press (auto-repeat included) or a release.
--- @param mods table|nil { shift, ctrl, alt, meta } as booleans: what else the hand holds.
--- @return string mode The mode that governs this event.
--- @return boolean changed Whether the mode changed after it.
function M.key(machine, code, down, mods)
	mods = type(mods) == "table" and mods or {}
	if code == nil then return machine.state, false end
	if not down then
		local mode = machine.held[code] or machine.state
		machine.held[code] = nil
		return mode, false
	end
	if machine.held[code] ~= nil then return machine.held[code], false end
	local mode = machine.state
	machine.held[code] = mode
	local chord = mods.ctrl == true or mods.alt == true or mods.meta == true
	if mode == M.GAME and machine.keys[code] and not chord then
		return mode, set_state(machine, M.CHAT)
	end
	if mode == M.CHAT and (CANCEL[code] or (SEND[code] and mods.shift ~= true)) then
		return mode, set_state(machine, M.GAME)
	end
	return mode, false
end

--- The resync shortcut: a game goes back to game mode.
--- @param machine table
--- @return boolean changed
function M.resync(machine)
	if machine.state == M.NONE then return false end
	return set_state(machine, M.GAME)
end

--- What the screen shows (game_chat_vision.lua, after its confirmations): the
--- chat box seen in game mode opens chat mode, gone in chat mode gives game
--- mode back. Outside a game it changes nothing.
--- @param machine table
--- @param visible boolean
--- @return boolean changed
function M.vision(machine, visible)
	if machine.state == M.GAME and visible == true then return set_state(machine, M.CHAT) end
	if machine.state == M.CHAT and visible == false then return set_state(machine, M.GAME) end
	return false
end

--- Whether Ergopti remaps, emulates and runs its typing layers in this state.
--- @param state string
--- @return boolean
function M.ergopti_on(state)
	return state ~= M.GAME
end

--- Whether the hotstrings run for the application in front.
--- @param state string The machine's state.
--- @param disabled_apps table|nil hotstrings.disabled_apps.
--- @param platform string
--- @param app string|nil
--- @return boolean
function M.hotstrings_on(state, disabled_apps, platform, app)
	return M.ergopti_on(state) and not M.app_listed(disabled_apps, platform, app)
end

--- Whether the keyboard layout of the game window should be a QWERTY one:
--- game mode only; chat mode and any other window keep the user's layout.
--- @param state string
--- @return boolean
function M.wants_qwerty(state)
	return state == M.GAME
end

return M
