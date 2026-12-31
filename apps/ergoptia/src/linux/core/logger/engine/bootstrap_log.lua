--- core/logger/engine/bootstrap_log.lua

--- ==============================================================================
--- MODULE: Pre-sink Fatal Record (Linux)
--- DESCRIPTION:
--- Appends one line to bootstrap.log in the DEFAULT logs folder for the
--- outcomes that happen before the logger sink can exist: a refused session lock,
--- a refused privacy admission, a boot that failed before the sink opened (the
--- entry point's boot guard), and a second start that yielded to the live daemon. Windows keeps the same file for the same
--- purpose (a yielding second instance, a refused configuration transition) and
--- macOS keeps launcher.log and a fatal report in the native launcher; the name is
--- declared once in common/core/fs/data/paths/app_dirs.toml.
---
--- FEATURES & RATIONALE:
--- 1. Closed vocabulary. The privacy policy is not loaded yet, so a free-text
---    message could carry a path or an exception with the account name. Only the
---    codes below are accepted; anything else is refused instead of written.
--- 2. Default folder. LogsDirPath lives in bootstrap storage that has not been
---    read, so the file is always in ${XDG_STATE_HOME:-~/.local/state}/
---    ergopti/logs, like the Windows file.
--- 3. Never fatal itself. The record is best effort: a folder that cannot be
---    created leaves the stderr line (journald under systemd) as the only
---    evidence, and the caller still exits with its own code.
--- 4. Dependency-free at load. Only app_dirs is loaded with the module, so
---    Main can hold it before the session lock; infra.config_paths and
---    text_utils load when a record is written.
--- ==============================================================================

local M = {}




-- ===============================
-- ===============================
-- ======= 1/ Vocabulary =========
-- ===============================
-- ===============================

--- The fatal outcomes this record can name.
M.CODES = {
	session_lock_refused = "Session lock refused; daemon not started.",
	privacy_admission_refused = "Privacy initialization refused; daemon not started.",
	second_instance_yielded = "Another daemon owns the session lock; this start yielded.",
	boot_failed = "Daemon boot failed before its log opened; the error is on stderr.",
}

--- The severity of each code that is not a failure. A second start yielding to
--- the live daemon is the single-owner rule working: the record is a WARNING,
--- as the Windows driver writes for its yielding second instance, never an
--- ERROR that reads as a broken boot. Every other code is a refused boot.
M.SEVERITIES = {
	second_instance_yielded = "WARNING",
}

--- The severity a code is written with.
--- @param code string A key of M.CODES.
--- @return string severity "WARNING" or "ERROR".
function M.severity(code)
	return M.SEVERITIES[code] or "ERROR"
end

local AppDirs = require("core.fs._generated.app_dirs")
local NativePath = require("core.fs.engine.native_path")




-- ===============================
-- ===============================
-- ======= 2/ Writing ============
-- ===============================
-- ===============================

--- Absolute path of the pre-configuration log.
--- @return string
function M.path()
	return require("settings.engine.paths").default_logs_dir() .. "/" .. AppDirs.files.bootstrap_log
end

--- Appends one record, creating the default logs folder if needed.
--- @param code string A key of M.CODES.
--- @param opts table|nil { dir = string } explicit folder, for fixtures.
--- @return boolean written
--- @return string|nil reason
function M.append(code, opts)
	local message = M.CODES[code]
	if message == nil then return false, "unknown bootstrap code" end
	local ok, path = pcall(function()
		if opts and opts.dir then return opts.dir .. "/" .. AppDirs.files.bootstrap_log end
		return M.path()
	end)
	if not ok then return false, "default logs folder unresolved" end
	local dir = NativePath.dirname(path)
	-- Required here, not at load: Main loads this module before the session
	-- lock retains the launcher's lock, and text_utils pulls compat.utf8 and the
	-- rest of the shared tree that must load after it.
	os.execute(require("core.process.engine.system_commands").path("mkdir") .. " -p " .. require("core.text.engine.utils_core").shell_quote(dir) .. " 2>/dev/null")
	local handle = require("core.fs.engine.regular_file_writer").open(path, "a")
	if not handle then return false, "bootstrap log not writable" end
	local wrote = handle:write(os.date("%Y-%m-%d %H:%M:%S"), " [", M.severity(code), "] [bootstrap] ", message, "\n")
	local closed = handle:close()
	if not wrote or not closed then return false, "bootstrap log write refused" end
	return true
end

return M
