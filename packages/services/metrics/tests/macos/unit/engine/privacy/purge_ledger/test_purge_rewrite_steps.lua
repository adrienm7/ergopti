--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_rewrite_steps.lua

--- ==============================================================================
--- MODULE: What The Rewrite Of data.sql Publishes, Refuses And Starts Again
--- DESCRIPTION:
--- What stays keeps its exact bytes; what arrives meanwhile gives the file one
--- pass over everything would give, with nothing of an earlier try in it; and a
--- refused file operation ends the rewrite instead of publishing half of it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rewrite = require("metrics.engine.journal.purge_rewrite")

local PURGE = { ts = "2030-01-01 10:00:00.000", utc = "2030-01-01 10:00:00.000" }
local OLD, LATER, NEWEST = "2029-01-01 10:00:00.000", "2031-01-01 10:00:00.000", "2032-01-01 10:00:00.000"
local HEADER = "-- ergopti metrics — device d — schema_version 2\nPRAGMA foreign_keys = OFF;\n"
local ROLLOVER = "\n-- === day rollover 2031-01-01 -> 2031-01-02 ===\n"
local LIMIT = 500

local function typed(ts, text)
	return string.format("INSERT OR IGNORE INTO events_typing (device_id, id, ts, text, utc_offset_min) VALUES "
		.. "('d', 1, '%s', '%s', 0);", ts, text)
end

local function tombstone(ts)
	return string.format("INSERT OR IGNORE INTO events_system (device_id, id, ts, action, metadata_json, "
		.. "utc_offset_min) VALUES ('d', 2, '%s', 'metrics_purge', '{\"utc\":\"%s\"}', 0);", ts, ts)
end

--- One committed batch, under its header when it has a position.
local function batch(row, to)
	local header = to and string.format("-- === ingest batch 2031-01-01 11:00:00.000 (offset 0 -> %d, 1 entry(ies)) ===", to)
	return "\n" .. (header and header .. "\n" or "") .. "BEGIN TRANSACTION;\n" .. row .. "\nCOMMIT;\n"
end

--- A ledger in memory and the rewrite over it.
--- @param options table|nil { purges, budget_ms }
--- @return table world { source, stage, published, refuse = { read, write, publish }, busy, wait }
local function open(source, options)
	options = options or {}
	local world = { source = source, stage = "", refuse = {}, reads = 0 }
	local clock = 0
	local files = {}
	function files.read(offset, count)
		world.reads = world.reads + 1
		if world.refuse.read == world.reads then return nil end
		return world.source:sub(offset + 1, offset + count)
	end
	function files.write(offset, text)
		if world.refuse.write and text:find(world.refuse.write, 1, true) then return false end
		helpers.assert_true(offset <= #world.stage, "a hole in the stage")
		world.stage = world.stage:sub(1, offset) .. text .. world.stage:sub(offset + #text + 1)
		return true
	end
	function files.discard() world.stage = "" end
	function files.publish(source_size, stage_size)
		if world.refuse.publish then return "failed", "read-only folder" end
		if world.wait or source_size ~= #world.source then return "wait" end
		helpers.assert_eq(stage_size, #world.stage, "bytes of an earlier try stay after the end")
		world.published = world.stage
		return "done"
	end
	local ports = { files = files, purges = options.purges or { PURGE }, budget_ms = options.budget_ms or math.huge,
		is_idle = function() return not world.busy end, now_ms = function() clock = clock + 1 return clock end }
	local rewrite = Rewrite.new(ports)
	world.ports = ports
	--- Steps until the rewrite answers something else than "more".
	function world.run()
		for count = 1, LIMIT do
			local status, reason = rewrite.step()
			if status ~= "more" then return status, reason, count end
		end
		error("the rewrite never ends")
	end
	return world
end

--- @return string published What one pass over the whole source gives.
local function rewritten(source, options)
	local world = open(source, options)
	helpers.assert_eq((world.run()), "done")
	return world.published
end

helpers.describe("the ledger a purge publishes", function()
	helpers.it("keeps the exact bytes of all that stays", function()
		local pieces = { { HEADER, true }, { batch(typed(OLD, "gone"), 4), false }, { batch(typed(LATER, "kept"), 9), true },
			{ "-- a note\n", true }, { batch(typed(LATER, "without header")), true }, { ROLLOVER, true },
			{ "\n" .. typed(LATER, "alone") .. "\n", true }, { "\n" .. typed(OLD, "alone") .. "\n", false },
			{ batch(typed(NEWEST, "last"), 12), true } }
		local source, expected = "", ""
		for _, piece in ipairs(pieces) do
			source = source .. piece[1]
			if piece[2] then expected = expected .. piece[1] end
		end
		for _, budget in ipairs({ 1, math.huge }) do
			helpers.assert_eq(rewritten(source, { budget_ms = budget }), expected)
		end
	end)

	helpers.it("obeys the newest tombstone the file itself holds", function()
		local source = HEADER .. batch(typed(OLD, "gone"), 4) .. batch(tombstone(PURGE.ts), 9)
			.. batch(typed(LATER, "gone too"), 12) .. batch(tombstone(NEWEST), 20)
		helpers.assert_eq(rewritten(source, { purges = {} }), HEADER .. batch(tombstone(NEWEST), 20))
	end)

	helpers.it("spreads its work over slices of its budget", function()
		local source = HEADER .. batch(typed(OLD, "gone"), 4) .. batch(typed(LATER, "kept"), 9)
		local _, _, whole = open(source).run()
		local _, _, sliced = open(source, { budget_ms = 1 }).run()
		helpers.assert_true(sliced > whole + 6, "slices: " .. sliced .. ", against " .. whole)
	end)
end)

helpers.describe("what is appended while the ledger is rewritten", function()
	local source = HEADER .. batch(typed(OLD, "gone"), 4) .. batch(typed(LATER, "kept"), 9)
	local unfinished = "\n-- === ingest batch 2031-01-01 12:00:00.000 (offset 9 -> 20, 1 entry(ies)) ===\nBEGIN TRANSACTION;\n"
	local old_row = typed(OLD, "a long purged text the writer had not finished")
	local kept_row = typed(NEWEST, "a later text the writer had not finished")
	for name, case in pairs({
		["a later batch"] = { source, batch(typed(NEWEST, "more"), 20) },
		["a day rollover"] = { source, ROLLOVER },
		["a purge of what was kept"] = { source, batch(tombstone(NEWEST), 20) },
		["the end of a purged row"] = { source .. unfinished .. old_row:sub(1, -9), old_row:sub(-8) .. "\nCOMMIT;\n" },
		["the end of a later row"] = { source .. unfinished .. kept_row:sub(1, -9), kept_row:sub(-8) .. "\nCOMMIT;\n" },
		["one more row of an open batch"] = { source .. unfinished .. typed(LATER, "first"), "\n" .. kept_row .. "\nCOMMIT;\n" },
	}) do
		helpers.it("gives the file of one pass over everything: " .. name, function()
			local world = open(case[1])
			world.wait = true
			helpers.assert_eq((world.run()), "wait")
			world.wait, world.source = false, world.source .. case[2]
			local status = "wait"
			for _ = 1, LIMIT do
				if status ~= "wait" then break end
				status = world.run()
			end
			helpers.assert_eq(status, "done")
			-- A shorter ending is followed by blank lines: they are no content
			helpers.assert_eq((world.published:gsub("\n+$", "\n")), rewritten(case[1] .. case[2]))
		end)
	end

	helpers.it("waits while the writer is busy, with something to erase or not", function()
		for _, given in ipairs({ { source, "done" }, { HEADER .. batch(typed(LATER, "kept"), 9), "unchanged" } }) do
			local world = open(given[1])
			world.busy = true
			helpers.assert_eq((world.run()), "wait")
			helpers.assert_nil(world.published)
			world.busy = false
			helpers.assert_eq((world.run()), given[2])
		end
	end)
end)

helpers.describe("a refused file operation", function()
	local source = HEADER .. batch(typed(OLD, "gone"), 4) .. batch(typed(LATER, "kept"), 9) .. ROLLOVER

	helpers.it("ends the rewrite with its reason and publishes nothing", function()
		for _, case in ipairs({
			{ { write = "PRAGMA" }, "stage could not be written" }, { { write = "day rollover" }, "stage could not be written" },
			{ { publish = true }, "read-only folder" }, { { read = 1 }, "ledger could not be read" },
			{ { read = 3 }, "ledger could not be read" },
		}) do
			local world = open(source)
			world.refuse = case[1]
			local status, reason = world.run()
			helpers.assert_eq(status, "failed")
			helpers.assert_true(tostring(reason):find(case[2], 1, true) ~= nil, tostring(reason))
			helpers.assert_nil(world.published)
		end
	end)
end)

helpers.describe("reading only the tombstones of a ledger", function()
	local source = HEADER .. batch(typed(OLD, "metrics_purge"), 4) .. batch(tombstone(PURGE.ts), 9)
		.. batch(typed(LATER, "'metrics_purge'"), 12) .. batch(tombstone(NEWEST), 20)

	--- @return string status, table|nil purges, integer steps
	local function read(world)
		local reader = Rewrite.tombstones(world.ports)
		for count = 1, LIMIT do
			local status, purges = reader.step()
			if status ~= "more" then return status, purges, count end
		end
		error("the reader never ends")
	end

	helpers.it("gives them all, in slices of the budget", function()
		local expected = { { ts = PURGE.ts, utc = PURGE.ts, utc_offset_min = 0 }, { ts = NEWEST, utc = NEWEST, utc_offset_min = 0 } }
		local status, purges, steps = read(open(source))
		helpers.assert_eq({ status, purges, steps }, { "done", expected, 1 })
		status, purges, steps = read(open(source, { budget_ms = 1 }))
		helpers.assert_eq({ status, purges }, { "done", expected })
		helpers.assert_true(steps > 6, "slices: " .. steps)
	end)

	helpers.it("fails when the ledger cannot be read, rather than find none", function()
		local world = open(source)
		world.refuse.read = 1
		helpers.assert_eq({ read(world) }, { "failed", nil, 1 })
	end)
end)
