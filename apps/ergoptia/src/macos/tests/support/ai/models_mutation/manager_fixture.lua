--- tests/support/ai/models_mutation/manager_fixture.lua

--- ==============================================================================
--- MODULE: Models Manager Behaviour Fixture
--- DESCRIPTION:
--- Loads the real models router against recording doubles at each of its outer
--- boundaries (logger, i18n, dialog, timer scheduler, shell runner, backend
--- managers) so a suite can observe every call, argument and log line.
---
--- FEATURES & RATIONALE:
--- 1. The timer double never fires by itself: the suite decides when the native
---    callback and the settlement observer run, and in which order.
--- 2. Hooks let a suite revoke the owner at any boundary the router crosses.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = {
	"core.logger.engine.logger", "core.i18n.engine.i18n", "core.ui.engine.dialog_util",
	"platform.focus.running_application", "ai.engine", "core.fs.engine.paths",
	"core.events.timer_scheduler", "core.fs.adapters.json_codec",
	"core.process.adapters.shell_runner", "ai.ui.menu.requirement_operation_registry",
	"core.timing.engine.timings", "ai.ui.menu.models.manager_ollama",
	"ai.ui.menu.models.manager_mlx", "ai.ui.menu.models.manager",
}

M.GIB = 1024 ^ 3

--- A catalogue with one model carrying hardware requirements and URLs.
local function default_catalogue()
	return { { label = "Prov", families = { { label = "Fam", models = {
		{ name = "big:8b", parameters = { total = "8B" },
			hardware_requirements = { ollama = { download_gb = 2.51, ram_gb = 6 },
				mlx = { download_gb = 4, ram_gb = 7 } },
			urls = { ollama = "https://ollama.com/library/big:8b-q4",
				mlx = "https://huggingface.co/mlx-community/Big-8bit" } },
	} } } } }
end

--- Installs the recording logger.
local function install_logger(f)
	local function record(level)
		return function(log, fmt, ...)
			f.logs[#f.logs + 1] = { level, log, string.format(fmt, ...) }
		end
	end
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "done" }) do logger[level] = record(level) end
	logger.callback = function(log, label, fn, ...)
		f.labels[#f.labels + 1] = label
		assert(log == "menu_llm.models", "callback logged under " .. tostring(log))
		return xpcall(fn, debug.traceback, ...)
	end
	package.loaded["core.logger.engine.logger"] = logger
end

--- Installs the translations, the dialog, the application and the backend name.
local function install_surfaces(f)
	local formats = {
		["menu.llm.req_ram_low"] = "RAMLOW %s %s",
		["menu.llm.req_ram_ok"] = "RAMOK %s %s",
		["menu.llm.req_disk_insufficient"] = "DISKNO %s %s",
		["menu.llm.req_disk_tight"] = "⚠️ DISKTIGHT %s %s",
		["menu.llm.req_disk_ok"] = "DISKOK %s %s",
		["menu.llm.model_label"] = "MODEL %s",
		["menu.llm.hw_header"] = "HEADER %s",
	}
	package.loaded["core.i18n.engine.i18n"] = { get = function(key)
		if f.on_i18n then f.on_i18n(key) end
		return formats[key] or key
	end }

	package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
		f.dialogs[#f.dialogs + 1] = table.pack(...)
		if f.on_dialog then return f.on_dialog() end
		return f.choice
	end }

	package.loaded["platform.focus.running_application"] = { current = function()
		f.app_calls = f.app_calls + 1
		if f.on_app then f.on_app() end
		return f.app
	end }

	package.loaded["ai.engine"] = { get_backend = function() return f.backend end }
end

--- Installs the virtual catalogue file and the timing registry.
local function install_catalogue(f, opts, saved_open)
	local catalogue_path = "/virtual/mutation/models.json"
	package.loaded["core.fs.engine.paths"] = { shared_llm_path = function(name)
		f.path_name = name
		if opts.path == false then return nil end
		return catalogue_path
	end }
	io.open = function(path, mode)
		if path ~= catalogue_path then return saved_open(path, mode) end
		f.open_mode = mode
		if opts.open_fails then return nil end
		return {
			read = function(_, what) f.reads[#f.reads + 1] = what; return "RAW-CATALOGUE" end,
			close = function() f.closed = f.closed + 1; return true end,
		}
	end
	package.loaded["core.fs.adapters.json_codec"] = { decode = function(raw)
		f.decoded_raw = raw
		if opts.decode then return opts.decode() end
		return f.catalogue, nil
	end }

	package.loaded["core.timing.engine.timings"] = { sec = function(group, key)
		f.timing = { group, key }
		return 1.25
	end }
end

--- Installs the timer double.
local function install_scheduler(f)
	local Scheduler = {}
	function Scheduler.after(delay, fn)
		local handle = { id = #f.timers + 1 }
		local timer = { delay = delay, fn = fn, handle = handle }
		f.timers[#f.timers + 1] = timer
		if f.on_after then f.on_after(timer) end
		if f.after_mode == "throw" then error("after raised") end
		if f.after_mode == "no_handle" then return "not-a-table", true end
		return handle, f.committed
	end
	function Scheduler.onSettled(handle, observer)
		handle.observer = observer
		f.observed = handle
		if f.observe_mode == "throw" then error("observe raised") end
		if f.observe_mode == "false" then return false end
		if f.observe_mode == "truthy" then return "yes" end
		return true
	end
	function Scheduler.cancel(handle)
		f.cancel_calls[#f.cancel_calls + 1] = handle
		if f.cancel_mode == "throw" then error("cancel raised") end
		if f.cancel_mode == "sync" then
			if handle.observer then handle.observer() end
			return true
		end
		return f.cancel_mode
	end
	package.loaded["core.events.timer_scheduler"] = Scheduler
end

--- Installs the shell runner and the two backend managers.
local function install_backends(f)
	package.loaded["core.process.adapters.shell_runner"] = { run = function(executable, args, on_done)
		local run = { executable = executable, args = args, on_done = on_done, terminated = 0 }
		run.handle = { terminate = function() run.terminated = run.terminated + 1; return true end }
		f.runs[#f.runs + 1] = run
		if f.task_handle then return true, f.task_handle(#f.runs, run) end
		return true, run.handle
	end }

	local function manager_double()
		local m = { calls = {}, installed = {} }
		local function log_call(method, ...)
			m.calls[#m.calls + 1] = { method, ... }
		end
		function m.get_installed_models() return m.installed end
		function m.installed_model_names() return m.names end
		function m.get_mlx_repo(value) log_call("get_mlx_repo", value); return m.repo end
		function m.delete_model(...) log_call("delete_model", ...); return m.delete_result end
		function m.pull_model(...) log_call("pull_model", ...); return m.pull_result end
		function m.check_requirements(...) log_call("check_requirements", ...); return m.check_result end
		return m
	end
	for _, name in ipairs({ "ollama", "mlx" }) do
		f.managers[name] = manager_double()
		package.loaded["ai.ui.menu.models.manager_" .. name] = { new = function(...)
			f.managers[name].new_args = table.pack(...)
			return f.managers[name]
		end }
	end
	f.mlx, f.ollama = f.managers.mlx, f.managers.ollama
end

--- Installs the recording collaborators of one hardware system check.
local function add_system_check_helpers(f)
	f.downloads, f.cancels = 0, {}
	f.lifecycle = {
		adopt = function(child, pause_join, label)
			f.adopts[#f.adopts + 1] = { child = child, pause_join = pause_join, label = label }
			f.owner, f.pause_join = child, pause_join
			if f.adopt_mode == "throw" then error("adopt raised") end
			return f.adopt_mode
		end,
		settle = function(child)
			f.settles = f.settles + 1
			f.settled_child = child
			if f.settle_mode == "throw" then error("settle raised") end
			return f.settle_mode
		end,
	}
	f.freshness = 0
	--- Freshness answer: true unless a suite revokes the Nth call.
	function f.is_current()
		f.freshness = f.freshness + 1
		if f.stale_at == f.freshness then return false end
		if f.current_hook then return f.current_hook(f.freshness) end
		return true
	end
	function f.on_cancel(...)
		f.cancels[#f.cancels + 1] = table.pack(...)
		return true
	end
	function f.do_download()
		f.downloads = f.downloads + 1
		if f.download_hook then return f.download_hook() end
		return true
	end
end

--- Installs the helpers that drive the probes and the timer of a check.
local function add_system_check_drivers(f)
	--- Starts a check; `options` replaces the options table passed to it.
	function f.start(model, engine, repo, options)
		if options == nil then
			options = { _requirement_lifecycle = f.lifecycle, is_current = f.is_current }
		end
		return f.deps.shared_system_check(model or "big:8b", engine or "Ollama", repo, f.do_download,
			f.on_cancel, options)
	end
	--- Completes both probes; values default to 16 GiB of RAM and 100 free GB.
	function f.finish_probes(ram, disk, ok_ram, ok_disk)
		ram = ram == nil and tostring(16 * M.GIB) or ram
		disk = disk == nil and "header\nx 1 2 100 5\n" or disk
		f.runs[1].on_done(ok_ram == nil and true or ok_ram, ram)
		f.runs[2].on_done(ok_disk == nil and true or ok_disk, disk)
	end
	--- Fires the native timer callback of timer i and returns what it answered.
	function f.fire(i) return f.timers[i or 1].fn() end
	--- Reports the native timer of timer i settled.
	function f.settle_timer(i) f.timers[i or 1].handle.observer() end
	--- Arms a check end to end, then delivers it as TimerScheduler does.
	function f.run_check(model, engine, repo, ram, disk)
		f.start(model, engine, repo)
		f.finish_probes(ram, disk)
		f.settle_timer()
		f.fire()
	end
end

--- A fixture's initial state.
local function new_state(opts)
	local f = {
		logs = {}, labels = {}, backend = opts.backend or "ollama", runs = {}, timers = {},
		dialogs = {}, focus = 0, app_calls = 0, after_mode = "ok", committed = true,
		observe_mode = "ok", cancel_mode = true, settle_mode = true, adopt_mode = true,
		cancel_calls = {}, settles = 0, adopts = {}, choice = "menu.llm.btn_download",
		closed = 0, reads = {}, managers = {},
	}
	f.catalogue = opts.catalogue or default_catalogue()
	return f
end

--- Requires the router, builds it over recording icon callbacks and runs the case.
local function run_case(f, opts, body)
	f.Manager = require("ai.ui.menu.models.manager")
	if not opts.no_new then
		f.icons, f.menubar = {}, {}
		f.deps = opts.deps or {
			update_icon = function(...) f.icons[#f.icons + 1] = table.pack(...); return f.icon_result end,
			reset_menubar = function(...) f.menubar[#f.menubar + 1] = table.pack(...); return f.menubar_result end,
		}
		f.manager = f.Manager.new(f.deps)
	end
	add_system_check_helpers(f)
	add_system_check_drivers(f)
	body(f)
end

--- Runs one case with a fresh real router.
--- @param opts table|nil { catalogue, backend, no_new, path, open_fails, decode, deps }.
--- @param body function Receives the fixture table.
function M.with(opts, body)
	opts = opts or {}
	helpers.with_fresh_modules(MODULES, function()
		local saved_hs, saved_open = _G.hs, io.open
		local f = new_state(opts)
		install_logger(f)
		install_surfaces(f)
		install_catalogue(f, opts, saved_open)
		install_scheduler(f)
		install_backends(f)
		_G.hs = { focus = function() f.focus = f.focus + 1; if f.on_focus then f.on_focus() end end }
		local outcome = table.pack(xpcall(run_case, debug.traceback, f, opts, body))
		_G.hs, io.open = saved_hs, saved_open
		if not outcome[1] then error(outcome[2], 0) end
	end)
end

--- The logged lines of one level.
function M.lines(f, level)
	local out = {}
	for _, entry in ipairs(f.logs) do
		if entry[1] == level then
			assert(entry[2] == "menu_llm.models", "logged under " .. tostring(entry[2]))
			out[#out + 1] = entry[3]
		end
	end
	return out
end

--- How often a label was passed to Logger.callback.
function M.label_count(f, label)
	local n = 0
	for _, seen in ipairs(f.labels) do if seen == label then n = n + 1 end end
	return n
end

return M
