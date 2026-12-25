--- tests/unit/metrics/engine/aggregation/test_flush_every_family.lua

--- ==============================================================================
--- MODULE: Aggregate Flush Over Every Family
--- DESCRIPTION:
--- A row the database accepted must leave the batch, or the next flush adds it
--- to the totals a second time; a row it refused must stay, or it is lost. This
--- is pinned for every family of the batch at once, with the fallback finger
--- map and the media catalogue refusals of the same aggregator.
--- ==============================================================================

local helpers = require("tests.helpers")

local DAY = "2026-11-04"
local SEP = "\1"

local SLOTS = {
	"metrics.engine.aggregator.aggregator", "metrics.engine.aggregator.events",
	"metrics.engine.aggregator.core", "metrics.engine.aggregator.state",
	"metrics.engine.aggregator.physical", "metrics.engine.aggregator.sql",
	"core.logger.engine.logger", "core.timing.engine.timings", "core.fs.engine.paths",
	"metrics.engine.reader.export", "metrics.engine.journal.sqlite_writer",
}

--- Runs a body against a fresh aggregator.
--- @param prepare function|nil Replaces ports before the load.
--- @param body function Receives the aggregator, its state and the statements.
local function with_aggregator(prepare, body)
	helpers.with_fresh_modules(SLOTS, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["metrics.engine.reader.export"] = { init = function() end,
			get_native_app_category = function() return "Development" end }
		package.loaded["metrics.engine.journal.sqlite_writer"] = { get_db = function() return nil end }
		if prepare then prepare() end
		local aggregator = helpers.load_with_stubs("metrics.engine.aggregator.aggregator")
		aggregator.init({ device_id = "probe" })
		body(aggregator, require("metrics.engine.aggregator.state"))
	end)
end

--- A database answering `code` to every statement.
--- @param code number
--- @param seen table Receives each statement.
--- @return table db
local function database(code, seen)
	return {
		exec = function(_, sql) seen[#seen + 1] = sql; return code end,
		errmsg = function() return "refused" end,
	}
end

--- Puts one row in every family of the batch.
--- @param batch table
local function fill(batch)
	local function row(extra)
		local made = { date = DAY, app = "Editor", title = "T", hour = "09", slot = "09:00",
			layout = "en", token = "t", keycode = 4, bucket_ms = 1000, app_from = "A", app_to = "B" }
		for name, value in pairs(extra or {}) do made[name] = value end
		return made
	end
	local key = DAY .. SEP .. "Editor"
	for _, family in ipairs({ "app_day", "app_time", "app_buckets", "titles", "hourly",
		"hourly_min5", "layouts", "chars_class", "errors", "ergo", "bursts", "sessions",
		"switches_to", "system_day", "kc_ngram", "kc_hold" }) do
		batch[family][key] = row()
	end
	batch.ngram.ngram_chars[key .. SEP .. "a"] = { c = 1, td = 0, cd = 0, e = 0, esrc = {} }
	batch.sc_ngram.ngram_shortcuts[key .. SEP .. "s"] = row({ count = 1 })
end

helpers.describe("aggregate flush: each family leaves only when accepted", function()
	helpers.it("empties every family after the database accepts it", function()
		with_aggregator(nil, function(aggregator, state)
			fill(state.agg_batch)
			local seen = {}
			helpers.assert_eq(aggregator.flush(database(0, seen)), true)
			helpers.assert_eq(aggregator.has_pending_batch(), false, "no row stays to be counted twice")
			helpers.assert_true(#seen >= 18)
		end)
	end)

	helpers.it("keeps every family the database refuses", function()
		with_aggregator(nil, function(aggregator, state)
			fill(state.agg_batch)
			local families = {}
			for name, rows in pairs(state.agg_batch) do
				if next(rows) then families[#families + 1] = name end
			end
			helpers.assert_eq(aggregator.flush(database(1, {})), false)
			for _, name in ipairs(families) do
				helpers.assert_true(next(state.agg_batch[name]) ~= nil, name .. " is retried")
			end
		end)
	end)

	helpers.it("writes nothing without a database or a batch", function()
		with_aggregator(nil, function(aggregator, state)
			helpers.assert_eq(aggregator.flush(), nil)
			state.agg_batch = nil
			local seen = {}
			helpers.assert_eq(aggregator.flush(database(0, seen)), nil)
			helpers.assert_eq(#seen, 0)
		end)
	end)
end)

helpers.describe("aggregator: finger map and media catalogue", function()
	helpers.it("uses the same fingers when the key catalogue cannot be read", function()
		local shared
		with_aggregator(nil, function()
			shared = require("metrics.engine.aggregator.core").KC_TO_FINGER
		end)
		with_aggregator(function()
			package.loaded["core.fs.engine.paths"] = { shared = function() return nil end }
		end, function()
			local fallback = require("metrics.engine.aggregator.core").KC_TO_FINGER
			local count = 0
			for keycode, finger in pairs(shared) do
				count = count + 1
				helpers.assert_eq(fallback[keycode], finger, "keycode " .. keycode)
			end
			helpers.assert_true(count > 30)
		end)
	end)

	helpers.it("names a media catalogue that cannot be opened", function()
		with_aggregator(nil, function()
			local core = require("metrics.engine.aggregator.core")
			local real_open = io.open
			io.open = function() error("private detail") end
			local ok, problem = pcall(core.media_policy)
			io.open = real_open
			helpers.assert_eq(ok, false)
			helpers.assert_true(problem:find("Media catalogue acquisition failed", 1, true) ~= nil)
		end)
	end)

	helpers.it("starts a batch for the first event after it was dropped", function()
		with_aggregator(nil, function(aggregator, state)
			state.agg_batch = nil
			aggregator.walk_system_event({ action = "wifi_change", timestamp = DAY .. " 10:00:00" })
			helpers.assert_eq(state.agg_batch.system_day[DAY].wifi_changes, 1)
		end)
	end)

	helpers.it("settles a stream of a single key under its day", function()
		with_aggregator(nil, function(aggregator, state)
			aggregator.walk_typing({ app = "Editor", timestamp = DAY .. " 09:00:00.000",
				events = { { "a", 0, { kc = 4 } } } })
			helpers.assert_eq(aggregator.settle_contexts(), true)
			helpers.assert_eq(state.agg_batch.ngram.ngram_words[DAY .. SEP .. "Editor" .. SEP .. "a"].c, 1)
		end)
	end)
end)
