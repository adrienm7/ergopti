--- diagnostics/engine/reports/crash_reporter.lua

--- ==============================================================================
--- MODULE: Crash Reporter
--- DESCRIPTION:
--- Automatic crash report builder and persistence layer for the Hammerspoon driver.
--- When the global error handler fires, this module saves a full diagnostic report
--- to disk immediately — no confirmation step — and notifies the user of the file
--- path. No network calls are ever made.
---
--- FEATURES & RATIONALE:
--- 1. Privacy-first: the report never contains keystrokes or file contents, and
---    the whole document goes through the logger's privacy redactor before it is
---    opened, so a token, account name or path quoted by an error or the log
---    tail never reaches the disk (the policy Linux already applies; Windows
---    keeps full local detail by its own documented choice). The report mirrors
---    what Debug > Diagnostic shows plus the full log ring buffer, so one file
---    is almost always enough to diagnose the crash.
--- 2. No confirmation, no modal: the old opt-in prompt added friction with zero
---    privacy benefit — the report is local-only and redacted. The outcome
---    is announced with a non-blocking notification naming the saved file, because
---    a modal alert would stall the main thread and every event tap with it.
--- 3. Rich diagnostics: includes everything from the healthcheck (OS, HS version,
---    adapters, session counters) PLUS the full in-memory log ring buffer (up to
---    200 lines), the active window, and the stack trace.
--- 4. Logs-scoped directory: reports live in <logs>/crash_reports/, beside the
---    daily log that explains them (Logger.crash_reports_dir()).
--- 5. Structured output: reports are written as JSON for easy machine and human
---    readability, one file per incident.
--- 6. One format and one cap with Linux: the record, its serialisation, its file
---    names and the retention (the 20 newest reports) are the shared
---    crash_report module's (parity audit D6, R31). After every save the oldest
---    reports beyond the cap are deleted; nothing but report files is touched.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local CrashReport = require("diagnostics.engine.reports.crash_report")
local NativePath = require("core.fs.engine.native_path")
local i18n   = require("core.i18n.engine.i18n")

local LOG = "crash_reporter"





-- ============================
-- ============================
-- ======= 1/ Constants =======
-- ============================
-- ============================

-- A crash storm can legitimately fill many names within one timestamp second.
-- The bound prevents corrupted or hostile directories from turning report
-- persistence into an unbounded collision loop.
local MAX_REPORT_FILENAME_ATTEMPTS = 1000

-- Whether report() collects the healthcheck's SYSTEM snapshot. ui.healthcheck.run()
-- used to fork seven synchronous subprocesses (sysctl, vm_stat, uname, git) through
-- hs.execute, and report() is reached from an async callback on the SAME main run
-- loop that dispatches the CGEventTaps — so a crash report stalled the typing tap
-- for as long as those probes took. The genuinely valuable field, the in-memory
-- ring buffer, is collected unconditionally below; the OS trivia is available on
-- demand from Debug > Diagnostic, so it is opt-in per call via
-- context.system_probes rather than paid for on every report.
local COLLECT_SYSTEM_PROBES_DEFAULT = false





-- ==========================
-- ==========================
-- ======= 2/ Helpers =======
-- ==========================
-- ==========================

--- Resolves the crash folder through its logger owner for the diagnostics page.
--- @return string Absolute path ending with a directory separator.
function M.reports_dir()
	return Logger.crash_reports_dir()
end

--- Returns the ErgoptiPlus version the About menu shows. hs.processInfo.version
--- is the nested Hammerspoon's own version, which the report already carries as
--- hs_version; reporting it here made every crash look like the same release.
--- @return string Launcher version, "local" outside the packaged app, or "unknown".
local function _driver_version()
	-- Required lazily: crash_reporter loads early in init.lua, before the
	-- updater, and a report must never fail to build over its version field.
	local ok, Updater = pcall(require, "updater.engine")
	if ok and type(Updater) == "table" and type(Updater.current_version) == "function" then
		local ok_version, version = pcall(Updater.current_version)
		if ok_version and type(version) == "string" and version ~= "" then
			return version
		end
		Logger.warn(LOG, "Crash report version unavailable: %s.", tostring(version))
	else
		Logger.warn(LOG, "Crash report version unavailable: %s.", tostring(Updater))
	end
	return "unknown"
end

--- The commit the driver was built from and where that answer came from. Read
--- on every report, not only with system probes: it costs a few file reads, and
--- "which build crashed" is the first question a report has to answer.
--- @return string commit Abbreviated commit id or "unknown".
--- @return string source "build", "git" or "unknown".
local function _build_commit()
	local ok, commit, source = pcall(function()
		return require("diagnostics.engine.reports.snapshot").resolve_commit()
	end)
	if ok then return commit, source end
	Logger.error(LOG, "Build commit resolution raised: %s.", tostring(commit))
	return "unknown", "unknown"
end

--- The configuration directory the driver reads config.toml from — never
--- hs.configdir, which inside the packaged app is the bundle's resources.
--- @return string Absolute path, or "" when config_paths is not initialised.
local function _config_dir()
	local ok, ConfigPaths = pcall(require, "settings.engine.paths")
	if ok and type(ConfigPaths) == "table" and type(ConfigPaths.is_initialized) == "function"
		and ConfigPaths.is_initialized() then
		return ConfigPaths.get_config_dir()
	end
	Logger.warn(LOG, "config_paths is not initialised — the report carries no configuration directory.")
	return ""
end

--- Deletes the reports beyond the shared cap, oldest first.
--- The shared policy selects report names only, so any other file in the folder
--- stays. A refusal is logged and never fails the save that triggered it.
--- @param dir string Absolute report directory ending in a separator.
local function _enforce_retention(dir)
	local names, listed, list_err = require("core.fs.engine.dir").try_entries(dir)
	if not listed then
		Logger.warn(LOG, "Crash report retention skipped, the folder cannot be listed: %s.", tostring(list_err))
		return
	end
	local expired = CrashReport.expired(names)
	if #expired == 0 then return end
	local adapter_ok, FileSystem = pcall(require, "core.fs.adapters.file_system")
	if not adapter_ok or type(FileSystem) ~= "table" or type(FileSystem.remove_exact) ~= "function" then
		Logger.error(LOG, "Crash report retention cannot delete: the file system adapter is unavailable.")
		return
	end
	for _, name in ipairs(expired) do
		local removed, detail = FileSystem.remove_exact(dir .. name)
		if removed ~= true then
			Logger.warn(LOG, "Crash report '%s' could not be deleted by the retention policy: %s.",
				name, tostring(detail))
		end
	end
end

--- Atomically creates one uniquely named report without truncating a prior file.
--- The timestamp-only name remains canonical; collisions receive `-2`, `-3`,
--- and so on (CrashReport.file_name). FileSystem.create_if_absent owns the create-vs-existing race.
--- @param dir string Absolute report directory ending in a separator.
--- @param stem string Sanitised timestamp filename stem.
--- @param json_str string Encoded report bytes.
--- @return string|nil path
--- @return string|nil error_message
local function _create_unique_report(dir, stem, json_str)
	local adapter_ok, FileSystem = pcall(require, "core.fs.adapters.file_system")
	if not adapter_ok or type(FileSystem) ~= "table"
		or type(FileSystem.create_if_absent) ~= "function" then
		return nil, "atomic create-if-absent persistence is unavailable"
	end

	for attempt = 1, MAX_REPORT_FILENAME_ATTEMPTS do
		local path = dir .. CrashReport.file_name(stem, attempt)
		local call_ok, created, status, detail = pcall(
			FileSystem.create_if_absent,
			path,
			json_str
		)
		if not call_ok then
			return nil, "atomic report creation raised: " .. tostring(created)
		end
		if created == true and status == "created" then return path end
		if created ~= false or status ~= "exists" then
			return nil, string.format(
				"atomic report creation failed (status=%s): %s",
				tostring(status),
				tostring(detail or created)
			)
		end
	end

	return nil, string.format(
		"cannot reserve a unique filename after %d attempts",
		MAX_REPORT_FILENAME_ATTEMPTS
	)
end





-- ======================
-- ======================
-- ======= 3/ API =======
-- ======================
-- ======================

--- Builds a rich crash report from an error string and optional context.
--- Includes the full system snapshot, adapter status, session counters, the
--- complete in-memory log ring buffer, and the active window context.
--- The report never contains keystrokes, personal data, or file contents.
--- @param err string The error message (and optionally stack trace).
--- @param context table|nil Optional extra context (only safe metadata fields are read).
--- @return table Report table with all diagnostic fields.
function M.report(err, context)
	Logger.trace(LOG, "Building crash report…")

	local error_msg   = tostring(err or ""):match("^([^\n]+)") or tostring(err or "")
	local stack_trace = tostring(err or ""):match("\n(.+)$") or ""

	if type(context) == "table" and type(context.stack) == "string" then
		if stack_trace == "" then
			stack_trace = context.stack
		end
	end

	local driver = "hammerspoon"
	if type(context) == "table" and type(context.driver) == "string" and context.driver ~= "" then
		driver = context.driver
	end

	local timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ")

	-- Run the healthcheck once to collect system info, adapter status, session
	-- counters, and uptime — reusing the existing collection logic in healthcheck
	-- avoids duplicating hs.* OS calls in this module (which would raise the
	-- port-adapter purity baseline).
	local sys            = {}
	local uptime_sec     = 0
	local adapters_ok    = ""
	local adapters_failed = ""
	-- Unknown until the diagnostics give them: « 0 » would claim a clean session
	local session_warnings = "unknown"
	local session_errors   = "unknown"
	local collect_probes = COLLECT_SYSTEM_PROBES_DEFAULT
	if type(context) == "table" and context.system_probes == true then
		collect_probes = true
	end
	local ok_hc, hc = false, nil
	if collect_probes then ok_hc, hc = pcall(require, "diagnostics.ui.healthcheck") end
	if ok_hc and hc and type(hc.run) == "function" then
		-- Phase A leaves the versions and the module check to the local_state
		-- steps, which a report without a page completes at once
		local ok_run, snap = pcall(hc.run, { complete_local = true })
		if ok_run and type(snap) == "table" and type(snap.sections) == "table" then
			-- The version 2 snapshot of _shared/diagnostics/data/schema.json
			local sections = snap.sections
			local system, versions = sections.system or {}, sections.versions or {}
			local developer, issues = sections.developer or {}, sections.issues or {}
			sys = {
				os_version = system.os,
				hs_version = versions.runtime,
				screen_res = type((sections.hardware or {}).displays) == "table"
					and table.concat(sections.hardware.displays, ", ") or nil,
				locale     = system.locale,
			}
			uptime_sec       = system.uptime or 0
			adapters_ok      = table.concat(developer.modules_ok or {}, ", ")
			adapters_failed  = table.concat(developer.modules_failed or {}, ", ")
			session_warnings = tostring(issues.warn_count or "unknown")
			session_errors   = tostring(issues.err_count  or "unknown")
		elseif ok_run then
			Logger.error(LOG, "The diagnostics snapshot has no sections; the report carries no system details.")
		else
			Logger.error(LOG, "The diagnostics snapshot failed: %s.", tostring(snap))
		end
	end

	-- Full in-memory log ring buffer — the single most valuable diagnostic field.
	-- Contains the complete event sequence leading up to the crash.
	local log_tail = ""
	local ok_snap, all_lines = pcall(Logger.ring_buffer_snapshot)
	if ok_snap and type(all_lines) == "table" then
		log_tail = table.concat(all_lines, "\n")
	end

	local git_hash, commit_source = _build_commit()
	local script_dir = ""
	if type(hs) == "table" and type(hs.configdir) == "string" then script_dir = hs.configdir end

	local result = CrashReport.build({
		-- Identification
		version     = _driver_version(),
		driver      = driver,
		timestamp   = timestamp,
		-- Error details
		error_msg   = error_msg,
		stack_trace = stack_trace,
		-- System environment (from healthcheck.run().sections)
		os_version  = sys.os_version  or "unknown",
		hs_version  = sys.hs_version  or "unknown",
		screen_res  = sys.screen_res  or "unknown",
		locale      = sys.locale      or "unknown",
		config_dir  = _config_dir(),
		script_dir  = script_dir,
		git_hash    = git_hash,
		commit_source = commit_source,
		-- Runtime context
		uptime_sec   = tostring(uptime_sec),
		-- Adapter / session health
		adapters_ok      = adapters_ok,
		adapters_failed  = adapters_failed,
		session_warnings = session_warnings,
		session_errors   = session_errors,
		-- Full log ring buffer (up to 200 lines)
		log_tail = log_tail,
	})

	Logger.done(LOG, "Crash report built (ts=%s).", result.timestamp)
	return result
end

--- Writes a crash report to disk as a JSON file in crash_reports/.
--- Creates the directory if it does not exist. Returns the path on success or nil.
--- @param report table The report table returned by M.report().
--- @return string|nil Absolute path to the written file, or nil if the write failed.
function M.save(report)
	Logger.start(LOG, "Saving crash report to disk…")

	local dir = M.reports_dir()
	-- Recursive mkdir: create every missing ancestor before the leaf directory.
	-- The single 2-level approach (parent + dir) fails when two or more ancestors
	-- are absent simultaneously (lib-update-05).
	pcall(function()
		local path = NativePath.without_trailing_separators(dir)
		local segments = NativePath.components(path)
		local built = path:sub(1, 1) == "/" and "/" or ""
		for _, seg in ipairs(segments) do
			built = built .. seg .. "/"
			if not hs.fs.attributes(built) then
				hs.fs.mkdir(built)
			end
		end
	end)

	local ts = CrashReport.stem(report.timestamp or os.date("!%Y-%m-%dT%H:%M:%SZ"))
	-- Redacted before anything is opened, as on Linux: the error text, stack and
	-- log tail may quote a token, an account name or a path. A redactor that
	-- cannot answer refuses the report; no raw fallback is written.
	local admitted, json_str = pcall(function()
		local redacted = CrashReport.redact(CrashReport.build(report), Logger.redact_message)
		return redacted and CrashReport.encode(redacted) or nil
	end)
	if not admitted or type(json_str) ~= "string" then
		Logger.error(LOG, "Crash report refused: the privacy redactor is unavailable (%s).",
			tostring(json_str))
		return nil
	end
	local fname, write_err = _create_unique_report(dir, ts, json_str)
	if not fname then
		Logger.error(LOG, "Crash report write failed: %s.", tostring(write_err))
		return nil
	end

	Logger.success(LOG, "Crash report saved: %s.", fname)
	_enforce_retention(dir)
	return fname
end

--- Shows a non-blocking notification; a driver that cannot show one stays quiet.
--- The module is required lazily: it requires the logger, and crash_reporter is
--- itself reachable from the logger's error paths, so a top-level require would
--- tighten that cycle for a dependency only this needs.
--- @param title string Notification title.
--- @param text string Notification body.
--- @param kind string "info" or "error".
local function announce(title, text, kind)
	pcall(function() require("core.ui.engine.notifications").notify(title, text, kind) end)
end

--- Saves the crash report immediately (no confirmation) then tells the user where
--- it landed via a system notification. If saving fails, notifies about that instead.
--- Safe to call from within an error handler — wrapped in pcall throughout.
---
--- The outcome is announced with a NON-BLOCKING notification, never a modal.
--- A modal alert runs a nested run loop that stalls the main thread — and with it
--- every event tap, timer and hotkey in the driver — until a human clicks it. A
--- reporter that freezes the driver is worse than the failure it reports, and it
--- would freeze it precisely when something has already gone wrong. The
--- notification carries the same single piece of information: the report path.
--- @param report table The report table returned by M.report().
function M.prompt_user(report)
	Logger.start(LOG, "Saving crash report…")

	local path = M.save(report)

	if path then
		Logger.success(LOG, "Crash report saved at '%s'.", path)
		announce(i18n.get("crash.report.saved_title"), path, "info")
	else
		Logger.warn(LOG, "Crash report could not be saved.")
		announce(i18n.get("crash.report.save_failed"), "", "error")
	end
end

return M
