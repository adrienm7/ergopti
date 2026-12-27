--- tests/unit/keyboard/engine/install_reports/runtime_install_progress_world.lua

--- ==============================================================================
--- MODULE: Install Progress Presenter World
--- DESCRIPTION:
--- Attaches keyboard/ui/runtime_install_progress.lua to a recording window,
--- menu bar, timer and dialog, with translations that echo their key and
--- arguments, so a test reads exactly what the user is shown.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local M = {}

local MODULES = {
	"ai.ui.owned_runtime_install",
	"core.events.timer_scheduler",
	"core.fs.adapters.file_system",
	"core.i18n.engine.i18n",
	"core.logger.engine.logger",
	"core.timing.engine.deferred_work",
	"core.timing.engine.timings",
	"core.ui.engine.dialog_util",
	"keyboard.engine.runtime.install_progress",
	"keyboard.engine.runtime.install_step_log",
	"keyboard.ui.runtime_install_progress",
	"menu.ui",
	"updater.ui.download_window",
}

--- Echoes a translation key, without the install's prefix, and its arguments.
local function echo(key, ...)
	local parts = { (key:gsub("^karabiner%.install_progress%.", "")) }
	for _, value in ipairs({ ... }) do parts[#parts + 1] = tostring(value) end
	return table.concat(parts, "|")
end

--- Builds the shared window double. `world.refuses_window` keeps it closed and
--- `world.hide_lingers` leaves it on screen when it is told to hide.
--- @param world table Observations.
--- @return table window
function M.window(world)
	local function record(name)
		return function(...)
			local parts = { name }
			for _, value in ipairs({ ... }) do parts[#parts + 1] = tostring(value) end
			world.calls[#world.calls + 1] = table.concat(parts, " ")
		end
	end
	return {
		show = function(options)
			record("show")(options.kind)
			world.on_cancel = options.on_cancel
			if world.refuses_window then return false end
			world.session, world.active = world.session + 1, true
			return true
		end,
		session_id = function() return world.session end,
		is_active = function() return world.active end,
		hide = function() record("hide")(); if not world.hide_lingers then world.active = false end end,
		set_step = record("step"),
		set_progress = record("progress"),
		transfer = record("transfer"),
		complete = record("complete"),
		set_error = record("error"),
		set_step_log = function(lines) world.log = lines; world.log_writes = world.log_writes + 1 end,
	}
end

--- Builds the presenter's injected dependencies over a world.
--- @param world table Observations.
--- @return table deps
function M.deps(world)
	return {
		window = M.window(world),
		now = function() return world.clock end,
		every = function(seconds, fn)
			world.timers[#world.timers + 1] = { seconds = seconds, fire = fn }
			return #world.timers
		end,
		cancel = function(handle) world.cancelled[#world.cancelled + 1] = handle or "no timer" end,
		frame_sec = 0.25,
		size = function(path) world.sized = path; return world.size end,
		defer = function(fn, label)
			world.deferred[#world.deferred + 1] = { run = fn, label = label }
			return not world.refuses_defer
		end,
		alert = function(...) world.alerts[#world.alerts + 1] = { ... }; return world.answer end,
		menubar = function(text, tooltip) world.menubar[#world.menubar + 1] = { text or "", tooltip or "" } end,
		log_path = function() return "/logs/today.log" end,
	}
end

--- Runs a scenario with a fresh presenter, not attached yet.
--- @param run function fn(world, Presenter, Progress).
function M.with_presenter(run)
	helpers.with_fresh_modules(MODULES, function()
		local logger, lines = Log.new()
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = { get = echo, format = echo }
		package.loaded["ai.ui.owned_runtime_install"] = {
			reason_sentence = function(reason) return "because " .. tostring(reason) end,
		}
		local world = { active = false, alerts = {}, calls = {}, cancelled = {}, clock = 10, deferred = {}, lines = lines,
			log_writes = 0, menubar = {}, session = 0, timers = {} }
		run(world, require("keyboard.ui.runtime_install_progress"), require("keyboard.engine.runtime.install_progress"))
	end)
end

--- Runs a scenario with an attached presenter.
--- @param run function fn(world, Progress, Presenter).
function M.attached(run)
	M.with_presenter(function(world, Presenter, Progress)
		Presenter.attach(M.deps(world))
		run(world, Progress, Presenter)
	end)
end

--- The lines of the step log on screen, as "state text" strings.
--- @param world table Observations.
--- @return table texts
function M.log_texts(world)
	local texts = {}
	for index, line in ipairs(world.log or {}) do texts[index] = line.state .. " " .. line.text end
	return texts
end

return M
