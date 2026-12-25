--- layouts/engine/game_keys_focus.lua

--- ==============================================================================
--- MODULE: Game Keys Focus (Linux)
--- DESCRIPTION:
--- The owner of what a listed game (layout.game_keys_apps) changes while it has
--- the focus: its tap-holds, game mode and chat mode (maintainer decision of
--- 2026-12-07, _shared/layouts/engine/emulation/game_chat.lua) and the session
--- layout. In game mode Ergopti is off for the game and the session layout is a
--- QWERTY one of the user's list, so every game binding sits at its QWERTY
--- place; the game's chat key opens chat mode, where Ergopti types again (over
--- the installed Ergopti XKB layout for a « physical » game when one is listed,
--- maintainer decision of 2026-11-26, else through the emulation); Enter,
--- Escape, a focus change or AltGr+the resync key give game mode back. A game
--- with a reference of its chat box (layout.game_chat_vision) is also looked
--- at (hotstrings/engine/expander/game_chat_look.lua): the screen corrects a chat state the
--- keys lost.
---
--- FEATURES & RATIONALE:
--- 1. One owner of the session layout in games: the layout before the first
---    switch is given back when no switch is wanted any more, so the QWERTY
---    switch of game mode and the installed-layout switch of chat mode never
---    remember each other's layout as the user's.
--- 2. Focus decided on a focus change only (the daemon's focus callback); the
---    key path feeds the shared state machine and reads one table per press.
--- 3. Every collaborator is injected (M.init), so tests drive the switches and
---    the chat keys without a desktop.
--- ==============================================================================

local GameKeys = require("layouts.engine.emulation.game_keys")
local GameChat = require("layouts.engine.emulation.game_chat")
local Logger = require("core.logger.engine.shim")

local M = {}

local LOG = "keymap.game_keys_focus"

-- evdev KEY_RIGHTALT: AltGr on an Ergopti or AZERTY layout, Alt on a US one;
-- the resync chord reads the physical key, whichever role the layout gives it.
local KEY_RIGHTALT = 100

local REQUIRED_DEPS = { "settings", "chat_settings", "emulation", "switcher", "set_game", "registry",
	"held_modifiers", "indicator", "look" }
local LOOK_METHODS = { "update", "key_changed", "settings_changed", "stop", "refused" }

-- XKB layout names whose letters are QWERTY, the closest to US first.
local QWERTY_LAYOUTS = {}
for rank, layout in ipairs({ "us", "gb", "ie", "au", "ca", "es", "latam", "it", "pt", "br", "nl", "dk", "no", "se", "fi",
	"is", "ee", "lv", "lt", "pl", "ro", "tr", "jp", "kr", "cn", "tw", "in", "za", "nz", "ph" }) do
	QWERTY_LAYOUTS[layout] = rank
end
-- The variants of these layouts without QWERTY letters: named so, or holding the word.
local NOT_QWERTY_NAMES = { f = true, mac_f = true }
local NOT_QWERTY_WORDS = { "dvorak", "colemak", "workman", "bepo", "ergopti", "azerty", "qwertz", "neo", "norman",
	"carpalx", "halmak" }

-- Collaborators (M.init) and the focus state.
local _deps = nil
local _app = nil
local _machine = GameChat.new()
local _evdev_to_code = nil
local _right_alt_down = false
-- The session layout: the id this owner selected (nil: the user's own), the
-- user's layout to give back, and whether the selected one is the installed
-- Ergopti layout the emulation lets keys through to.
local _selected = nil
local _previous = nil
local _passing = false
-- Whether the session's layouts were read once: the switcher lists them only
-- after a refresh, which the menu may not have asked for yet.
local _listed = false

--- Takes the collaborators. Called once, before the first focus change.
--- @param deps table { settings = fn() -> GameKeys.resolve result, chat_settings = fn() ->
---   GameChat.resolve result, emulation = fn() -> { active, ergopti } (the layout emulation's
---   status), switcher = fn() -> an input_source_switch switcher, nil when the desktop has
---   none, set_game = fn(boolean) the tap-hold owner told whether a game has the focus,
---   registry = fn() -> decoded physical_keys.json, held_modifiers = fn() -> the keyboard
---   hook's held modifiers, indicator = { show = fn(), hide = fn() } the chat-mode indicator,
---   look = a hotstrings/engine/expander/game_chat_look.lua loop (its visible port calls M.on_vision) }
function M.init(deps)
	if _deps ~= nil then error("game_keys_focus: already initialized", 2) end
	if type(deps) ~= "table" then error("game_keys_focus.init needs its collaborators", 2) end
	for _, name in ipairs(REQUIRED_DEPS) do
		local dep = deps[name]
		local valid = type(dep) == "function"
		if name == "indicator" then valid = type(dep) == "table" and type(dep.show) == "function" and type(dep.hide) == "function" end
		if name == "look" then
			valid = type(dep) == "table"
			for _, method in ipairs(LOOK_METHODS) do valid = valid and type(dep[method]) == "function" end
		end
		if not valid then error("game_keys_focus.init needs " .. name, 2) end
	end
	local registry = deps.registry()
	if type(registry) ~= "table" or type(registry.keys) ~= "table" then
		error("game_keys_focus.init needs the physical-key registry", 2)
	end
	local map = {}
	for code, key in pairs(registry.keys) do
		if type(key) == "table" and type(key.evdev) == "number" and key.kind == "key" then map[key.evdev] = code end
	end
	_deps, _evdev_to_code = deps, map
	Logger.info(LOG, "Game keys focus initialized.")
end





-- ======================================
-- ======================================
-- ======= 1/ The session layouts =======
-- ======================================
-- ======================================

--- The session layout of the installed Ergopti XKB layout, nil when none is listed.
--- @param switcher table|nil
--- @return table|nil choice { id, label, active }
function M.installed_choice(switcher)
	if type(switcher) ~= "table" or type(switcher.choices) ~= "function" then return nil end
	for _, choice in ipairs(switcher.choices()) do
		if type(choice.id) == "string" and choice.id:lower():find("ergopti") then return choice end
	end
	return nil
end

--- Whether a session layout id types QWERTY letters: GNOME "xkb:us+intl",
--- KDE and X11 "us(intl)".
--- @param id any
--- @return boolean
function M.is_qwerty(id)
	if type(id) ~= "string" then return false end
	local spec = id:lower():gsub("^xkb:", "")
	local layout, variant = spec:match("^([%a_]+)[+(]?([%w_%-]*)%)?$")
	if layout == nil or QWERTY_LAYOUTS[layout] == nil then return false end
	for _, word in ipairs(NOT_QWERTY_WORDS) do
		if variant:find(word) then return false end
	end
	return NOT_QWERTY_NAMES[variant] == nil
end

--- The QWERTY layout of the user's list game mode switches to, the closest to
--- US first: nil when the list has none.
--- @param switcher table|nil
--- @return table|nil choice
function M.qwerty_choice(switcher)
	if type(switcher) ~= "table" or type(switcher.choices) ~= "function" then return nil end
	local best, rank = nil, nil
	for _, choice in ipairs(switcher.choices()) do
		if M.is_qwerty(choice.id) then
			local spec = choice.id:lower():gsub("^xkb:", "")
			local layout = spec:match("^([%a_]+)")
			-- A layout without variant before its variants (us before us(intl)).
			local order = QWERTY_LAYOUTS[layout] * 2 + (spec == layout and 0 or 1)
			if rank == nil or order < rank then best, rank = choice, order end
		end
	end
	return best
end

--- The active session layout, nil when the desktop does not say (X11 setxkbmap).
local function active_choice(switcher)
	if type(switcher) ~= "table" or type(switcher.choices) ~= "function" then return nil end
	for _, choice in ipairs(switcher.choices()) do
		if choice.active == true then return choice end
	end
	return nil
end

--- The reason the menu shows when game mode cannot give a game QWERTY letters:
--- the session lists no QWERTY layout. Nil when it does or cannot list.
--- @return string|nil reason_key
function M.no_qwerty_reason()
	if _deps == nil then return nil end
	local switcher = _deps.switcher()
	if type(switcher) ~= "table" or #switcher.choices() == 0 then return nil end
	if M.qwerty_choice(switcher) ~= nil then return nil end
	return "platform_reason.game_chat_no_qwerty_layout"
end





-- ==============================
-- ==============================
-- ======= 2/ Game routes =======
-- ==============================
-- ==============================

--- The capabilities a route reads for an application.
--- @param app string|nil
--- @param settings table|nil The game-key settings already read; read now when nil.
--- @return table caps { installed_layout, game }
--- @return string mode The Ergopti mode: emulation, installed or system.
--- @return table settings The game-key settings they were read with.
function M.caps(app, settings)
	if _deps == nil then error("game_keys_focus.caps needs M.init first", 2) end
	local status = _deps.emulation()
	local switcher = _deps.switcher()
	local installed = M.installed_choice(switcher)
	local mode = GameKeys.MODE_SYSTEM
	if type(status) == "table" and status.active == true then
		mode = GameKeys.MODE_EMULATION
	elseif installed ~= nil and installed.active == true then
		mode = GameKeys.MODE_INSTALLED
	end
	settings = settings or _deps.settings()
	return { installed_layout = installed ~= nil and type(status) == "table" and status.ergopti == true,
		game = GameKeys.is_game(settings, "linux", app) }, mode, settings
end

--- The route of an application in force now.
--- @param app string|nil
--- @return table route GameKeys.route's result.
function M.route(app)
	local caps, mode, settings = M.caps(app)
	return GameKeys.route("linux", mode, (GameKeys.choice_for(settings, "linux", app)), caps)
end

--- The layout the session should have now: QWERTY in game mode (when the active
--- layout is known and not QWERTY), the installed Ergopti layout in chat mode
--- for a « physical » game whose route says so, else the user's own (nil).
--- @return string|nil id
--- @return boolean passing Whether that id is the installed Ergopti layout.
local function wanted_layout(switcher)
	if _machine.state == GameChat.GAME then
		-- Already on a layout this owner chose: keep deciding against the user's own.
		local active = active_choice(switcher)
		local own = _selected ~= nil and _previous or (active and active.id)
		if own == nil or M.is_qwerty(own) then return nil end
		local qwerty = M.qwerty_choice(switcher)
		return qwerty and qwerty.id or nil, false
	end
	if _machine.state == GameChat.CHAT then
		local called, route = pcall(M.route, _app)
		if not called then
			Logger.error(LOG, "The game keys of %s could not be decided: %s.", tostring(_app), tostring(route))
			return nil
		end
		if route.strategy == GameKeys.SWITCH_TO_INSTALLED then
			-- A route says so only where the session lists the installed layout.
			return M.installed_choice(switcher).id, true
		end
	end
	return nil
end

--- Selects the layout the state wants, remembering the user's own once.
local function apply_layout()
	local switcher = _deps.switcher()
	local target, passing = wanted_layout(switcher)
	-- QWERTY is wanted only over a known layout, so the user's own can come back.
	-- Already asked for: a refusal of it stands until another layout is wanted.
	if target == _selected then return end
	if target ~= nil then
		if _selected == nil then
			local active = active_choice(switcher)
			_previous = active and active.id or nil
		end
		_selected, _passing = target, passing
		Logger.start(LOG, "Switching the session layout to '%s' for %s…", target, tostring(_app))
		switcher.select(target, function(ok, detail)
			if ok then
				Logger.success(LOG, "Layout '%s' types in %s.", target, tostring(_app))
			elseif _selected == target then
				-- The emulation types again: the keys follow the letters there.
				_passing = false
				Logger.error(LOG, "Layout '%s' could not be selected for %s: %s.", target, tostring(_app), tostring(detail))
			end
		end)
		return
	end
	_selected, _passing = nil, false
	local previous = _previous
	if previous == nil or type(switcher) ~= "table" then return end
	Logger.start(LOG, "Giving the session layout '%s' back…", previous)
	switcher.select(previous, function(ok, detail)
		if ok then
			Logger.success(LOG, "Layout '%s' is back.", previous)
		else
			Logger.error(LOG, "Layout '%s' could not be given back: %s.", previous, tostring(detail))
		end
	end)
end

--- Applies a state change: the indicator, the layout, then the looks.
--- @param by_keys boolean|nil The keys changed it: the screen waits out its grace.
local function state_changed(by_keys)
	if _machine.state == GameChat.CHAT then _deps.indicator.show() else _deps.indicator.hide() end
	Logger.info(LOG, "Game chat state of %s: %s.", tostring(_app), _machine.state)
	apply_layout()
	if by_keys then _deps.look.key_changed() end
	_deps.look.update(_app, _machine.state)
end

--- Follows a focus change, or the settings of the application in front.
--- @param app string|nil The focused application's WM class or app_id.
function M.on_focus(app)
	if _deps == nil then error("game_keys_focus.on_focus needs M.init first", 2) end
	_app = app
	local listing = _deps.switcher()
	if listing ~= nil and not _listed then
		_listed = true
		-- Decided once the layouts are listed, for the application still focused.
		listing.refresh(function() if _app == app then M.on_focus(app) end end)
		return
	end
	-- A game skips the tap-hold delays, in game mode and chat mode alike.
	local answered, answer = pcall(function() return GameKeys.is_game(_deps.settings(), "linux", app) end)
	local game = answer == true
	if answered then
		_deps.set_game(game)
	else
		Logger.error(LOG, "Whether %s is a game could not be read: %s.", tostring(app), tostring(answer))
	end
	local keys = nil
	if game then
		local called, codes = pcall(function() return (GameChat.keys_for(_deps.chat_settings(), "linux", app)) end)
		if called then
			keys = codes
		else
			Logger.error(LOG, "The chat keys of %s could not be read: %s.", tostring(app), tostring(codes))
			keys = GameChat.resolve({}, require("menu.engine.manifest_reader").default_for).default_keys
		end
	end
	local changed = GameChat.focus(_machine, app, game, keys)
	if changed then
		state_changed()
	else
		apply_layout()
		_deps.look.update(app, _machine.state)
	end
end

--- What the screen shows of the focused game's chat (game_chat_look.lua, once
--- its confirmations agree): the same effects as a change by the keys.
--- @param visible boolean
function M.on_vision(visible)
	if GameChat.vision(_machine, visible) then state_changed() end
end

--- The references changed (a menu edit): the focused game is looked at afresh.
function M.vision_changed()
	if _deps ~= nil then _deps.look.settings_changed() end
end

--- Why the chat looks of a game stopped, nil while they run or never ran.
--- @param app string|nil
--- @return string|nil reason
function M.vision_refused(app)
	return _deps ~= nil and _deps.look.refused(app) or nil
end

--- A pause stops the looks; the resume looks again at the game in front.
--- @param paused boolean
function M.on_pause_change(paused)
	if _deps == nil then return end
	if paused then _deps.look.stop() else _deps.look.update(_app, _machine.state) end
end

--- M.on_focus once the owner is started: the daemon's focus callback runs in
--- replays and sessions that start no focus owner, which have no game to follow.
--- @param app string|nil
function M.follow_focus(app)
	if _deps ~= nil then M.on_focus(app) end
end

--- Reads the settings of the application in front again (a menu choice).
function M.refresh()
	if _deps ~= nil then M.on_focus(_app) end
end





-- ===============================
-- ===============================
-- ======= 3/ The key path =======
-- ===============================
-- ===============================

--- Feeds one physical key transition (the hook's physical-key callback: a down
--- or an up, modifiers included) to the state machine.
--- @param evdev integer
--- @param value integer 1 down, 0 up.
function M.on_physical(evdev, value)
	if _deps == nil then return end
	if evdev == KEY_RIGHTALT then _right_alt_down = value ~= 0 end
	if _machine.state == GameChat.NONE and next(_machine.held) == nil then return end
	local held = _deps.held_modifiers() or {}
	local _, changed = GameChat.key(_machine, _evdev_to_code[evdev], value ~= 0,
		{ shift = held.shift == true, ctrl = held.ctrl == true, alt = held.alt == true, meta = held.meta == true })
	if changed then state_changed(true) end
end

--- The mode a key event belongs to: the mode its press was made in.
--- @param evdev integer|nil
--- @return string state game_chat.lua's NONE, GAME or CHAT.
function M.key_mode(evdev)
	local code = evdev and _evdev_to_code and _evdev_to_code[evdev]
	return (code and _machine.held[code]) or _machine.state
end

--- Whether Ergopti stays off for a key press: game mode in a game.
--- @param evdev integer|nil The key, nil for the state alone.
--- @return boolean
function M.gaming(evdev)
	return not GameChat.ergopti_on(M.key_mode(evdev))
end

--- Whether the hotstrings run for a character typed with a key in the
--- application in front (game mode and hotstrings.disabled_apps).
--- @param evdev integer|nil
--- @param disabled_apps table|nil hotstrings.disabled_apps.
--- @param app string|nil
--- @return boolean
function M.hotstrings_on(evdev, disabled_apps, app)
	return GameChat.hotstrings_on(M.key_mode(evdev), disabled_apps, "linux", app)
end

--- The resync chord: AltGr (the physical right Alt) and the resync key, in a
--- listed game. Consumed, and game mode is back.
--- @param detail table The hook's consumption detail { code, value }.
--- @return boolean consumed
function M.consume_resync(detail)
	if _deps == nil or _machine.state == GameChat.NONE or not _right_alt_down then return false end
	if type(detail) ~= "table" or _evdev_to_code[detail.code] == nil then return false end
	local called, settings = pcall(_deps.chat_settings)
	if not called then
		Logger.error(LOG, "The resync key could not be read: %s.", tostring(settings))
		return false
	end
	if _evdev_to_code[detail.code] ~= settings.resync_key then return false end
	Logger.info(LOG, "Resync chord in %s: back to game mode.", tostring(_app))
	if GameChat.resync(_machine) then state_changed(true) end
	return true
end

--- The resync chord as a person reads it.
--- @return string
function M.resync_label()
	local called, settings = pcall(function() return _deps and _deps.chat_settings() end)
	local code = called and type(settings) == "table" and settings.resync_key
		or require("menu.engine.manifest_reader").default_for(require("settings.engine.keys").KEY.LAYOUT_GAME_CHAT_RESYNC_KEY)
	return "AltGr+" .. GameChat.label(code)
end

--- The state of the application in front: none, game or chat.
--- @return string
function M.chat_state()
	return _machine.state
end

--- Whether M.init ran: a daemon without focus reports has no game to follow.
--- @return boolean
function M.is_initialised() return _deps ~= nil end

--- Whether the emulation leaves the focused application's keys to the
--- installed Ergopti layout.
--- @return boolean
function M.passes_through()
	return _passing
end

--- The application last focused, for the menu's per-application rows.
--- @return string|nil
function M.current_app()
	return _app
end

--- Forgets the collaborators and the focus state (test seam).
function M._reset_for_test()
	_deps, _app, _passing, _previous, _selected, _listed = nil, nil, false, nil, nil, false
	_machine, _evdev_to_code, _right_alt_down = GameChat.new(), nil, false
end





-- =======================================
-- =======================================
-- ======= 4/ Daemon collaborators =======
-- =======================================
-- =======================================

--- The daemon's collaborators.
--- @param ports table|nil { notify = fn(text) the chat-mode indicator's surface }
--- @return table deps
function M.production_deps(ports)
	local Preferences = require("layouts.engine.registry.emulation_preferences")
	local notify = type(ports) == "table" and ports.notify or nil
	return {
		settings = function() return Preferences.game_keys() end,
		chat_settings = function() return Preferences.game_chat() end,
		emulation = function() return require("layouts.engine.registry.emulation").status() end,
		switcher = function()
			local Pause = require("layouts.engine.emulation.pause_layout_switch")
			return Pause.is_initialised() and Pause.switcher() or nil
		end,
		set_game = function(game)
			local TapHolds = require("tap_hold.engine.manager")
			if TapHolds.is_initialized() and TapHolds.set_game(game) ~= true then
				Logger.error(LOG, "The tap-holds could not follow the game focus.")
			end
		end,
		registry = function()
			local Json = require("core.text.engine.json")
			local text = require("core.fs.adapters.file_system").read(
				require("core.fs.engine.paths").shared("layouts/data/keycodes/physical_keys.json"))
			if type(text) ~= "string" then error("game_keys_focus: physical_keys.json is unreadable") end
			return Json.decode(text)
		end,
		held_modifiers = function() return require("platform.input.keyboard_hook").held_modifiers() end,
		-- A desktop notification, the one transient surface the daemon owns
		-- outside the hotstring preview: it expires by itself, so leaving chat
		-- mode has nothing to take down.
		look = require("hotstrings.engine.expander.game_chat_look").new(M.look_ports()),
		indicator = {
			show = function()
				if notify == nil then return end
				local ok, i18n = pcall(require, "core.i18n.engine.i18n")
				local text = ok and i18n.get("menu.layout.game_chat_indicator") or nil
				if type(text) == "string" and text ~= "" then notify(text) end
			end,
			hide = function() end,
		},
	}
end

--- The daemon's ports of the chat looks (hotstrings/engine/expander/game_chat_look.lua):
--- the shared vision policy's settings and limits, the X focus and the screen
--- vision service's window capture, the reference PNG decoded once per content.
--- @return table ports
function M.look_ports()
	local Look = require("hotstrings.engine.expander.game_chat_look")
	local Vision = require("layouts.engine.emulation.game_chat_vision")
	local Timers = require("core.events.timer_scheduler")
	local decoded, defaults = {}, nil
	-- One session starts the screen vision service for every caller.
	local function service()
		return require("platform.system.vision.session").service()
	end
	-- The matcher options (auto_click_defaults.json), read once.
	local function matcher_defaults()
		if defaults == nil then
			defaults = require("core.text.engine.json").decode(require("core.fs.adapters.file_system").read(
				require("core.fs.engine.paths").shared("shortcuts/data/auto_click_defaults.json")))
			if type(defaults) ~= "table" then error("auto_click_defaults.json is unreadable") end
		end
		return defaults
	end
	return {
		settings = function() return require("layouts.engine.registry.emulation_preferences").game_chat_vision() end,
		limits = function() return Vision.limits(require("core.timing.engine.timings")) end,
		state = function() return _machine.state end,
		now_ms = require("core.logger.engine.monotonic").now_ms,
		after = function(ms, callback)
			local handle = Timers.after(ms / 1000, callback)
			return { stop = function() Timers.cancel(handle) end }
		end,
		window = function(app)
			local Focus = require("platform.focus.x11_focus")
			local window = Focus.query()
			-- A native Wayland window has no X window: the screen cannot be read silently there.
			local class = window and Focus.window_class(window) or nil
			if window == nil or type(class) ~= "string" or class:lower() ~= tostring(app):lower() then
				if os.getenv("WAYLAND_DISPLAY") ~= nil and os.getenv("WAYLAND_DISPLAY") ~= "" then
					return nil, "capture_wayland_region"
				end
				return nil
			end
			return window
		end,
		frame = function(window) return service().window_frame(window) end,
		capture = function(window, part, callback) service().capture_window_part(window, part, callback) end,
		template = function(ref)
			local path = require("settings.engine.paths").config(Look.FOLDER .. "/" .. ref.image)
			local bytes = require("core.fs.adapters.file_system").read(path)
			if type(bytes) ~= "string" then return nil, "template_unreadable" end
			if decoded[path] ~= nil and decoded[path].bytes == bytes then return decoded[path].image end
			local Json = require("core.text.engine.json")
			local steps = Json.decode(require("core.fs.adapters.file_system").read(
				require("core.fs.engine.paths").shared("shortcuts/data/workflows/steps.json")))
			local image, reason = require("platform.system.vision.png_codec").decode_gray(bytes,
				steps.limits.template_pixels_max)
			if image == nil then return nil, reason or "template_unreadable" end
			decoded[path] = { bytes = bytes, image = image }
			return image
		end,
		match = function(image, template, callback)
			service().match(image, { template }, matcher_defaults(), function(hits) callback(hits[1]) end)
		end,
		threshold = function() return matcher_defaults().threshold end,
		visible = function(visible) M.on_vision(visible) end,
	}
end

--- Initializes the module with the daemon's collaborators.
--- @param ports table|nil M.production_deps's ports.
function M.start(ports)
	M.init(M.production_deps(ports))
end

return M
