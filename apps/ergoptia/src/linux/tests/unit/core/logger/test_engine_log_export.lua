--- tests/unit/core/logger/test_engine_log_export.lua

--- ==============================================================================
--- MODULE: Log Export Selection and Scrub Boundaries (Linux)
--- DESCRIPTION:
--- The edges the shared vectors leave open: the date window, every platform's
--- pre-logger files, the crash report names, every privacy rule of
--- log_export.toml written out here, and the record boundaries of the scrub.
--- ==============================================================================

local helpers = require("tests.helpers")

local shared = helpers.driver_root() .. "/../_shared"
local Export = dofile(shared .. "/core/logger/engine/log_export.lua")
local Data = dofile(shared .. "/core/logger/engine/log_export_data.lua")

local W = "<text withheld>"

local Files = require("core.fs.engine.app_dirs").files
local DAILY, ERRORS = Files.unified_prefix, Files.errors_prefix
local ARCHIVE_PREFIX = require("core.text.engine.repo_paths").products["layout.display"] .. "-logs_"

--- The daily log's name for one date, or its errors mirror's.
local function daily(date, prefix)
	return (prefix or DAILY) .. date .. ".log"
end

--- The archive names of a selection, in order.
local function archives(selected)
	local names = {}
	for index, item in ipairs(selected) do names[index] = item.archive end
	return names
end

--- Asserts that fn raises with `text`, blamed on this file.
local function raises_at_caller(fn, text)
	local ok, err = pcall(fn)
	helpers.assert_true(not ok, "must raise")
	helpers.assert_true(tostring(err):find("test_engine_log_export.lua", 1, true) ~= nil,
		"blamed on the caller: " .. tostring(err))
	helpers.assert_true(tostring(err):find(text, 1, true) ~= nil, "message: " .. tostring(err))
end





-- =======================================
-- =======================================
-- ======= 1/ Window and Selection =======
-- =======================================
-- =======================================

helpers.describe("log export: date window", function()
	helpers.it("counts today and the days before it, across months and years", function()
		helpers.assert_eq(Export.window_dates("2026-01-02", 4),
			{ "2026-01-02", "2026-01-01", "2025-12-31", "2025-12-30" })
		helpers.assert_eq(Export.window_dates("2026-03-01", 1), { "2026-03-01" })
		helpers.assert_eq(Export.DAYS, 3)
		helpers.assert_eq(Export.WITHHELD, W)
	end)

	helpers.it("keeps its dates when a clock change shifts the computed moment by an hour", function()
		local real_time = os.time
		os.time = function(t) if t then return real_time(t) - 3600 end return real_time() end
		local ok, dates = pcall(Export.window_dates, "2026-04-02", 2)
		os.time = real_time
		helpers.assert_true(ok, tostring(dates))
		helpers.assert_eq(dates, { "2026-04-02", "2026-04-01" })
	end)

	helpers.it("refuses a date or day count that is not well formed", function()
		for _, today in ipairs({ "x2026-01-02", "2026-01-02x", "2026-1-02", "26-01-02" }) do
			raises_at_caller(function() Export.window_dates(today, 1) end, "today must be YYYY-MM-DD")
		end
		for _, days in ipairs({ 0, -1, 1.5, "3" }) do
			raises_at_caller(function() Export.window_dates("2026-01-02", days) end,
				"days must be a positive whole number")
		end
		raises_at_caller(function() Export.window_dates("2026-01-02", nil) end, "positive whole number")
	end)
end)

helpers.describe("log export: selection", function()
	local DEFAULT = { "bootstrap.log", "boot_journal.log", "launcher.log", "hammerspoon-fatal.txt",
		"reload_breadcrumb.txt", "notes.txt" }

	helpers.it("takes each platform's own pre-logger files from the default folder", function()
		for platform, expected in pairs({
			hs = { "boot_journal.log", "bootstrap.log", "hammerspoon-fatal.txt", "launcher.log",
				"reload_breadcrumb.txt" },
			linux = { "bootstrap.log" },
			ahk = { "bootstrap.log" },
		}) do
			local selected = Export.select({ platform = platform, today = "2026-05-05", default = DEFAULT })
			helpers.assert_eq(archives(selected), expected, platform)
			helpers.assert_eq(selected[1].folder, "default")
			helpers.assert_eq(selected[1].name, expected[1])
		end
		helpers.assert_eq(Export.select({ platform = "linux", today = "2026-05-05" }), {})
	end)

	helpers.it("takes the daily logs and mirrors of three days by default, sorted", function()
		local logs = { daily("2026-05-02"), daily("2026-05-03"), daily("2026-05-05"),
			daily("2026-05-04", ERRORS), "bootstrap.log" }
		local listing = { platform = "linux", today = "2026-05-05", logs = logs }
		local selected = Export.select(listing)
		helpers.assert_eq(archives(selected),
			{ daily("2026-05-03"), daily("2026-05-05"), daily("2026-05-04", ERRORS) })
		helpers.assert_eq(selected[1],
			{ folder = "logs", name = daily("2026-05-03"), archive = daily("2026-05-03") })
		listing.days = 1
		helpers.assert_eq(archives(Export.select(listing)), { daily("2026-05-05") })
	end)

	helpers.it("takes only visible, flat .json crash reports", function()
		local selected = Export.select({ platform = "linux", today = "2026-05-05", crash_reports = {
			"b.json", "a.json", ".hidden.json", ".json", "c.txt", "json", "d.json.bak", "e/f.json",
			"g\\h.json", "x.json" } })
		helpers.assert_eq(archives(selected),
			{ "crash_reports/a.json", "crash_reports/b.json", "crash_reports/x.json" })
		helpers.assert_eq(selected[1], { folder = "crash_reports", name = "a.json",
			archive = "crash_reports/a.json" })
	end)

	helpers.it("refuses a missing listing and an unknown platform", function()
		raises_at_caller(function() Export.select(nil) end, "listing must be a table")
		raises_at_caller(function() Export.select({ platform = "beos" }) end, "unknown platform beos")
	end)

	helpers.it("names the archive with padded local date and time", function()
		helpers.assert_eq(Export.archive_name({ year = 2026, month = 1, day = 2, hour = 3, min = 4, sec = 5 }),
			ARCHIVE_PREFIX .. "2026-01-02_03-04-05.zip")
		raises_at_caller(function() Export.archive_name("now") end, "stamp must be a date table")
		raises_at_caller(function() Export.archive_name({ month = 1 }) end, "stamp must be a date table")
		raises_at_caller(function() Export.archive_name(nil) end, "stamp must be a date table")
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Privacy Scrub =======
-- ================================
-- ================================

helpers.describe("log export: scrub rules", function()
	-- One row per rule of log_export.toml: the line, then what survives.
	local CASES = {
		{ "a Auto-expand: SECRET", "a Auto-expand: " },
		{ "a Terminator-expand: SECRET", "a Terminator-expand: " },
		{ "a KL_LogHotstring: trigger=SECRET", "a KL_LogHotstring: trigger=" },
		{ "a Fire-log drain failed for trigger SECRET", "a Fire-log drain failed for trigger " },
		{ "a PROMPT (12) -> SECRET", "a PROMPT (12) -> " },
		{ "a STREAM chunk (3c): SECRET", "a STREAM chunk (3c): " },
		{ "a KEEP: keystroke SECRET", "a KEEP: keystroke " },
		{ "a DISMISS: keystroke SECRET", "a DISMISS: keystroke " },
		{ "a OnChar error for char SECRET", "a OnChar error for char " },
		{ "a UIA wrap error for char SECRET", "a UIA wrap error for char " },
		{ "a DBG calling TooltipShow: n=1 first=SECRET", "a DBG calling TooltipShow: n=1 first=" },
		{ "a Raw (4c): SECRET", "a Raw (4c): " },
		{ "a Opening the selected url SECRET", "a Opening the selected url " },
		{ "a Handed the selected path SECRET", "a Handed the selected path " },
		{ "a Registry navigation to SECRET", "a Registry navigation to " },
		{ "a inject(): bc=2 text=SECRET", "a inject(): bc=2 text=" },
		{ "a Cannot deliver 'SECRET", "a Cannot deliver '" },
		{ "a selection window opened — typing SECRET", "a selection window opened — typing " },
		{ "a «SECRET", "a «" },
	}

	helpers.it("cuts every rule where log_export.toml says", function()
		for _, case in ipairs(CASES) do
			local kept, withheld = Export.scrub_line(case[1])
			helpers.assert_eq(kept, case[2] .. W, case[1])
			helpers.assert_eq(withheld, true, case[1])
		end
		helpers.assert_eq(#Data.rules, #CASES, "a new rule needs its case here")
		helpers.assert_eq({ Data.days, Data.name_prefix, Data.extension, Data.crash_report_extension,
			Data.withheld }, { 3, ARCHIVE_PREFIX, ".zip", ".json", W })
	end)

	helpers.it("cuts right after the marker when the cut is absent or only precedes it", function()
		helpers.assert_eq((Export.scrub_line("PROMPT (SECRET")), "PROMPT (" .. W)
		helpers.assert_eq((Export.scrub_line("first= DBG calling TooltipShow: SECRET")),
			"first= DBG calling TooltipShow: " .. W)
	end)

	helpers.it("reads a cut as plain text too", function()
		helpers.assert_eq((Export.scrub_line("a PROMPT (> 5) -> SECRET")), "a PROMPT (> 5) -> " .. W)
	end)

	helpers.it("leaves a harmless line alone, reading markers as plain text", function()
		helpers.assert_eq({ Export.scrub_line("Raw data loaded") }, { "Raw data loaded", false })
		helpers.assert_eq({ Export.scrub_line("inject: bc=1") }, { "inject: bc=1", false })
	end)
end)

helpers.describe("log export: scrubbed text", function()
	local RECORD = "2026-05-05 10:00:00:000 [INFO] [m] "

	helpers.it("drops the continuation of a withheld record until the next record", function()
		local text = table.concat({
			RECORD .. "Auto-expand: SECRET", "more SECRET", " 2026-05-05 10:00:00 SECRET", "==== SECRET",
			"===== banner", "after banner",
			RECORD .. "«SECRET", "SECRET tail", "2026-05-05 10:00:01 next", "its continuation",
		}, "\n") .. "\n"
		helpers.assert_eq(Export.scrub_text(text), table.concat({
			RECORD .. "Auto-expand: " .. W, "===== banner", "after banner",
			RECORD .. "«" .. W, "2026-05-05 10:00:01 next", "its continuation",
		}, "\n") .. "\n")
	end)

	helpers.it("treats a date without a time as a continuation", function()
		helpers.assert_eq(Export.scrub_text("Auto-expand: SECRET\n2026-05-05 SECRET\n"),
			"Auto-expand: " .. W .. "\n")
	end)

	helpers.it("keeps a withheld record that ends the file", function()
		helpers.assert_eq(Export.scrub_text("Auto-expand: SECRET\n"), "Auto-expand: " .. W .. "\n")
		helpers.assert_eq(Export.scrub_text("Auto-expand: SECRET"), "Auto-expand: " .. W .. "\n")
	end)

	helpers.it("normalises BOM and line endings and keeps blank lines", function()
		helpers.assert_eq(Export.scrub_text("\239\187\191abc\r\ndef\r\n"), "abc\ndef\n")
		helpers.assert_eq(Export.scrub_text("abc"), "abc\n")
		helpers.assert_eq(Export.scrub_text("a\n\n"), "a\n\n")
		helpers.assert_eq(Export.scrub_text("a\n\nb\n"), "a\n\nb\n")
		helpers.assert_eq(Export.scrub_text("\n"), "\n")
		helpers.assert_eq(Export.scrub_text("xy\239\187\191z\n"), "xy\239\187\191z\n")
	end)

	helpers.it("refuses anything but a string", function()
		raises_at_caller(function() Export.scrub_text(nil) end, "text must be a string")
	end)
end)

helpers.describe("log export: crash reports and joined lines", function()
	local CrashReport = require("diagnostics.engine.reports.crash_report")
	local STAMP = "2026-11-25 10:00:00:000"
	local TYPED = { "bleu indigo", "vert olive", "zzq", "cerise noire", "12 allée Imaginaire", "lundi matin" }
	local RECORDS = {
		"[TRACE] [inject] inject(): bc=3 text='bleu indigo'",
		"[DEBUG] [expander] Auto-expand: 'zzq' → 'vert olive'.",
		"[DEBUG] [llm] STREAM chunk (9 bytes): 'cerise noire'",
		"[DEBUG] [expander] Terminator-expand: 'zzq' → '12 allée Imaginaire'.",
		"[INFO] [llm] Model answered «lundi matin»",
	}

	--- The report document the drivers write, with these records as its log tail.
	local function report(records)
		local tail = {}
		for _, record in ipairs(records) do tail[#tail + 1] = STAMP .. " " .. record end
		return CrashReport.encode(CrashReport.build({ driver = "linux", error_msg = "boom",
			log_tail = table.concat(tail, "\n") }))
	end

	helpers.it("keeps no typed text of a log tail, whatever record comes first", function()
		for first = 1, #RECORDS do
			local records = {}
			for offset = 0, #RECORDS - 1 do records[#records + 1] = RECORDS[(first + offset - 1) % #RECORDS + 1] end
			local out = Export.scrub_text(report(records))
			for _, typed in ipairs(TYPED) do
				helpers.assert_true(not out:find(typed, 1, true), records[1] .. " first keeps " .. typed)
			end
			helpers.assert_true(out:find('"error_msg": "boom"', 1, true) ~= nil, "the rest of the report stays")
		end
	end)

	helpers.it("does not take a cut from beyond another marker", function()
		helpers.assert_eq(Export.scrub_line("PROMPT (12 chars) orange amère\\nSTREAM chunk (4 bytes): 'prune' -> done"),
			"PROMPT (" .. W)
		helpers.assert_eq(Export.scrub_line("PROMPT (1 chars) m -> x «y»"), "PROMPT (1 chars) m -> " .. W,
			"a marker after the cut leaves it")
	end)
end)
