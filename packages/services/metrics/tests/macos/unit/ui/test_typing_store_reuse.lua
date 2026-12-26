--- tests/unit/metrics/ui/test_typing_store_reuse.lua

--- ==============================================================================
--- MODULE: Typing Snapshot and Projection Reuse
--- DESCRIPTION:
--- The saved publication the next open paints, and the histories the dashboard
--- keeps between requests: what is refused, what is named in the log, and what
--- is read again.
--- ==============================================================================

local helpers = require("tests.helpers")

local PAYLOAD = '{"manifest":{}}'
local OWNERS = {
	"core.fs.adapters.file_system", "core.logger.engine.logger",
	"metrics.ui.metrics_typing.snapshot", "metrics.ui.metrics_typing.projection",
}

--- Loads a fresh snapshot owner over a file system double.
local function with_snapshot(file_system, scenario)
	helpers.with_stub_scope(OWNERS, function()
		local warnings = {}
		local logger = helpers.make_logger_stub()
		logger.warn = function(_, template, ...) warnings[#warnings + 1] = string.format(template, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = file_system
		package.loaded["metrics.ui.metrics_typing.snapshot"] = nil
		scenario(require("metrics.ui.metrics_typing.snapshot"), warnings)
	end)
end

--- Runs a callback with os.getenv and io.open replaced, then restores them.
local function with_native(getenv, open, callback)
	local original_getenv, original_open = os.getenv, io.open
	os.getenv = getenv or original_getenv
	io.open = open or original_open
	local ok, err = xpcall(callback, debug.traceback)
	os.getenv, io.open = original_getenv, original_open
	if not ok then error(err, 0) end
end

helpers.describe("typing snapshot: where and why", function()
	for label, case in pairs({
		["no temporary directory variable"] = { value = nil, path = "/tmp/ergopti_metrics_typing_cache.json" },
		["a directory without a trailing slash"] = { value = "/var/t", path = "/var/t/ergopti_metrics_typing_cache.json" },
	}) do
		helpers.it("keeps the snapshot in a temporary folder with " .. label, function()
			with_native(function() return case.value end, nil, function()
				with_snapshot({}, function(snapshot) helpers.assert_eq(snapshot.PATH, case.path) end)
			end)
		end)
	end

	for category, read in pairs({
		read = function() return nil, "error" end,
		dependency = function() error("adapter missing") end,
	}) do
		helpers.it("warns once that the snapshot " .. category .. " failed", function()
			with_snapshot({ read_with_status = read }, function(snapshot, warnings)
				helpers.assert_nil(snapshot.load())
				helpers.assert_nil(snapshot.load())
				helpers.assert_eq(#warnings, 1)
				helpers.assert_true(warnings[1]:find("refused at " .. category .. ";", 1, true) ~= nil, warnings[1])
			end)
		end)
	end

	helpers.it("keeps the category the file system itself reports", function()
		with_snapshot({ read_with_status = function(_, report)
			report("lock")
			return nil, "error"
		end }, function(snapshot, warnings)
			helpers.assert_nil(snapshot.load())
			helpers.assert_eq(#warnings, 1)
			helpers.assert_true(warnings[1]:find("refused at lock;", 1, true) ~= nil, warnings[1])
		end)
	end)

	helpers.it("refuses a time no calendar can hold", function()
		with_snapshot({}, function(snapshot)
			local opened = 0
			with_native(nil, function() opened = opened + 1 end, function()
				helpers.assert_eq(snapshot.save(PAYLOAD, 1e300), false)
			end)
			helpers.assert_eq(opened, 0)
		end)
	end)

	helpers.it("names a write that returns nothing", function()
		with_snapshot({}, function(snapshot, warnings)
			local file = { write = function() return nil end, close = function() return true end }
			with_native(nil, function() return file end, function()
				helpers.assert_eq(snapshot.save(PAYLOAD, 1700000000), false)
			end)
			helpers.assert_true(warnings[1]:find("save refused at write;", 1, true) ~= nil, warnings[1])
		end)
	end)
end)

--- A reader that certifies its rows and counts the histories it reads.
local function reader(reads)
	return {
		history_fingerprint_exact = true,
		split_bounds = function(_, end_date)
			return { historical_end = end_date and end_date < "2026-09-09" and end_date or "2026-09-09" }
		end,
		fingerprint = function()
			if reads.uncertified then return nil, "busy" end
			return "same"
		end,
		next_day = function() return "2026-09-11" end,
		read_ngrams = function(_, start_date, through)
			reads[#reads + 1] = (start_date or "open") .. ".." .. through
			return { c = {} }, true
		end,
		merge_ngrams = function(into) return into end,
		read_today_split = function(_, _, end_date)
			reads.today_end = end_date == nil and "open" or end_date
			return {}, true
		end,
	}
end

local function with_session(scenario)
	helpers.with_stub_scope(OWNERS, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["metrics.ui.metrics_typing.projection"] = nil
		local projection = require("metrics.ui.metrics_typing.projection")
		local reads = {}
		scenario(projection.session(reader(reads), "/db", "2026-09-10"), reads, function(log)
			return projection.session(reader(log), "/db", "2026-09-10")
		end)
	end)
end

helpers.describe("typing projection: kept histories", function()
	helpers.it("treats a blank end date as no end date", function()
		with_session(function(session, reads)
			local payload, complete = session.range("", "", nil, nil)
			helpers.assert_eq(complete, true)
			helpers.assert_eq(reads[1], "open..2026-09-09", "history is read up to yesterday")
			helpers.assert_eq(reads.today_end, "open")
			helpers.assert_true(payload:find('"historical":', 1, true) ~= nil)
		end)
	end)

	helpers.it("keeps two views even when one is asked for twice in a row", function()
		with_session(function(session, reads)
			local function ask(start_date) session.range(start_date, nil, nil, nil) end
			ask("2026-09-01")
			ask("2026-09-02")
			ask("2026-09-02")
			ask("2026-09-01")
			helpers.assert_eq(reads, { "2026-09-01..2026-09-09", "2026-09-02..2026-09-09",
				today_end = "open" })
		end)
	end)

	helpers.it("forgets a view it re-read without a certificate", function()
		with_session(function(_, _, new_session)
			local reads = {}
			local function ask() new_session(reads).range("2026-09-01", nil, nil, nil) end
			ask()
			reads.uncertified = true
			ask()
			reads.uncertified = false
			ask()
			helpers.assert_eq(#reads, 3, "the older certified copy must not come back")
		end)
	end)

	helpers.it("drops the oldest view once a third is asked for", function()
		with_session(function(session, reads)
			local function ask(start_date) session.range(start_date, nil, nil, nil) end
			ask("2026-09-01")
			ask("2026-09-02")
			ask("2026-09-03")
			ask("2026-09-01")
			helpers.assert_eq(#reads, 4)
		end)
	end)
end)
