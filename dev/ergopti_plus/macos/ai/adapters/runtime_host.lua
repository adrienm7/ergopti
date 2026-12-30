--- ai/adapters/runtime_host.lua

--- ==============================================================================
--- MODULE: Local Runtime Host Adapter (Hammerspoon)
--- DESCRIPTION:
--- The operating-system boundary of the runtimes Ergopti starts on demand
--- (ai/engine/runtimes/mtplx.lua, ai/engine/runtimes/control.lua): the
--- processor and macOS version, files, child processes, loopback HTTP and
--- timers. The engine modules hold no hs.* call, and the tests replace this
--- table with a fake host.
---
--- FEATURES & RATIONALE:
--- 1. Pinned children: every hs.task is held in _active_tasks until its completion
---    callback ran; an unpinned task is collected, killed and never reports.
--- 2. One shell line per child: the network prelude (ai/engine/api/network_env)
---    and the child's own variables are exported by /bin/bash, then the
---    program replaces the shell (exec), so the task's process is the server
---    itself and terminate() reaches it.
--- 3. Line streaming: stdout and stderr chunks are split into whole lines for
---    the caller (pull progress, install markers, server log).
--- ==============================================================================

local M = {}

local hs             = hs
local Logger         = require("core.logger.engine.logger")
local TaskLifecycle  = require("core.process.adapters.task_lifecycle")
local TimerScheduler = require("core.events.timer_scheduler")
local HttpClient     = require("core.network.adapters.http_client")
local TableUtil      = require("core.text.engine.table_util")
local TextUtils      = require("core.text.engine.utils_core")
local Timings        = require("core.timing.engine.timings")

local LOG = "ai.adapters.runtime_host"

-- Native tasks kept alive until their completion callback ran.
M._active_tasks = {}





-- ================================
-- ================================
-- ======= 1/ Machine Facts =======
-- ================================
-- ================================

--- The processor this process runs on: "arm64" or "x86_64".
--- @return string|nil arch
function M.arch()
	local info = type(hs.processInfo) == "table" and hs.processInfo.arch or nil
	return type(info) == "string" and info ~= "" and info or nil
end

--- The running macOS major version.
--- @return number|nil major
function M.os_major()
	if type(hs.host) ~= "table" or type(hs.host.operatingSystemVersion) ~= "function" then return nil end
	local ok, version = pcall(hs.host.operatingSystemVersion)
	return ok and type(version) == "table" and tonumber(version.major) or nil
end

--- The Hammerspoon process id, which an MTPLX server watches to stop with it.
--- @return number|nil pid
function M.pid()
	local info = type(hs.processInfo) == "table" and hs.processInfo.processID or nil
	return tonumber(info)
end

--- Reads one environment variable.
--- @param name string Variable name.
--- @return string|nil value
function M.getenv(name)
	local ok, value = pcall(os.getenv, name)
	return ok and type(value) == "string" and value ~= "" and value or nil
end

--- The physical memory of this Mac, in gigabytes.
--- @return number|nil gb
function M.memory_gb()
	local ok, stats = pcall(hs.host.vmStat)
	local bytes = ok and type(stats) == "table" and tonumber(stats.memSize) or nil
	return bytes and bytes / 1e9 or nil
end

--- The free space of the volume holding a folder, in gigabytes.
--- @param path string Absolute folder.
--- @return number|nil gb
function M.free_disk_gb(path)
	local ok, volumes = pcall(hs.fs.volume.allVolumes)
	if not ok or type(volumes) ~= "table" then return nil end
	local best, best_length = nil, -1
	for mount, info in pairs(volumes) do
		local root = tostring(mount):gsub("/$", "")
		if (path == root or path:sub(1, #root + 1) == root .. "/") and #root > best_length then
			best, best_length = info, #root
		end
	end
	local bytes = type(best) == "table" and tonumber(best.NSURLVolumeAvailableCapacityKey) or nil
	return bytes and bytes / 1e9 or nil
end

--- The logs folder (LogsDirPath, or ~/Library/Logs/<app folder>/).
--- @return string|nil folder
function M.logs_dir()
	return Logger.logs_dir()
end

--- A monotonic clock in milliseconds.
--- @return number ms
function M.now_ms()
	return hs.timer.absoluteTime() / 1e6
end

--- The macOS driver root (the folder holding init.lua), from this file's path.
--- @return string|nil root
function M.driver_root()
	local source = debug.getinfo(1, "S").source or ""
	source = source:sub(1, 1) == "@" and source:sub(2) or source
	return source:match("^(.*)/ai/adapters/runtime_host%.lua$")
end





-- ========================
-- ========================
-- ======= 2/ Files =======
-- ========================
-- ========================

--- The kind of a path: "file", "directory", another hs.fs mode, or nil.
--- @param path string Absolute path.
--- @return string|nil mode
function M.mode(path)
	local ok, mode = pcall(hs.fs.attributes, path, "mode")
	return ok and mode or nil
end

--- Resolves a path inside the _shared/ tree (core/fs/engine/paths.lua).
--- @param relative string Path below _shared/.
--- @return string|nil path
function M.shared_path(relative)
	return require("core.fs.engine.paths").shared(relative)
end

--- Creates a folder and its parents.
--- @param path string Absolute folder.
--- @return boolean created True when the folder exists afterwards.
function M.make_dir(path)
	local current = ""
	for part in path:gmatch("[^/]+") do
		current = current .. "/" .. part
		if M.mode(current) == nil then pcall(hs.fs.mkdir, current) end
	end
	return M.mode(path) == "directory"
end

--- Writes a whole file.
--- @param path string Absolute path.
--- @param content string Bytes.
--- @return boolean written
function M.write_file(path, content)
	local handle = io.open(path, "wb")
	if not handle then return false end
	local written = handle:write(content) ~= nil
	-- Buffered bytes reach the disk at close: a full volume only fails there.
	local closed = handle:close()
	return written and closed ~= nil and closed ~= false
end

--- Reads a whole file.
--- @param path string Absolute path.
--- @return string|nil content
function M.read_file(path)
	return require("core.fs.adapters.file_system").read(path)
end





-- ============================
-- ============================
-- ======= 3/ Processes =======
-- ============================
-- ============================

--- Splits streamed chunks into whole lines for one stream.
--- @param on_line function Receives (line, stream_name).
--- @param stream_name string "stdout" or "stderr".
--- @return function feed Accepts the next chunk.
local function line_splitter(on_line, stream_name)
	local pending = ""
	return function(chunk)
		if type(chunk) ~= "string" or chunk == "" then return end
		pending = pending .. chunk
		while true do
			local newline = pending:find("\n", 1, true)
			if not newline then break end
			local line = pending:sub(1, newline - 1):gsub("\r$", "")
			pending = pending:sub(newline + 1)
			pcall(on_line, line, stream_name)
		end
	end
end

--- Starts one child through /bin/bash: the prelude, the exported variables,
--- then exec of the program.
--- @param spec table { label, command, arguments, environment = { name = value }, prelude = string|nil }.
--- @param on_exit function Receives (exit_status) once.
--- @param on_line function|nil Receives (line, stream_name) for every output line.
--- @return table|nil handle { terminate = fn() -> boolean, kill = fn() -> boolean, pid = fn() -> number|nil }
--- @return string|nil err Why the child did not start.
function M.spawn(spec, on_exit, on_line)
	local label = tostring(spec.label or spec.command)
	local words = { "exec", TextUtils.shell_quote(spec.command) }
	for _, argument in ipairs(spec.arguments or {}) do words[#words + 1] = TextUtils.shell_quote(tostring(argument)) end
	local exports = {}
	for _, name in ipairs(TableUtil.sorted_keys(spec.environment or {})) do
		if not name:match("^[%a_][%w_]*$") then return nil, "invalid environment name " .. name end
		exports[#exports + 1] = "export " .. name .. "=" .. TextUtils.shell_quote(tostring(spec.environment[name])) .. "; "
	end
	local line = (spec.prelude or "") .. table.concat(exports) .. table.concat(words, " ")
	local stdout = on_line and line_splitter(on_line, "stdout") or nil
	local stderr = on_line and line_splitter(on_line, "stderr") or nil
	local task
	local function done(status)
		if task then M._active_tasks[task] = nil end
		pcall(on_exit, status)
	end
	task = TaskLifecycle.native(label, "/bin/bash", function(status) done(status) end, function(_, out, err)
		if stdout then stdout(out) end
		if stderr then stderr(err) end
		return true
	end, { "-c", line })
	if not task then return nil, "the task could not be created" end
	M._active_tasks[task] = true
	if not TaskLifecycle.start(task, label) then
		M._active_tasks[task] = nil
		return nil, "the task did not start"
	end
	Logger.info(LOG, "Started %s.", label)
	return {
		terminate = function() return TaskLifecycle.terminate(task, label) end,
		kill = function()
			local ok, pid = pcall(function() return task:pid() end)
			if not ok or type(pid) ~= "number" then return false end
			local killer
			killer = TaskLifecycle.native(label .. " kill", "/bin/kill", function()
				if killer then M._active_tasks[killer] = nil end
			end, { "-KILL", tostring(pid) })
			if not killer then return false end
			M._active_tasks[killer] = true
			local started = TaskLifecycle.start(killer, label .. " kill")
			if not started then M._active_tasks[killer] = nil end
			return started
		end,
		pid = function()
			local ok, pid = pcall(function() return task:pid() end)
			return ok and tonumber(pid) or nil
		end,
	}, nil
end





-- ===========================
-- ===========================
-- ======= 4/ Loopback =======
-- ===========================
-- ===========================

--- GETs one loopback URL; status 0 means nothing answered.
--- @param url string Absolute http URL.
--- @param on_result function Receives (status, body).
function M.probe(url, on_result)
	local client = HttpClient.new({ timeout_ms = Timings.ms("llm", "owned_runtime_probe_timeout_ms") })
	client.get(url, {}, function(result)
		local status = type(result) == "table" and tonumber(result.status) or nil
		if not status or status < 0 then status = 0 end
		pcall(on_result, status, type(result) == "table" and result.body or nil)
	end)
end

--- POSTs one JSON body to a loopback URL.
--- @param url string Absolute http URL.
--- @param body string JSON body.
--- @param on_result function Receives (status, body).
function M.post(url, body, on_result)
	local client = HttpClient.new({ timeout_ms = Timings.ms("llm", "owned_runtime_request_timeout_ms") })
	client.post(url, { ["Content-Type"] = "application/json" }, body, function(result)
		local status = type(result) == "table" and tonumber(result.status) or nil
		if not status or status < 0 then status = 0 end
		pcall(on_result, status, type(result) == "table" and result.body or nil)
	end)
end

--- Runs fn once after seconds.
--- @param seconds number Delay.
--- @param fn function Callback.
--- @return function cancel
function M.after(seconds, fn)
	local handle = TimerScheduler.after(seconds, fn)
	return function() TimerScheduler.cancel(handle) end
end

return M
