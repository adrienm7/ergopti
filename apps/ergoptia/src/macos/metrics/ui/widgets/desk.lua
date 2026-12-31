--- metrics/ui/widgets/desk.lua

--- ==============================================================================
--- MODULE: Desktop Widgets (macOS)
--- DESCRIPTION:
--- Gives the shared desk of the widgets (metrics/engine/widgets/widget_service.lua)
--- what only macOS knows: its canvases, its screens, its history of the statistics, its
--- appearance and the applications that record the screen. Runs the desk's turns.
---
--- FEATURES & RATIONALE:
--- 1. No timer without a widget: it starts with the first one and stops with the last.
--- 2. The statements are read one at a time, each in a turn of its own, so none adds to
---    another before a key.
--- 3. The mark of what was typed is the date of the history on the disk: nothing is
---    counted on the way of a key.
--- ==============================================================================

local M = {}

local hs = hs

local Logger = require("core.logger.engine.logger")
local Service = require("metrics.engine.widgets.widget_service")
local TimerScheduler = require("core.events.timer_scheduler")
local Timings = require("core.timing.engine.timings")

local LOG = "metrics.widgets"

-- What the menu hands: whether the statistics are kept, and how it is drawn again.
local _menu = nil
local _timer = nil
local _scan = { at = 0, is_shared = false }

local function path()
	return assert(os.getenv("HOME"), "the desktop widgets need HOME") .. "/"
		.. require("core.fs.engine.app_dirs").macos.support_relative .. "/" .. Service.FILE
end

local function database()
	return require("metrics.engine.journal.log_manager").get_sqlite_path()
end

--- When a file last changed, in seconds; 0 without one.
local function changed_at(file)
	local attributes = file and hs.fs.attributes(file)
	return attributes and attributes.modification or 0
end

--- Reads the statements, one a turn.
local function query(statements, done)
	local Reader = require("metrics.engine.reader.sqlite_reader")
	local answers = {}
	local function next_one()
		local read = Reader.answers(database(), { statements[#answers + 1] })
		if not read then return done(nil) end
		answers[#answers + 1] = read[1]
		if #answers == #statements then return done(answers) end
		TimerScheduler.after(0, next_one)
	end
	TimerScheduler.after(0, next_one)
end

--- Whether an application that records the screen runs, asked no more often than the
--- statistics ask it.
local function is_shared()
	local now = hs.timer.absoluteTime() / 1000000
	if now < _scan.at then return _scan.is_shared end
	_scan.at = now + Timings.ms("keystats", "av_state_slow_tick_ms")
	_scan.is_shared = false
	for _, id in ipairs(require("metrics.engine.widgets.widget_catalogue").sharing("macos")) do
		if require("platform.focus.running_application").by_bundle_id(id) then _scan.is_shared = true end
	end
	return _scan.is_shared
end

local function appearance()
	if require("core.ui.adapters.system_accessibility").display_settings().increase_contrast then return "contrast" end
	return hs.host.interfaceStyle() == "Dark" and "dark" or "light"
end

local function ports()
	local Surface = require("metrics.adapters.widget_surface")
	Surface.listen({
		moving = function(...) return Service.desk():moving(...) end,
		dropped = function(...) Service.desk():dropped(...) end,
		stretched = function(...) Service.desk():stretched(...) end,
	})
	return {
		screens = Surface.screens, show = Surface.show, close = Surface.close, appearance = appearance, query = query,
		is_shared = is_shared, language = require("core.i18n.engine.i18n").get_locale,
		is_on = function() return _menu.is_on() end,
		live = function() return math.floor(require("metrics.engine").get_live_stats().wpm or 0) end,
		typed = function() return changed_at(database()) end,
		now_ms = function() return hs.timer.absoluteTime() / 1000000 end,
		today = function() return os.date("%Y-%m-%d"), tonumber(os.date("%u")) end,
		shortcut = function(stored) return require("metrics.engine.widgets.widget_desk").shortcut_label(stored, "macos") end,
		application = function(stored) return stored end,
	}
end

--- Runs the turns while something needs them.
function M.follow()
	if Service.is_needed() == (_timer ~= nil) then return end
	if _timer then
		if TimerScheduler.cancel(_timer) then _timer = nil end
		return
	end
	local timer, is_armed = TimerScheduler.every(Timings.sec("ui", "widgets_live_ms"), function()
		Service.tick()
		-- The page that was the last to need the turns may have closed.
		if not Service.is_needed() then M.follow() end
	end)
	if is_armed then
		_timer = timer
	else
		Logger.error(LOG, "The desktop widgets have no timer: they show what they showed last.")
	end
end

--- Starts the widgets of the last time. Called at each build of the menu.
--- @param menu table { is_on() -> boolean whether the statistics are kept, on_change() draws the menu again }
function M.start(menu)
	_menu = menu
	if not Service.is_bound() then
		local FileSystem = require("core.fs.adapters.file_system")
		Service.bind({
			read = function() return FileSystem.exists(path()) and FileSystem.read(path()) or nil end,
			write = function(text)
				local folder = path():match("^(.*/)")
				return require("settings.engine.paths").ensure_dir(folder) == true and FileSystem.write(path(), text) == true
			end,
			ports = ports,
			on_change = function()
				M.follow()
				_menu.on_change()
			end,
		})
		Service.restore()
	end
	M.follow()
end

return M
