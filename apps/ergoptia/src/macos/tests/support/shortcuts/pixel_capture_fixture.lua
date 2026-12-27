--- tests/support/shortcuts/pixel_capture_fixture.lua

--- ==============================================================================
--- MODULE: Pixel Capture Fixture Support
--- DESCRIPTION:
--- Loads the real system_pixel owner over recording doubles of the native task,
--- temporary file, capture verdict, clipboard and log contracts. Each task
--- carries its own knobs so a scenario refuses exactly one native answer.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = {
	"shortcuts.engine.actions.system_pixel", "shortcuts.engine.actions.screen_capture_flow",
	"core.ui.engine.notifications", "core.logger.engine.logger", "core.i18n.engine.i18n",
	"core.fs.adapters.file_system", "core.process.adapters.task_lifecycle",
	"ai.adapters.python_interpreter", "ai.ui.python_runtime_offer",
}

local LOG_LEVELS = { "trace", "debug", "info", "start", "success", "done", "warn", "error" }

local function answer(value, what)
	if value == "throw" then error(what .. " exploded") end
	return value
end

local function build_task(label, executable, callback, args)
	local task = { label = label, executable = executable, args = args, running = false,
		start_result = true, terminate_result = true, terminations = 0, starts = 0 }
	function task.deliver(...) task.running = false; return callback(...) end
	function task:isRunning()
		if self.probe then return self.probe() end
		return self.running
	end
	function task:terminate()
		self.terminations = self.terminations + 1
		if self.on_terminate then self.on_terminate() end
		return answer(self.terminate_result, "terminate")
	end
	return task
end

--- Publishes the logger, notification, translation and file doubles.
local function install_services(fx)
	local logger = {}
	for _, level in ipairs(LOG_LEVELS) do
		logger[level] = function(tag, format, ...)
			fx.tags[tag] = true
			fx.logs[#fx.logs + 1] = level .. " " .. string.format(format, ...)
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(message, _, level)
			fx.notifications[#fx.notifications + 1] = { message, level }
		end,
	}
	package.loaded["core.i18n.engine.i18n"] = {
		get = function(key)
			if key == "shortcuts.color_copied" then return key .. " %s" end
			return key
		end,
	}
	package.loaded["core.fs.adapters.file_system"] = {
		create_secure_temp_file = function()
			local path = "/private/tmp/capture-" .. (#fx.created + 1)
			fx.created[#fx.created + 1] = path
			if fx.on_create then return fx.on_create(path) end
			return path
		end,
		remove_exact = function(path)
			fx.removed[#fx.removed + 1] = path or "<nil>"
			if fx.on_remove then return fx.on_remove(path) end
			return true
		end,
		-- The file reads as present unless a scenario says otherwise: a removal
		-- that answered true is the proof, not a second look.
		classify_no_follow = function()
			if fx.on_classify then return fx.on_classify() end
			return { mode = "file" }, "ok"
		end,
	}
end

--- Publishes the task, capture verdict and interpreter doubles.
local function install_capture_ports(fx)
	package.loaded["core.process.adapters.task_lifecycle"] = {
		native = function(label, executable, callback, args)
			local task = build_task(label, executable, callback, args)
			fx.tasks[#fx.tasks + 1] = task
			if fx.on_native then return fx.on_native(task) end
			return task
		end,
		start = function(task)
			task.starts = task.starts + 1
			task.running = task.start_result == true
			if task.on_start then task.on_start() end
			return answer(task.start_result, "start")
		end,
	}
	package.loaded["shortcuts.engine.actions.screen_capture_flow"] = {
		OUTCOME_COPIED = "copied", OUTCOME_CANCELLED = "cancelled", OUTCOME_FAILED = "failed",
		ensure_permission = function(context)
			fx.permissions[#fx.permissions + 1] = context
			return fx.permission
		end,
		clipboard_mark = function()
			if fx.on_mark then fx.on_mark() end
			return 41
		end,
		settle = function(capture)
			fx.settles[#fx.settles + 1] = capture
			if fx.on_settle then fx.on_settle(capture) end
			return fx.outcome, "verdict detail"
		end,
	}
	package.loaded["ai.adapters.python_interpreter"] = {
		resolve = function()
			if fx.on_resolve then fx.on_resolve() end
			return fx.python, "missing"
		end,
	}
	package.loaded["ai.ui.python_runtime_offer"] = {
		offer = function(state) fx.offers[#fx.offers + 1] = state end,
	}
end

--- Publishes the native pointer and clipboard surface.
local function install_native(fx)
	_G.hs = {
		mouse = {
			absolutePosition = function()
				if fx.on_position then fx.on_position() end
				return answer(fx.position, "mouse position")
			end,
		},
		pasteboard = {
			setContents = function(value)
				fx.clipboard[#fx.clipboard + 1] = value
				return answer(fx.write_result, "clipboard write")
			end,
		},
	}
end

--- Adds the log questions the scenarios ask.
local function add_log_queries(fx)
	--- Tells whether one line of this level contains every fragment.
	function fx.logged(level, ...)
		return fx.count(level, ...) > 0
	end

	--- Counts the lines of this level that contain every fragment.
	function fx.count(level, ...)
		local total = 0
		for _, line in ipairs(fx.logs) do
			if line:sub(1, #level + 1) == level .. " " then
				local all = true
				for _, fragment in ipairs({ ... }) do
					all = all and line:find(fragment, 1, true) ~= nil
				end
				if all then total = total + 1 end
			end
		end
		return total
	end
end

local function load_subject()
	local fx = {
		logs = {}, tags = {}, notifications = {}, tasks = {}, offers = {}, settles = {},
		created = {}, removed = {}, permissions = {}, clipboard = {},
		python = "/opt/native/python3", permission = true, outcome = "copied",
		position = { x = 10.7, y = 20.2 }, write_result = true,
	}
	install_services(fx)
	install_capture_ports(fx)
	install_native(fx)
	fx.subject = require("shortcuts.engine.actions.system_pixel")
	add_log_queries(fx)
	return fx
end

--- Runs one scenario with an isolated module and restores every cache entry.
--- @param scenario function Receives the fixture.
function M.with_pixel(scenario)
	helpers.with_stub_scope(MODULES, function()
		scenario(load_subject())
	end)
end

return M
