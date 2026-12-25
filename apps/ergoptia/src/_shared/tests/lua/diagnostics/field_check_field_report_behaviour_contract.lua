--- _shared/tests/lua/diagnostics/field_check_field_report_behaviour_contract.lua

--- ==============================================================================
--- MODULE: In-App Field Report Behaviour
--- DESCRIPTION:
--- What the shared report contract leaves open: the coverage and verdict
--- refusals, the exact rendered text and evidence line, the report lines of a
--- step in each shape, and every failure of the aggregate.
--- ==============================================================================

-- Set by the entry point below, before any case is registered.
local helpers

local FieldReport = require("diagnostics.engine.field_check.field_report")

local Json = require("core.text.engine.json")

local function raises(fragment, fn)
	helpers.assert_contains(tostring(helpers.assert_throws(fn)), fragment)
end

local function translate(key)
	if key == "common.label_value" then return "{1}={2}" end
	if key == "field_check.all.saved_in" then return "saved {1}" end
	return "[" .. key .. "]"
end

local function no_title() return nil end

local function summary(over)
	local opts = { results = {}, not_run = {}, done = { request_id = "app-1" }, dir = "/d" }
	for key, value in pairs(over or {}) do opts[key] = value end
	return FieldReport.summary(opts)
end

--- Registers the "field report: summary" cases.
local function describe_summary()
	helpers.describe("field report: summary", function()
		helpers.it("declares its line id, verdict order and aggregate files", function()
			helpers.assert_eq(FieldReport.CHECK_ID, "field_report")
			helpers.assert_eq(FieldReport.VERDICT_ORDER, { "pass", "fail", "timeout", "skip", "needs_person", "needs_typing" })
			helpers.assert_eq(FieldReport.AGGREGATE, { json = "report.json", text = "report.txt", schema = 1 })
		end)

		helpers.it("refuses a coverage file without points or a point without an id", function()
			raises("field report: the coverage file has no points", function() FieldReport.points_by_step({}) end)
			for _, id in ipairs({ "", 3 }) do
				raises("field report: a coverage point has no id",
					function() FieldReport.points_by_step({ points = { { id = id } } }) end)
			end
			helpers.assert_eq(FieldReport.points_by_step({ points = { { id = "p" },
				{ id = "q", checks = { {}, { step = 2 }, { step = "s" } } } } }), { s = { "q" } })
		end)

		helpers.it("defaults codes, points and separate rows, and keeps what it was given", function()
			local report = {}
			local made = summary({ results = { { step = "a", verdict = "pass", report = report } },
				not_run = { { step = "b", reason = "r" } } })
			helpers.assert_eq(made.entries[1], { step = "a", verdict = "pass", codes = {}, report = {}, points = {} })
			helpers.assert_true(rawequal(made.entries[1].report, report))
			helpers.assert_eq(made.not_run, { { step = "b", reason = "r", points = {} } })
			helpers.assert_eq({ made.separate, made.dir, made.request_id, made.interrupted, made.passed },
				{ {}, "/d", "app-1", false, true })
		end)

		helpers.it("fails on any verdict but pass and skip", function()
			for _, verdict in ipairs({ "fail", "timeout", "needs_person", "needs_typing" }) do
				helpers.assert_eq(summary({ results = { { step = "a", verdict = verdict }, { step = "b", verdict = "pass" } } })
					.passed, false, verdict)
			end
			helpers.assert_eq(summary({ results = { { step = "a", verdict = "skip" } } }).passed, true)
			helpers.assert_eq(summary({ done = { interrupted = "yes" } }).interrupted, false)
		end)

		helpers.it("writes the counts in protocol order and redacts an unsafe request id", function()
			local results = {}
			for _, verdict in ipairs({ "needs_typing", "needs_person", "skip", "timeout", "fail", "pass", "pass" }) do
				results[#results + 1] = { step = "s" .. #results, verdict = verdict }
			end
			helpers.assert_eq(FieldReport.format_log_line(summary({ results = results, done = { request_id = "a b" } })),
				"check=field_report verdict=fail request=redacted pass=2 fail=1 timeout=1 skip=1 needs_person=1 needs_typing=1 "
				.. "not_run=0 s0=needs_typing s1=needs_person s2=skip s3=timeout s4=fail s5=pass s6=pass")
			helpers.assert_eq(FieldReport.format_log_line(summary({ done = {} })),
				"check=field_report verdict=pass request=redacted not_run=0")
			helpers.assert_contains(FieldReport.format_log_line(summary({ done = { request_id = "x", interrupted = true } })),
				"verdict=interrupted request=x")
		end)
	end)
end

local function details(report, title, codes)
	return FieldReport.details(summary({ results = { { step = "a", verdict = "fail", report = report, codes = codes } } }),
		translate, function() return title end).a
end

--- Registers cases of "field report: text".
local function rendered_text_cases()
	helpers.it("renders the whole text of a run", function()
		local results = {}
		for _, verdict in ipairs({ "pass", "fail", "timeout", "skip", "needs_person", "needs_typing" }) do
			results[#results + 1] = { step = verdict .. "_step", verdict = verdict }
		end
		results[2].codes = { "x", "y" }
		local made = summary({ results = results, not_run = { { step = "g", reason = "needs_person" } },
			separate = { { row = "one" } }, dir = "/d/%1" })
		helpers.assert_eq(FieldReport.format_text(made, translate, no_title), table.concat({
			"[field_check.all.verdict_fail]",
			"✅ 1 · ❌ 1 · ⏱️ 1 · ➖ 1 · 🙋 1 · ⌨️ 1 · ➖ 1",
			"", "✅ pass_step", "", "❌ fail_step", "    x, y", "", "⏱️ timeout_step", "", "➖ skip_step", "",
			"🙋 needs_person_step", "", "⌨️ needs_typing_step", "",
			"[field_check.all.not_run_header]", "➖ g=[field_check.all.reason.needs_person]", "",
			"[field_check.all.separate_header]", "➖ [menu.debug.one]", "",
			"saved /d/%1", "[field_check.all.attach]" }, "\n"))
	end)

	helpers.it("renders a run with nothing left out without those sections", function()
		helpers.assert_eq(FieldReport.format_text(summary(), translate, no_title), table.concat({
			"[field_check.all.verdict_pass]", "", "", "saved /d", "[field_check.all.attach]" }, "\n"))
	end)

	helpers.it("names a titled step by title then id, and an untitled one by id then points", function()
		local made = summary({ results = { { step = "a", verdict = "pass" }, { step = "b", verdict = "pass" },
			{ step = "c", verdict = "pass" } }, coverage = { points = { { id = "p", checks = { { step = "c" } } } } } })
		local text = FieldReport.format_text(made, translate, function(step) if step == "a" then return "Title" end end)
		helpers.assert_contains(text, "✅ Title — a\n\n✅ b\n\n✅ c — p\n")
	end)
end

--- Registers cases of "field report: text".
local function detail_cases()
	helpers.it("shows the codes of a step without report steps, none without codes", function()
		for _, report in ipairs({ false, "x", {}, { steps = "x" }, { steps = {} } }) do
			helpers.assert_eq(details(report or nil, nil, { "c1", "c2" }), { "c1, c2" })
			helpers.assert_nil(details(report or nil, nil, {}))
		end
	end)

	helpers.it("reads a developer step as closed codes and a titled one as sentences", function()
		local report = { passed = false, steps = { { id = "host_x", state = "pass", value = "12" },
			{ id = "b", state = "fail" }, { id = "c", state = "info" }, { id = "d", state = "skip" },
			{ id = "e", state = "odd" } } }
		helpers.assert_eq(details(report, nil), { "✅ host_x=12", "❌ b", "ℹ️ c", "➖ d", "➖ e" })
		report.steps[5] = nil
		helpers.assert_eq(details(report, "T"), { "✅ [field_check.step_family.host]=12", "❌ [field_check.step.b]",
			"ℹ️ [field_check.step.c]", "➖ [field_check.step.d]" })
		report.passed = nil
		helpers.assert_eq(details(report, "T"), { "✅ host_x=12", "❌ b", "ℹ️ c", "➖ d" })
	end)
end

--- Registers the "field report: text" cases.
local function describe_text()
	helpers.describe("field report: text", function()
		rendered_text_cases()
		detail_cases()
	end)
end

local DIR, FILES = "/d", { accepted = "accepted.json", done = "done.json" }

local function opts(over, files)
	files = files or { ["/d/accepted.json"] = '{"steps":["a","b"]}', ["/d/done.json"] = '{"cause":"text"}',
		["/d/01_a.json"] = '{"verdict":"pass"}' }
	local writes = {}
	local result = { driver = "linux", summary = summary({ results = { { step = "a", verdict = "pass" } } }),
		details = {}, title_of = no_title, files = FILES, dir = DIR, text = "T",
		read = function(path) return files[path] end,
		write = function(path, text) writes[#writes + 1] = { path, text }; return true end }
	for key, value in pairs(over or {}) do result[key] = value end
	return result, writes, files
end

--- Registers cases of "field report: aggregate failures".
local function aggregate_file_cases()
	helpers.it("keeps empty lists as lists, drops a non-table cause and names the unfinished steps", function()
		local options, writes = opts()
		local document = FieldReport.aggregate(options)
		helpers.assert_eq(document.verdict, "pass")
		helpers.assert_nil(document.cause)
		helpers.assert_eq(document.steps[1].title, "a")
		local raw = Json.encode(document)
		for _, fragment in ipairs({ '"points":[]', '"details":[]', '"not_run":[]', '"separate":[]', '"unfinished":["b"]' }) do
			helpers.assert_contains(raw, fragment)
		end
		helpers.assert_eq(writes, {})
	end)

	helpers.it("refuses a missing or unparsable accepted or done file and an unparsable result", function()
		for _, case in ipairs({
			{ "accepted.json", nil, "field report: the run has no readable accepted.json" },
			{ "done.json", nil, "field report: the run has no readable done.json" },
			{ "accepted.json", "{", "field report: accepted.json does not parse" },
			{ "done.json", "3", "field report: done.json does not parse" },
			{ "01_a.json", "{", "field report: 01_a.json does not parse" },
			{ "accepted.json", "{}", "field report: the accepted file lists no steps" },
		}) do
			local options, writes, files = opts()
			files["/d/" .. case[1]] = case[2]
			raises(case[3], function() FieldReport.save_aggregate(options) end)
			helpers.assert_eq(writes, {}, case[3])
		end
	end)

	helpers.it("writes the text first and stops at the file it cannot write", function()
		local options, writes = opts()
		helpers.assert_eq(FieldReport.save_aggregate(options), "/d/report.json")
		helpers.assert_eq({ writes[1][1], writes[1][2], writes[2][1], writes[2][2]:sub(-2) },
			{ "/d/report.txt", "T\n", "/d/report.json", "}\n" })
		local tried = {}
		raises("field report: report.txt could not be written", function()
			FieldReport.save_aggregate(opts({ write = function(path) tried[#tried + 1] = path; return false end }))
		end)
		helpers.assert_eq(tried, { "/d/report.txt" })
		raises("field report: report.json could not be written", function()
			FieldReport.save_aggregate(opts({ write = function(path) return path == "/d/report.txt" end }))
		end)
	end)
end

--- Registers cases of "field report: aggregate failures".
local function aggregate_logging_cases()
	helpers.it("logs the saved path, or why the run could not be saved", function()
		local lines = {}
		local logger = {
			info = function(tag, fmt, arg) lines[#lines + 1] = "info|" .. tag .. "|" .. fmt:format(arg) end,
			error = function(tag, fmt, arg) lines[#lines + 1] = "error|" .. tag .. "|" .. fmt:format(arg) end,
		}
		local options = opts()
		local run = { driver = "linux", summary = options.summary, text = "T", dir = DIR, translate = translate,
			title_of = no_title, logger = logger, log = "tag",
			session = { spec = { files = FILES }, ports = { read = options.read, write = options.write } } }
		local details_made, path = FieldReport.save_run(run)
		helpers.assert_eq({ details_made, path }, { {}, "/d/report.json" })
		helpers.assert_eq(lines, { "info|tag|Field report aggregate saved: /d/report.json." })
		run.session.ports.read = function() return nil end
		details_made, path = FieldReport.save_run(run)
		helpers.assert_eq(details_made, {})
		helpers.assert_nil(path)
		helpers.assert_contains(lines[2], "error|tag|The field report aggregate could not be saved: ")
		helpers.assert_contains(lines[2], "no readable accepted.json")
	end)
end

--- Registers the "field report: aggregate failures" cases.
local function describe_aggregate_failures()
	helpers.describe("field report: aggregate failures", function()
		aggregate_file_cases()
		aggregate_logging_cases()
	end)
end

return function(contract_helpers)
	helpers = contract_helpers
	describe_summary()
	describe_text()
	describe_aggregate_failures()
end
