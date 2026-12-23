--- diagnostics/ui/field_check/init.lua

--- ==============================================================================
--- MODULE: Field Check Window
--- DESCRIPTION:
--- The Debug menu's one-click Mac checks: a click runs the check
--- (diagnostics/engine/field_check/field_check.lua over the real ports), writes the evidence line to the
--- log and shows the result, one line per step, with a « Copy report » button.
---
--- FEATURES & RATIONALE:
--- 1. One click, no arguments: the menu row names the check; nothing else is
---    asked of the user. The key accounting check says once, in a
---    notification, that it watches the keyboard, and that it keeps counts only.
--- 2. The same text goes to the window and the clipboard, built from the same
---    privacy-safe result as the log line.
--- 3. Localized: every sentence comes from the locales, step values included
---    (field_check.value.*, _shared/diagnostics/engine/field_check/report.lua
---    display_value); counts and versions are shown as they are.
--- 4. « Lancer le field report » runs this app's own field run in-app in the
---    shared progress window (diagnostics/ui/field_check/field_report_window.lua,
---    M.run_field_report): each step as it goes, then the report, its folder in
---    Finder, the report on the clipboard and the GitHub issue form. The run
---    never goes on unseen: a window that cannot open stops it, and its report
---    opens in the dialog above.
--- 5. Every step reads as its own localized title (field_report.step_title.<id>,
---    _shared/core/i18n), never as its id.
--- 6. A run its driver died under (a reload, a quit, a crash) is told at the
---    next start (M.show_interrupted_run): the step it stopped at, why, and the
---    folder of its partial report.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local I18n = require("core.i18n.engine.i18n")
local text_utils = require("core.text.engine.utils")
local Engine = require("diagnostics.engine.field_check.field_check")
local FieldReport = require("diagnostics.engine.field_check.field_report")

--- The report's translate: a value token may be an open code, probed without a missing-translation warning.
local function report_translate()
	return require("diagnostics.engine.field_check.report").translator(I18n.get, I18n.has)
end
local FieldReportProgress = require("diagnostics.ui.field_check.field_report_progress")

local LOG = "diagnostics.ui.field_check"

--- Menu row id → check identity and window title key.
M.ROWS = {
	field_check_lease = { check = "lease", title = "menu.debug.field_check_lease" },
	field_check_owned_runtime = { check = "owned_runtime", title = "menu.debug.field_check_owned_runtime" },
	field_check_toolchain = { check = "toolchain", title = "menu.debug.field_check_toolchain" },
	field_check_login_items = { check = "login_items", title = "menu.debug.field_check_login_items" },
	-- The one timed Mac check: it announces its watch time and counts it down
	-- in a banner (planned_ms, the plan of diagnostics/engine/test_progress.lua).
	field_check_key_accounting = { check = "key_accounting", title = "menu.debug.field_check_key_accounting", watches_keys = true,
		planned_ms = function()
			return { require("diagnostics.engine.field_check.checks").KEY_ACCOUNTING_SECONDS * 1000 }
		end },
}

--- Rows every driver shows (declared for all platforms in the shared manifest), as
--- opposed to the Mac-only ones above.
M.SHARED_ROWS = {
	field_check_network = { check = "network", title = "menu.debug.field_check_network" },
	composer_check = { check = "composer", title = "menu.debug.composer_check" },
}

--- The « Lancer le field report » row and the title of its report (the row's own label).
M.FIELD_REPORT_ROW = require("settings.engine.keys").COMMAND.FIELD_REPORT
M.FIELD_REPORT_TITLE = "menu.debug." .. M.FIELD_REPORT_ROW

--- Reads and decodes one bundled JSON declaration; a missing or broken file raises.
--- @param path string|nil Absolute path.
--- @return table
local function read_json(path)
	assert(type(path) == "string", "field check: a declaration path is unresolved")
	local value, err = require("core.fs.adapters.json_codec").decode_file(path)
	assert(type(value) == "table", "field check: unreadable declaration: " .. tostring(err))
	return value
end

--- This app's field run session for the in-app run: the running one, or one
--- started on demand on the installed folder.
--- @return table|nil session, string|nil error
local function in_app_session()
	return require("diagnostics.engine.field_run.field_run").start_in_app({})
end

--- The TODO-tests coverage of this driver's field run steps.
--- @return table coverage
local function coverage()
	local source = debug.getinfo(1, "S").source or ""
	local root = assert((source:sub(1, 1) == "@" and source:sub(2) or source):match("^(.*)/diagnostics/ui/field_check/init%.lua$"),
		"field check: the driver root is unresolved")
	return read_json(root .. "/diagnostics/data/field_todo_coverage.json")
end

--- Native services, replaceable by tests.
local function native()
	return {
		ports = function() return require("diagnostics.adapters.field_check_ports").new() end,
		notify = function(title, body, kind)
			return require("platform.focus.application_notifier").send(title, { body = body, kind = kind })
		end,
		alert = function(...) return require("core.ui.engine.dialog_util").block_alert(...) end,
		copy = function(text) return hs.pasteboard.setContents(text) end,
		after = function(seconds, fn) return require("core.events.timer_scheduler").after(seconds, fn) end,
		every = function(seconds, fn)
			local handle, committed = require("core.events.timer_scheduler").every(seconds, fn)
			if committed ~= true then error("field check: the progress timer could not be armed", 0) end
			return handle
		end,
		cancel = function(handle) return require("core.events.timer_scheduler").cancel(handle) end,
		progress = require("diagnostics.adapters.progress_banner"),
		session = in_app_session,
		coverage = coverage,
		window = function(owner) return require("diagnostics.ui.field_check.field_report_window").open(owner) end,
		interrupted_run = function() return require("diagnostics.engine.field_run.field_run").take_interrupted_in_app() end,
		bring_to_front = function() return require("diagnostics.ui.field_check.field_report_window").bring_to_front() end,
		effects = {
			-- The run's report.json selected in the Finder, else its folder
			open_folder = function(dir, done, file)
				local Shell = require("core.process.adapters.shell_runner")
				if file then Shell.reveal(file, done) else Shell.open(dir, done) end
			end,
			copy = function(text) return require("clipboard.adapters.clipboard").write(text) == true end,
			issue = function(line, text, done)
				return require("diagnostics.ui.healthcheck.report").report_field_run(line, text, nil, done)
			end,
		},
	}
end

--- Shows a finished report from a fresh turn, with « Copy report » and « Close ».
--- @param env table Native services.
--- @param title_key string Locale key of the window title.
--- @param text string The report text.
local function show_report(env, title_key, text)
	-- A modal dialog is shown from a fresh turn, not from the port callback.
	env.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"), function()
		local copy_label, close_label = I18n.get("field_check.copy"), I18n.get("field_check.close")
		local clicked = env.alert(I18n.get(title_key), text, copy_label, close_label)
		if clicked == copy_label then
			local ok = env.copy(text)
			Logger.info(LOG, "Report copy %s.", ok and "done" or "refused")
			if ok then env.notify(I18n.get(title_key), I18n.get("field_check.copied"), "info") end
		end
	end)
end

--- Shows a timed check's progress line (« About 26 s left ») until it ends,
--- redrawn at the shared refresh interval. The banner never takes the keyboard,
--- so the keys the person types keep reaching their own application.
--- @param env table Native services.
--- @param ports table The check's ports (now_ms).
--- @param plan table One planned duration per step, in milliseconds.
--- @return function stop Closes the line; idempotent.
local function start_progress(env, ports, plan)
	local TestProgress = require("diagnostics.engine.test_progress")
	local started = ports.now_ms()
	local function draw()
		env.progress.show(TestProgress.text(I18n.get, plan, 0, ports.now_ms() - started))
	end
	draw()
	local handle = env.every(require("core.timing.engine.timings").sec("ui", "test_progress_refresh_ms"), draw)
	local live = true
	return function()
		if not live then return end
		live = false
		env.cancel(handle)
		env.progress.close()
	end
end

--- Runs the check of a Debug menu row.
--- @param row_id string A key of M.ROWS.
--- @param services table|nil Test doubles for native services.
--- @return boolean started
function M.run(row_id, services)
	local row = M.ROWS[row_id] or M.SHARED_ROWS[row_id]
	assert(row ~= nil, "field check: unknown menu row " .. tostring(row_id))
	local env = services or native()
	if Engine.is_running() then
		env.notify(I18n.get(row.title), I18n.get("field_check.busy"), "warn")
		return false
	end
	local ports = env.ports()
	local plan = row.planned_ms and row.planned_ms() or nil
	if row.watches_keys then
		local seconds = require("diagnostics.engine.test_progress").seconds_left(plan, 0, 0)
		env.notify(I18n.get(row.title), (I18n.get("field_check.keys_prompt"):gsub("{1}", text_utils.escape_gsub_replacement(tostring(seconds)))), "info")
	end
	-- Started before the run: a check that settles at once still closes it.
	local stop_progress = plan and start_progress(env, ports, plan) or nil
	local started = Engine.run(row.check, ports, function(result)
		if stop_progress then stop_progress() end
		show_report(env, row.title, Engine.format_text(result, report_translate()))
	end)
	if not started and stop_progress then stop_progress() end
	return started
end

--- The checks that type into their own scratch window, which needs the focus.
M.TYPING_CHECKS = { typing_selftest = true, hotstring_roundtrip = true, prediction_tooltip = true }

-- True while the in-app field report runs, and whether its window opened.
local _report_running = false
local _report_windowed = false

--- The Tests rows a person runs alone: a row whose check no step of the run takes.
--- @param steps table The steps the in-app run takes.
--- @return table rows { {row} }
local function separate_rows(steps)
	local taken = {}
	for _, step in ipairs(steps) do taken[step.check] = true end
	local rows = {}
	for id, row in pairs(M.ROWS) do
		if not taken[row.check] then rows[#rows + 1] = { row = id } end
	end
	table.sort(rows, function(a, b) return a.row < b.row end)
	return rows
end

--- The locale key of a field run step's title.
--- @param step_id string
--- @return string key
function M.step_title_key(step_id)
	return "field_report.step_title." .. step_id
end

--- Asks, from a fresh turn, whether to stop the running field report.
--- @param env table Native services.
--- @param done function fn(stop) with true to stop the run.
local function confirm_stop(env, done)
	env.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"), function()
		local stop_label, continue_label = I18n.get("field_report.confirm_stop.stop"),
			I18n.get("field_report.confirm_stop.continue")
		local clicked = env.alert(I18n.get(M.FIELD_REPORT_TITLE), I18n.get("field_report.confirm_stop.body"),
			continue_label, stop_label)
		done(clicked == stop_label)
	end)
end

--- Débogage's « Lancer le field report (tous les tests) »: hands this app's
--- field run session (diagnostics/engine/field_run/field_run.lua; started on
--- demand on the installed folder when no clone opened one) its steps
--- in-process and shows them in the progress window as they go; when the run
--- ends, the window shows the report (_shared/diagnostics/engine/field_check/field_report.lua)
--- and its evidence line is written. Nothing is committed or pushed: the
--- window names the folder of the result files.
--- @param services table|nil Test doubles for native services.
--- @return boolean started
function M.run_field_report(services)
	local env = services or native()
	if _report_running then
		Logger.warn(LOG, "The field report refused: it is still running.")
		if not (_report_windowed and env.bring_to_front()) then
			env.notify(I18n.get(M.FIELD_REPORT_TITLE), I18n.get("field_check.busy"), "warn")
		end
		return false
	end
	local session, why = env.session()
	if session == nil then
		Logger.error(LOG, "The field report cannot run: no field run session (%s).", tostring(why))
		env.notify(I18n.get(M.FIELD_REPORT_TITLE), I18n.get("field_check.all.unavailable"), "warn")
		return false
	end
	local coverage = env.coverage()
	local results = {}
	local function title_of(step_id)
		return I18n.get(M.step_title_key(step_id))
	end
	local window
	window = FieldReportProgress.new({
		open_key = "field_report.open_finder",
		title_of = function(step) return title_of(step.id) end,
		cancel = function() return session:cancel_in_app() end,
		confirm_stop = function(done) confirm_stop(env, done) end,
		reopen = function() return env.window(window) == true end,
		-- A typing step focuses its own scratch window: raising this one then
		-- would take the focus its keys need
		raise = function(step)
			if not M.TYPING_CHECKS[step.check] then env.bring_to_front() end
		end,
		effects = env.effects,
		logger = Logger,
		log = LOG,
	})
	-- Whether the window opened: without it the end shows the report in a dialog
	local windowed = false
	_report_running = true
	Logger.start(LOG, "In-app field report started…")
	-- Declared first: the observer reads the run the session hands back
	local run
	run, why = session:submit_in_app({
		step_started = function(_, step)
			window.started(step)
		end,
		step_recorded = function(_, step, result)
			results[#results + 1] = result
			window.recorded(result.step or step.id, result.verdict)
		end,
		finished = function(done, dir)
			_report_running = false
			local summary = FieldReport.summary({ results = results, not_run = run.not_run,
				separate = separate_rows(run.steps), coverage = coverage, done = done, dir = dir })
			Logger.evidence(LOG, "Field report result: %s", FieldReport.format_log_line(summary))
			Logger.success(LOG, "In-app field report finished: %s.",
				summary.interrupted and "interrupted" or summary.passed and "pass" or "fail")
			local translate = report_translate()
			local text = FieldReport.format_text(summary, translate, title_of)
			local details, file = FieldReport.save_run({ driver = "macos", session = session, summary = summary,
				text = text, dir = dir, translate = translate, title_of = title_of, logger = Logger, log = LOG })
			window.finished(summary, text, details, file)
			if not windowed then
				Logger.warn(LOG, "The field report window is not open; the report opens in a dialog.")
				show_report(env, M.FIELD_REPORT_TITLE, text)
			end
		end,
	})
	if run == nil then
		_report_running = false
		Logger.warn(LOG, "The field report refused by the field run session: %s.", tostring(why))
		env.notify(I18n.get(M.FIELD_REPORT_TITLE),
			I18n.get(why == "busy" and "field_check.busy" or "field_check.all.unavailable"), "warn")
		return false
	end
	window.attach(run)
	windowed = env.window(window) == true
	_report_windowed = windowed
	if not windowed then
		-- Never unseen: the run stops, and its end opens the report dialog
		Logger.error(LOG, "The field report window could not open; the run stops.")
		window.lost("window_unavailable")
	end
	return true
end

--- The text of the notice of a run its driver died under.
--- @param run table From field_run.take_interrupted_in_app.
--- @return string text
function M.interrupted_text(run)
	local step = run.step and I18n.get(M.step_title_key(run.step)) or I18n.get("field_report.interrupted.no_step")
	local cause_key = "field_report.interrupted.cause." .. tostring(run.kind)
	local cause = I18n.get(I18n.has(cause_key) and cause_key or "field_report.interrupted.cause.unknown")
	return I18n.format("field_report.interrupted.body", tostring(run.index or "?"), tostring(run.total or "?"), step,
		cause .. " (" .. tostring(run.reason) .. ")", run.dir)
end

--- Tells the person, once, about the in-app run a reload, a quit or a crash
--- cut short: the step it stopped at, why, and the folder of its partial
--- report, with a button that shows it in Finder. Called at boot.
--- @param services table|nil Test doubles for native services.
--- @return boolean shown
function M.show_interrupted_run(services)
	local env = services or native()
	local ok, run = pcall(env.interrupted_run)
	if not ok then
		Logger.error(LOG, "The interrupted field report could not be read: %s.", tostring(run))
		return false
	end
	if run == nil then return false end
	local text = M.interrupted_text(run)
	env.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"), function()
		local open_label, close_label = I18n.get("field_report.open_finder"), I18n.get("field_check.close")
		local clicked = env.alert(I18n.get("field_report.interrupted.title"), text, open_label, close_label)
		if clicked == open_label then
			env.effects.open_folder(run.dir, function(opened)
				if not opened then Logger.error(LOG, "The interrupted field report folder could not be shown.") end
			end)
		end
	end)
	return true
end

--- Forgets a pending field report; tests only.
function M._reset()
	_report_running, _report_windowed = false, false
end

return M
