--- modules/keymap/game_chat_mode.lua

--- ==============================================================================
--- MODULE: Game Chat Mode (macOS)
--- DESCRIPTION:
--- The macOS owner of game mode and chat mode (maintainer decision of
--- 2026-12-07; the state machine is _shared/layouts/engine/emulation/game_chat.lua).
--- In an application listed in layout.game_keys_apps the keyboard is plain
--- QWERTY at its physical places: the keymap tap lets every key through
--- untouched (no emulation, hotstring, magic key, dictionary or AI) and a QWERTY
--- input source is selected, until one of the game's chat keys opens its chat.
--- Ergopti then types, on the user's own input source, until Enter sends or
--- Escape cancels, or the focus moves. Right Option with
--- layout.game_chat_resync_key forces game mode back.
---
--- FEATURES & RATIONALE:
--- 1. One machine, one owner: M.init takes the collaborators once, M.start reads
---    the settings and follows the application in front; a second init fails.
--- 2. No OS call here: the ports (adapters/game_chat_ports.lua) read the
---    configuration, the application in front, the input sources and draw the
---    indicator, so the key path costs table lookups only.
--- 3. The input source is switched by this owner only, and given back: the one
---    selected before game mode returns on chat mode and when the game leaves
---    the front. Without an enabled QWERTY source the source is kept (the keys
---    still keep their physical place) and the menu says why.
--- 4. A paused driver switches nothing: the pause gives the source back and
---    hides the badge (M.set_paused, from the menu's pause listener).
--- ==============================================================================

local GameChat = require("layouts.engine.emulation.game_chat")
local GameKeys = require("layouts.engine.emulation.game_keys")
local Logger = require("core.logger.engine.logger")

local M = {}

local LOG = "keymap.game_chat_mode"

-- The enabled input sources a game types QWERTY with, in order of preference
-- (TIS identifiers of Apple's QWERTY keyboard layouts).
M.QWERTY_SOURCES = {
	"com.apple.keylayout.ABC",
	"com.apple.keylayout.US",
	"com.apple.keylayout.USExtended",
	"com.apple.keylayout.British",
	"com.apple.keylayout.British-PC",
	"com.apple.keylayout.Australian",
	"com.apple.keylayout.Canadian",
	"com.apple.keylayout.Irish",
	"com.apple.keylayout.USInternational-PC",
}
local QWERTY = {}
for _, id in ipairs(M.QWERTY_SOURCES) do QWERTY[id] = true end

local REQUIRED_DEPS = { "read_config", "default_for", "watch_front", "frontmost_app", "code_of", "keycode_of",
	"right_option", "current_source", "enabled_sources", "select_source", "show_indicator", "hide_indicator", "t" }

local _deps = nil
local _machine = nil
local _games = nil      -- game_keys.lua resolve result: the listed games
local _settings = nil   -- game_chat.lua resolve result: the chat keys and the resync key
local _resync_keycode = nil
local _watcher = nil
local _switched = nil   -- { id, name } of the source selected before this owner chose a QWERTY one
local _qwerty_missing = false
local _indicator = false
local _paused = false   -- a paused driver switches no source and shows no badge





-- ================================
-- ================================
-- ======= 1/ Lifecycle ===========
-- ================================
-- ================================

--- Takes the collaborators. Called once, before the keymap tap starts.
--- @param deps table { read_config, default_for, report_outdated?, watch_front(on_front) -> handle,
---   frontmost_app() -> bundle id|nil, code_of(e, key_code) -> W3C code|nil, keycode_of(code) -> macOS
---   key code|nil, right_option(e) -> boolean, current_source() -> TIS id|nil, enabled_sources() ->
---   { ids, names }|nil, select_source(name|nil, id) -> boolean, show_indicator(text), hide_indicator(),
---   t(key) -> string }
function M.init(deps)
	if _deps ~= nil then error("game_chat_mode: already initialized", 2) end
	if type(deps) ~= "table" then error("game_chat_mode.init needs its collaborators", 2) end
	for _, name in ipairs(REQUIRED_DEPS) do
		if type(deps[name]) ~= "function" then error("game_chat_mode.init needs " .. name, 2) end
	end
	_deps, _machine = deps, GameChat.new()
	Logger.info(LOG, "Game chat mode initialized.")
end

--- Reads the settings and follows the application in front.
--- @return boolean ok
function M.start()
	if _deps == nil then error("game_chat_mode.start needs M.init first", 2) end
	if _watcher ~= nil then error("game_chat_mode: already started", 2) end
	M.reload()
	_watcher = _deps.watch_front(M.on_front)
	Logger.info(LOG, "Game chat mode started (%d listed game(s)).", M.game_count())
	return true
end

--- Reads layout.game_keys_apps and the chat settings again (a menu change) and
--- decides the application in front with them.
function M.reload()
	if _deps == nil then error("game_chat_mode.reload needs M.init first", 2) end
	local config = _deps.read_config()
	_games = GameKeys.resolve(config, _deps.default_for, _deps.report_outdated)
	_settings = GameChat.resolve(config, _deps.default_for, _deps.report_outdated)
	_resync_keycode = _deps.keycode_of(_settings.resync_key)
	if _resync_keycode == nil then
		Logger.error(LOG, "The resync key %s has no macOS key code: the resync chord is off.", _settings.resync_key)
	end
	M.on_front(_deps.frontmost_app())
end

--- Reloads after a menu change: a no-op answering nil while not started.
--- @return boolean|nil
function M.reload_if_started()
	if _watcher == nil then return nil end
	M.reload()
	return true
end

--- Forgets everything (test seam).
function M._reset_for_test()
	if _watcher ~= nil and type(_watcher.stop) == "function" then _watcher:stop() end
	_deps, _machine, _games, _settings, _resync_keycode, _watcher = nil, nil, nil, nil, nil, nil
	_switched, _qwerty_missing, _indicator, _paused = nil, false, false, false
end

--- Follows the driver's pause: paused, the user's source comes back and the
--- badge goes; resumed, the application in front is decided again.
--- @param paused boolean
function M.set_paused(paused)
	if type(paused) ~= "boolean" then error("game_chat_mode.set_paused needs a boolean", 2) end
	if _paused == paused then return end
	_paused = paused
	Logger.debug(LOG, "Game chat mode %s with the driver.", paused and "paused" or "resumed")
	if _machine ~= nil and _deps ~= nil then
		if paused then GameChat.resync(_machine) end
		M.on_front(_deps.frontmost_app())
	end
end





-- =========================================
-- =========================================
-- ======= 2/ Input source and badge =======
-- =========================================
-- =========================================

--- The localized name of an enabled source, nil when unlisted.
local function name_of(sources, id)
	for index, value in ipairs(sources.ids or {}) do
		if value == id then return sources.names and sources.names[index] or nil end
	end
	return nil
end

--- Selects an enabled QWERTY source for game mode, remembering the one to give back.
local function ensure_qwerty()
	local current = _deps.current_source()
	if current ~= nil and QWERTY[current] then
		_qwerty_missing = false
		return
	end
	local sources = _deps.enabled_sources()
	local target = nil
	if type(sources) == "table" and type(sources.ids) == "table" then
		local enabled = {}
		for _, id in ipairs(sources.ids) do enabled[id] = true end
		for _, id in ipairs(M.QWERTY_SOURCES) do
			if enabled[id] then target = id break end
		end
	end
	if target == nil then
		if not _qwerty_missing then
			Logger.warn(LOG, "No QWERTY input source is enabled: %s keeps %s, its keys at their physical place.",
				tostring(_machine.app), tostring(current))
		end
		_qwerty_missing = true
		return
	end
	_qwerty_missing = false
	if _switched == nil then _switched = { id = current, name = current and name_of(sources, current) or nil } end
	if _deps.select_source(name_of(sources, target), target) then
		Logger.info(LOG, "Game mode in %s: input source %s.", tostring(_machine.app), target)
	else
		Logger.error(LOG, "Game mode in %s: the input source %s could not be selected.", tostring(_machine.app), target)
	end
end

--- Gives back the source selected before game mode, once.
local function restore_source()
	local previous = _switched
	if previous == nil then return end
	_switched = nil
	if previous.id == nil then return end
	if not _deps.select_source(previous.name, previous.id) then
		Logger.error(LOG, "The input source %s could not be given back after game mode.", previous.id)
	end
end

--- Applies the machine's state: the source and the chat badge.
local function apply()
	local state = _paused and GameChat.NONE or _machine.state
	if GameChat.wants_qwerty(state) then ensure_qwerty() else restore_source() end
	local chat = state == GameChat.CHAT
	if chat and not _indicator then
		_deps.show_indicator(_deps.t("menu.layout.game_chat_indicator"))
	elseif not chat and _indicator then
		_deps.hide_indicator()
	end
	_indicator = chat
end





-- ====================================
-- ====================================
-- ======= 3/ Focus and keys ==========
-- ====================================
-- ====================================

--- The application in front changed (watcher callback, reload).
--- @param app string|nil Its bundle identifier.
function M.on_front(app)
	if _machine == nil or _games == nil then return end
	local game = GameKeys.is_game(_games, "macos", app)
	local keys = game and (GameChat.keys_for(_settings, "macos", app)) or nil
	if GameChat.focus(_machine, app, game, keys) then
		Logger.debug(LOG, "Game chat: %s in front, %s.", tostring(app), _machine.state)
	end
	apply()
end

--- The modifiers GameChat.key reads, from an event's flags.
local function mods_of(e)
	local flags = e:getFlags()
	return { shift = flags.shift == true, ctrl = flags.ctrl == true, alt = flags.alt == true, meta = flags.cmd == true }
end

--- One physical key-down of the keymap tap.
--- @param e table|userdata The event.
--- @param key_code integer Its key code.
--- @return boolean consume True for the resync chord (deleted).
--- @return string mode The mode that governs the event (GameChat.NONE, GAME or CHAT).
--- @return boolean changed Whether the mode changed after it.
function M.key_down(e, key_code)
	local machine = _machine
	if machine == nil or (machine.state == GameChat.NONE and next(machine.held) == nil) then
		return false, GameChat.NONE, false
	end
	if machine.state ~= GameChat.NONE and key_code == _resync_keycode and _deps.right_option(e) then
		local changed = GameChat.resync(machine)
		if changed then
			Logger.info(LOG, "Game mode forced back in %s.", tostring(machine.app))
			apply()
		end
		return true, GameChat.GAME, changed
	end
	local mode, changed = GameChat.key(machine, _deps.code_of(e, key_code), true, mods_of(e))
	if changed then apply() end
	return false, mode, changed
end

--- One physical key-up: the release follows its press's mode.
--- @param e table|userdata The event.
--- @param key_code integer Its key code.
--- @return string mode
function M.key_up(e, key_code)
	local machine = _machine
	if machine == nil or next(machine.held) == nil then return machine and machine.state or GameChat.NONE end
	return (GameChat.key(machine, _deps.code_of(e, key_code), false))
end

--- Forces game mode back in a game (the resync shortcut).
--- @return boolean changed
function M.resync()
	if _machine == nil then return false end
	local changed = GameChat.resync(_machine)
	if changed then apply() end
	return changed
end

--- The machine's state: GameChat.NONE before the start.
--- @return string
function M.state()
	return _machine and _machine.state or GameChat.NONE
end

--- Whether Ergopti types and remaps now (false in game mode).
--- @return boolean
function M.ergopti_on()
	return GameChat.ergopti_on(M.state())
end

--- Whether game mode found no enabled QWERTY source, for the menu's reason.
--- @return boolean
function M.qwerty_missing()
	return _qwerty_missing
end

--- How many games are listed.
--- @return integer
function M.game_count()
	local count = 0
	for _ in pairs(_games and _games.apps or {}) do count = count + 1 end
	return count
end

--- The bundle identifiers of the listed games, sorted (the Karabiner tap-hold
--- exclusion). Read from config.toml each time, so a regeneration after a menu
--- change sees the change.
--- @return table ids
function M.listed_games()
	if _deps == nil then error("game_chat_mode.listed_games needs M.init first", 2) end
	local games = GameKeys.resolve(_deps.read_config(), _deps.default_for, _deps.report_outdated)
	local ids = {}
	for app in pairs(games.apps) do ids[#ids + 1] = app end
	table.sort(ids)
	return ids
end

return M
