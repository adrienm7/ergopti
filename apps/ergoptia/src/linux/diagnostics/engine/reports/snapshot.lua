--- diagnostics/engine/reports/snapshot.lua

--- ==============================================================================
--- MODULE: Diagnostic Snapshot Collector (Linux)
--- DESCRIPTION:
--- Gathers the environment facts of the cross-driver diagnostic snapshot
--- (common/core/logger/data/diagnostic_snapshot.json) and logs them as one INFO
--- line once the daemon is ready. Formatting is shared with macOS through
--- common/diagnostics/engine/snapshot.lua; only the probes live here.
---
--- FEATURES & RATIONALE:
--- 1. No subprocess on the boot path: every fact comes from /proc, /etc and the
---    already-initialized modules, so the snapshot costs a few file reads.
--- 2. Injectable reads: the tests drive the real collector against fixture
---    files instead of asserting on its source.
--- 3. Unknown is an answer: monitors and DPI have no probe that does not need a
---    display client, so they report "unknown" rather than a guessed number.
--- ==============================================================================

local M = {}
local TextUtils = require("core.text.engine.utils_core")

local Logger        = require("core.logger.engine.shim")
local Snapshot      = require("diagnostics.engine.snapshot")
local Version       = require("updater.engine.version")
local ConfigPaths   = require("settings.engine.paths")
local LoggerSink    = require("core.logger.engine.sink")
local Paths         = require("core.fs.engine.paths")
local DisplayServer = require("core.ui.engine.display_server")
local FileSystem    = require("core.fs.adapters.file_system")
local ConfigKeys = require("settings._generated.keys")

M.DRIVER = "linux"

-- Log tag of the unknown-commit warning. Not Snapshot.MODULE: that tag is the
-- cross-driver grep key for the single snapshot line.
local COMMIT_LOG = "BuildCommit"




-- =================================
-- =================================
-- ======= 1/ System probes ========
-- =================================
-- =================================

--- Default probe environment.
--- Native reads refuse special endpoints; metadata probes never open a stream.
--- @return table
local function default_env()
	return {
		read = FileSystem.read,
		exists = FileSystem.exists,
	}
end

--- Extracts one KEY=value entry from /etc/os-release, unquoting it.
--- @param text string|nil
--- @param key string
--- @return string|nil
local function os_release_value(text, key)
	if type(text) ~= "string" then return nil end
	local value
	for line in text:gmatch("[^\n]+") do
		local k, v = line:match("^([%u_]+)=(.*)$")
		if k == key then value = v end
	end
	if value == nil then return nil end
	local quote = value:sub(1, 1)
	if #value >= 2 and quote == "'" and value:sub(-1) == quote then return value:sub(2, -2) end
	if #value >= 2 and quote == '"' and value:sub(-1) == quote then
		return (value:sub(2, -2):gsub("\\(.)", function(char)
			if char == "\\" or char == '"' or char == "$" or char == string.char(96) then return char end
			return "\\" .. char
		end))
	end
	return value
end

--- Reads one "Key:   value kB" entry of /proc/meminfo, in kilobytes.
--- @param text string|nil
--- @param key string
--- @return number|nil
local function meminfo_kb(text, key)
	if type(text) ~= "string" then return nil end
	return tonumber(text:match("\n" .. key .. ":%s+(%d+)") or text:match("^" .. key .. ":%s+(%d+)"))
end

--- Converts kilobytes to bytes: the diagnostics page formats every size itself.
--- @param kb number|nil
--- @return number|nil
local function kb_to_bytes(kb)
	if not kb then return nil end
	return kb * 1024
end

--- The machine facts the boot snapshot and the healthcheck both report. One
--- probe set, so the two surfaces cannot describe the same machine differently.
--- Every value is nil when it could not be read; nothing is guessed.
--- @param env table|nil { read = fn(path) } probe override.
--- @return table { os_name, os_version_id, kernel, arch, runtime, display_server,
---   desktop, cpu_model, cpu_cores, ram_total, ram_free (bytes), locale }
function M.system_facts(env)
	env = env or default_env()
	local os_release = env.read("/etc/os-release")
	local kernel = env.read("/proc/sys/kernel/osrelease")
	kernel = type(kernel) == "string" and TextUtils.trim(kernel) or nil
	if kernel == "" then kernel = nil end
	local arch = (jit and jit.arch) or nil
	if not arch then
		local probed = env.read("/proc/sys/kernel/arch")
		arch = type(probed) == "string" and TextUtils.trim(probed) or nil
	end
	local cpuinfo = env.read("/proc/cpuinfo")
	local cpu_model, cpu_cores = nil, nil
	if type(cpuinfo) == "string" then
		cpu_model = cpuinfo:match("model name%s*:%s*([^\n]+)")
		local count = 0
		for _ in cpuinfo:gmatch("processor%s*:") do count = count + 1 end
		if count > 0 then cpu_cores = count end
	end
	local meminfo = env.read("/proc/meminfo")
	local desktop = DisplayServer.desktop()
	local locale = os.getenv("LC_ALL")
	if not locale or locale == "" then locale = os.getenv("LC_MESSAGES") end
	if not locale or locale == "" then locale = os.getenv("LANG") end
	return {
		os_name        = os_release_value(os_release, "PRETTY_NAME") or os_release_value(os_release, "NAME"),
		os_short_name  = os_release_value(os_release, "NAME"),
		os_version_id  = os_release_value(os_release, "VERSION_ID"),
		kernel         = kernel,
		arch           = arch,
		runtime        = (jit and jit.version) or _VERSION,
		display_server = DisplayServer.kind(),
		desktop        = desktop ~= "" and desktop or nil,
		cpu_model      = cpu_model,
		cpu_cores      = cpu_cores,
		ram_total      = kb_to_bytes(meminfo_kb(meminfo, "MemTotal")),
		ram_free       = kb_to_bytes(meminfo_kb(meminfo, "MemAvailable")),
		locale         = locale ~= "" and locale or nil,
	}
end

--- Reports whether the process runs with an effective uid of 0.
--- @param status string|nil Content of /proc/self/status.
--- @return string|nil "true", "false" or nil when unknown.
local function elevated_from_status(status)
	if type(status) ~= "string" then return nil end
	local _, effective = status:match("\nUid:%s+(%d+)%s+(%d+)")
	if not effective then return nil end
	return tostring(effective == "0")
end




-- ====================================
-- ====================================
-- ======= 2/ Collect and emit ========
-- ====================================
-- ====================================

--- Resolves the commit this daemon was built from: the package build stamp in
--- the shared tree (.deb, .rpm, AppImage, Flatpak, tarball), else the git
--- checkout a source run lives in, else "unknown" with the reason logged. The
--- single resolver behind the snapshot, the healthcheck and the crash dump.
--- @param opts table|nil { env, shared_root, source_dir } overrides for tests.
--- @return string commit Abbreviated commit id or Snapshot.UNKNOWN.
--- @return string source One of the Snapshot.COMMIT_SOURCE_* values.
function M.resolve_commit(opts)
	opts = opts or {}
	local shared_root = opts.shared_root
	if shared_root == nil then shared_root = Paths.shared_root() end
	local commit, source, detail = Snapshot.resolve_commit(opts.env or default_env(), shared_root,
		opts.source_dir or Paths.driver_root())
	if source == Snapshot.COMMIT_SOURCE_UNKNOWN then
		Logger.warn(COMMIT_LOG, "Build commit unknown: %s.", tostring(detail))
	end
	return commit, source
end

--- The daemon's process id, read from /proc so no subprocess is needed.
--- @param env table|nil Probe override.
--- @return string|nil
function M.pid(env)
	local stat = (env or default_env()).read("/proc/self/stat")
	return type(stat) == "string" and stat:match("^(%d+)") or nil
end

--- Builds the snapshot values.
--- @param ctx table { script_dir, shared_root, boot_ms, locale, keyboard_layout,
---   log_level, features_enabled, features_total }
--- @param env table|nil { read = fn(path), exists = fn(path) } probe override.
--- @return table Field name to raw value.
function M.collect(ctx, env)
	ctx = ctx or {}
	env = env or default_env()
	local facts = M.system_facts(env)
	local version_id = facts.os_version_id
	local os_version = version_id
	if facts.kernel then
		os_version = (version_id and (version_id .. " ") or "") .. "kernel " .. facts.kernel
	end
	local display = facts.display_server .. (facts.desktop and (" " .. facts.desktop) or "")
	return {
		driver           = M.DRIVER,
		version          = Version.VERSION,
		commit           = (M.resolve_commit({
			env = env, shared_root = ctx.shared_root, source_dir = ctx.script_dir,
		})),
		os               = facts.os_short_name,
		os_version       = os_version,
		arch             = facts.arch,
		runtime          = facts.runtime,
		elevated         = elevated_from_status(env.read("/proc/self/status")),
		locale           = ctx.locale,
		keyboard_layout  = ctx.keyboard_layout,
		monitors         = nil,
		dpi              = nil,
		display          = display,
		config_dir       = Snapshot.redact_home(ConfigPaths.get_config_dir(), ConfigPaths.home()),
		-- Where this report's own logs are: the folder the sink writes.
		logs_dir         = Snapshot.redact_home(LoggerSink.log_dir(), ConfigPaths.home()),
		log_level        = ctx.log_level,
		features_enabled = Snapshot.features_ratio(ctx.features_enabled, ctx.features_total),
		boot_ms          = ctx.boot_ms and string.format("%.0f", ctx.boot_ms) or nil,
	}
end

--- Collects environment facts before input admission without logging a snapshot.
--- The one-shot emitter accepts only the ready phase's cached metadata: machine
--- identity and paths cannot be replaced, and no probe runs under the grab.
--- @param ctx table See M.collect; source location is needed during preparation.
--- @param env table|nil Probe override.
--- @return function emit(final_ctx) Logs once and returns the formatted message.
function M.prepare(ctx, env)
	local values, emitted = M.collect(ctx, env), false
	return function(final_ctx)
		assert(not emitted, "Diagnostic snapshot preparation already emitted")
		emitted = true -- Reserve before any logger callback can reenter.
		if final_ctx ~= nil then
			assert(type(final_ctx) == "table", "Diagnostic snapshot metadata must be a table")
			for _, name in ipairs({ "locale", "keyboard_layout", ConfigKeys.LEAF.LOG_LEVEL }) do
				if final_ctx[name] ~= nil then values[name] = final_ctx[name] end
			end
			if final_ctx.features_enabled ~= nil or final_ctx.features_total ~= nil then
				values.features_enabled = Snapshot.features_ratio(final_ctx.features_enabled, final_ctx.features_total)
			end
			if final_ctx.boot_ms ~= nil then values.boot_ms = string.format("%.0f", final_ctx.boot_ms) end
		end
		local message = Snapshot.format(values)
		Logger.info(Snapshot.MODULE, "%s", message)
		return message
	end
end

--- Collects and logs the snapshot line.
--- @param ctx table See M.collect.
--- @param env table|nil Probe override.
--- @return string The logged message.
function M.emit(ctx, env)
	local message = Snapshot.format(M.collect(ctx, env))
	Logger.info(Snapshot.MODULE, "%s", message)
	return message
end

return M
