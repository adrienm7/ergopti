--- tests/unit/shortcuts/engine/apps_actions/apps_world.lua

--- ==============================================================================
--- MODULE: App Actions Native World
--- DESCRIPTION:
--- Loads the real app actions with the real timer scheduler, clipboard adapter
--- and borrowing register over controllable doubles of the pasteboard, native
--- timers, processes, synthetic keystrokes and file system.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local OWNED = {
	"shortcuts.engine.actions.apps", "shortcuts.engine.open_target", "core.events.timer_scheduler",
	"core.process.adapters.shell_runner", "apps.adapters.launcher", "platform.focus.window_info",
	"platform.focus.window_manager", "platform.input.synthetic_input", "clipboard.adapters.clipboard",
	"clipboard.borrowers", "core.fs.adapters.file_system", "core.logger.engine.logger",
	"core.ui.engine.notifications", "core.i18n.engine.i18n", "core.text.engine.utils",
	"tests.stubs.hs", "hs",
}

local function clone(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, child in pairs(value) do out[key] = clone(child) end
	return out
end

local function install_logger(w)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success" }) do
		logger[level] = function(source, message, ...)
			w.logs[#w.logs + 1] = { level = level, source = source, message = string.format(message, ...) }
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
end

--- Native timers the scheduler creates; `w.timer_modes` queues their refusals.
local function install_timers(w, hs_stub)
	local timer = {}
	for key, value in pairs(hs_stub.timer) do timer[key] = value end
	timer.absoluteTime = function() return w.now_ns end
	timer.new = function(delay, callback)
		local modes = table.remove(w.timer_modes, 1) or {}
		local native = { delay = delay, running_state = false, stop_mode = modes.stop or "success" }
		function native:start()
			self.running_state = true
			self.deadline_ns = w.now_ns + math.ceil(self.delay * 1e9)
			if modes.start == "false" then return false end
			return self
		end
		function native:stop()
			if self.stop_mode == "false" then return false end
			if self.stop_mode == "throw" then error("native stop exploded") end
			self.running_state = false
			return self
		end
		function native:running() return self.running_state end
		--- Delivers the callback at the deadline, even for a timer that refused to stop.
		function native:deliver()
			w.now_ns = math.max(w.now_ns, self.deadline_ns or w.now_ns)
			callback()
		end
		function native:fire() if self.running_state then self:deliver() end end
		w.timers[#w.timers + 1] = native
		return native
	end
	hs_stub.timer = timer
end

local function install_pasteboard(w, hs_stub)
	hs_stub.pasteboard = {
		changeCount = function()
			w.count_reads = w.count_reads + 1
			if w.count_hook then w.count_hook(w.count_reads) end
			if w.count_broken then return nil end
			return w.generation
		end,
		allContentTypes = function()
			if w.multi_item then return { { "public.utf8-plain-text" }, { "public.file-url" } } end
			local types = {}
			for uti in pairs(w.board) do types[#types + 1] = uti end
			if #types == 0 then return {} end
			return { types }
		end,
		readAllData = function()
			if w.on_read_all then w.on_read_all() end
			return clone(w.board)
		end,
		clearContents = function()
			w.clears = w.clears + 1
			if w.clear_error then error("clear exploded") end
			w.board = {}
			w.generation = w.generation + 1
			if w.on_clear then w.on_clear() end
		end,
		getContents = function()
			w.reads = w.reads + 1
			if w.on_get then w.on_get(w.reads) end
			return w.board["public.utf8-plain-text"]
		end,
		writeAllData = function(snapshot)
			w.writes = w.writes + 1
			local mode = table.remove(w.write_modes, 1) or "success"
			if mode == "false" then return false end
			if mode == "false_bumps" then
				w.generation = w.generation + 1
				return false
			end
			if mode == "false_blind" then
				w.count_broken = true
				return false
			end
			if mode == "throw" then error("write exploded") end
			w.board = clone(snapshot)
			w.generation = w.generation + 1
			if w.on_write then w.on_write() end
			return true
		end,
	}
end

--- One synthetic transaction. In manual mode the test reports its dispatch and end.
local function install_synthetic(w)
	local function finish(tx, status)
		if tx.status then return false end
		tx.status = status
		for _, callback in ipairs(tx.completed) do callback(tx, status) end
		return true
	end
	package.loaded["platform.input.synthetic_input"] = {
		begin = function(_, _, options)
			if w.begin_error then error("begin exploded") end
			local tx = { completed = {}, dispatched = {}, options = options }
			tx.complete = function(status) return finish(tx, status) end
			tx.dispatch = function(status)
				for _, callback in ipairs(tx.dispatched) do callback(tx, {}, status) end
			end
			w.txs[#w.txs + 1] = tx
			if w.on_begin then w.on_begin(tx) end
			return tx
		end,
		on_complete = function(tx, callback) tx.completed[#tx.completed + 1] = callback end,
		on_dispatched = function(tx, callback) tx.dispatched[#tx.dispatched + 1] = callback end,
		emit_key_stroke = function(modifiers, key, delay, tx)
			w.emits[#w.emits + 1] = { keys = table.concat(modifiers, "+") .. "+" .. key, delay = delay, tx = tx }
			if w.emit_refused then return false end
			local path = table.concat(modifiers, "+") == "cmd+alt"
			local text = path and w.finder_path or w.selection
			if not path or w.finder_path then
				w.board = { ["public.utf8-plain-text"] = text }
				w.generation = w.generation + 1
			end
			return true
		end,
		seal = function(tx)
			if w.seal_refused then return false end
			if w.manual then return true end
			tx.dispatch("dispatched")
			finish(tx, "complete")
			if w.on_seal then w.on_seal(tx) end
			return true
		end,
		cancel = function(tx)
			w.cancels = w.cancels + 1
			if w.cancel_async then
				tx.cancel_pending = true
				return true
			end
			return finish(tx, "cancelled")
		end,
	}
end

--- A process handle; `options` come from w.queue_shell().
local function make_shell(w, kind, payload, callback)
	local options = table.remove(w.shell_options, 1) or {}
	local shell = { kind = kind, payload = payload, settled = false, terminate_calls = 0,
		terminate_mode = options.terminate or "pending", observers = {}, observer_refusals = options.observer_refusals or 0 }
	function shell.isSettled() return shell.settled end
	function shell.onSettled(observer)
		if shell.observer_refusals > 0 then
			shell.observer_refusals = shell.observer_refusals - 1
			if options.observer_throws then error("observer exploded") end
			return false
		end
		if shell.settled then observer() else shell.observers[#shell.observers + 1] = observer end
		return true
	end
	function shell.terminate()
		shell.terminate_calls = shell.terminate_calls + 1
		if shell.terminate_mode == "refused" then return false, "refused" end
		if shell.terminate_mode == "throw" then error("terminate exploded") end
		if shell.terminate_mode == "done" then return true, "settled" end
		if shell.terminate_mode == "lying" then return false, "settled" end
		return true, "pending"
	end
	function shell.settle()
		if shell.settled then return end
		shell.settled = true
		local observers = shell.observers
		shell.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end
	--- Reports the process result, the process still unsettled.
	function shell.report(...) callback(...) end
	--- Settles the process and reports its result, as the native runner does.
	function shell.deliver(...)
		shell.settled = true
		callback(...)
		shell.settled = false
		shell.settle()
	end
	w.shells[#w.shells + 1] = shell
	if w.on_shell then w.on_shell(shell) end
	if options.sync then
		if not options.unsettled then shell.settled = true end
		callback(table.unpack(options.sync))
	end
	if options.missing then shell[options.missing] = nil end
	if options.throws then error("spawn exploded") end
	if options.no_handle then return false, nil end
	if options.refused then return false, shell end
	return true, shell
end

local function install_services(w, hs_stub)
	package.loaded["core.process.adapters.shell_runner"] = {
		open = function(target, callback) return make_shell(w, "open", target, callback) end,
		applescript = function(script, callback) return make_shell(w, "applescript", script, callback) end,
	}
	package.loaded["apps.adapters.launcher"] = { launch = function(name)
		w.launches[#w.launches + 1] = name
		if w.on_launch then w.on_launch(name) end
		return w.launchable[name] == true
	end }
	package.loaded["platform.focus.window_manager"] = { activate = function(name)
		w.activations[#w.activations + 1] = name
		return false
	end }
	package.loaded["platform.focus.window_info"] = { getFocused = function() return { appId = w.app_id } end }
	package.loaded["core.fs.adapters.file_system"] = {
		exists = function(path) return w.files[path] == true end,
		path_status = function(path)
			assert(type(path) == "string", "a path is needed")
			if w.status_error then error("status exploded") end
			return w.statuses[path] or (w.files[path] and "present" or "absent")
		end,
	}
	package.loaded["core.ui.engine.notifications"] = { notify = function(message, _, kind)
		w.notices[#w.notices + 1] = { message = message, kind = kind }
		if w.notice_refused then return false, "no notification center" end
		return true
	end }
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key .. " %s" end }
	hs_stub.application = {
		runningApplications = function()
			if w.running_error then error("running applications exploded") end
			return w.running
		end,
		frontmostApplication = function()
			if w.front_error then error("frontmost exploded") end
			return w.front
		end,
	}
	hs_stub.urlevent = { openURL = function(url)
		w.urls[#w.urls + 1] = url
		if w.url_error then error("url handler exploded") end
		return w.url_result
	end }
	hs_stub.http = { encodeForQuery = function(value) return "q:" .. value end }
end

--- The scheduler itself, with seams a test can override per call.
local function install_scheduler(w)
	local real = require("core.events.timer_scheduler")
	local proxy = setmetatable({}, { __index = real })
	for _, name in ipairs({ "after", "cancel", "onSettled" }) do
		proxy[name] = function(...)
			if w.scheduler[name] then return w.scheduler[name](real[name], ...) end
			return real[name](...)
		end
	end
	package.loaded["core.events.timer_scheduler"] = proxy
end

local function new_state()
	return {
		logs = {}, timers = {}, timer_modes = {}, now_ns = 1000, scheduler = {},
		board = { ["public.utf8-plain-text"] = "ORIGINAL", ["public.html"] = "<b>ORIGINAL</b>" },
		generation = 0, count_reads = 0, clears = 0, reads = 0, writes = 0, write_modes = {},
		txs = {}, emits = {}, cancels = 0, selection = "selected words", finder_path = "/Users/user/report.txt",
		shells = {}, shell_options = {}, launches = {}, activations = {}, launchable = {}, running = {},
		app_id = "TextEdit", files = {}, statuses = {}, notices = {}, urls = {}, url_result = true,
		env = { HOME = "/Users/user" },
	}
end

local function add_helpers(w)
	w.original = clone(w.board)
	function w.queue_shell(options) w.shell_options[#w.shell_options + 1] = options end
	function w.queue_timer(modes) w.timer_modes[#w.timer_modes + 1] = modes or {} end
	--- Fires every running native timer until none is left.
	function w.run_timers()
		for _ = 1, 50 do
			local fired = false
			for _, timer in ipairs(w.timers) do
				if timer.running_state then
					timer:fire()
					fired = true
				end
			end
			if not fired then return end
		end
	end
	function w.running_timers()
		local count = 0
		for _, timer in ipairs(w.timers) do
			if timer.running_state then count = count + 1 end
		end
		return count
	end
	--- Counts the error lines of every module, the clipboard adapter included.
	function w.all_errors()
		local count = 0
		for _, line in ipairs(w.logs) do
			if line.level == "error" then count = count + 1 end
		end
		return count
	end
	--- Counts the app actions' log lines of one level holding the plain text.
	function w.logged(level, text)
		local count = 0
		for _, line in ipairs(w.logs) do
			if line.source == "shortcuts.actions.apps" and line.level == level
				and line.message:find(text, 1, true) then count = count + 1 end
		end
		return count
	end
end

--- Runs one scenario in a fresh module world and restores every global after it.
--- @param callback function Receives the world; w.apps is the module under test.
function M.run(callback)
	return helpers.with_stub_scope(OWNED, function()
		local hs_stub = require("tests.stubs.hs")
		hs_stub.__reset()
		local w = new_state()
		add_helpers(w)
		install_logger(w)
		install_timers(w, hs_stub)
		install_pasteboard(w, hs_stub)
		install_synthetic(w)
		install_services(w, hs_stub)
		_G.hs = hs_stub
		package.loaded["hs"] = hs_stub
		install_scheduler(w)
		w.apps = require("shortcuts.engine.actions.apps")
		local real_getenv = os.getenv
		os.getenv = function(name)
			if name == "HOME" then return w.env.HOME end
			return w.env[name] or real_getenv(name)
		end
		local ok, err = xpcall(callback, debug.traceback, w)
		os.getenv = real_getenv
		if not ok then error(err, 0) end
	end)
end

return M
