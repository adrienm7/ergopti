--- tests/unit/diagnostics/ui/field_check/field_check_fixture.lua

--- ==============================================================================
--- MODULE: Field Check Behaviour Fixture (macOS)
--- DESCRIPTION:
--- Loads diagnostics/ui/field_check/init.lua over a scripted engine, report,
--- progress controller and services for the behaviour tests of this folder.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = { "diagnostics.ui.field_check", "core.logger.engine.logger", "core.i18n.engine.i18n",
	"diagnostics.engine.field_check.field_check", "diagnostics.engine.field_check.field_report",
	"diagnostics.ui.field_check.field_report_progress", "core.fs.adapters.json_codec" }

--- Loads the module over a scripted engine, report and progress controller.
--- @param body function(Window, world, services)
function M.with_window(body)
	helpers.with_fresh_modules(MODULES, function()
		local world = { log = {}, notes = {}, alerts = {}, copies = {}, delays = {}, cancels = 0, closes = 0,
			shown = {}, ticks = {}, running = false, start_answer = true, now = 0, controllers = {},
			fronts = 0, has = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "warn", "error", "success", "evidence", "start" }) do
			logger[level] = function(_, message, ...)
				world.log[#world.log + 1] = level .. "|" .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key)
				if key == "field_check.keys_prompt" then return "watch {1} s" end
				if key == "test_progress.left" then return "left {1}" end
				return "[" .. key .. "]"
			end,
			has = function(key) return world.has[key] == true end,
			format = function(key, ...) return key .. "|" .. table.concat({ ... }, "|") end,
		}
		package.loaded["diagnostics.engine.field_check.field_check"] = {
			is_running = function() return world.running end,
			run = function(check, ports, done)
				world.check, world.ran_ports, world.finish = check, ports, done
				return world.start_answer
			end,
			format_text = function(result) return "report of " .. result end,
		}
		package.loaded["diagnostics.engine.field_check.field_report"] = {
			summary = function(opts)
				world.summary_opts = opts
				return { interrupted = opts.done.interrupted == true, passed = opts.done.passed == true }
			end,
			format_log_line = function() return "LINE" end,
			format_text = function() return "TEXT" end,
			save_run = function(opts)
				world.save_opts = opts
				return "details", "file"
			end,
		}
		package.loaded["diagnostics.ui.field_check.field_report_progress"] = { new = function(opts)
			local controller = { opts = opts, events = {} }
			function controller.attach(run) controller.run = run end
			function controller.started(step) controller.events[#controller.events + 1] = "started:" .. step.id end
			function controller.recorded(id, verdict)
				controller.events[#controller.events + 1] = "recorded:" .. id .. ":" .. verdict
			end
			function controller.finished(...) controller.finish_args = { ... } end
			function controller.lost(why) controller.events[#controller.events + 1] = "lost:" .. why end
			world.controllers[#world.controllers + 1] = controller
			return controller
		end }
		local Window = require("diagnostics.ui.field_check")
		Window._reset()
		local services = {
			ports = function() return { now_ms = function() return world.now end } end,
			notify = function(title, text, kind) world.notes[#world.notes + 1] = { title, text, kind } end,
			alert = function(...)
				world.alerts[#world.alerts + 1] = { ... }
				return world.click
			end,
			copy = function(text) world.copies[#world.copies + 1] = text; return world.copy_answer end,
			after = function(seconds, fn) world.delays[#world.delays + 1] = seconds; fn() end,
			every = function(_, fn) world.ticks[#world.ticks + 1] = fn; return "handle" end,
			cancel = function(handle) world.cancels = world.cancels + (handle == "handle" and 1 or 100) end,
			progress = {
				show = function(text) world.shown[#world.shown + 1] = text end,
				close = function() world.closes = world.closes + 1 end,
			},
			coverage = function() return "coverage" end,
			window = function(owner) world.windowed_for = owner; return world.window_answer end,
			bring_to_front = function() world.fronts = world.fronts + 1; return world.front_answer end,
			interrupted_run = function() return world.interrupted end,
			effects = { open_folder = function(dir, done) world.folder = dir; done(world.folder_answer) end },
		}
		body(Window, world, services)
	end)
end

function M.logged(world, line)
	for _, entry in ipairs(world.log) do
		if entry == line then return true end
	end
	return false
end

--- A session handing back a run of the given steps.
function M.session_of(world, steps, answer)
	local session = {}
	function session:cancel_in_app() world.cancelled_session = self == session return "cancel-answer" end
	function session:submit_in_app(observer)
		world.observer = observer
		if answer then return nil, answer end
		return { steps = steps, not_run = { "nr" } }
	end
	return session
end

function M.handoff() return require("core.timing.engine.timings").sec("ui", "ui_handoff_ms") end

return M
