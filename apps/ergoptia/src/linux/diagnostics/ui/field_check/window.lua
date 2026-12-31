--- diagnostics/ui/field_check/window.lua

--- ==============================================================================
--- MODULE: Field Check Window Runner (Linux)
--- DESCRIPTION:
--- The one-click Debug menu checks (« Test the composed layout », « Test network
--- (PAC, proxy, download) ») share their run: a click runs the check's steps,
--- writes the one evidence record to the log and shows the result, one line per
--- step, with a « Copy report » button. This module is that run; a check supplies
--- only its identity, its steps and the environment they need.
---
--- FEATURES & RATIONALE:
--- 1. One click, no arguments: the menu row names the check; nothing else is
---    asked of the user.
--- 2. The same text goes to the window and the clipboard, built from the same
---    privacy-safe result as the log line (diagnostics/engine/field_check/report.lua).
--- 3. One run at a time per check: a second click while a check is pending only
---    says so.
--- 4. The dialog is a native question whose two buttons are « Copy report » and
---    « Close »; it opens through ui.modal, which hands the keyboard back to the
---    desktop while it is open. Every collaborator is injectable.
--- 5. The logger is resolved at call time, so a suite can replace it per case.
--- ==============================================================================

local M = {}

local Report = require("diagnostics.engine.field_check.report")

--- The logger, looked up on every use (a suite swaps it per case).
--- @return table
local function logger()
	return require("core.logger.engine.shim")
end

--- Native services, replaceable by tests.
--- @param spec table|nil The check's spec (supplies the environment), or nil for
---   a caller that runs no environment of its own (the in-app field report).
--- @return table
local function native(spec)
	local I18n = require("core.i18n.engine.i18n")
	local Shell = require("core.process.adapters.shell_runner")
	return {
		-- A value token may be an open code: probed without a missing-translation warning.
		translate = Report.translator(I18n.get, I18n.has),
		env = spec and spec.env,
		notify = function(message) return require("platform.focus.application_notifier").send(message, { level = "info" }) end,
		--- Shows the report; returns true when the user asked to copy it.
		dialog = function(title, text, copy_label, close_label)
			local command = require("core.ui.ui.native_dialog").command() .. " --question --no-markup --title=" .. Shell.quote(require("core.ui._generated.window_titles").compose(title))
				.. " --text=" .. Shell.quote(text)
				.. " --ok-label=" .. Shell.quote(copy_label)
				.. " --cancel-label=" .. Shell.quote(close_label)
			return (require("core.ui.ui.modal").run(function() return Shell.exec_checked(command) end)) == true
		end,
		copy = function(text) return require("clipboard.adapters.clipboard").write(text) end,
		defer = function(fn) return require("core.events.loop").defer(fn, 0) end,
	}
end

M.native_services = native

--- Shows a finished report from a fresh turn of the event loop, with « Copy
--- report » and « Close », and copies it on request.
--- @param services table Native services (or test doubles).
--- @param log string Logger module tag.
--- @param title_key string Locale key of the window title.
--- @param text string The report text.
function M.show_report(services, log, title_key, text)
	local translate = services.translate
	-- The dialog blocks: it opens from a fresh turn of the event loop.
	services.defer(function()
		local copy_label, close_label = translate("field_check.copy"), translate("field_check.close")
		if services.dialog(translate(title_key), text, copy_label, close_label) then
			local copied = services.copy(text)
			logger().info(log, "Report copy %s.", copied and "done" or "refused")
			if copied then services.notify(translate("field_check.copied")) end
		end
	end)
end

--- Creates the runner of one check.
--- @param spec table {
---   label = string        name in log lines ("Network check"),
---   log = string          logger module tag,
---   check_id = string     identity in the evidence record,
---   title_key = string    locale key of the window title,
---   steps = function(env, report, finish)  the check's steps,
---   env = function() -> env|nil, err       the environment the steps need,
---   unusable_step = string  step recorded when the environment is unusable }
--- @return table runner { run, is_running, _reset }
function M.new(spec)
	-- The locale key of the check's title, which an in-app field report reads too.
	local runner = { title_key = spec.title_key }
	local running = false

	--- Reports whether a check is pending.
	--- @return boolean
	function runner.is_running()
		return running
	end

	--- Runs the check's steps once; on_result(result) receives the settled
	--- report after its evidence record is logged.
	--- @param env_services table Native services (or test doubles).
	--- @param on_result function
	--- @return boolean started False when a check is already pending.
	local function run_check(env_services, on_result)
		if running then
			logger().warn(spec.log, "%s refused: another one is still running.", spec.label)
			return false
		end
		running = true
		logger().start(spec.log, "%s started…", spec.label)
		local report = Report.new_report(spec.check_id)
		local settled = false
		local function finish()
			if settled then return end
			settled = true
			running = false
			local result = report.result()
			logger().evidence(spec.log, "%s result: %s", spec.label, Report.format_log_line(result))
			logger().success(spec.log, "%s finished: %s.", spec.label, result.passed and "pass" or "fail")
			on_result(result)
		end
		local built, env, env_err = pcall(env_services.env)
		if not built then env, env_err = nil, env end
		if not env then
			logger().error(spec.log, "The %s is unusable: %s.", spec.label:lower(), tostring(env_err))
			report.step(spec.unusable_step, Report.STATE_FAIL, "unusable")
			finish()
			return true
		end
		local ran, err = pcall(spec.steps, env, report, finish)
		if not ran then
			logger().error(spec.log, "%s raised: %s", spec.label, tostring(err))
			if not report.has("internal_error") then report.step("internal_error", Report.STATE_FAIL, "raised") end
			finish()
		end
		return true
	end

	--- Runs the check of the Debug menu row and shows its result.
	--- @param services table|nil Test doubles for native services.
	--- @return boolean started False when a check is already pending.
	function runner.run(services)
		local env_services = services or native(spec)
		local translate = env_services.translate
		local started = run_check(env_services, function(result)
			M.show_report(env_services, spec.log, spec.title_key, Report.format_text(result, translate))
		end)
		if not started then env_services.notify(translate("field_check.busy")) end
		return started
	end

	--- Runs the check with no window, for the developer field run
	--- (diagnostics/engine/field_run/field_run.lua): the same steps and the same evidence record.
	--- @param on_result function on_result(result) once the report settles.
	--- @param services table|nil Test doubles for native services.
	--- @return boolean started False when a check is already pending.
	function runner.run_headless(on_result, services)
		assert(type(on_result) == "function", "a headless field check needs its result callback")
		return run_check(services or native(spec), on_result)
	end

	--- Forgets a pending run; tests only.
	function runner._reset()
		running = false
	end

	return runner
end

return M
