--- tests/support/core/logger_sink_world.lua

--- ==============================================================================
--- MODULE: Logger Sink World
--- DESCRIPTION:
--- A closed world for the Linux log sink: files, folder, clock, calendar,
--- console and account are all in memory, so a case can refuse any one of them
--- and read back exactly what the sink did.
---
--- FEATURES & RATIONALE:
--- 1. Only the sink's ports are replaced. Redaction, the policy decoding and the
---    log names stay the shipped ones.
--- 2. Every replaced module and global is restored, whether the case passes or
---    raises.
--- ==============================================================================

local Doubles = require("tests.support.core.module_doubles")
local AppDirs = require("core.fs._generated.app_dirs")

local M = {}

M.DIR = "/logs"
M.DAY = "2030-03-15"
M.USER = "fixtureuser"
M.HOME = "/home/fixtureuser"
--- The daily file of a folder and day, named as the sink's own owner names it.
--- @param dir string
--- @param day string|nil
--- @return string
function M.main_file(dir, day)
	return dir .. "/" .. AppDirs.files.unified_prefix .. (day or M.DAY) .. AppDirs.files.extension
end

--- The errors mirror of a folder and day.
--- @param dir string
--- @param day string|nil
--- @return string
function M.errors_file(dir, day)
	return dir .. "/" .. AppDirs.files.errors_prefix .. (day or M.DAY) .. AppDirs.files.extension
end

M.MAIN = M.main_file(M.DIR)
M.ERRORS = M.errors_file(M.DIR)

local SINK = "core.logger.engine.sink"

--- The shipped privacy policy text.
--- @return string
function M.shipped_policy()
	local Paths = require("core.fs.engine.paths")
	local file = assert(io.open(Paths.shared_root_from(Paths.driver_root()) .. "/diagnostics/data/redaction.json", "r"))
	local raw = file:read("*a")
	file:close()
	return raw
end

--- A logger double exposing the core contract the sink uses.
--- @return table logger
local function fake_logger()
	local logger = { armed = 0, disarmed = 0, sinks = {} }
	function logger.default_timestamp() return "default" end
	logger.timestamp_fn = logger.default_timestamp
	function logger.set_sink(callback) logger.emit = callback; logger.sinks[#logger.sinks + 1] = callback or false end
	function logger.enable_repeat_collapsing() logger.armed = logger.armed + 1 end
	function logger.disable_repeat_collapsing() logger.disarmed = logger.disarmed + 1 end
	return logger
end

--- Builds the fresh state of one case.
--- @return table world
local function new_world()
	local W = {
		day = M.DAY, clock = 1000, days = 14, interval = 500,
		policy = M.shipped_policy(), policy_close = true,
		refuse = {}, fail = {}, files = {}, handles = {}, opens = {}, console = {}, stderr = {},
		commands = {}, removed = {}, mkdir_result = true, dir_kind = "directory",
		entries = {}, stats = {}, logs_dir = M.DIR, config_dir = M.HOME .. "/.config/fixture",
		shared_root = nil, console_flushes = 0,
	}
	W.logger = fake_logger()

	--- The text one path holds.
	--- @param path string
	--- @return string
	function W.text(path) return W.files[path] or "" end

	--- The handles opened on one path, oldest first.
	--- @param path string
	--- @return table handles
	function W.on(path)
		local found = {}
		for _, handle in ipairs(W.handles) do if handle.path == path then found[#found + 1] = handle end end
		return found
	end

	return W
end

--- Builds an append handle over the world's files.
--- @param W table
--- @param path string
--- @return table handle
local function handle_on(W, path)
	local handle = { path = path, closes = 0, flushes = 0, writes = 0 }
	--- The failure a case declared for this path and stage.
	--- @param stage string
	--- @return string|nil
	local function failing(stage)
		local declared = W.fail[path]
		return type(declared) == "function" and declared(stage, handle) or (declared == stage and stage or nil)
	end
	function handle:write(...)
		self.writes = self.writes + 1
		if failing("write") then return nil, "write refused" end
		W.files[path] = W.text(path) .. table.concat({ ... })
		return self
	end
	function handle:flush()
		self.flushes = self.flushes + 1
		if failing("flush") then return nil, "flush refused" end
		return true
	end
	function handle:close()
		self.closes = self.closes + 1
		if failing("close") then return nil, "close refused" end
		return true
	end
	W.handles[#W.handles + 1] = handle
	return handle
end

--- The port modules the sink reaches, answering from the world.
--- @param W table
--- @return table modules Name to double.
local function ports(W)
	local real_paths = require("core.fs.engine.paths")
	-- Resolved before the doubles are in place: the lookup reads the real tree.
	local root = assert(real_paths.shared_root_from(real_paths.driver_root()), "the shared tree is missing")
	return {
		["core.fs.engine.paths"] = setmetatable({
			shared_root_from = function() return W.shared_root or root end,
		}, { __index = real_paths }),
		["core.fs.engine.regular_file_writer"] = { open = function(path, mode)
			W.opens[#W.opens + 1] = { path = path, mode = mode }
			local refused = W.refuse[path]
			if refused == "raise" then error("open raised") end
			if refused then return nil, "open refused" end
			return handle_on(W, path)
		end },
		["core.fs.engine.regular_file_reader"] = { open_source = function(path)
			W.policy_path = path
			if W.policy == false then return nil end
			return {
				read = function(_, format)
					assert(format == "*a", "the policy is read whole")
					if W.policy == "raise" then error("read raised") end
					return W.policy
				end,
				close = function() W.policy_closed = true; return W.policy_close end,
			}
		end },
		["core.fs.engine.native_directory"] = {
			target_kind = function(path) W.probed = path; return W.dir_kind end,
			entries = function(path)
				W.listed = path
				if W.list_raises then error("no backend") end
				if W.list_error then return nil, "listing refused", W.list_error end
				return W.entries
			end,
			join = function(base, name) return base .. "/" .. name end,
			stat = function(path)
				local answer = W.stats[path]
				if answer == nil then return { kind = "file" } end
				if answer == "raise" then error("stat raised") end
				if answer.code then return nil, "stat refused", answer.code end
				return answer
			end,
		},
		["core.logger.engine.monotonic"] = { now_ms = function() return W.clock end },
		["core.timing.engine.timings"] = {
			count = function(section, key)
				assert(section == "logger" and key == "retention_days", "unknown count " .. tostring(key))
				return W.days
			end,
			ms = function(section, key)
				assert(section == "logger" and key == "flush_interval_ms", "unknown interval " .. tostring(key))
				return W.interval
			end,
		},
		["settings.engine.paths"] = {
			get_logs_dir = function() return W.logs_dir end,
			get_config_dir = function() return W.config_dir end,
			account_home = function() return M.HOME end,
		},
		["core.lifecycle.engine.account_name"] = { resolve = function() return M.USER end },
	}
end

--- Replaces both console streams by the world's records.
--- @param W table
local function take_console(W)
	io.stdout = {
		write = function(_, ...) W.console[#W.console + 1] = table.concat({ ... }); return true end,
		flush = function() W.console_flushes = W.console_flushes + 1; return true end,
	}
	io.stderr = { write = function(_, text) W.stderr[#W.stderr + 1] = text; return true end }
end

--- Makes the undated calendar calls answer the world's day.
--- @param W table
--- @param date function The real os.date.
local function take_calendar(W, date)
	os.date = function(format, ...)
		if select("#", ...) == 0 and format == "%Y-%m-%d" then return W.day end
		if select("#", ...) == 0 and format == "%Y-%m-%d %H:%M:%S" then return W.day .. " 12:34:56" end
		return date(format, ...)
	end
end

--- Records process commands and file removals instead of running them.
--- @param W table
local function take_processes(W)
	os.execute = function(command) W.commands[#W.commands + 1] = command; return W.mkdir_result end
	os.remove = function(path)
		W.removed[#W.removed + 1] = path
		if W.remove_raises then error("remove raised") end
		if W.remove_refused then return nil, "remove refused" end
		return true
	end
end

--- Runs a case with the console, calendar and process calls taken from the world.
--- @param Sink table The freshly loaded sink.
--- @param W table
--- @param body function Receives (Sink, world).
local function run_over(Sink, W, body)
	local stdout, stderr = io.stdout, io.stderr
	local date, execute, remove = os.date, os.execute, os.remove
	take_console(W)
	take_calendar(W, date)
	take_processes(W)
	local ok, err = xpcall(function() body(Sink, W) end, debug.traceback)
	pcall(Sink.uninstall, W.logger)
	io.stdout, io.stderr = stdout, stderr
	os.date, os.execute, os.remove = date, execute, remove
	if not ok then error(err, 0) end
end

--- Runs one case against a freshly loaded sink in a closed world.
--- @param body function Receives (Sink, world).
function M.run(body)
	local W = new_world()
	Doubles.run(SINK, ports(W), function(Sink) run_over(Sink, W, body) end)
end

--- Installs the world's sink with the fixture identity.
--- @param Sink table
--- @param W table
--- @return boolean durable
function M.install(Sink, W)
	return Sink.install(W.logger, { log_dir = M.DIR, redaction_context = { home = M.HOME, user = M.USER } })
end

--- A core-shaped line carrying one message.
--- @param message string
--- @param variant string|nil Severity label shown in the line.
--- @return string
function M.line(message, variant)
	return "2030-03-15 10:00:00:000 [" .. (variant or "INFO") .. "] [probe] " .. message
end

return M
