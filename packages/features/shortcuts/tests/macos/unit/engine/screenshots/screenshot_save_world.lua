--- tests/unit/shortcuts/engine/screenshots/screenshot_save_world.lua

--- ==============================================================================
--- MODULE: Screenshot Save World
--- DESCRIPTION:
--- Loads the real screenshot owner and capture flow against scripted processes,
--- files, pasteboard, logger and notifier. A scenario decides how each process
--- answers start, terminate and its settlement observer.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = {
	"platform.system.screen_capture",
	"core.process.adapters.shell_runner",
	"core.fs.adapters.file_system",
	"core.fs.engine.native_path",
	"core.ui.engine.notifications",
	"core.i18n.engine.i18n",
	"core.logger.engine.logger",
	"shortcuts.adapters.mouse_control",
	"shortcuts.engine.actions.screen_capture_flow",
	"shortcuts.engine.actions.screenshot_save",
}

local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

local TEXTS = { ["shortcuts.saved"] = "Saved %s" }

--- Encodes a number as a big-endian 32-bit integer.
local function be32(value)
	return string.char(math.floor(value / 16777216) % 256, math.floor(value / 65536) % 256,
		math.floor(value / 256) % 256, value % 256)
end

--- Builds the bytes of a PNG header of one size.
--- @param width number
--- @param height number
--- @return string bytes
function M.png(width, height)
	return "\137PNG\r\n\26\n" .. be32(13) .. "IHDR" .. be32(width) .. be32(height) .. "\8\6\0\0\0"
end

--- Builds one scripted process handle. `script` may replace start, terminate
--- and observe; each receives the record.
local function handle_for(record)
	local script = record.script
	local handle = {}
	function handle.start()
		record.started = record.started + 1
		if script.start then return script.start(record) end
		return true
	end
	function handle.isSettled() return record.settled end
	function handle.onSettled(observer)
		record.registrations = record.registrations + 1
		if script.observe then return script.observe(record, observer) end
		if record.settled then observer() else record.observers[#record.observers + 1] = observer end
		return true
	end
	function handle.terminate()
		record.terminations = record.terminations + 1
		if script.terminate then return script.terminate(record) end
		return true, "pending"
	end
	return handle
end

--- Builds the scripted ShellRunner.
local function runner(f)
	return {
		open = function() return true end,
		spawn = function(executable, args, on_done)
			local record = { executable = executable, args = args, started = 0, terminations = 0,
				registrations = 0, observers = {}, settled = false,
				script = table.remove(f.scripts, 1) or {} }
			f.tasks[#f.tasks + 1] = record
			--- Marks the process gone and tells its observers.
			function record.settle()
				record.settled = true
				local observers = record.observers
				record.observers = {}
				for _, observer in ipairs(observers) do observer() end
			end
			--- Delivers the native completion, then settles.
			function record.finish(...)
				record.settled = true
				record.answer = on_done(...)
				record.settle()
			end
			record.deliver = on_done
			record.handle = handle_for(record)
			if record.script.construct then return record.script.construct(record) end
			return record.handle
		end,
	}
end

--- Builds the scripted private file system.
local function file_system(f)
	local opts = f.opts
	return {
		expand_path = function(path)
			if opts.home then return opts.home(path) end
			return "/Users/test"
		end,
		create_secure_temp_file = function()
			if opts.create then return opts.create() end
			local path = "/private/tmp/shot-" .. (#f.temps + 1)
			f.temps[#f.temps + 1] = path
			f.files[path] = ""
			return path
		end,
		remove_exact = function(path)
			f.removals[#f.removals + 1] = path
			if opts.remove then return opts.remove(path) end
			f.files[path] = nil
			return true
		end,
		classify_no_follow = function(path)
			if opts.classify then return opts.classify(path) end
			if f.files[path] == nil then return nil, "absent" end
			return { mode = "file", size = #f.files[path] }, "ok"
		end,
		read_with_status = function(path)
			if opts.read then return opts.read(path) end
			if f.files[path] == nil then return nil, "absent", "gone" end
			return f.files[path], "ok"
		end,
	}
end

--- Builds the scripted screen capture adapter.
local function screen_capture(f)
	local opts = f.opts
	return {
		permission_state = function()
			f.permission_queries = f.permission_queries + 1
			if opts.permission then return opts.permission() end
			return true
		end,
		bundle_id = function() return nil, "none" end,
		request_permission = function() return true end,
		open_permission_settings = function() return true end,
		clipboard_change_count = function()
			if opts.change_count then return opts.change_count() end
			return 1
		end,
		clipboard_has_image = function() return false end,
		copy_image_file_to_clipboard = function(path)
			if opts.copy then return opts.copy(path) end
			return true
		end,
		encode_base64 = function(data)
			if opts.encode then return opts.encode(data) end
			return "B64:" .. data
		end,
	}
end

--- Runs one scenario against the real screenshot owner.
--- @param opts table|nil Scripted answers, read at call time.
--- @param scenario function Receives (subject, fixture).
function M.run(opts, scenario)
	opts = opts or {}
	helpers.with_fresh_modules(MODULES, function()
		local saved_hs = rawget(_G, "hs")
		local f = { opts = opts, tasks = {}, scripts = {}, logs = {}, notices = {}, temps = {},
			files = {}, removals = {}, permission_queries = 0 }
		local logger = {}
		for _, level in ipairs(LEVELS) do
			logger[level] = function(tag, message, ...)
				local line = string.format(message, ...)
				f.logs[#f.logs + 1] = { level = level, tag = tag, text = line }
				if f.on_log then f.on_log(level, line) end
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		if opts.dirname then package.loaded["core.fs.engine.native_path"] = { dirname = opts.dirname } end
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return TEXTS[key] or key end }
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(message, _, kind)
				f.notices[#f.notices + 1] = { message = message, kind = kind }
				if opts.notify_raises then error("notifier down") end
				return true
			end,
		}
		package.loaded["core.process.adapters.shell_runner"] = runner(f)
		package.loaded["core.fs.adapters.file_system"] = file_system(f)
		package.loaded["platform.system.screen_capture"] = screen_capture(f)
		package.loaded["shortcuts.adapters.mouse_control"] = {
			getMonitorCount = function() return opts.displays or 1 end,
		}
		_G.hs = {
			processInfo = { processID = 4242 },
			timer = { absoluteTime = function()
				if opts.ticks then return opts.ticks() end
				return 1000
			end },
		}

		--- Returns the joined log lines of one level.
		function f.log(level)
			local lines = {}
			for _, entry in ipairs(f.logs) do
				if entry.level == level then lines[#lines + 1] = entry.text end
			end
			return table.concat(lines, "\n")
		end
		--- Writes bytes where one capture process was told to write them.
		function f.write(task, data) f.files[task.args[#task.args]] = data or M.png(10, 10) end

		local ok, err = xpcall(function()
			scenario(require("shortcuts.engine.actions.screenshot_save"), f)
		end, debug.traceback)
		_G.hs = saved_hs
		package.loaded["core.process.adapters.shell_runner"] = nil
		if not ok then error(err, 0) end
	end)
end

return M
