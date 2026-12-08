--- hotstrings/engine/expander/game_chat_mode.lua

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
--- 2. No OS call here: the ports (platform/system/game_chat_ports.lua) read the
---    configuration, the application in front, the input sources and draw the
---    indicator, so the key path costs table lookups only.
--- 3. The input source is switched by this owner only, and given back: the one
---    selected before game mode returns on chat mode and when the game leaves
---    the front. Without an enabled QWERTY source the source is kept (the keys
---    still keep their physical place) and the menu says why.
--- 4. A paused driver switches nothing: the pause gives the source back and
---    hides the badge (M.set_paused, from the menu's pause listener).
--- 5. Chat detection on screen (layout.game_chat_vision, phase 2): while a game
---    with a reference is in front, its chat region alone is captured and
---    matched in the launcher's vision worker, paced and confirmed by
---    _shared/layouts/engine/emulation/game_chat_vision.lua. A look runs on a
---    one-shot timer and answers through callbacks, so the keymap tap never
---    waits on one; a refusal (Screen Recording not granted) stops the looks
---    for that game until it comes back to the front or the settings change,
---    and the menu shows why. The chat key stays the instant trigger.
--- ==============================================================================

local GameChat = require("layouts.engine.emulation.game_chat")
local GameKeys = require("layouts.engine.emulation.game_keys")
local GameChatVision = require("layouts.engine.emulation.game_chat_vision")
local Logger = require("core.logger.engine.logger")
local TableUtil = require("core.text.engine.table_util")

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
-- The ports of the chat detection (deps.vision).
local REQUIRED_VISION = { "window", "capture_region", "match", "reference_path", "after", "cancel", "now", "limits",
	"matcher_options" }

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
local _vision_settings = nil -- game_chat_vision.lua resolve result: the references and the interval
-- The looks at the game in front: its app, reference, tracker and pending timer;
-- generation drops the answer of a look that outlived its run.
local _look = { app = nil, ref = nil, tracker = nil, timer = nil, generation = 0 }
local _refused = {}     -- bundle id -> the reason its looks stopped, for the menu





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
---   t(key) -> string, vision = { window() -> { x, y, width, height }|nil (the front window, in points),
---   capture_region(rect, callback(image|nil, reason)), match(image, templates, options,
---   callback(hits, refused)), reference_path(image) -> path, after(ms, fn) -> handle, cancel(handle),
---   now() -> ms, limits() -> game_chat_vision.lua limits, matcher_options() -> table } }
function M.init(deps)
	if _deps ~= nil then error("game_chat_mode: already initialized", 2) end
	if type(deps) ~= "table" then error("game_chat_mode.init needs its collaborators", 2) end
	for _, name in ipairs(REQUIRED_DEPS) do
		if type(deps[name]) ~= "function" then error("game_chat_mode.init needs " .. name, 2) end
	end
	if type(deps.vision) ~= "table" then error("game_chat_mode.init needs its vision ports", 2) end
	for _, name in ipairs(REQUIRED_VISION) do
		if type(deps.vision[name]) ~= "function" then error("game_chat_mode.init needs vision." .. name, 2) end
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
	_vision_settings = GameChatVision.resolve(config, _deps.default_for, _deps.report_outdated)
	-- New settings: every game may look again, and the running looks restart.
	_refused = {}
	M._stop_looks()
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
	if _deps ~= nil and _look.timer ~= nil then _deps.vision.cancel(_look.timer) end
	_deps, _machine, _games, _settings, _resync_keycode, _watcher = nil, nil, nil, nil, nil, nil
	_switched, _qwerty_missing, _indicator, _paused = nil, false, false, false
	_vision_settings, _refused = nil, {}
	_look = { app = nil, ref = nil, tracker = nil, timer = nil, generation = 0 }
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

local sync_looks

--- Applies the machine's state: the source, the chat badge and the looks.
local function apply()
	local state = _paused and GameChat.NONE or _machine.state
	sync_looks(state)
	if GameChat.wants_qwerty(state) then ensure_qwerty() else restore_source() end
	local chat = state == GameChat.CHAT
	if chat and not _indicator then
		_deps.show_indicator(_deps.t("menu.layout.game_chat_indicator"))
	elseif not chat and _indicator then
		_deps.hide_indicator()
	end
	_indicator = chat
end





-- ===========================================
-- ===========================================
-- ======= 3/ Chat detection on screen =======
-- ===========================================
-- ===========================================

--- Stops the looks: the pending timer is cancelled and a look still running
--- has its answer dropped.
function M._stop_looks()
	if _look.timer ~= nil and _deps ~= nil then _deps.vision.cancel(_look.timer) end
	if _look.tracker ~= nil then Logger.debug(LOG, "Chat detection stopped in %s.", tostring(_look.app)) end
	_look = { app = nil, ref = nil, tracker = nil, timer = nil, generation = _look.generation + 1 }
end

--- Stops the looks of the game in front for a reason, kept for the menu and logged once.
local function refuse(app, reason)
	if _refused[app] == nil then
		Logger.warn(LOG, "Chat detection off in %s: %s; the chat key alone switches the mode.", tostring(app), tostring(reason))
	end
	_refused[app] = reason
	M._stop_looks()
end

local look

--- Arms the next look of the current run.
local function schedule(delay_ms)
	local generation = _look.generation
	_look.timer = _deps.vision.after(delay_ms, function()
		if generation ~= _look.generation then return end
		_look.timer = nil
		look(generation)
	end)
end

--- One look's outcome, applied: the mode the screen asks for, the next wait.
local function settle(generation, outcome_look, elapsed_ms)
	if generation ~= _look.generation or _look.tracker == nil then return end
	elapsed_ms = math.floor(elapsed_ms + 0.5)
	local vision = _deps.vision
	local limits = vision.limits()
	local outcome = GameChatVision.observe(_look.tracker, _machine.state, outcome_look, vision.now(), limits)
	if outcome.stop ~= nil then
		refuse(_look.app, outcome.stop)
		return
	end
	if outcome.visible ~= nil and GameChat.vision(_machine, outcome.visible) then
		Logger.info(LOG, "Chat %s on screen in %s: %s.", outcome.visible and "seen" or "gone", tostring(_look.app),
			_machine.state)
		apply()
		if generation ~= _look.generation then return end
	end
	local before = _look.tracker.interval_ms
	local delay = GameChatVision.next_delay(_look.tracker, elapsed_ms, limits)
	Logger.debug(LOG, "Chat look in %s: %s in %d ms.", tostring(_look.app),
		outcome_look.visible and "seen" or "not seen", elapsed_ms)
	if delay ~= before then
		Logger.info(LOG, "Chat looks in %s every %d ms (a look took %d ms, budget %d ms).", tostring(_look.app), delay,
			elapsed_ms, limits.budget_ms)
	end
	schedule(delay)
end

--- One look: the region of the front window, captured and matched.
look = function(generation)
	local vision = _deps.vision
	local ref, app = _look.ref, _look.app
	local frame = vision.window()
	if frame == nil then
		-- No window to look at this time (a Space switch): try again later.
		schedule(_look.tracker.interval_ms)
		return
	end
	local rect, reason = GameChatVision.region(ref, frame, vision.limits())
	if rect == nil then
		refuse(app, reason)
		return
	end
	local started = vision.now()
	vision.capture_region(rect, function(image, capture_reason)
		if generation ~= _look.generation then return end
		if image == nil then
			settle(generation, { reason = capture_reason or "capture_unavailable" }, vision.now() - started)
			return
		end
		local options = vision.matcher_options()
		local templates = { { id = "chat", path = vision.reference_path(ref.image),
			threshold = ref.threshold or options.threshold } }
		vision.match(image, templates, options, function(hits, refused)
			if generation ~= _look.generation then return end
			local refusal = type(refused) == "table" and refused.chat or nil
			if refusal ~= nil then
				settle(generation, { reason = refusal }, vision.now() - started)
				return
			end
			settle(generation, { visible = type(hits) == "table" and #hits > 0 }, vision.now() - started)
		end)
	end)
end

--- Starts or stops the looks for the machine's state: they run while a game
--- with a reference is in front, in game or chat mode, and the driver runs.
sync_looks = function(state)
	local app = _machine.app
	local ref = (state == GameChat.GAME or state == GameChat.CHAT) and _vision_settings ~= nil
		and GameChatVision.ref_for(_vision_settings, "macos", app) or nil
	if ref == nil then
		if _look.tracker ~= nil then M._stop_looks() end
		return
	end
	if _look.tracker ~= nil and _look.app == app then return end
	if _refused[app] ~= nil then return end
	local ok, reason = GameChatVision.detector_ok(ref)
	if not ok then
		refuse(app, reason)
		return
	end
	M._stop_looks()
	_look.app, _look.ref, _look.tracker = app, ref, GameChatVision.new(_vision_settings.interval_ms)
	Logger.debug(LOG, "Chat detection started in %s, every %d ms.", tostring(app), _vision_settings.interval_ms)
	schedule(_look.tracker.interval_ms)
end

--- The keys changed the mode: the screen is not trusted for a while.
local function keys_changed()
	if _look.tracker ~= nil then
		GameChatVision.key_changed(_look.tracker, _deps.vision.now(), _deps.vision.limits())
	end
end

--- Why the looks stopped in a game, for the menu; nil while they run or never ran.
--- @param app string|nil
--- @return string|nil reason
function M.vision_refusal(app)
	return app and _refused[app] or nil
end





-- ====================================
-- ====================================
-- ======= 4/ Focus and keys ==========
-- ====================================
-- ====================================

--- The application in front changed (watcher callback, reload).
--- @param app string|nil Its bundle identifier.
function M.on_front(app)
	if _machine == nil or _games == nil then return end
	local game = GameKeys.is_game(_games, "macos", app)
	local keys = game and (GameChat.keys_for(_settings, "macos", app)) or nil
	-- A game that comes back to the front may look again (a permission granted meanwhile).
	if app ~= _machine.app and _machine.app ~= nil then _refused[_machine.app] = nil end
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
			keys_changed()
			apply()
		end
		return true, GameChat.GAME, changed
	end
	local mode, changed = GameChat.key(machine, _deps.code_of(e, key_code), true, mods_of(e))
	if changed then
		keys_changed()
		apply()
	end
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
	if changed then
		keys_changed()
		apply()
	end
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
	return TableUtil.count(_games and _games.apps or {})
end

--- The bundle identifiers of the listed games, sorted (the Karabiner tap-hold
--- exclusion). Read from config.toml each time, so a regeneration after a menu
--- change sees the change.
--- @return table ids
function M.listed_games()
	if _deps == nil then error("game_chat_mode.listed_games needs M.init first", 2) end
	local games = GameKeys.resolve(_deps.read_config(), _deps.default_for, _deps.report_outdated)
	return TableUtil.sorted_keys(games.apps)
end

return M
