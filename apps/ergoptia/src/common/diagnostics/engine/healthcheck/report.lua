--- common/diagnostics/engine/healthcheck/report.lua

--- ==============================================================================
--- MODULE: Diagnostics Action Runner (Shared)
--- DESCRIPTION:
--- The engine behind the diagnostics page's buttons and the Debug menu's
--- "Report a bug" and "Suggest a feature" rows on macOS and Linux
--- (diagnostics/ui/healthcheck/report.lua): one action runs under an exact owner, through
--- an explicit completion, with every side effect (clipboard, file save,
--- folder creation, opener, notification) injected.
---
--- FEATURES & RATIONALE:
--- 1. Async opener admission is never a result: an action finishes once, from
---    the child's receipt, and a superseded or cancelled request neither
---    completes nor starts a successor child.
--- 2. The driver supplies what differs by platform: its effects table, the
---    extra actions that open a URL,
---    how a failed reveal is judged, and whether the action is bound to the
---    loaded driver module.
--- 3. A Debug menu row holds one request: a second click supersedes the first.
--- 4. « Report a bug » copies the complete report bounded to the bug form's
---    full_report_max_bytes, cut at whole lines with a note, and saves it whole.
--- 5. The field report window's « Create a GitHub issue » opens the bug form
---    with this machine's version, OS and driver and the run's evidence line,
---    a closed vocabulary; its complete report goes redacted to the clipboard.
--- ==============================================================================

local IssueLink = require("diagnostics.engine.reports.issue_link")
local Redact = require("diagnostics.engine.reports.redact")
local Share = require("diagnostics.engine.healthcheck.share")
local ConfigKeys = require("settings._generated.keys")

local M = {}

-- The path fields that name a folder: created when missing, then opened.
M.FOLDER_IDS = { config_dir = true, logs_dir = true, crash_dir = true, diagnostics_dir = true, app_dir = true }

-- The actions that open a URL the caller built, by effect kind.
local URL_EFFECTS = { suggest_feature = "open_url", field_report = "open_url" }

-- The field report's evidence line, the only text of it a bug form carries:
-- keys, step ids, verdict enums and counts, never a path or a sentence.
local EVIDENCE_LINE = "^check=field_report verdict=[%w_]+ request=[%w_.:-]+[%w_=%s-]*$"




-- =============================================
-- =============================================
-- ======= 1/ Public API =======================
-- =============================================
-- =============================================

--- Builds one driver's runner.
--- @param ports table {
---   logger = central logger, log = log namespace,
---   effects_with = function(overrides) -> effects table,
---   url_effects = map of extra action name -> effect kind opening action.url,
---   reveal_outcome = function(receipt, path, finish) -> boolean: logs a failed
---     reveal and returns true when it already finished the action,
---   module_current = function() -> boolean: the driver module is still the loaded one,
---   perform_requires_loaded_owner = boolean: whether perform() also checks it }
--- @return table runner { perform, menu_request, report_field_run }
function M.new(ports)
	assert(type(ports) == "table" and type(ports.logger) == "table" and type(ports.log) == "string",
		"a diagnostics runner needs a logger and a log namespace")
	for _, name in ipairs({ "effects_with", "reveal_outcome", "module_current" }) do
		assert(type(ports[name]) == "function", "a diagnostics runner needs the port " .. name)
	end
	assert(type(ports.url_effects) == "table" and type(ports.perform_requires_loaded_owner) == "boolean",
		"a diagnostics runner needs url_effects and perform_requires_loaded_owner")
	local Logger, LOG = ports.logger, ports.log
	local runner = {}

	--- Performs one action through an explicit completion and retained owner.
	--- Async opener admission is never a result. Inline completion is valid for
	--- synchronous actions and native ports that have already received their exit.
	--- @param owner table { current = function(): boolean, complete = function(result) }
	--- @return table operation { cancel = function() }
	local function perform(action, paths, documents, context, overrides, snapshot, owner)
		assert(type(owner) == "table" and type(owner.current) == "function" and type(owner.complete) == "function",
			"Diagnostics action needs its current owner and completion")
		local effects, request = ports.effects_with(overrides), {}
		local active, child, pending = true, nil, nil
		function request.cancel()
			active, pending = false, nil
			local retained = child
			child = nil
			if retained then retained.cancel() end
		end
		local function current()
			if not active or (ports.perform_requires_loaded_owner and not ports.module_current()) then return false end
			if owner.current() == true then return true end
			request.cancel()
			return false
		end
		local function finish(result, detail)
			if not current() then return end
			active, pending = false, nil
			if result.missing then
				Logger.info(LOG, "Diagnostics action '%s': the file does not exist yet.", action.action)
			elseif result.ok then
				Logger.success(LOG, "Diagnostics action '%s' done.", action.action)
			else
				Logger.error(LOG, "Diagnostics action '%s' failed: %s", action.action, tostring(detail))
			end
			if owner.current() == true then owner.complete(result) end
		end
		local function invoke(fn, ...)
			if not current() then return end
			local ok, detail = xpcall(fn, debug.traceback, ...)
			if not ok then finish({ ok = false }, detail) end
		end
		local function launch(kind, target, next_step)
			if not current() then return end
			local ticket = {}
			pending = ticket
			local function completed(receipt)
				if not current() or pending ~= ticket then return end
				pending, child = nil, nil
				invoke(next_step, type(receipt) == "table" and receipt or { ok = false, error = "invalid launcher receipt" })
			end
			local called, handle, detail = pcall(effects[kind], target, completed, current)
			if pending == ticket and current() then
				if called and type(handle) == "table" and type(handle.cancel) == "function" then child = handle
				else completed({ ok = false, error = tostring(called and detail or handle) }) end
			elseif not called then
				Logger.error(LOG, "The completed launcher port failed: %s", tostring(handle))
			elseif type(handle) == "table" and type(handle.cancel) == "function" then
				-- An inline callback may already have dispatched a successor child.
				handle.cancel()
			end
		end
		local function opened(receipt, path)
			finish({ ok = receipt.ok == true, path = path, exit_code = receipt.code }, receipt.error)
		end
		local function save_then(next_step)
			if type(paths.diagnostics_dir) ~= "string" then error("the diagnostics folder is unknown") end
			-- The opt-in day log first, so the report is the file revealed last
			if action.day_log_file then
				local log_path, log_detail = effects.save(paths.diagnostics_dir, action.day_log_file.name, action.day_log_file.text)
				if not current() then return end
				if not log_path then error("the day log could not be saved: " .. tostring(log_detail)) end
			end
			local path, detail = effects.save(paths.diagnostics_dir, action.name, action.text)
			if not current() then return end
			if not path then error("the report could not be saved: " .. tostring(detail)) end
			launch("reveal", path, function(receipt)
				if ports.reveal_outcome(receipt, path, finish) then return end
				if current() then next_step(path) end
			end)
		end
		invoke(function()
			Logger.start(LOG, "Diagnostics action '%s'…", action.action)
			if not current() then return end
			if action.action == "copy" or action.action == "save" or action.action == "report" then
				-- The opt-in day log is written by save and report only, and only from
				-- the collection prepared for this very snapshot
				local with_log = action.day_log == true
				if with_log and action.action == "copy" then error("the day log is saved with the report, never copied") end
				local document = Share.document(snapshot, documents.schema,
					require("core.i18n.engine.i18n").get(documents.schema.share_policy.notice_key), with_log)
				assert(action.text == document.text, "Diagnostic sharing preview is stale or invalid")
				action = { action = action.action, text = document.text, fields = document.fields, notes = document.notes, name = document.name,
					day_log_file = with_log and require("diagnostics.engine.healthcheck.day_log").file(snapshot, documents, document.snapshot) or nil }
			end
			if not current() then return end
			if action.action == "copy" or action.action == "report" then
				-- The report's clipboard is pasted into the bug form, whose body GitHub
				-- refuses past its limit: a longer report is cut at whole lines with a
				-- note, and the saved file stays complete
				local copied = effects.copy(action.action == "report" and IssueLink.fit_lines(action.text,
					documents.templates.full_report_max_bytes, documents.templates.truncation_marker,
					action.notes.full_report) or action.text)
				if not current() then return end
				if copied ~= true then error("the clipboard refused the report") end
			end
			if action.action == "copy" then finish({ ok = true })
			elseif action.action == "save" then save_then(function(path) finish({ ok = true, path = path }) end)
			elseif action.action == "report" then
				save_then(function(path)
					local fields = {}
					local report_field = documents.templates.templates.bug.report_field
					assert(type(report_field) == "string", "the bug template names no report field")
					for _, id in ipairs({ "version", "os", "driver", report_field }) do fields[id] = action.fields[id] end
					local url = IssueLink.build_url(documents.templates, documents.repository, "bug", fields, action.notes)
					launch("open_url", url, function(receipt) opened(receipt, path) end)
				end)
			elseif action.action == "open_path" then
				local path = paths[action.id]
				if type(path) ~= "string" or path == "" then error("the path " .. action.id .. " is unknown") end
				if M.FOLDER_IDS[action.id] then
					local created = effects.make_dir(path)
					if not current() then return end
					if created ~= true then error("cannot create " .. path) end
				end
				local exists = effects.exists(path)
				if not current() then return end
				if not exists then
					if M.FOLDER_IDS[action.id] then error(path .. " does not exist") end
					finish({ ok = false, missing = true }); return
				end
				launch("open", path, function(receipt) opened(receipt) end)
			elseif URL_EFFECTS[action.action] or ports.url_effects[action.action] then
				local kind = URL_EFFECTS[action.action] or ports.url_effects[action.action]
				launch(kind, action.url, function(receipt) opened(receipt) end)
			else error("no handler for the action " .. tostring(action.action)) end
		end)
		return request
	end
	runner.perform = perform

	-- One request per Debug menu row: a second click supersedes the first
	local menu_slots = { report_bug = {}, suggest_feature = {}, field_report = {} }

	--- Runs one Debug menu GitHub request under an exact owner: a failure is
	--- logged and notified, and the completion receives the child outcome.
	--- @param id string The menu row, a key of menu_slots.
	--- @param overrides table|nil Replacement side effects (tests only).
	--- @param complete function|nil Receives true once the form opened.
	--- @param start function Receives the owner and returns the perform request.
	--- @return table|nil cancellable request
	local function menu_request(id, overrides, complete, start)
		local slot = menu_slots[id]
		local previous = slot.request
		local token = {}
		slot.owner, slot.request = token, nil
		local function current() return slot.owner == token and ports.module_current() end
		if previous then previous.cancel() end
		if not current() then return nil end
		local effects = ports.effects_with(overrides)
		local function finished(result)
			if not current() then return end
			slot.request = nil
			if result.ok ~= true then
				local i18n = require("core.i18n.engine.i18n")
				effects.notify(i18n.get("menu.debug." .. id), i18n.get("notify.github_report_failed"), "error")
			end
			if current() and type(complete) == "function" then complete(result.ok == true) end
		end
		local completed = false
		local ok, request = xpcall(start, debug.traceback, {
			current = current, complete = function(result) completed = true; finished(result) end,
		})
		if not ok then Logger.error(LOG, "Debug menu request '%s' failed: %s", id, tostring(request)); finished({ ok = false }); return nil end
		if current() and not completed then slot.request = request else request.cancel() end
		return request
	end

	runner.menu_request = menu_request

	--- Opens the bug form for a finished field report: version, OS and driver
	--- from a fresh snapshot, the run's evidence line in the report field, and
	--- the complete report redacted on the clipboard for the Full report field.
	--- @param line string The run's evidence line (field_report.format_log_line).
	--- @param text string The complete report.
	--- @param collect function() -> snapshot, documents, redaction context.
	--- @param overrides table|nil Replacement side effects (tests only).
	--- @param complete function|nil Receives true once the form opened.
	--- @return table|nil cancellable request
	function runner.report_field_run(line, text, collect, overrides, complete)
		assert(type(line) == "string" and line:match(EVIDENCE_LINE), "a field report issue needs its evidence line")
		assert(type(text) == "string" and type(collect) == "function", "a field report issue needs its report and snapshot")
		-- config-key-literal-ok: the help action id, named like the menu row
		return menu_request("field_report", overrides, complete, function(owner)
			local snapshot, documents, context = collect()
			local document = Share.document(snapshot, documents.schema, nil)
			local report_field = documents.templates.templates.bug.report_field
			assert(type(report_field) == "string", "the bug template names no report field")
			local fields = { version = document.fields.version, os = document.fields.os, driver = document.fields.driver,
				[report_field] = line }
			local url = IssueLink.build_url(documents.templates, documents.repository, "bug", fields)
			-- The clipboard first: the form the browser opens asks for it
			if ports.effects_with(overrides).copy(Redact.apply(text, documents.redaction, context)) ~= true then
				error("the clipboard refused the field report")
			end
			-- config-key-literal-ok: the help action id, named like the menu row
			return perform({ action = "field_report", url = url }, {}, documents, {}, overrides, nil, owner)
		end)
	end


	--- Reports a bug exactly as the diagnostics page's report button does,
	--- without the window: the approved report of a fresh snapshot is copied,
	--- saved and shown, then the bug form opens with the host version, OS and driver.
	--- @param collect function collect() -> snapshot, documents of a fresh run.
	--- @param context function context() -> the redaction context.
	--- @param overrides table|nil Replacement side effects (tests only).
	--- @param complete function|nil Receives true once the form opened.
	--- @return table|nil cancellable request
	function runner.report_bug(collect, context, overrides, complete)
		return menu_request(ConfigKeys.COMMAND.REPORT_BUG, overrides, complete, function(owner)
			local snapshot, documents = collect()
			assert(type(snapshot) == "table" and type(snapshot.sections) == "table"
				and type(snapshot.sections.paths) == "table", "the diagnostics snapshot has no paths section")
			local document = Share.document(snapshot, documents.schema,
				require("core.i18n.engine.i18n").get(documents.schema.share_policy.notice_key))
			return perform({ action = "report", text = document.text, fields = document.fields },
				snapshot.sections.paths, documents, context(), overrides, snapshot, owner)
		end)
	end

	--- Opens the GitHub feature form with the version and the system prefilled.
	--- @param collect function collect() -> snapshot, documents; the versions are
	---   the local_state probe's, else the form says "unknown" for the version.
	--- @param overrides table|nil Replacement side effects (tests only).
	--- @param complete function|nil Receives true once the form opened.
	--- @return table|nil cancellable request; completion receives the child outcome.
	function runner.suggest_feature(collect, overrides, complete)
		return menu_request(ConfigKeys.COMMAND.SUGGEST_FEATURE, overrides, complete, function(owner)
			local snapshot, documents = collect()
			local document = Share.document(snapshot, documents.schema,
				require("core.i18n.engine.i18n").get(documents.schema.share_policy.notice_key))
			local url = IssueLink.build_url(documents.templates, documents.repository, "feature", document.fields)
			return perform({ action = ConfigKeys.COMMAND.SUGGEST_FEATURE, url = url }, {}, documents, {}, overrides, nil, owner)
		end)
	end

	return runner
end

--- Merges test overrides over a driver's production effects.
--- @param defaults table The driver's production effects.
--- @return function effects_with(overrides) -> table
function M.effects_merger(defaults)
	return function(overrides)
		local effects = {}
		for name, fn in pairs(defaults) do effects[name] = fn end
		for name, fn in pairs(overrides or {}) do effects[name] = fn end
		return effects
	end
end

--- What identifies this machine in paths and text, for redaction.
--- @param identity table { home, user, config_dir } from the driver's effects.
--- @param case_insensitive boolean Whether the file system compares paths without case.
--- @return table { home, user, config_dir, case_insensitive }
function M.redaction_context(identity, case_insensitive)
	-- Without the home folder nothing would remove it, and every path under it
	-- would be published
	if type(identity.home) ~= "string" or identity.home == "" then
		error("the home folder is unknown, so nothing could be redacted", 2)
	end
	return { home = identity.home, user = identity.user, config_dir = identity.config_dir,
		case_insensitive = case_insensitive }
end

return M
