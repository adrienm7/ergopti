--- tests/support/ai/ui/menu_startup_fixture.lua

--- ==============================================================================
--- MODULE: AI Menu Startup Fixture
--- DESCRIPTION:
--- Builds the real startup controller, activation pause owner or warmup
--- controller behind scripted ports, for the startup suites of the AI menu.
---
--- FEATURES & RATIONALE:
--- 1. One journal: every port call lands in `calls`, in order and with its
---    scalar arguments, so a skipped, repeated or reordered call is visible.
--- 2. Scripted answers: `answers[port]` replaces the healthy answer of a port
---    by a value or by a function, which may refuse, raise or re-enter.
--- 3. Real timer semantics: a native delivery fences and stops the timer before
---    it runs the callback, and a refused stop keeps the timer live, exactly as
---    the production scheduler does.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local SESSION_PATH = "/tmp/hs_mlx_active_download.json"

local MODULES = {
	"core.events.timer_scheduler",
	"core.fs.adapters.json_codec",
	"core.logger.engine.logger",
	"ai.engine",
	"ai.engine.local_servers.warmup_controller",
	"ai.engine.ollama.endpoint",
	"ai.ui.menu.activation_pause_owner",
	"ai.ui.menu.prediction_lock_registry",
	"ai.ui.menu.requirement_operation_registry",
	"ai.ui.menu.startup_controller",
	"ai.ui.menu.warmup_controller",
	"shortcuts.engine.script_control",
}





-- ==================================
-- ==================================
-- ======= 1/ Scripted Ports ========
-- ==================================
-- ==================================

--- An answer that raises a plain message, without a source position.
--- @param message string
--- @return function
function M.raises(message)
	return function() error(message, 0) end
end

--- An answer that returns nothing at all.
function M.silent() return nil end

--- Formats the scalar arguments of one port call.
local function describe(name, ...)
	local parts = { name }
	for index = 1, select("#", ...) do
		local value = select(index, ...)
		local kind = type(value)
		if kind == "string" or kind == "number" or kind == "boolean" then
			parts[#parts + 1] = tostring(value)
		end
	end
	return table.concat(parts, " ")
end

--- A logger that keeps "LEVEL text" lines and the module names that wrote them.
--- A traceback is cut after its message: the frames are not a contract.
local function recording_logger(fixture)
	local logger = helpers.make_logger_stub()
	local function without_frames(text)
		return (text:gsub("\nstack traceback:.*$", function(frames)
			return frames:sub(-1) == "." and "." or ""
		end))
	end
	local function record(level, tag, fmt, ...)
		local text = select("#", ...) > 0 and string.format(fmt, ...) or fmt
		fixture.lines[#fixture.lines + 1] = level .. " " .. without_frames(text)
		fixture.tags[tag] = true
	end
	for _, level in ipairs({ "debug", "trace", "done", "info", "warn", "error" }) do
		logger[level] = function(tag, fmt, ...) record(level, tag, fmt, ...) end
	end
	logger.callback = function(tag, label, fn, ...)
		if type(fn) ~= "function" then
			record("error", tag, "Callback '%s' is not callable.", tostring(label))
			return false, "not callable"
		end
		local results = table.pack(xpcall(fn, debug.traceback, ...))
		if not results[1] then
			record("error", tag, "Callback '%s' raised: %s.", tostring(label), tostring(results[2]))
		end
		return table.unpack(results, 1, results.n)
	end
	return logger
end

--- The TimerScheduler port over timers the test delivers itself.
local function scripted_scheduler(fixture)
	local scheduler = {}
	local function settle(handle)
		local observers = handle.observers
		handle.observers = {}
		handle.fired = true
		handle.timer = nil
		for _, observer in ipairs(observers) do observer() end
	end
	--- Asks the scripted answer first; without one the port behaves normally.
	local function scripted(name, handle)
		local answer = fixture.answers[name]
		if answer == nil then return false end
		if type(answer) ~= "function" then return true, answer end
		return true, answer(handle)
	end
	function scheduler.after(delay, callback)
		local handle = { timer = {}, observers = {}, delay = delay, callback = callback }
		fixture.timers[#fixture.timers + 1] = handle
		fixture.calls[#fixture.calls + 1] = "timer.after " .. tostring(delay)
		local results = table.pack(scripted("timer.after", handle))
		if results[1] and results.n > 1 then return table.unpack(results, 2, results.n) end
		return handle, true
	end
	function scheduler.cancel(handle)
		if type(handle) ~= "table" or handle.timer == nil then return true end
		fixture.calls[#fixture.calls + 1] = "timer.cancel " .. tostring(handle.delay)
		local replaced, answer = scripted("timer.cancel", handle)
		if replaced then return answer end
		settle(handle)
		return true
	end
	function scheduler.onSettled(handle, observer)
		local replaced, answer = scripted("timer.onSettled", handle)
		if replaced then return answer end
		if handle.timer == nil then
			observer()
		else
			handle.observers[#handle.observers + 1] = observer
		end
		return true
	end
	--- One native delivery. A timer whose stop was refused repeats, and the
	--- repetition only retries the stop.
	function fixture.deliver(handle)
		if handle.fired == true then
			scheduler.cancel(handle)
			return
		end
		handle.fired = true
		scheduler.cancel(handle)
		handle.callback()
	end
	return scheduler
end

--- Creates the journal, the scripted answers and the timer registry.
local function new_fixture()
	local fixture = {
		calls = {}, lines = {}, tags = {}, timers = {}, answers = {}, arguments = {},
		epoch = 0, paused = false,
	}
	--- Builds one port: journals the call, then gives the scripted answer.
	--- @param name string Port name, the key of `answers` and `arguments`.
	--- @param healthy any Answer without a script.
	function fixture.port(name, healthy)
		return function(...)
			fixture.calls[#fixture.calls + 1] = describe(name, ...)
			fixture.arguments[name] = table.pack(...)
			local answer = fixture.answers[name]
			if answer == nil then return healthy end
			if type(answer) == "function" then return answer(...) end
			return answer
		end
	end
	--- Returns the journal since the last call, and empties it.
	function fixture.take_calls()
		local calls = fixture.calls
		fixture.calls = {}
		return calls
	end
	--- Returns the log lines since the last call, and empties them.
	--- @param level string|nil Keeps only this level.
	function fixture.take_lines(level)
		local lines = fixture.lines
		fixture.lines = {}
		if level == nil then return lines end
		local kept = {}
		for _, line in ipairs(lines) do
			if line:sub(1, #level + 1) == level .. " " then kept[#kept + 1] = line end
		end
		return kept
	end
	function fixture.forget()
		fixture.take_calls()
		fixture.take_lines()
	end
	--- The delays of the timers still live, in the order they were armed.
	function fixture.live()
		local delays = {}
		for _, handle in ipairs(fixture.timers) do
			if handle.timer ~= nil then delays[#delays + 1] = handle.delay end
		end
		return delays
	end
	--- The newest timer armed with this delay.
	function fixture.timer(delay)
		for index = #fixture.timers, 1, -1 do
			if fixture.timers[index].delay == delay then return fixture.timers[index] end
		end
		return nil
	end
	return fixture
end

--- Runs a body with fresh modules, the scripted scheduler and the recording logger.
--- @param body function Receives the fixture.
function M.with_ports(body)
	helpers.with_stub_scope(MODULES, function()
		local fixture = new_fixture()
		package.loaded["core.logger.engine.logger"] = recording_logger(fixture)
		package.loaded["core.events.timer_scheduler"] = scripted_scheduler(fixture)
		fixture.scheduler = package.loaded["core.events.timer_scheduler"]
		fixture.script_control = {
			get_pause_epoch = function()
				if type(fixture.epoch) == "function" then return fixture.epoch() end
				return fixture.epoch
			end,
			is_paused = function()
				if type(fixture.paused) == "function" then return fixture.paused() end
				return fixture.paused
			end,
			register_pause_owner = function(name, owner)
				fixture.calls[#fixture.calls + 1] = "register " .. tostring(name)
				fixture.owner = owner
				local answer = fixture.answers.register
				if type(answer) == "function" then return answer() end
				if answer == nil then return true end
				return answer
			end,
		}
		body(fixture)
	end)
end





-- ======================================
-- ======================================
-- ======= 2/ Startup Controller ========
-- ======================================
-- ======================================

--- Scripts the ports of the startup controller and its healthy context.
local function install_ports(fixture)
	local port = fixture.port
	fixture.engine = {
		BUILTIN_PROFILES = {},
		DEFAULT_STATE = { llm_ollama_owned_port = 12345, llm_ollama_port = 11434 },
	}
	package.loaded["ai.engine"] = fixture.engine
	fixture.state = { llm_enabled = true, llm_backend = "mlx", llm_model = "model-a" }
	fixture.requirement_owner = {}
	fixture.models = {
		create_requirement_owner = port("create_owner", fixture.requirement_owner),
		pause_requirements = port("pause_requirements", true),
		get_installed_models = port("installed", { ["model-a"] = true }),
		force_mlx_check = port("mlx_check", true),
		check_requirements = port("check", true),
		reattach_download = port("reattach", true),
		has_reattached_download = port("has_reattached", true),
		pause_reattached_download = port("pause_reattached", true),
		resume_reattached_download = port("resume_reattached", true),
	}
	fixture.models.when_requirements_settled = function(owner, retired)
		fixture.calls[#fixture.calls + 1] = "observe"
		fixture.arguments.observe = { owner, retired }
		fixture.retired = retired
		local answer = fixture.answers.observe
		if answer ~= nil then return answer(owner, retired) end
		return { cancel = port("unobserve", true) }, true
	end
	fixture.locks = {
		acquire = port("lock.acquire", true),
		release = port("lock.release", true),
		ensure_locked = port("lock.ensure", true),
		apply_preference = port("lock.preference", true),
	}
	fixture.ctx = {
		state = fixture.state,
		keymap = { set_llm_backend_name = port("backend_name", true) },
		models_mgr = fixture.models,
		save_prefs = port("save", true),
		update_menu = port("menu", true),
		apply_llm_profile_shortcut = port("apply", true),
		activate_hotkey = port("activate", true),
		runtime_installed = port("runtime", true),
		offer_unreachable_ollama = port("offer", true),
		deps = { script_control = fixture.script_control, update_menu = port("deps.menu", true) },
		set_startup_silence = port("silence", true),
		get_profile_hks = port("hotkeys", {}),
		disarm_shortcuts = port("disarm", true),
		prediction_locks = fixture.locks,
	}
end

--- Adds the moves a scenario makes: build, boot, fire, pause and resume.
local function install_moves(fixture)
	--- Builds the real controller from the current `ctx`.
	function fixture.build()
		local Startup = helpers.load_with_stubs("ai.ui.menu.startup_controller")
		fixture.check, fixture.idle, fixture.switch = Startup.new(fixture.ctx)
		return fixture
	end
	--- Builds, boots, and forgets the journal of that healthy boot.
	function fixture.boot()
		fixture.build()
		helpers.assert_eq(fixture.check(), true, "the fixture boots")
		fixture.forget()
		return fixture
	end
	--- Delivers the newest timer of this delay.
	--- @param delay number
	function fixture.fire(delay)
		local handle = fixture.timer(delay)
		assert(handle ~= nil, "no timer was armed with delay " .. tostring(delay))
		fixture.deliver(handle)
	end
	--- Pauses as ScriptControl does: a new epoch, then the owner, then the bit.
	function fixture.pause()
		fixture.epoch = fixture.epoch + 1
		local settled = fixture.owner.pause()
		fixture.paused = true
		return settled
	end
	--- Resumes as ScriptControl does: the public bit clears after the owner.
	function fixture.resume()
		fixture.epoch = fixture.epoch + 1
		local committed = fixture.owner.resume()
		if committed == true then fixture.paused = false end
		return committed
	end
end

--- Serves the session file of an interrupted download from the fixture.
--- @return function restore Gives the real io.open back.
local function install_session(fixture)
	-- The interrupted-download session file; false means it is absent
	fixture.session = '{"log_path":"/tmp/fixture.log"}'
	local saved_open = io.open
	io.open = function(path, ...)
		if path ~= SESSION_PATH then return saved_open(path, ...) end
		fixture.calls[#fixture.calls + 1] = "session.open " .. tostring((...))
		local text = fixture.session
		if type(text) == "function" then text = text() end
		if text == false then return nil end
		return {
			read = function(_, format) return format == "*a" and text or nil end,
			close = fixture.port("session.close", true),
		}
	end
	return function() io.open = saved_open end
end

--- Runs a body over a startup controller it builds itself with fixture.build().
--- Before that call the body may change `state`, `models`, `ctx` and `answers`.
--- @param body function Receives the fixture.
function M.with_startup(body)
	M.with_ports(function(fixture)
		install_ports(fixture)
		install_moves(fixture)
		local restore = install_session(fixture)
		local ok, err = xpcall(body, debug.traceback, fixture)
		restore()
		if not ok then error(err, 0) end
	end)
end

--- Builds a controller whose reattachment owns nothing beyond the download.
function M.boot_reattachment(f)
	f.state.llm_model = nil
	return f.boot()
end

--- Appends lists of calls into one journal.
function M.join(...)
	local all = {}
	for _, list in ipairs({ ... }) do
		for _, call in ipairs(list) do all[#all + 1] = call end
	end
	return all
end

--- Boots, then fires the primary check up to its dispatch.
--- @param backend string
--- @return table check { on_ok, on_fail, opts }
function M.dispatch_check(f, backend)
	f.state.llm_backend = backend
	f.boot()
	f.fire(1)
	f.forget()
	local arguments = f.arguments[backend == "mlx" and "mlx_check" or "check"]
	return { on_ok = arguments[2], on_fail = arguments[3], opts = arguments[4] }
end





-- ==========================================
-- ==========================================
-- ======= 3/ Activation Pause Owner ========
-- ==========================================
-- ==========================================

--- Builds the real owner over scripted ports.
--- @param options table|nil Changes to the options given to new().
--- @param body function Receives the fixture.
function M.with_owner(options, body)
	M.with_ports(function(f)
		local Owner = helpers.load_with_stubs("ai.ui.menu.activation_pause_owner")
		f.join = { true, false }
		local given = {
			script_control = f.script_control,
			pause_join = function()
				f.calls[#f.calls + 1] = "join"
				if type(f.join) == "function" then return f.join() end
				return f.join[1], f.join[2]
			end,
		}
		for key, value in pairs(options or {}) do given[key] = value end
		f.module = Owner
		f.controller = Owner.new(given)
		f.resumes = {}
		f.outcome = true
		--- The continuation of the enable action.
		function f.continue(token, from_pause)
			f.resumes[#f.resumes + 1] = { token.serial, from_pause }
			if type(f.outcome) == "function" then return f.outcome() end
			return f.outcome
		end
		function f.begin() return f.controller.begin(f.continue) end
		--- Commits a pause: the owner first, then the public bit.
		function f.pause()
			f.epoch = f.epoch + 1
			local settled = f.owner.pause()
			f.paused = true
			return settled
		end
		--- Resumes: the owner stages its work while the public bit is still set.
		function f.stage()
			f.epoch = f.epoch + 1
			local committed = f.owner.resume()
			f.paused = false
			return committed
		end
		f.take_calls()
		body(f)
	end)
end

return M
