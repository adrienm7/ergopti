--- tests/unit/core/logger/test_sink_purge.lua

--- ==============================================================================
--- MODULE: Logger Sink Retention Sweep
--- DESCRIPTION:
--- Which entries the sweep deletes, what it keeps, and what it reports when the
--- kernel refuses to list, inspect or delete, over a folder held in memory.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.logger_sink_world")

local AppDirs = require("core.fs._generated.app_dirs")

local DIR = World.DIR
local MAIN, ERRORS, EXT = AppDirs.files.unified_prefix, AppDirs.files.errors_prefix, AppDirs.files.extension
-- The former app's daily prefixes (errors first) and one retired topical file.
local OLD_ERRORS, OLD_MAIN = AppDirs.files.retired_prefixes[1], AppDirs.files.retired_prefixes[2]
local TOPICAL = AppDirs.files.retired_topical_logs[1]

--- A daily log name.
--- @param day string
--- @param prefix string|nil The main prefix by default.
--- @return string
local function daily(day, prefix) return (prefix or MAIN) .. day .. EXT end

--- A regular file entry.
--- @param name string
--- @return table entry
local function file(name) return { name = name, kind = "file" } end

--- The paths a sweep over these entries deletes.
--- @param prepare function Receives the world before the install.
--- @param check function Receives (Sink, W).
local function sweep(prepare, check)
	World.run(function(Sink, W)
		prepare(W)
		World.install(Sink, W)
		check(Sink, W)
	end)
end

--- Names to the paths the sweep would remove.
--- @param names table
--- @return table paths
local function paths(names)
	local list = {}
	for _, name in ipairs(names) do list[#list + 1] = DIR .. "/" .. name end
	return list
end




-- =================================
-- =================================
-- ======= 1/ Selection ============
-- =================================
-- =================================

helpers.describe("linux-logger-sink-purge-selection", function()
	helpers.it("removes expired dated logs and retired names, nothing else", function()
		-- The sweep compares calendar days with the real clock.
		local function ago(days)
			local calendar = os.date("*t")
			calendar.day, calendar.hour, calendar.isdst = calendar.day - days, 12, nil
			return os.date("%Y-%m-%d", os.time(calendar))
		end
		local old, recent = ago(20), ago(13)
		local removed = {
			daily(old), daily(old, ERRORS), daily(recent, OLD_MAIN), daily(recent, OLD_ERRORS), TOPICAL,
		}
		local kept = {
			daily(recent), daily(recent, ERRORS), daily("2001-02-30"), daily(old) .. ".bak", MAIN .. old .. ".txt",
			daily(""), "x" .. daily(old):sub(2), daily("2000-01-01", "other_"), daily("x" .. old), daily(old .. "x"),
			daily("20-02-28"), daily("2001-13-01"), "notes.log",
		}
		sweep(function(W)
			for _, name in ipairs(removed) do W.entries[#W.entries + 1] = file(name) end
			for _, name in ipairs(kept) do W.entries[#W.entries + 1] = file(name) end
		end, function(_, W)
			helpers.assert_eq(W.removed, paths(removed))
			helpers.assert_eq(#W.stderr, 0)
		end)
	end)

	helpers.it("a link or folder is never removed, whatever the listing or the second look says", function()
		sweep(function(W)
			W.entries = {
				{ name = daily("2000-01-01"), kind = "link" },
				{ name = daily("2000-01-02"), kind = "directory" },
				file(daily("2000-01-03")), file(TOPICAL), file(daily("2000-01-04")),
			}
			W.stats[DIR .. "/" .. daily("2000-01-03")] = { kind = "link" }
			W.stats[DIR .. "/" .. TOPICAL] = { kind = "directory" }
			W.stats[DIR .. "/" .. daily("2000-01-01")] = { kind = "file" }
		end, function(_, W)
			helpers.assert_eq(W.removed, paths({ daily("2000-01-04") }))
		end)
	end)

	helpers.it("without a readable retention period dated logs stay and retired names go", function()
		for _, days in ipairs({ 0, -3, "14", false }) do
			sweep(function(W)
				W.days = days or nil
				W.entries = { file(daily("2000-01-01")), file(TOPICAL) }
			end, function(_, W)
				helpers.assert_eq(W.removed, paths({ TOPICAL }), "days " .. tostring(days))
			end)
		end
	end)

	helpers.it("one day of retention keeps yesterday and removes the day before", function()
		local yesterday, before = os.date("*t"), os.date("*t")
		yesterday.day, before.day = yesterday.day - 1, before.day - 2
		yesterday.hour, before.hour, yesterday.isdst, before.isdst = 12, 12, nil, nil
		local kept = daily(os.date("%Y-%m-%d", os.time(yesterday)))
		local gone = daily(os.date("%Y-%m-%d", os.time(before)))
		sweep(function(W) W.days = 1; W.entries = { file(kept), file(gone) } end, function(_, W)
			helpers.assert_eq(W.removed, paths({ gone }))
		end)
	end)

end)

helpers.describe("linux-logger-sink-purge-dates", function()
	helpers.it("retired_dated_name answers only for a dated log of a former name", function()
		World.run(function(Sink)
			for name, expected in pairs({
				[daily("2030-01-01", OLD_MAIN)] = true, [daily("2030-01-01", OLD_ERRORS)] = true,
				[daily("2030-01-01")] = false, [daily("2030-13-01", OLD_MAIN)] = false,
				[daily("notes", OLD_MAIN)] = false,
			}) do
				helpers.assert_eq(Sink.retired_dated_name(name), expected, name)
			end
		end)
	end)

	helpers.it("expiry is the calendar day strictly before today minus the retention", function()
		World.run(function(Sink)
			-- One in the morning: a cutoff taken from the current hour would differ.
			local now = os.time({ year = 2031, month = 1, day = 10, hour = 1 })
			helpers.assert_eq(Sink.dated_log_expired("2030-12-30", now, 10), true)
			helpers.assert_eq(Sink.dated_log_expired("2030-12-31", now, 10), false)
			helpers.assert_eq(Sink.dated_log_expired("2030-12-31", now, 10.5), false)
			helpers.assert_eq(Sink.dated_log_expired("2031-01-01", now, 10), false)
			helpers.assert_eq(Sink.dated_log_expired("2031-01-09", now, 0), true)
			helpers.assert_eq(Sink.dated_log_expired("2031-01-10", now, 0), false)
		end)
	end)
end)




-- =================================
-- =================================
-- ======= 2/ Refusals =============
-- =================================
-- =================================

helpers.describe("linux-logger-sink-purge-refusals", function()
	helpers.it("a refused listing is reported once with the folder, an absent folder is silent", function()
		for _, case in ipairs({ { "EACCES", 1 }, { "ENOENT", 0 } }) do
			sweep(function(W) W.list_error = case[1] end, function(Sink, W)
				helpers.assert_eq(#W.stderr, case[2], case[1])
				if case[2] == 1 then
					helpers.assert_contains(W.stderr[1], "[logger_sink]")
					helpers.assert_contains(W.stderr[1], "list " .. DIR .. ": listing refused")
					helpers.assert_eq(W.stderr[1]:sub(-1), "\n")
				end
				helpers.assert_eq(Sink.is_file_sink_active(), true)
			end)
		end
		sweep(function(W) W.list_raises = true end, function(_, W)
			helpers.assert_eq(#W.stderr, 1)
			helpers.assert_contains(W.stderr[1], "no backend")
		end)
	end)

	helpers.it("an entry that cannot be inspected is kept; only a real refusal is reported", function()
		local path = DIR .. "/" .. TOPICAL
		for _, case in ipairs({ { { code = "EACCES" }, 1, "stat refused" }, { { code = "ENOENT" }, 0 },
			{ "raise", 1, "stat raised" } }) do
			sweep(function(W)
				W.entries, W.stats[path] = { file(TOPICAL) }, case[1]
			end, function(_, W)
				helpers.assert_eq(#W.removed, 0)
				helpers.assert_eq(#W.stderr, case[2])
				if case[2] == 1 then
					helpers.assert_contains(W.stderr[1], "inspect " .. path)
					helpers.assert_contains(W.stderr[1], case[3])
				end
			end)
		end
	end)

	helpers.it("a refused deletion is reported with the native reason and the sweep goes on", function()
		for _, case in ipairs({ { "remove_refused", "remove refused" }, { "remove_raises", "remove raised" } }) do
			sweep(function(W)
				W[case[1]] = true
				W.entries = { file(daily("2000-01-01")), file(daily("2000-01-02")) }
			end, function(_, W)
				helpers.assert_eq(#W.removed, 2)
				helpers.assert_eq(#W.stderr, 2)
				helpers.assert_contains(W.stderr[1], daily("2000-01-01"))
				helpers.assert_contains(W.stderr[1], case[2])
			end)
		end
	end)

	helpers.it("a report naming the home folder is redacted", function()
		World.run(function(Sink, W)
			W.list_error = "EACCES"
			Sink.install(W.logger, { log_dir = World.HOME .. "/logs",
				redaction_context = { home = World.HOME, user = World.USER } })
			helpers.assert_contains(W.stderr[1], "~/logs")
		end)
	end)
end)
