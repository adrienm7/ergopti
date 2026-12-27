--- tests/unit/metrics/ui/typing/test_projection_cache_identity.lua

--- ==============================================================================
--- MODULE: Typing Projection Cache Identity
--- DESCRIPTION:
--- Which cached projection may answer a request: only one certified by the same
--- past data, for the same dates and applications, without a day the store no
--- longer holds. A page is never told that it already has a history it lacks.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local PROJECTION = "metrics.ui.metrics_typing.projection"
local TODAY, YESTERDAY, OLD = "2026-10-20", "2026-10-19", "2026-10-01"
local PACER = { pause = function() end }

--- Loads fresh projections over a scripted store.
--- @param body function Receives open(today) and the world.
local function with_store(body)
	helpers.with_stub_scope({ PROJECTION, "core.logger.engine.logger", "core.timing.engine.paced_json",
		"metrics.engine.reader.sqlite_reader" }, function()
		local real = helpers.load_with_stubs("metrics.engine.reader.sqlite_reader")
		local world = { records = {}, encoded = {}, reads = {}, manifests = {}, days = {}, fingerprint = "one", count = 1 }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "info", "warn" }) do
			logger[level] = function(tag, message, ...)
				if tag == "metrics_typing.projection" then
					world.records[#world.records + 1] = level .. ": " .. string.format(message, ...)
				end
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		local Paced = require("core.timing.engine.paced_json")
		package.loaded["core.timing.engine.paced_json"] = { encode = function(value, pacer)
			world.encoded[#world.encoded + 1] = value
			return Paced.encode(value, pacer)
		end }
		local reader = {
			next_day = real.next_day, split_bounds = real.split_bounds, merge_ngrams = real.merge_ngrams,
			history_fingerprint_exact = true,
			fingerprint = function() return world.fingerprint, world.fingerprint == nil and "locked" or nil end,
			read_manifest = function(_, from)
				world.manifests[#world.manifests + 1] = from or "all"
				local fresh = {}
				for date, day in pairs(world.days) do if not from or date >= from or world.whole then fresh[date] = day end end
				return fresh, true
			end,
			read_ngrams = function(_, first, last, apps)
				world.reads[#world.reads + 1] = (first or "") .. ".." .. (last or "") .. ":" .. table.concat(apps or {}, "+")
				return { c = { a = { c = world.count, t = 0, e = 0, hs = 0, llm = 0, o = 0 } } }, true
			end,
			read_today_split = function() return {}, true end,
		}
		world.projection = helpers.load_with_stubs(PROJECTION)
		body(function(today) return world.projection.session(reader, "/db.sqlite", today or TODAY, PACER) end, world)
	end)
end

--- The records that start with a text, forgotten afterwards.
local function said(world, start)
	local found = {}
	for _, record in ipairs(world.records) do
		if record:sub(1, #start) == start then found[#found + 1] = record end
	end
	world.records = {}
	return found
end

helpers.describe("typing manifest cache", function()
	helpers.it("shows no day the store has lost, and encodes no past day twice", function()
		with_store(function(open, world)
			local past = { Editor = { chars = 5 } }
			world.days = { [YESTERDAY] = past, [TODAY] = { Editor = { chars = 1 } }, ["2026-12-31"] = { Editor = { chars = 9 } } }
			open().manifest()
			world.days = { [YESTERDAY] = past }
			world.encoded = {}
			local days, encoded = open().manifest()
			helpers.assert_eq(days, { [YESTERDAY] = past })
			helpers.assert_eq(Json.decode(encoded), { [YESTERDAY] = past })
			for _, value in ipairs(world.encoded) do helpers.assert_true(value ~= past, "a past day keeps its JSON") end
			helpers.assert_eq(world.manifests, { "all", TODAY })
			helpers.assert_eq(said(world, "debug"),
				{ "debug: Manifest reused through " .. YESTERDAY .. "; reading from " .. TODAY .. "." })
		end)
	end)

	helpers.it("sends a day as it was just read, even one it had kept", function()
		with_store(function(open, world)
			world.days, world.whole = { [YESTERDAY] = { Editor = { chars = 5 } } }, true
			open().manifest()
			world.days = { [YESTERDAY] = { Editor = { chars = 6 } } }
			local days, encoded = open().manifest()
			helpers.assert_eq(Json.decode(encoded), days)
		end)
	end)

	helpers.it("reads everything again after a reset", function()
		with_store(function(open, world)
			open().manifest()
			world.projection.reset()
			helpers.assert_contains(world.records[#world.records], "info: Cached typing projections dropped.")
			open().manifest()
			helpers.assert_eq(world.manifests, { "all", "all" })
		end)
	end)

	helpers.it("keeps nothing it could not certify, and says why once a session", function()
		with_store(function(open, world)
			world.fingerprint = nil
			local session = open()
			session.manifest()
			session.range(OLD)
			helpers.assert_eq(said(world, "warn"), { "warn: Past-data fingerprint through " .. YESTERDAY
				.. " unavailable (locked); cached projections are rebuilt." })
			open().manifest()
			helpers.assert_eq(world.manifests, { "all", "all" })
			world.records, world.fingerprint = {}, "one"
			open().manifest()
			helpers.assert_eq(said(world, "warn"), {})
		end)
	end)
end)

helpers.describe("typing history cache", function()
	helpers.it("tells apart applications and dates whose names run together", function()
		with_store(function(open, world)
			open().range(nil, nil, { "A", "BC" })
			open().range(nil, nil, { "AB", "C" })
			helpers.assert_eq(world.reads, { ".." .. YESTERDAY .. ":A+BC", ".." .. YESTERDAY .. ":AB+C" })
			world.projection.reset()
			world.reads = {}
			open().range(nil, OLD, { "open" })
			open().range(OLD)
			helpers.assert_eq(world.reads, { ".." .. OLD .. ":open", OLD .. ".." .. YESTERDAY .. ":" })
		end)
	end)

	helpers.it("gives a longer history a new serial, so that the page receives it", function()
		with_store(function(open)
			local first = Json.decode((open().range(OLD)))
			local held = Json.decode((open().range(OLD, nil, nil, first.historical_serial)))
			helpers.assert_eq(held.historical_reused, true)
			local longer = Json.decode((open("2026-10-21").range(OLD, nil, nil, first.historical_serial)))
			helpers.assert_nil(longer.historical_reused)
			helpers.assert_eq(longer.historical.c.a.c, 2)
			helpers.assert_true(longer.historical_serial ~= first.historical_serial)
		end)
	end)

	helpers.it("drops only the history it could no longer certify", function()
		with_store(function(open, world)
			open().range(OLD, nil, { "Mail" })
			open().range(OLD)
			world.fingerprint = nil
			open().range(OLD)
			world.fingerprint, world.reads = "one", {}
			open().range(OLD, nil, { "Mail" })
			helpers.assert_eq(world.reads, {}, "the other history is still certified")
			open().range(OLD)
			helpers.assert_eq(world.reads, { OLD .. ".." .. YESTERDAY .. ":" })
		end)
	end)

	helpers.it("says why a history was read from scratch", function()
		with_store(function(open, world)
			open().range(OLD)
			local scratch = "info: N-gram history projected from scratch through " .. YESTERDAY
			helpers.assert_eq(said(world, "info"), { scratch .. " (no cached projection)." })
			world.fingerprint = "two"
			open().range(OLD)
			helpers.assert_eq(said(world, "info"), { scratch .. " (past data changed)." })
		end)
	end)

	helpers.it("reads future rows from the first day asked for, and only when asked", function()
		with_store(function(open, world)
			open().range(TODAY)
			helpers.assert_eq(world.reads, {})
			open().range("2026-10-25")
			open().range("2026-10-25", "2026-10-30")
			open().range(TODAY, "2026-10-30")
			helpers.assert_eq(world.reads, { "2026-10-25..:", "2026-10-25..2026-10-30:", "2026-10-21..2026-10-30:" })
		end)
	end)
end)
