--- tests/unit/core/logger/test_sink_purge.lua

--- ==============================================================================
--- MODULE: Logger Sink Retention Sweep
--- DESCRIPTION:
--- Which entries the sweep deletes, what it keeps, and what it reports when the
--- kernel refuses to list, inspect or delete, over a folder held in memory.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.logger_sink_world")

local DIR = World.DIR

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
			"Ergoptia_" .. old .. ".log", "Ergoptia_errors_" .. old .. ".log", "ErgoptiPlus_" .. recent .. ".log",
			"ErgoptiPlus_errors_" .. recent .. ".log", "ErgoptiPlus_hotstrings.log",
		}
		local kept = {
			"Ergoptia_" .. recent .. ".log", "Ergoptia_errors_" .. recent .. ".log", "Ergoptia_2001-02-30.log",
			"Ergoptia_" .. old .. ".log.bak", "Ergoptia_" .. old .. ".txt", "Ergoptia_.log", "xrgoptia_" .. old .. ".log",
			"other_2000-01-01.log", "Ergoptia_x" .. old .. ".log", "Ergoptia_" .. old .. "x.log", "Ergoptia_20-02-28.log",
			"Ergoptia_2001-13-01.log", "notes.log",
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
				{ name = "Ergoptia_2000-01-01.log", kind = "link" },
				{ name = "Ergoptia_2000-01-02.log", kind = "directory" },
				file("Ergoptia_2000-01-03.log"), file("ErgoptiPlus_hotstrings.log"), file("Ergoptia_2000-01-04.log"),
			}
			W.stats[DIR .. "/Ergoptia_2000-01-03.log"] = { kind = "link" }
			W.stats[DIR .. "/ErgoptiPlus_hotstrings.log"] = { kind = "directory" }
			W.stats[DIR .. "/Ergoptia_2000-01-01.log"] = { kind = "file" }
		end, function(_, W)
			helpers.assert_eq(W.removed, paths({ "Ergoptia_2000-01-04.log" }))
		end)
	end)

	helpers.it("without a readable retention period dated logs stay and retired names go", function()
		for _, days in ipairs({ 0, -3, "14", false }) do
			sweep(function(W)
				W.days = days or nil
				W.entries = { file("Ergoptia_2000-01-01.log"), file("ErgoptiPlus_hotstrings.log") }
			end, function(_, W)
				helpers.assert_eq(W.removed, paths({ "ErgoptiPlus_hotstrings.log" }), "days " .. tostring(days))
			end)
		end
	end)

	helpers.it("one day of retention keeps yesterday and removes the day before", function()
		local yesterday, before = os.date("*t"), os.date("*t")
		yesterday.day, before.day = yesterday.day - 1, before.day - 2
		yesterday.hour, before.hour, yesterday.isdst, before.isdst = 12, 12, nil, nil
		local kept = "Ergoptia_" .. os.date("%Y-%m-%d", os.time(yesterday)) .. ".log"
		local gone = "Ergoptia_" .. os.date("%Y-%m-%d", os.time(before)) .. ".log"
		sweep(function(W) W.days = 1; W.entries = { file(kept), file(gone) } end, function(_, W)
			helpers.assert_eq(W.removed, paths({ gone }))
		end)
	end)

	helpers.it("retired_dated_name answers only for a dated log of a former name", function()
		World.run(function(Sink)
			for name, expected in pairs({
				["ErgoptiPlus_2030-01-01.log"] = true, ["ErgoptiPlus_errors_2030-01-01.log"] = true,
				["Ergoptia_2030-01-01.log"] = false, ["ErgoptiPlus_2030-13-01.log"] = false,
				["ErgoptiPlus_notes.log"] = false,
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
					helpers.assert_contains(W.stderr[1], DIR)
					helpers.assert_contains(W.stderr[1], "listing refused")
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
		local path = DIR .. "/ErgoptiPlus_hotstrings.log"
		for _, case in ipairs({ { { code = "EACCES" }, 1, "stat refused" }, { { code = "ENOENT" }, 0 },
			{ "raise", 1, "stat raised" } }) do
			sweep(function(W)
				W.entries, W.stats[path] = { file("ErgoptiPlus_hotstrings.log") }, case[1]
			end, function(_, W)
				helpers.assert_eq(#W.removed, 0)
				helpers.assert_eq(#W.stderr, case[2])
				if case[2] == 1 then
					helpers.assert_contains(W.stderr[1], path)
					helpers.assert_contains(W.stderr[1], case[3])
				end
			end)
		end
	end)

	helpers.it("a refused deletion is reported with the native reason and the sweep goes on", function()
		for _, case in ipairs({ { "remove_refused", "remove refused" }, { "remove_raises", "remove raised" } }) do
			sweep(function(W)
				W[case[1]] = true
				W.entries = { file("Ergoptia_2000-01-01.log"), file("Ergoptia_2000-01-02.log") }
			end, function(_, W)
				helpers.assert_eq(#W.removed, 2)
				helpers.assert_eq(#W.stderr, 2)
				helpers.assert_contains(W.stderr[1], "Ergoptia_2000-01-01.log")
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
