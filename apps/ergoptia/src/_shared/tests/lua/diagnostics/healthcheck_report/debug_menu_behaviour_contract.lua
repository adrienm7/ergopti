--- _shared/tests/lua/diagnostics/healthcheck_report/debug_menu_behaviour_contract.lua

--- ==============================================================================
--- TEST: Diagnostics action runner, Debug menu and field report requests
--- DESCRIPTION:
--- What each Debug menu request copies, opens and notifies, and how a newer
--- request supersedes an older one.
--- ==============================================================================

local Share = require("diagnostics.engine.healthcheck.share")
local IssueLink = require("diagnostics.engine.reports.issue_link")
local Redact = require("diagnostics.engine.reports.redact")

-- Set by the entry point below, before any case is registered.
local helpers, DOCUMENTS, make_snapshot, with_i18n, harness, names, sentence, ends_with

local function collect() return make_snapshot(), DOCUMENTS end

--- Registers cases of "diagnostics runner: Debug menu requests".
local function menu_outcome_cases()
	helpers.it("suggests a feature with the document's fields and reports success", function()
		with_i18n(function()
			local record, done = harness(), {}
			local overrides = { marker = true }
			record.runner.suggest_feature(collect, overrides, function(ok) done[#done + 1] = ok end)
			helpers.assert_true(record.overrides == overrides)
			local fields = Share.document(make_snapshot(), DOCUMENTS.schema, "").fields
			helpers.assert_eq(record.calls, { { "open_url",
				IssueLink.build_url(DOCUMENTS.templates, DOCUMENTS.repository, "feature", fields) } })
			record.launches[1].done({ ok = true })
			helpers.assert_eq(done, { true })
			helpers.assert_eq(names(record), { "open_url" }, "no failure notice")
		end)
	end)

	helpers.it("notifies a failed request and completes with false", function()
		with_i18n(function()
			local record, done = harness(), {}
			record.runner.suggest_feature(collect, nil, function(ok) done[#done + 1] = ok end)
			record.launches[1].done({ ok = false })
			helpers.assert_eq(record.calls[2],
				{ "notify", "t:menu.debug.suggest_feature", "t:notify.github_report_failed", "error" })
			helpers.assert_eq(done, { false })
		end)
	end)

	helpers.it("logs, notifies and returns nothing when the request cannot start", function()
		with_i18n(function()
			local record, done = harness(), {}
			local request = record.runner.report_bug(function() return {}, DOCUMENTS end, function() return {} end, nil,
				function(ok) done[#done + 1] = ok end)
			helpers.assert_eq(request, nil)
			helpers.assert_eq(done, { false })
			helpers.assert_eq(record.calls[1][2], "t:menu.debug.report_bug")
			helpers.assert_eq(record.log[1][1], "error")
			helpers.assert_contains(record.log[1][3], "Debug menu request 'report_bug' failed")
			ends_with(sentence(record, 1):match("^[^\n]*"), "the diagnostics snapshot has no paths section")
		end)
	end)

	helpers.it("reports a bug from a fresh snapshot and its context", function()
		with_i18n(function()
			local record, contexts = harness(), 0
			record.runner.report_bug(collect, function() contexts = contexts + 1; return {} end)
			helpers.assert_eq(contexts, 1)
			helpers.assert_eq(names(record), { "copy", "save", "reveal" })
		end)
	end)
end

--- Registers cases of "diagnostics runner: Debug menu requests".
local function menu_ownership_cases()
	helpers.it("supersedes the first request of a row, leaving other rows alone", function()
		with_i18n(function()
			local record, first, second = harness(), {}, {}
			record.runner.suggest_feature(collect, nil, function(ok) first[#first + 1] = ok end)
			record.runner.report_bug(collect, function() return {} end)
			helpers.assert_eq(record.cancelled, {})
			record.runner.suggest_feature(collect, nil, function(ok) second[#second + 1] = ok end)
			helpers.assert_eq(record.cancelled, { "open_url" })
			record.launches[1].done({ ok = true })
			record.launches[#record.launches].done({ ok = true })
			helpers.assert_eq({ first, second }, { {}, { true } })
		end)
	end)

	helpers.it("does nothing once the module is replaced", function()
		with_i18n(function()
			local record, collected = harness(), false
			record.module_current = false
			local request = record.runner.suggest_feature(function() collected = true; return collect() end)
			helpers.assert_eq({ request, collected, #record.calls }, { nil, false, 0 })
			record.module_current = true
			local done = {}
			record.runner.suggest_feature(collect, nil, function(ok) done[#done + 1] = ok end)
			record.module_current = false
			record.launches[1].done({ ok = false })
			helpers.assert_eq({ done, names(record) }, { {}, { "open_url" } })
		end)
	end)
end

--- Registers the "diagnostics runner: Debug menu requests" cases.
local function describe_menu_requests()
	helpers.describe("diagnostics runner: Debug menu requests", function()
		menu_outcome_cases()
		menu_ownership_cases()
	end)
end

--- Registers the "diagnostics runner: field report" cases.
local function describe_field_report()
	helpers.describe("diagnostics runner: field report", function()
		local LINE = "check=field_report verdict=pass request=a.b:c-1 passed=2"
		local CONTEXT = { home = "/home/zed", user = "zed", config_dir = "/home/zed/c", case_insensitive = false }
		local function collect() return make_snapshot(), DOCUMENTS, CONTEXT end

		helpers.it("copies the redacted report first, then opens the form with the evidence line", function()
			local record = harness()
			local text = "log /home/zed/c/x"
			record.runner.report_field_run(LINE, text, collect)
			local document = Share.document(make_snapshot(), DOCUMENTS.schema)
			local url = IssueLink.build_url(DOCUMENTS.templates, DOCUMENTS.repository, "bug",
				{ version = document.fields.version, os = document.fields.os, driver = document.fields.driver, diagnostics = LINE })
			helpers.assert_eq(record.calls, { { "copy", Redact.apply(text, DOCUMENTS.redaction, CONTEXT) }, { "open_url", url } })
			helpers.assert_true(not record.calls[1][2]:find("/home/zed", 1, true))
		end)

		helpers.it("fails when the clipboard refuses, opening nothing", function()
			with_i18n(function()
				local record, done = harness({ effects = { copy = function() return false end } }), {}
				record.runner.report_field_run(LINE, "t", collect, nil, function(ok) done[#done + 1] = ok end)
				helpers.assert_eq(done, { false })
				helpers.assert_eq(#record.launches, 0)
				ends_with(sentence(record, 1):match("^[^\n]*"), "the clipboard refused the field report")
			end)
		end)

		helpers.it("refuses anything but an evidence line, a text and a collector", function()
			local record = harness()
			for _, line in ipairs({ 1, "", "x " .. LINE, "check=field_report verdict=pass",
				"check=field_report verdict=pass request=a /home/zed", LINE .. " \"free text\"" }) do
				helpers.assert_throws(function() record.runner.report_field_run(line, "t", collect) end, tostring(line))
			end
			helpers.assert_throws(function() record.runner.report_field_run(LINE, 1, collect) end)
			helpers.assert_throws(function() record.runner.report_field_run(LINE, "t", "c") end)
			helpers.assert_eq(record.calls, {})
		end)
	end)
end

return function(contract_helpers, fixture)
	helpers = contract_helpers
	DOCUMENTS = fixture.DOCUMENTS
	make_snapshot = fixture.make_snapshot
	with_i18n = fixture.with_i18n
	harness = fixture.harness
	names = fixture.names
	sentence = fixture.sentence
	ends_with = fixture.ends_with
	describe_menu_requests()
	describe_field_report()
end
