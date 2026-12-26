--- _shared/tests/lua/diagnostics/healthcheck_report_behaviour_contract.lua

--- ==============================================================================
--- TEST: Diagnostics action runner, every effect and receipt
--- DESCRIPTION:
--- The exact effect calls of each action in order, the failure each refused
--- effect produces, cancellation and supersession, and the Debug menu requests.
--- ==============================================================================

local Runner = require("diagnostics.engine.healthcheck.report")
local Share = require("diagnostics.engine.healthcheck.share")
local IssueLink = require("diagnostics.engine.reports.issue_link")

-- Set by the entry point below, before any case is registered.
local helpers, DOCUMENTS, make_snapshot, with_i18n, harness, names, failed

--- Registers the "diagnostics runner: construction and merging" cases.
local function describe_construction()
	helpers.describe("diagnostics runner: construction and merging", function()
		helpers.it("requires every port", function()
			local good = { logger = {}, log = "l", effects_with = print, reveal_outcome = print, module_current = print,
				url_effects = {}, perform_requires_loaded_owner = false }
			Runner.new(good)
			for key in pairs(good) do
				local ports = {}
				for k, v in pairs(good) do ports[k] = v end
				ports[key] = nil
				helpers.assert_throws(function() Runner.new(ports) end, key)
			end
			helpers.assert_throws(function() Runner.new(nil) end)
			local record = harness()
			for _, owner in ipairs({ {}, { current = print }, { complete = print } }) do
				local err = helpers.assert_throws(function() record.runner.perform({}, {}, {}, {}, nil, nil, owner) end)
				helpers.assert_contains(tostring(err), "current owner and completion")
			end
		end)

		helpers.it("merges overrides over the defaults without changing them", function()
			local defaults = { a = 1, b = 2 }
			local merge = Runner.effects_merger(defaults)
			helpers.assert_eq(merge({ b = 3, c = 4 }), { a = 1, b = 3, c = 4 })
			helpers.assert_eq(merge(nil), { a = 1, b = 2 })
			helpers.assert_eq(defaults, { a = 1, b = 2 })
		end)

		helpers.it("builds the redaction context only with a home folder", function()
			helpers.assert_eq(Runner.redaction_context({ home = "/h", user = "u", config_dir = "/c", extra = 1 }, true),
				{ home = "/h", user = "u", config_dir = "/c", case_insensitive = true })
			for _, identity in ipairs({ {}, { home = "" }, { home = 1 } }) do
				local err = helpers.assert_throws(function() Runner.redaction_context(identity, false) end)
				helpers.assert_contains(tostring(err), "home folder is unknown")
			end
		end)
	end)
end

local function approved(snapshot, with_log)
	return Share.document(snapshot, DOCUMENTS.schema, "", with_log)
end

--- Registers cases of "diagnostics runner: copy, save and report".
local function copy_and_save_cases()
	helpers.it("copies the approved text and succeeds", function()
		with_i18n(function()
			local record, snapshot = harness(), make_snapshot()
			local text = approved(snapshot).text
			record.perform({ action = "copy", text = text }, nil, snapshot)
			helpers.assert_eq(record.calls, { { "copy", text } })
			helpers.assert_eq(record.results, { { ok = true } })
			helpers.assert_eq({ record.log[1][1], record.log[2][1] }, { "start", "success" })
			helpers.assert_eq(record.log[2][3], "Diagnostics action 'copy' done.")
		end)
	end)

	helpers.it("refuses a stale preview and a refused clipboard", function()
		with_i18n(function()
			local record = harness()
			record.perform({ action = "copy", text = "stale" }, nil, make_snapshot())
			helpers.assert_eq(record.calls, {})
			failed(record, "stale or invalid")
			for _, answer in ipairs({ false, "yes" }) do
				local snapshot = make_snapshot()
				local refused = harness({ effects = { copy = function() return answer end } })
				refused.perform({ action = "copy", text = approved(snapshot).text }, nil, snapshot)
				failed(refused, "the clipboard refused the report")
			end
		end)
	end)

	helpers.it("saves the host's own file name, reveals it and answers its path", function()
		with_i18n(function()
			local record, snapshot = harness(), make_snapshot()
			local document = approved(snapshot)
			record.perform({ action = "save", text = document.text, name = "page-name" }, nil, snapshot)
			local path = "/d/" .. document.name
			helpers.assert_eq(record.calls, { { "save", "/d", document.name, document.text }, { "reveal", path } })
			helpers.assert_eq(record.results, {})
			record.launches[1].done({ ok = true })
			helpers.assert_eq(record.results, { { ok = true, path = path } })
		end)
	end)

	helpers.it("fails a save without folder, or refused by the effect", function()
		with_i18n(function()
			local snapshot = make_snapshot()
			local action = { action = "save", text = approved(snapshot).text }
			local record = harness()
			record.perform(action, {}, snapshot)
			failed(record, "the diagnostics folder is unknown")
			record = harness({ effects = { save = function() return nil, "full" end } })
			record.perform(action, nil, snapshot)
			failed(record, "the report could not be saved: full")
			helpers.assert_eq(#record.launches, 0)
		end)
	end)
end

--- Registers cases of "diagnostics runner: copy, save and report".
local function day_log_and_report_cases()
	helpers.it("writes the day log first and never copies it", function()
		with_i18n(function()
			local Host = require("diagnostics.engine.healthcheck.day_log")
			local original = Host.file
			Host.file = function() return { name = "day.log", text = "lines" } end
			local ok, err = pcall(function()
				local snapshot = make_snapshot()
				snapshot.day_log_attachment = { included = true, bytes = 1, lines = 1 }
				local document = approved(snapshot, true)
				local record = harness()
				record.perform({ action = "save", text = document.text, day_log = true }, nil, snapshot)
				helpers.assert_eq(record.calls[1], { "save", "/d", "day.log", "lines" })
				helpers.assert_eq(record.calls[2], { "save", "/d", document.name, document.text })
				record = harness({ effects = { save = function() return nil, "full" end } })
				record.perform({ action = "save", text = document.text, day_log = true }, nil, snapshot)
				failed(record, "the day log could not be saved: full")
				record = harness()
				record.perform({ action = "copy", text = document.text, day_log = true }, nil, snapshot)
				helpers.assert_eq(record.calls, {})
				failed(record, "never copied")
			end)
			Host.file = original
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("copies, saves, reveals then opens the bug form with four fields", function()
		with_i18n(function()
			local record, snapshot = harness(), make_snapshot()
			local document = approved(snapshot)
			record.perform({ action = "report", text = document.text }, nil, snapshot)
			record.launches[1].done({ ok = true })
			local fields = {}
			for _, key in ipairs({ "version", "os", "driver", "diagnostics" }) do fields[key] = document.fields[key] end
			local url = IssueLink.build_url(DOCUMENTS.templates, DOCUMENTS.repository, "bug", fields, document.notes)
			local path = "/d/" .. document.name
			helpers.assert_eq(record.calls, { { "copy", document.text }, { "save", "/d", document.name, document.text },
				{ "reveal", path }, { "open_url", url } })
			record.launches[2].done({ ok = true, code = 0 })
			helpers.assert_eq(record.results, { { ok = true, path = path, exit_code = 0 } })
		end)
	end)
end

--- Registers cases of "diagnostics runner: copy, save and report".
local function report_cut_cases()
	helpers.it("cuts only the report's clipboard to the form's limit, at whole lines", function()
		with_i18n(function()
			local snapshot = make_snapshot()
			local document = approved(snapshot)
			local limit = DOCUMENTS.templates.full_report_max_bytes
			DOCUMENTS.templates.full_report_max_bytes = #document.text - 1
			local ok, err = pcall(function()
				local record = harness()
				record.perform({ action = "report", text = document.text }, nil, snapshot)
				helpers.assert_eq(record.calls[1][2], IssueLink.fit_lines(document.text, #document.text - 1,
					DOCUMENTS.templates.truncation_marker, document.notes.full_report))
				helpers.assert_eq(record.calls[2][4], document.text, "the saved file stays complete")
				record = harness()
				record.perform({ action = "copy", text = document.text }, nil, snapshot)
				helpers.assert_eq(record.calls[1][2], document.text)
			end)
			DOCUMENTS.templates.full_report_max_bytes = limit
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("lets reveal_outcome finish the action instead of the next step", function()
		with_i18n(function()
			local seen
			local record = harness({ ports = { reveal_outcome = function(receipt, path, finish)
				seen = { receipt, path }
				finish({ ok = false }, "reveal failed")
				return true
			end } })
			local snapshot = make_snapshot()
			local document = approved(snapshot)
			record.perform({ action = "report", text = document.text }, nil, snapshot)
			record.launches[1].done({ ok = false })
			helpers.assert_eq(seen, { { ok = false }, "/d/" .. document.name })
			helpers.assert_eq(#record.launches, 1)
			failed(record, "reveal failed")
		end)
	end)
end

--- Registers the "diagnostics runner: copy, save and report" cases.
local function describe_delivery()
	helpers.describe("diagnostics runner: copy, save and report", function()
		copy_and_save_cases()
		day_log_and_report_cases()
		report_cut_cases()
	end)
end

--- Registers the "diagnostics runner: paths and URLs" cases.
local function describe_paths()
	helpers.describe("diagnostics runner: paths and URLs", function()
		local function open(id, paths, effects)
			local record = harness({ effects = effects })
			record.perform({ action = "open_path", id = id }, paths)
			return record
		end

		helpers.it("creates a folder, checks it, then opens it", function()
			for _, id in ipairs({ "config_dir", "logs_dir", "crash_dir", "diagnostics_dir", "app_dir" }) do
				local record = open(id, { [id] = "/p" })
				helpers.assert_eq(record.calls, { { "make_dir", "/p" }, { "exists", "/p" }, { "open", "/p" } }, id)
				record.launches[1].done({ ok = true, code = 0 })
				helpers.assert_eq(record.results, { { ok = true, exit_code = 0 } })
			end
		end)

		helpers.it("opens a file without creating it, and says a missing one is missing", function()
			local record = open("log_today", { log_today = "/f" })
			helpers.assert_eq(names(record), { "exists", "open" })
			record = open("log_today", { log_today = "/f" }, { exists = function() return false end })
			helpers.assert_eq(record.results, { { ok = false, missing = true } })
			helpers.assert_eq(record.log[#record.log][1], "info")
			helpers.assert_contains(record.log[#record.log][3], "does not exist yet")
			helpers.assert_eq(#record.launches, 0)
		end)

		helpers.it("fails on an unknown path, an uncreatable or vanished folder", function()
			failed(open("log_today", {}), "the path log_today is unknown")
			failed(open("log_today", { log_today = "" }), "the path log_today is unknown")
			failed(open("logs_dir", { logs_dir = "/p" }, { make_dir = function() return nil end }), "cannot create /p")
			failed(open("logs_dir", { logs_dir = "/p" }, { exists = function() return false end }), "/p does not exist")
		end)

		helpers.it("opens each URL action through its own effect", function()
			for _, case in ipairs({ { "suggest_feature", "open_url" }, { "field_report", "open_url" }, { "open_settings", "extra" } }) do
				local record = harness()
				record.perform({ action = case[1], url = "u:" .. case[1] })
				helpers.assert_eq(record.calls, { { case[2], "u:" .. case[1] } })
				record.launches[1].done({ ok = false, code = 4, error = "no browser" })
				helpers.assert_eq(record.results, { { ok = false, exit_code = 4 } })
				helpers.assert_contains(record.log[#record.log][3], "failed: no browser")
			end
			local record = harness()
			record.perform({ action = "bogus" })
			failed(record, "no handler for the action bogus")
		end)
	end)
end

local URL = { action = "suggest_feature", url = "u" }

local function with_launcher(launcher)
	local record = harness({ effects = { open_url = launcher } })
	record.request = record.perform(URL)
	return record
end

--- Registers cases of "diagnostics runner: receipts, cancellation and owners".
local function receipt_cases()
	helpers.it("turns a refused, raising or garbled launcher into one failure", function()
		failed(with_launcher(function() return nil, "not found" end), "not found")
		failed(with_launcher(function() error("kaboom") end), "kaboom")
		failed(with_launcher(function() return { cancel = 1 }, "bad handle" end), "bad handle")
		failed(with_launcher(function(_, done) done("junk"); return { cancel = function() end } end),
			"invalid launcher receipt")
	end)

	helpers.it("ignores a second receipt and cancels the handle of an inline completion", function()
		local cancels, again = 0, nil
		local record = with_launcher(function(_, done)
			again = done
			done({ ok = true })
			return { cancel = function() cancels = cancels + 1 end }
		end)
		again({ ok = false })
		helpers.assert_eq(record.results, { { ok = true } })
		helpers.assert_eq(cancels, 1)
	end)

	helpers.it("logs a launcher that raises after completing", function()
		local record = with_launcher(function(_, done) done({ ok = true }); error("late") end)
		helpers.assert_eq(record.results, { { ok = true } })
		helpers.assert_eq(record.log[#record.log][1], "error")
		helpers.assert_contains(record.log[#record.log][3], "completed launcher port failed")
	end)
end

--- Registers cases of "diagnostics runner: receipts, cancellation and owners".
local function cancellation_cases()
	helpers.it("cancels the running child once and never completes after it", function()
		local record = harness()
		local request = record.perform(URL)
		helpers.assert_eq(record.launches[1].current(), true)
		request.cancel()
		request.cancel()
		helpers.assert_eq(record.cancelled, { "open_url" })
		record.launches[1].done({ ok = true })
		helpers.assert_eq(record.results, {})
		helpers.assert_eq(record.launches[1].current(), false)
	end)

	helpers.it("stops and cancels its child once the owner is no longer current", function()
		local record = harness()
		record.perform(URL)
		record.current = false
		record.launches[1].done({ ok = true })
		helpers.assert_eq(record.results, {})
		helpers.assert_eq(record.cancelled, { "open_url" })
		record = harness()
		record.current = false
		record.perform(URL)
		helpers.assert_eq(record.calls, {})
		helpers.assert_eq(record.results, {})
	end)

	helpers.it("binds perform to the loaded module only when its port says so", function()
		local record = harness({ ports = { perform_requires_loaded_owner = true } })
		record.module_current = false
		record.perform(URL)
		helpers.assert_eq(record.calls, {})
		record = harness()
		record.module_current = false
		record.perform(URL)
		helpers.assert_eq(names(record), { "open_url" })
	end)

	helpers.it("stops between two saves once cancelled by the effect", function()
		with_i18n(function()
			local snapshot = make_snapshot()
			local document = Share.document(snapshot, DOCUMENTS.schema, "")
			local record
			record = harness({ effects = { copy = function() record.current = false; return true end } })
			record.perform({ action = "report", text = document.text }, nil, snapshot)
			helpers.assert_eq(record.calls, {})
			helpers.assert_eq(record.results, {})
		end)
	end)
end

--- Registers the "diagnostics runner: receipts, cancellation and owners" cases.
local function describe_receipts()
	helpers.describe("diagnostics runner: receipts, cancellation and owners", function()
		receipt_cases()
		cancellation_cases()
	end)
end

return function(contract_helpers, shared_root)
	helpers = contract_helpers
	local fixture = require("tests.lua.diagnostics.healthcheck_report.fixture")(helpers, shared_root)
	DOCUMENTS = fixture.DOCUMENTS
	make_snapshot = fixture.make_snapshot
	with_i18n = fixture.with_i18n
	harness = fixture.harness
	names = fixture.names
	failed = fixture.failed
	describe_construction()
	describe_delivery()
	describe_paths()
	describe_receipts()
	require("tests.lua.diagnostics.healthcheck_report.debug_menu_behaviour_contract")(helpers, fixture)
	require("tests.lua.diagnostics.healthcheck_report.sentences_behaviour_contract")(helpers, fixture)
	require("tests.lua.diagnostics.healthcheck_report.supersede_behaviour_contract")(helpers, fixture)
end
