--- metrics/ui/widgets/desk.lua

--- ==============================================================================
--- MODULE: Desktop Widgets (Linux)
--- DESCRIPTION:
--- Gives the shared desk of the widgets (metrics/engine/view/widgets/widget_service.lua)
--- what only Linux knows: its windows, its screens, the sqlite3 program that reads the
--- statistics, the desktop's appearance and the programs that record the screen.
---
--- FEATURES & RATIONALE:
--- 1. The statistics are read by another process, so the daemon that owns the keyboard
---    never waits for them.
--- 2. The mark of what was typed is the date of the history on the disk: nothing is
---    counted on the way of a key.
--- ==============================================================================

local M = {}

local Service = require("metrics.engine.view.widgets.widget_service")
local Timings = require("core.timing.engine.timings")

local SHELL = "/bin/sh"

-- What the daemon hands at each turn.
local _daemon = nil
local _scan = { at = 0, is_shared = false }

local function path()
	return require("settings.engine.paths").state(Service.FILE)
end

--- When a file last changed, in seconds, 0 without one or for an empty one: a reader
--- can leave an empty log beside the history.
local function changed_at(file)
	local stat = require("luv").fs_stat(file)
	return stat and stat.size > 0 and stat.mtime.sec or 0
end

--- Runs the statements in one sqlite3, which answers one line for each.
local function query(statements, done)
	local Command = require("metrics.engine.journal.sqlite_command")
	local command, reason = Command.build(require("settings.engine.paths").metrics_path(), table.concat(statements, "\n"),
		{ flags = { "-readonly" }, busy_timeout_ms = Timings.ms("keystats", "sqlite_read_busy_timeout_ms") })
	if not command then error(reason) end
	local handle = require("core.process.adapters.shell_runner").run_async(SHELL, { "-c", command },
		{ timeout_ms = Timings.ms("ui", "widgets_read_timeout_ms"), max_output_bytes = Timings.count("limits", "widgets_answer_bytes") }, function(result)
			if not result.ok then return done(nil) end
			local answers = {}
			for line in result.stdout:gmatch("[^\n]+") do answers[#answers + 1] = line end
			done(answers)
		end)
	if not handle then done(nil) end
end

--- Whether a program that records the screen runs, asked no more often than the
--- statistics ask it.
local function is_shared()
	local now = require("core.logger.engine.monotonic").now_ms()
	if now < _scan.at then return _scan.is_shared end
	_scan.at = now + Timings.ms("keystats", "av_state_slow_tick_ms")
	local Processes = require("metrics.engine.system.topology_metrics")
	local names = Processes.running_names()
	if not names then return _scan.is_shared end
	local listed = {}
	for _, name in ipairs(require("metrics.engine.view.widgets.widget_catalogue").sharing("linux")) do listed[name] = true end
	_scan.is_shared = false
	for _, name in ipairs(names) do
		if listed[name] then _scan.is_shared = true end
	end
	return _scan.is_shared
end

local function appearance()
	if require("core.ui.adapters.system_accessibility").settings().high_contrast then return "contrast" end
	local Appearance = require("core.ui.adapters.system_appearance")
	Appearance.poll()
	return Appearance.is_dark_now() and "dark" or "light"
end

local function ports()
	local Surface = require("metrics.adapters.widget_surface")
	local I18n = require("core.i18n.engine.i18n")
	if Surface.is_available() then
		require("core.ui.adapters.system_appearance").ensure_started(require("lgi"), require("core.events.loop"), Timings)
	end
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
	local database = require("settings.engine.paths").metrics_path()
	return {
		screens = Surface.screens, show = Surface.show, close = Surface.close, appearance = appearance, query = query,
		letters = function() return select(2, require("keyboard.ui.typed_layout").now()).base end, is_shared = is_shared, language = I18n.get_locale, text = I18n.get,
		is_on = function() return _daemon.is_on() end,
		enable = function() return _daemon.enable() end,
		live = function() return _daemon.live() end,
		typed = function() return changed_at(database) + changed_at(database .. "-wal") end,
		now_ms = function() return require("core.logger.engine.monotonic").now_ms() end,
		today = function() return os.date("%Y-%m-%d"), tonumber(os.date("%u")) end,
		shortcut = function(stored) return require("metrics.engine.view.widgets.widget_desk").shortcut_label(stored, "linux", I18n.get) end,
		application = function(stored) return stored end,
	}
end

--- Starts the widgets of the last time.
--- @param daemon table { is_on() -> boolean whether the statistics are kept, enable() turns them on, live() -> integer the speed now,
---   on_change() rebuilds the menu }
function M.start(daemon)
	_daemon = daemon
	Service.bind({
		read = function() return require("core.fs.adapters.file_system").read_bounded(path(), Timings.count("limits", "widgets_file_bytes")) end,
		write = function(text) return require("core.fs.engine.private_file").replace(path(), text) == true end,
		ports = ports,
		timings = Timings,
		on_change = daemon.on_change,
	})
	Service.restore()
end

--- One turn of the daemon: nothing to do, and nothing loaded, without a widget.
function M.daemon_tick()
	if not Service.is_needed() then return end
	Service.tick()
	require("metrics.adapters.widget_surface").pump(Timings.count("ui", "system_appearance_events_per_poll"))
end

return M
