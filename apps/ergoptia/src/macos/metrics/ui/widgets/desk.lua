--- metrics/ui/widgets/desk.lua

--- ==============================================================================
--- MODULE: Desktop Widgets (macOS)
--- DESCRIPTION:
--- Gives the shared desk of the widgets (metrics/engine/view/widgets/widget_service.lua)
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

local Logger = require("core.logger.engine.logger")
local Service = require("metrics.engine.view.widgets.widget_service")
local System = require("metrics.adapters.widget_system")
local TimerScheduler = require("core.events.timer_scheduler")
local Timings = require("core.timing.engine.timings")

local LOG = "metrics.widgets"

-- What the menu hands: whether the statistics are kept, what the keys type, and how it
-- is drawn again.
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

--- Reads the statements, one a turn.
local function query(statements, done)
	local Reader = require("metrics.engine.reader.statement_reader")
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

--- A clock that never goes back: a change of the date of the Mac delays no turn.
local function now_ms()
	return TimerScheduler.now_ns() / 1000000
end

--- Whether an application that records the screen runs, asked no more often than the
--- statistics ask it.
local function is_shared()
	local now = now_ms()
	if now < _scan.at then return _scan.is_shared end
	_scan.at = now + Timings.ms("keystats", "av_state_slow_tick_ms")
	_scan.is_shared = false
	for _, id in ipairs(require("metrics.engine.view.widgets.widget_catalogue").sharing("macos")) do
		if require("platform.focus.running_application").by_bundle_id(id) then _scan.is_shared = true end
	end
	return _scan.is_shared
end

local function appearance()
	if require("core.ui.adapters.system_accessibility").display_settings().increase_contrast then return "contrast" end
	return System.is_dark() and "dark" or "light"
end

local function ports()
	local Surface = require("metrics.adapters.widget_surface")
	local I18n = require("core.i18n.engine.i18n")
	Surface.listen({
		moving = function(...) return Service.desk():moving(...) end,
		dropped = function(...) Service.desk():dropped(...) end,
		stretched = function(...) Service.desk():stretched(...) end,
		menu = function(id)
			local WidgetMenu = require("metrics.engine.view.widgets.widget_menu")
			return WidgetMenu.of_widget(require("menu.engine.manifest_menu"),
				WidgetMenu.build(require("metrics.ui.widgets.window"), id))
		end,
	})
	return {
		screens = Surface.screens, show = Surface.show, close = Surface.close, appearance = appearance, query = query,
		letters = function() return _menu.letters() end, is_shared = is_shared, language = I18n.get_locale, text = I18n.get,
		is_on = function() return _menu.is_on() end,
		enable = function() return _menu.enable() end,
		live = function() return math.floor(require("metrics.engine").get_live_stats().wpm or 0) end,
		typed = function() return System.changed_at(database()) end,
		now_ms = now_ms,
		today = function() return os.date("%Y-%m-%d"), tonumber(os.date("%u")) end,
		shortcut = function(stored) return require("metrics.engine.view.widgets.widget_desk").shortcut_label(stored, "macos", I18n.get) end,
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
--- @param menu table { is_on() -> boolean whether the statistics are kept, enable() turns them on, on_change() draws the menu again,
---   letters() -> KeyboardEvent.code -> what the key types }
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
			timings = Timings,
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
