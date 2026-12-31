--- tests/unit/metrics/engine/reader/test_reader_history_bounds.lua

--- ==============================================================================
--- MODULE: The Days Of History A Paced Read Covers
--- DESCRIPTION:
--- A long history is read month by month between the first and the last day any
--- table holds. A table left out of those bounds loses its days without a word,
--- and a bound that could not be read must not pass for a complete history.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_reader = require("tests.support.metrics.reader_fixture")

local TABLES = {
	"agg_app_day", "agg_app_day_buckets", "agg_app_day_burst", "agg_app_day_session", "agg_app_day_chars_class",
	"agg_app_day_errors", "agg_app_day_ergo", "agg_app_day_layouts", "agg_app_day_kc_hold", "agg_app_day_titles",
	"agg_app_day_hourly", "agg_app_day_hourly_min5", "ngram_media_keys", "agg_app_day_media_hold",
	"agg_app_day_switches_to", "agg_system_day",
}

--- Reads a paced manifest over tables that hold { first, last } days.
--- @return table windows { { first, last } } read, boolean complete, string log
local function windows_of(held, options)
	options = options or {}
	local windows, lines, complete = {}, {}, nil
	with_reader({ refuse = options.refuse }, function(_, sql)
		local name = sql:match("^SELECT %(SELECT MIN%(date%) FROM ([%w_]+)%)")
		if name then return { { lo = (held[name] or {})[1], hi = (held[name] or {})[2] } } end
		if sql:find("^<manifest%.app_day:") then windows[#windows + 1] = { sql:match("'(.-)'.*'(.-)'") } end
		return {}
	end, function(reader)
		package.loaded["core.logger.engine.logger"].error = function(_, message, ...)
			lines[#lines + 1] = string.format(message, ...)
		end
		_, complete = reader.read_manifest("/db", options.first, options.last, { pause = function() end })
	end)
	return windows, complete, table.concat(lines, "\n")
end

helpers.describe("the history a paced read covers", function()
	for _, name in ipairs(TABLES) do
		helpers.it("holds the days of " .. name .. " alone", function()
			local windows, complete = windows_of({ [name] = { "2026-01-05", "2026-01-06" } })
			helpers.assert_eq({ windows, complete }, { { { "2026-01-05", "2026-01-06" } }, true })
		end)

		helpers.it("is not complete, and says so, when the days of " .. name .. " cannot be read", function()
			local _, complete, log = windows_of({}, { refuse = "FROM " .. name .. ")" })
			helpers.assert_eq(complete, false)
			helpers.assert_true(log:find("Query failed (" .. name .. "(bounds)): ", 1, true) ~= nil, log)
		end)
	end

	helpers.it("goes from the first day of any table to the last of any", function()
		local windows = windows_of({
			agg_app_day = { "2026-02-10", "2026-02-20" }, agg_app_day_burst = { "2026-02-05", "2026-02-15" },
			agg_app_day_ergo = { "2026-02-07", "2026-02-25" }, agg_system_day = { "2026-02-12", "2026-02-13" },
		})
		helpers.assert_eq(windows, { { "2026-02-05", "2026-02-25" } })
	end)

	helpers.it("is whole when the page sends both days empty", function()
		local held = { agg_app_day = { "2026-01-05", "2026-01-06" } }
		helpers.assert_eq((windows_of(held, { first = "", last = "" })), { { "2026-01-05", "2026-01-06" } })
	end)

	helpers.it("is empty and complete without a table that holds a day", function()
		helpers.assert_eq({ windows_of({}) }, { {}, true, "" })
	end)

	helpers.it("is empty and complete for a first day after it, even one no calendar has", function()
		helpers.assert_eq({ windows_of({ agg_app_day = { "2026-01-05", "2026-01-06" } }, { first = "2026-02-30" }) },
			{ {}, true, "" })
	end)

	helpers.it("reaches the last day a calendar can hold", function()
		local last = "9999-12-31"
		helpers.assert_eq({ windows_of({ agg_app_day = { last, last } }) }, { { { last, last } }, true, "" })
	end)

	helpers.it("is refused, and the log says why, when a stored day does not exist", function()
		helpers.assert_eq({ windows_of({ agg_app_day = { "2026-02-30", "2026-03-10" } }) },
			{ {}, false, "Cannot read manifest history: invalid date bound." })
	end)
end)
