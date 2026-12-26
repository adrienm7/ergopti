--- _shared/tests/lua/diagnostics/healthcheck_report_page_behaviour_contract.lua

--- ==============================================================================
--- TEST: Windowless diagnostics report page
--- DESCRIPTION:
--- The exact escaped page, and the delivery sequence with every port failing in
--- turn: what returns false, what only warns.
--- ==============================================================================

-- Set by the entry point below, before any case is registered.
local helpers

local ReportPage = require("diagnostics.engine.healthcheck.report_page")

--- Asserts fn raises exactly message; located says the error blames this file's
--- caller rather than the module (error level).
local function raises_exactly(fn, message, located)
	local err = tostring(helpers.assert_throws(fn, message))
	helpers.assert_eq(err:sub(-#message), message)
	if located then helpers.assert_contains(err, "_behaviour_contract.lua:", "the error blames the caller") end
end

--- Registers the "diagnostics report page: render_html" cases.
local function describe_render()
	helpers.describe("diagnostics report page: render_html", function()
		helpers.it("escapes every special character in title, lead, text and locale", function()
			local html = ReportPage.render_html("T&<", "L>\"", "x'&amp;", "f\"r")
			helpers.assert_eq(html, table.concat({
				"<!doctype html>",
				'<html lang="f&quot;r">',
				'<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">',
				"<title>T&amp;&lt;</title>",
				"<style>:root{color-scheme:light dark}body{font:15px/1.5 system-ui,sans-serif;margin:2em auto;max-width:60em;padding:0 1em}pre{white-space:pre-wrap;word-break:break-word;border:1px solid;padding:1em;border-radius:6px}</style>",
				"</head><body>",
				"<h1>T&amp;&lt;</h1>",
				"<p>L&gt;&quot;</p>",
				"<pre>x&#39;&amp;amp;</pre>",
				"</body></html>",
				"",
			}, "\n"))
		end)

		helpers.it("refuses a non-string part", function()
			for index = 1, 4 do
				local args = { "t", "l", "x", "fr" }
				args[index] = 1
				local err = helpers.assert_throws(function() ReportPage.render_html(args[1], args[2], args[3], args[4]) end)
				helpers.assert_eq(tostring(err):match("the diagnostics report page needs.*"),
					"the diagnostics report page needs a title, a lead, a text and a locale")
			end
		end)
	end)
end

--- A delivery spec recording every log line and port call.
local function spec_of(overrides)
	local record = { log = {}, calls = {} }
	local logger = {}
	for _, level in ipairs({ "start", "success", "warn", "error" }) do
		logger[level] = function(tag, fmt, ...)
			record.log[#record.log + 1] = { level, tag, string.format(fmt, ...) }
		end
	end
	local schema = { share_policy = { notice_key = "n.key" }, report = { name_suffix = ".md" } }
	local spec = {
		logger = logger, log = "tag", title = "Title", lead = "Lead", locale = "fr",
		collect = function() return { sections = { paths = { diagnostics_dir = "/d" } } }, { schema = schema } end,
		translate = function(key) record.calls[#record.calls + 1] = "translate " .. key; return "notice" end,
		save = function(dir, name, html)
			record.calls[#record.calls + 1] = "save"
			record.saved = { dir, name, html }
			return dir .. "/" .. name
		end,
		open = function(path, done, current)
			record.calls[#record.calls + 1] = "open " .. path
			record.done, record.current = done, current
			return {}
		end,
		notify = function(path) record.calls[#record.calls + 1] = "notify " .. path; return true end,
	}
	for key, value in pairs(overrides or {}) do spec[key] = value end
	record.schema = schema
	return spec, record
end

--- Delivers with Share.document answering a fixed document.
local function deliver(spec, name)
	local Share = require("diagnostics.engine.healthcheck.share")
	local original, seen = Share.document, nil
	Share.document = function(snapshot, schema, notice)
		seen = { schema = schema, notice = notice }
		return { name = name or "r.md", text = "a<b" }
	end
	local ok, result = pcall(ReportPage.deliver, spec)
	Share.document = original
	if not ok then error(result, 0) end
	return result, seen
end

local function levels(record)
	local out = {}
	for index, entry in ipairs(record.log) do out[index] = entry[1] end
	return out
end

--- Registers cases of "diagnostics report page: deliver".
local function delivery_cases()
	helpers.it("saves the page under the .html name, opens it, then names it", function()
		local spec, record = spec_of()
		local delivered, seen = deliver(spec)
		helpers.assert_eq(delivered, true)
		helpers.assert_eq(seen.notice, "notice")
		helpers.assert_true(seen.schema == record.schema)
		helpers.assert_eq(record.calls, { "translate n.key", "save", "open /d/r.html", "notify /d/r.html" })
		helpers.assert_eq({ record.saved[1], record.saved[2] }, { "/d", "r.html" })
		helpers.assert_eq(record.saved[3], ReportPage.render_html("Title", "Lead", "a<b", "fr"))
		helpers.assert_eq(levels(record), { "start", "success" })
		helpers.assert_eq(record.log[2], { "success", "tag", "Diagnostics report written to /d/r.html." })
		helpers.assert_eq(record.current(), true)
	end)

	helpers.it("requires the spec and every port by type", function()
		raises_exactly(function() ReportPage.deliver(nil) end, "the windowless diagnostics report needs its ports")
		for _, name in ipairs({ "logger", "log", "title", "lead", "locale", "collect", "translate", "save", "open", "notify" }) do
			local spec = spec_of()
			spec[name] = 1
			raises_exactly(function() ReportPage.deliver(spec) end,
				"the windowless diagnostics report needs its '" .. name .. "' port")
		end
	end)

	helpers.it("returns false and logs why when the file cannot be produced", function()
		local cases = {
			{ { collect = function() return {}, {} end }, "no paths section" },
			{ { collect = function() return { sections = {} }, {} end }, "no paths section" },
			{ { collect = function() return { sections = { paths = {} } }, {} end }, "diagnostics folder is unknown" },
			{ { collect = function() return { sections = { paths = { diagnostics_dir = "" } } }, {} end },
				"diagnostics folder is unknown" },
			{ { save = function() return nil, "disk full" end }, "the report could not be saved: disk full" },
		}
		for _, case in ipairs(cases) do
			local spec, record = spec_of(case[1])
			helpers.assert_eq(deliver(spec), false, case[2])
			helpers.assert_eq(levels(record), { "start", "error" })
			helpers.assert_contains(record.log[2][3], case[2])
		end
		local spec, record = spec_of()
		helpers.assert_eq(deliver(spec, "r.txt"), false)
		helpers.assert_contains(record.log[2][3], "does not end with the schema's suffix")
	end)
end

--- Registers cases of "diagnostics report page: deliver".
local function warning_cases()
	helpers.it("still delivers when the browser cannot be asked, warning why", function()
		for _, case in ipairs({
			{ function() return nil, "no opener" end, "no opener" },
			{ function() error("exploded") end, "exploded" },
		}) do
			local spec, record = spec_of({ open = case[1] })
			helpers.assert_eq(deliver(spec), true)
			helpers.assert_eq(levels(record), { "start", "success", "warn" })
			helpers.assert_contains(record.log[3][3], "could not be asked to open")
			helpers.assert_contains(record.log[3][3], case[2])
		end
	end)

	helpers.it("warns on a failed opener receipt only", function()
		local spec, record = spec_of()
		deliver(spec)
		record.done({ ok = true })
		helpers.assert_eq(#record.log, 2)
		record.done({ ok = false, code = 3, error = "denied" })
		helpers.assert_eq(record.log[3][3],
			"The browser did not open the diagnostics report (status=3, reason=denied).")
		record.done("junk")
		helpers.assert_eq({ record.log[4][1], #record.log }, { "warn", 4 })
		helpers.assert_contains(record.log[4][3], "did not open the diagnostics report")
	end)

	helpers.it("warns when the notice is not acknowledged", function()
		for _, notify in ipairs({ function() return false end, function() error("bus down") end, function() return "yes" end }) do
			local spec, record = spec_of({ notify = notify })
			helpers.assert_eq(deliver(spec), true)
			helpers.assert_eq(levels(record), { "start", "success", "warn" })
			helpers.assert_contains(record.log[3][3], "file notice was not delivered")
		end
	end)
end

--- Registers the "diagnostics report page: deliver" cases.
local function describe_delivery()
	helpers.describe("diagnostics report page: deliver", function()
		delivery_cases()
		warning_cases()
	end)
end

--- Registers the "diagnostics report page: exact log sentences" cases.
local function describe_log_sentences()
	helpers.describe("diagnostics report page: exact log sentences", function()
		helpers.it("logs the start, each failure and each warning word for word", function()
			local spec, record = spec_of({ open = function() return nil, "no opener" end, notify = function() return false end })
			deliver(spec)
			helpers.assert_eq(record.log[1][3], "Writing the diagnostics report to a file: no window can show it…")
			helpers.assert_eq(record.log[3][3], "The browser could not be asked to open the diagnostics report: no opener.")
			helpers.assert_eq(record.log[4][3], "The diagnostics file notice was not delivered: false.")
			for _, case in ipairs({
				{ { collect = function() return {}, {} end }, "the diagnostics snapshot has no paths section" },
				{ { collect = function() return { sections = { paths = {} } }, {} end }, "the diagnostics folder is unknown" },
			}) do
				spec, record = spec_of(case[1])
				deliver(spec)
				helpers.assert_contains(record.log[2][3], "The diagnostics report could not be written to a file: ")
				helpers.assert_contains(record.log[2][3], case[2] .. "\nstack traceback")
			end
			spec, record = spec_of()
			deliver(spec, "r.txt")
			helpers.assert_contains(record.log[2][3], "the report name does not end with the schema's suffix\nstack traceback")
		end)
	end)
end

return function(contract_helpers)
	helpers = contract_helpers
	describe_render()
	describe_delivery()
	describe_log_sentences()
end
