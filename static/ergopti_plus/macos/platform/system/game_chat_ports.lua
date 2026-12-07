--- platform/system/game_chat_ports.lua

--- ==============================================================================
--- MODULE: Game Chat Ports (Hammerspoon)
--- DESCRIPTION:
--- The native calls of game chat mode (hotstrings/engine/expander/game_chat_mode.lua): the
--- configuration, the application in front and its activations, the physical
--- key of an event, right Option, the enabled input sources and their
--- selection, and the chat badge (the driver's banner, which never becomes
--- the key window, so the keys keep reaching the game). The selection and the badge run on the next runloop turn: a chat key
--- changes them from inside the keymap event tap, which must never stall.
--- The chat detection's ports (M.vision_ports) reach the screen vision service
--- the auto-clicker starts (platform/system/vision/session.lua): its captures
--- and matches run in the launcher's worker and answer through callbacks, and
--- the service keeps at most [screen_vision] capture_keep_requests captures on
--- disk, so a look every 200 ms leaves no trail of files.
--- The owner keeps the rules; this file only calls hs.* and the driver's own
--- adapters.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "platform.system.game_chat_ports"

-- The chat badge: the driver's banner (diagnostics/adapters/progress_banner),
-- which never becomes the key window, so the keys keep reaching the game.
local _badge = nil

--- The chat badge's banner, made at its first use.
--- @return table banner
local function badge()
	if _badge == nil then _badge = require("diagnostics.adapters.progress_banner").new() end
	return _badge
end

--- Runs fn on the next runloop turn.
--- @param what string What it does, for the log.
--- @param fn function
--- @return boolean committed
local function deferred(what, fn)
	local _, committed = require("core.events.timer_scheduler").after(0, fn)
	if committed ~= true then Logger.error(LOG, "The %s could not be scheduled.", what) end
	return committed == true
end

--- The front window's frame in points, nil when none can be read.
local function front_window_frame()
	local ok, window = pcall(hs.window.frontmostWindow)
	if not ok or window == nil then return nil end
	local read, frame = pcall(function() return window:frame() end)
	if not read or type(frame) ~= "table" or not (frame.w and frame.w > 0 and frame.h and frame.h > 0) then return nil end
	return { x = frame.x, y = frame.y, width = frame.w, height = frame.h }
end

--- The chat detection's collaborators (game_chat_mode.init deps.vision).
--- @return table ports
function M.vision_ports()
	local TimerScheduler = require("core.events.timer_scheduler")
	local Timings = require("core.timing.engine.timings")
	local GameChatVision = require("layouts.engine.emulation.game_chat_vision")
	local ConfigPaths = require("settings.engine.paths")
	local options = nil
	local function service() return require("platform.system.vision.session").service() end
	return {
		window = front_window_frame,
		capture_region = function(rect, callback) service().capture_region(rect, callback) end,
		match = function(image, templates, match_options, callback) service().match(image, templates, match_options, callback) end,
		-- References live in the configuration folder's game_chat/, beside config.toml.
		reference_path = function(image)
			return (ConfigPaths.get_config_dir():gsub("/+$", "")) .. "/game_chat/" .. image
		end,
		after = function(ms, fn)
			local handle, committed = TimerScheduler.after(ms / 1000, fn)
			if committed ~= true then Logger.error(LOG, "The next chat look could not be scheduled.") end
			return handle
		end,
		cancel = function(handle) TimerScheduler.cancel(handle) end,
		now = function() return TimerScheduler.now_ns() / 1e6 end,
		limits = function() return GameChatVision.limits(Timings) end,
		-- The anti-sleep matcher's defaults: the same matcher, the same threshold.
		matcher_options = function()
			if options == nil then
				local raw = require("core.fs.adapters.file_system").read(
					require("core.fs.engine.paths").shared("shortcuts/data/auto_click_defaults.json"))
				options = assert(type(raw) == "string" and require("core.text.engine.json").decode(raw),
					"auto_click_defaults.json is not valid JSON")
			end
			return options
		end,
	}
end

--- The collaborators of a chat reference capture (modules/keymap/game_chat_capture.lua).
--- @param save function (ref) -> boolean: writes the reference through the menu's preferences.
--- @return table ports
function M.capture_ports(save)
	assert(type(save) == "function", "the chat capture needs its save port")
	local FileSystem = require("core.fs.adapters.file_system")
	local vision = M.vision_ports()
	local function service() return require("platform.system.vision.session").service() end
	return {
		front_app = function()
			local front = require("platform.focus.window_info").frontmost_application()
			return front and front.bundle_id or nil
		end,
		front_window = function()
			local ok, window = pcall(hs.window.frontmostWindow)
			if not ok or window == nil then return nil end
			local read, id = pcall(function() return window:id() end)
			return read and type(id) == "number" and { id = id } or nil
		end,
		-- The shared notice, as every other menu message.
		hint = function()
			local text = require("core.i18n.engine.i18n").get("menu.layout.game_chat_vision_hint")
			local ok, err = pcall(require("core.ui.engine.notifications").notify, text, nil, "info")
			if not ok then Logger.error(LOG, "The chat capture hint could not be shown: %s", tostring(err)) end
		end,
		-- macOS's own region selection, as « Capture → texte » and « Ajouter un bouton… ».
		select_region = function(callback) require("modules.shortcuts.actions.ocr_capture").select_region(callback) end,
		capture_window = function(id, callback) service().capture_window(id, callback) end,
		match = vision.match,
		matcher_options = vision.matcher_options,
		reference_path = vision.reference_path,
		ensure_dir = function(path) return require("settings.engine.paths").ensure_dir(path) ~= false end,
		copy = function(from, to)
			local bytes = FileSystem.read(from)
			return type(bytes) == "string" and FileSystem.write(to, bytes) == true
		end,
		remove = function(path) FileSystem.remove_exact(path) end,
		save = save,
	}
end

--- The collaborators of game_chat_mode.init.
--- @param options table { read_config = function() -> parsed config.toml }
--- @return table deps
function M.ports(options)
	assert(type(options) == "table" and type(options.read_config) == "function", "game chat ports need read_config")
	local LayoutEmulation = require("modules.keymap.layout_emulation")
	return {
		read_config = options.read_config,
		default_for = require("menu.engine.manifest_reader").default_for,
		report_outdated = function(segments, detail)
			require("settings.engine.migration.outdated").report(segments, detail, Logger)
		end,
		watch_front = function(on_front)
			return require("hotstrings.adapters.front_application").watch(function(bundle_id) on_front(bundle_id) end)
		end,
		frontmost_app = function()
			local front = require("platform.focus.window_info").frontmost_application()
			return front and front.bundle_id or nil
		end,
		code_of = LayoutEmulation.code_of,
		keycode_of = LayoutEmulation.keycode_of,
		-- The device-dependent flag of right Option (NX_DEVICERALTKEYMASK).
		right_option = function(e)
			local right = math.tointeger(hs.eventtap.event.rawFlagMasks.deviceRightAlternate)
			local raw = math.tointeger(e:rawFlags())
			return right ~= nil and raw ~= nil and (raw & right) ~= 0
		end,
		current_source = function() return require("adapters.keyboard_source_probe").current_source_id() end,
		enabled_sources = function()
			local layouts, err = require("adapters.keyboard_source_probe").enabled_layouts()
			if layouts == nil then Logger.error(LOG, "The enabled input sources could not be read: %s", tostring(err)) end
			return layouts
		end,
		select_source = function(name, id)
			return deferred("input source", function()
				local accepted = require("modules.keymap.input_sources").set_input_source_async(name, id, function(ok, _, reason)
					if ok ~= true then Logger.warn(LOG, "Input source %s not selected: %s.", tostring(id), tostring(reason)) end
				end)
				if accepted ~= true then Logger.warn(LOG, "Input source %s refused: another switch is running.", tostring(id)) end
			end)
		end,
		show_indicator = function(text) deferred("chat badge", function() badge().show(text) end) end,
		hide_indicator = function() deferred("chat badge", function() badge().close() end) end,
		t = function(key) return require("core.i18n.engine.i18n").get(key) end,
		vision = M.vision_ports(),
	}
end

return M
