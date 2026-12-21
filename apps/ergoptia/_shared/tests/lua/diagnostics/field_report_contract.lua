--- _shared/tests/lua/diagnostics/field_report_contract.lua

--- Exercises the report of Débogage's « Lancer le field report »
--- (_shared/diagnostics/engine/field_check/field_report.lua) under a driver's
--- suite: the field points come from the coverage file; the counts, each
--- step's verdict and its field points, the steps not run with their reason,
--- the rows to run separately and the saved folder are all in the text; a
--- step a Tests row runs alone reads as that row's sentences, a developer step
--- as its closed codes; an interrupted run says so; the evidence line follows
--- the field check grammar.
--- The run's aggregate (maintainer, 2026-12-21): report.json holds the
--- accepted steps in order, each with the whole result document its session
--- wrote, its title, field points and report lines, the unfinished steps of an
--- interrupted run and its cause; report.txt is the copied text; a folder
--- without its accepted file is refused and an unsaved aggregate is logged,
--- never a reason not to show the run.
return function(helpers)
	local FieldReport = require("diagnostics.engine.field_check.field_report")
	local Report = require("diagnostics.engine.field_check.report")

	local COVERAGE = { points = {
		{ id = "pac_real", checks = { { step = "field_network" }, { step = "field_network", report = { "x" } } } },
		{ id = "l42_off_company_network", checks = { { step = "field_network" } } },
		{ id = "timed_reload", checks = { { step = "driver_reload" } } },
		{ id = "untestable", checks = {}, not_testable = "needs a person" },
	} }

	local translate = function(key)
		if key == "common.label_value" then return "{1} : {2}" end
		if key == "field_check.all.saved_in" then return "saved {1}" end
		return "[" .. key .. "]"
	end

	local function report_of(check, state)
		local report = Report.new_report(check)
		report.step("probe", state, state == Report.STATE_INFO and 3010 or nil)
		return report.result()
	end

	local function summary(interrupted, results)
		return FieldReport.summary({
			results = results or {
				{ step = "field_network", verdict = "pass", codes = {}, report = report_of("network", Report.STATE_PASS) },
				{ step = "field_boot_cost", verdict = "fail", codes = { "fail_probe" }, report = report_of("boot_cost", Report.STATE_INFO) },
				{ step = "field_slow", verdict = "timeout", codes = { "deadline_10s" }, report = {} },
				{ step = "config_guard", verdict = "pass", codes = {} },
			},
			not_run = { { step = "driver_reload", reason = "needs_collector" } },
			separate = { { row = "field_check_key_accounting" } },
			coverage = COVERAGE,
			done = { request_id = "app-20261124T120000Z", interrupted = interrupted },
			dir = "/run/field-run/results/app-20261124T120000Z",
		})
	end

	local function title_of(step)
		return step == "field_network" and "[menu.debug.field_check_network]" or nil
	end

	helpers.describe("field report: the in-app report", function()
		helpers.it("lists each step's field points from the coverage, once each", function()
			local points = FieldReport.points_by_step(COVERAGE)
			helpers.assert_eq(points.field_network, { "pac_real", "l42_off_company_network" })
			helpers.assert_eq(points.driver_reload, { "timed_reload" })
			helpers.assert_eq(FieldReport.points_by_step(nil), {})
		end)

		helpers.it("names the counts, each verdict with its field points, the steps not run and the folder", function()
			local text = FieldReport.format_text(summary(false), translate, title_of)
			helpers.assert_true(text:find("[field_check.all.verdict_fail]", 1, true) == 1, text)
			helpers.assert_contains(text, "✅ 2 · ❌ 1 · ⏱️ 1 · ➖ 1")
			helpers.assert_contains(text, "✅ [menu.debug.field_check_network] — field_network, pac_real, l42_off_company_network\n    ✅ [field_check.step.probe]")
			helpers.assert_contains(text, "❌ field_boot_cost\n    ℹ️ probe : 3010")
			helpers.assert_contains(text, "⏱️ field_slow\n    deadline_10s")
			helpers.assert_contains(text, "[field_check.all.not_run_header]\n➖ driver_reload — timed_reload : [field_check.all.reason.needs_collector]")
			helpers.assert_contains(text, "[field_check.all.separate_header]\n➖ [menu.debug.field_check_key_accounting]")
			helpers.assert_contains(text, "saved /run/field-run/results/app-20261124T120000Z\n[field_check.all.attach]")
			helpers.assert_true(not text:find("[field_check.verdict_pass]", 1, true), "a step's own verdict line is its mark")
		end)

		helpers.it("passes only when every step passed or was skipped, and says when the run was interrupted", function()
			local passing = summary(false, { { step = "field_network", verdict = "pass", codes = {} },
				{ step = "field_lease", verdict = "skip", codes = { "not_granted" } } })
			helpers.assert_true(passing.passed)
			helpers.assert_contains(FieldReport.format_text(passing, translate, title_of), "[field_check.all.verdict_pass]")
			local cut = summary(true, { { step = "field_network", verdict = "pass", codes = {} } })
			helpers.assert_true(not cut.passed)
			helpers.assert_true(FieldReport.format_text(cut, translate, title_of):find("[field_check.all.interrupted]", 1, true) == 1)
		end)

		helpers.it("writes one evidence line in the field check grammar", function()
			helpers.assert_eq(FieldReport.format_log_line(summary(false)),
				"check=field_report verdict=fail request=app-20261124T120000Z pass=2 fail=1 timeout=1 not_run=1 "
				.. "field_network=pass field_boot_cost=fail field_slow=timeout config_guard=pass")
		end)

		helpers.it("gives each step's report lines, the ones its text shows", function()
			local details = FieldReport.details(summary(false), translate, title_of)
			helpers.assert_eq(details.field_network, { "✅ [field_check.step.probe]" })
			helpers.assert_eq(details.field_boot_cost, { "ℹ️ probe : 3010" })
			helpers.assert_eq(details.field_slow, { "deadline_10s" })
			helpers.assert_nil(details.config_guard, "a step without lines has none")
		end)

		--- A run folder in memory: the files its session wrote.
		local DIR = "/run/field-run/results/app-20261124T120000Z"
		local FILES = { accepted = "accepted.json", done = "done.json" }
		local function folder(interrupted)
			local files = {
				[DIR .. "/accepted.json"] = '{"schema":1,"request_id":"app-20261124T120000Z","started_at":"2026-11-24T12:00:00Z",'
					.. '"steps":["field_network","field_boot_cost","field_slow","config_guard"]}',
				[DIR .. "/01_field_network.json"] = '{"schema":1,"step":"field_network","verdict":"pass","codes":[],"elapsed_ms":12}',
				[DIR .. "/02_field_boot_cost.json"] = '{"schema":1,"step":"field_boot_cost","verdict":"fail","codes":["fail_probe"]}',
			}
			if interrupted then
				files[DIR .. "/done.json"] = '{"schema":1,"interrupted":true,"finished_at":"2026-11-24T12:01:00Z",'
					.. '"cause":{"kind":"cancelled","reason":"user_cancelled","step":"field_slow"}}'
			else
				files[DIR .. "/03_field_slow.json"] = '{"schema":1,"step":"field_slow","verdict":"timeout","codes":["deadline_10s"]}'
				files[DIR .. "/04_config_guard.json"] = '{"schema":1,"step":"config_guard","verdict":"pass","codes":[]}'
				files[DIR .. "/done.json"] = '{"schema":1,"interrupted":false,"finished_at":"2026-11-24T12:01:00Z"}'
			end
			return files
		end
		local function opts(files, interrupted)
			local run = summary(interrupted)
			return { driver = "linux", summary = run, details = FieldReport.details(run, translate, title_of),
				title_of = title_of, files = FILES, dir = DIR, read = function(path) return files[path] end,
				write = function(path, text) files[path] = text; return true end,
				text = FieldReport.format_text(run, translate, title_of) }
		end

		helpers.it("aggregates every result document of the run, in order, with its title, points and lines", function()
			local Json = require("core.text.engine.json")
			local files = folder(false)
			local options = opts(files, false)
			local path = FieldReport.save_aggregate(options)
			helpers.assert_eq(path, DIR .. "/" .. FieldReport.AGGREGATE.json)
			helpers.assert_eq(files[DIR .. "/" .. FieldReport.AGGREGATE.text], options.text .. "\n",
				"report.txt is the text the window copies")
			local raw = files[path]
			helpers.assert_contains(raw, '"codes":[]', "an empty list stays a list")
			helpers.assert_contains(raw, '"unfinished":[]')
			local report = Json.decode(raw)
			helpers.assert_eq(report.schema, FieldReport.AGGREGATE.schema)
			helpers.assert_eq(report.driver, "linux")
			helpers.assert_eq(report.verdict, "fail")
			helpers.assert_eq(report.interrupted, false)
			helpers.assert_eq(report.request_id, "app-20261124T120000Z")
			helpers.assert_eq(report.started_at, "2026-11-24T12:00:00Z")
			helpers.assert_eq(report.finished_at, "2026-11-24T12:01:00Z")
			helpers.assert_nil(report.cause, "a finished run names no cause")
			helpers.assert_eq(report.counts, { pass = 2, fail = 1, timeout = 1 })
			helpers.assert_eq(#report.steps, 4, "every accepted step, in order")
			local first = report.steps[1]
			helpers.assert_eq(first.file, "01_field_network.json")
			helpers.assert_eq(first.title, "[menu.debug.field_check_network]")
			helpers.assert_eq(first.points, { "pac_real", "l42_off_company_network" })
			helpers.assert_eq(first.details, { "✅ [field_check.step.probe]" })
			helpers.assert_eq(first.result.elapsed_ms, 12, "the whole result document")
			helpers.assert_eq(report.steps[2].title, "field_boot_cost", "a step without a title reads as its id")
			helpers.assert_eq(report.steps[2].details, { "ℹ️ probe : 3010" })
			helpers.assert_eq(report.steps[2].result.codes, { "fail_probe" })
			helpers.assert_eq(report.not_run, { { step = "driver_reload", title = "driver_reload",
				reason = "needs_collector", points = { "timed_reload" } } })
			helpers.assert_eq(report.separate, { "field_check_key_accounting" })
			helpers.assert_eq(report.text_file, FieldReport.AGGREGATE.text)
		end)

		helpers.it("names an interrupted run's cause and the accepted steps without a result", function()
			local Json = require("core.text.engine.json")
			local files = folder(true)
			local report = Json.decode(files[FieldReport.save_aggregate(opts(files, true))])
			helpers.assert_eq(report.verdict, "interrupted")
			helpers.assert_eq(report.cause, { kind = "cancelled", reason = "user_cancelled", step = "field_slow" })
			helpers.assert_eq(#report.steps, 2)
			helpers.assert_eq(report.unfinished, { "field_slow", "config_guard" })
		end)

		helpers.it("refuses a folder without its accepted file and writes nothing", function()
			local files = folder(false)
			files[DIR .. "/accepted.json"] = nil
			helpers.assert_throws(function() FieldReport.save_aggregate(opts(files, false)) end)
			helpers.assert_nil(files[DIR .. "/" .. FieldReport.AGGREGATE.json])
			helpers.assert_nil(files[DIR .. "/" .. FieldReport.AGGREGATE.text])
		end)

		helpers.it("saves a host's run through its session, and logs an aggregate it cannot save", function()
			local files = folder(false)
			local logged = {}
			local logger = {
				info = function(_, message) logged[#logged + 1] = "info:" .. message end,
				error = function(_, message, detail) logged[#logged + 1] = "error:" .. message .. tostring(detail) end,
			}
			local run = summary(false)
			local session = { spec = { files = FILES }, ports = {
				read = function(path) return files[path] end,
				write = function(path, text) files[path] = text; return true end } }
			local details, path = FieldReport.save_run({ driver = "macos", session = session, summary = run,
				text = "the report", dir = DIR, translate = translate, title_of = title_of, logger = logger, log = "t" })
			helpers.assert_eq(path, DIR .. "/report.json")
			helpers.assert_eq(details.field_slow, { "deadline_10s" })
			helpers.assert_eq(files[DIR .. "/report.txt"], "the report\n")
			session.ports.write = function() return false end
			local kept, none = FieldReport.save_run({ driver = "macos", session = session, summary = run,
				text = "the report", dir = DIR, translate = translate, title_of = title_of, logger = logger, log = "t" })
			helpers.assert_nil(none, "an aggregate that cannot be written is named as none")
			helpers.assert_eq(kept.field_slow, { "deadline_10s" }, "the window still gets each step's lines")
			helpers.assert_contains(logged[#logged], "error:The field report aggregate could not be saved")
		end)

		helpers.it("refuses a verdict the shared protocol does not declare", function()
			helpers.assert_throws(function()
				FieldReport.format_text(summary(false, { { step = "x", verdict = "partial", codes = {} } }), translate, title_of)
			end)
		end)
	end)
end
