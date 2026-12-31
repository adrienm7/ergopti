--- tests/unit/metrics/engine/storage/ledger/test_exporter_refusals.lua

--- ==============================================================================
--- MODULE: Ledger Exporter Refusal Tests (Linux)
--- DESCRIPTION:
--- Refuses each write, flush and commit of an export in turn, as a full disk or
--- an unreachable share does: data.sql keeps a whole ledger, the refusal is
--- answered until a retry, and no row is lost or written twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")
local World = require("tests.support.metrics.mutation.ledger_world")

--- A ledger whose first file, with two rows, is in place.
local function published(body)
	World.with(function(world, exporter, lines)
		assert(exporter:prepare())
		World.add(world, 2)
		assert(World.run(exporter) == "idle")
		body(world, exporter, lines)
	end)
end

--- Every row of the store is in data.sql exactly once.
local function assert_each_row_once(world)
	local text = world.files[World.FILE]
	for _, row in ipairs(world.rows) do
		local _, found = text:gsub(row.sql, "")
		helpers.assert_eq(found, 1, row.sql)
	end
end

--- The exporter keeps the world's table of refusals: empty it in place.
local function allow(world)
	for key in pairs(world.fail) do world.fail[key] = nil end
end

--- After the refusal passed, a retry leaves a whole ledger.
local function recovers(world, exporter)
	allow(world)
	exporter:retry()
	helpers.assert_eq(exporter:status().failed, nil)
	helpers.assert_eq(World.run(exporter), "idle")
	assert_each_row_once(world)
end

helpers.describe("ledger export: a refusal met while a retry is starting", function()
	helpers.it("is still told, and ends with the next retry", function()
		World.with(function(world, exporter)
			local reason = "the regenerated ledger could not be flushed to disk"
			World.add(world, 2)
			assert(exporter:prepare())
			world.fail.sync = true
			helpers.assert_eq({ World.run(exporter) }, { "failed", reason })
			local write, met = world.fs.write, nil
			world.fs.write = function(...)
				world.fs.write = write
				met = { exporter:step() }
				return write(...)
			end
			exporter:retry()
			helpers.assert_eq(met, { "failed", reason })
			helpers.assert_eq(exporter:status().failed, reason)
			helpers.assert_eq({ exporter:step() }, { "failed", reason })
			recovers(world, exporter)
		end)
	end)
end)

helpers.describe("ledger export: a refused write on a published file", function()
	for _, case in ipairs({
		{ "a cut append", "short", "the ledger append was not completely written" },
		{ "a commit of the position", "commit", "the ledger cursor could not be committed" },
	}) do
		helpers.it("latches " .. case[1] .. " until a retry writes the file again", function()
			published(function(world, exporter)
				World.add(world, 1)
				world.fail[case[2]] = true
				helpers.assert_eq({ exporter:step() }, { "failed", case[3] })
				helpers.assert_eq({ exporter:step() }, { "failed", case[3] })
				helpers.assert_eq(exporter:status().failed, case[3])
				allow(world)
				exporter:retry()
				helpers.assert_eq(exporter:status().rebuilding, true)
				helpers.assert_eq(World.run(exporter), "idle")
				assert_each_row_once(world)
			end)
		end)
	end

	for _, case in ipairs({ { "a refused append", "append", "cannot append to " .. World.FILE },
		{ "a refused query", "query", "the export query was refused" } }) do
		helpers.it("answers " .. case[1] .. " and tries again at the next step", function()
			published(function(world, exporter)
				World.add(world, 1)
				world.fail[case[2]] = true
				helpers.assert_eq({ exporter:step() }, { "failed", case[3] })
				helpers.assert_eq(exporter:status().failed, nil)
				local exports = world.exports
				exporter:retry()
				helpers.assert_eq(exporter:status().rebuilding, false, "nothing was latched")
				helpers.assert_eq(world.exports, exports)
				allow(world)
				helpers.assert_eq(World.run(exporter), "idle")
				assert_each_row_once(world)
			end)
		end)
	end
end)

helpers.describe("ledger export: a published file that changes or cannot be read", function()
	helpers.it("latches an answer it cannot read, and frames none of it", function()
		published(function(world, exporter)
			local before = world.files[World.FILE]
			world.malformed = true
			local reason = "the export query returned a malformed row"
			helpers.assert_eq({ exporter:step() }, { "failed", reason })
			world.malformed = false
			World.add(world, 1)
			helpers.assert_eq({ exporter:step() }, { "failed", reason })
			helpers.assert_eq(world.files[World.FILE], before)
		end)
	end)

	helpers.it("writes a file again that something else changed, without appending to it", function()
		published(function(world, exporter, lines)
			World.add(world, 1)
			world.files[World.FILE] = world.files[World.FILE] .. "intruder\n"
			helpers.assert_eq(exporter:step(), "more")
			helpers.assert_eq(Isolated.count(lines, "info", "data.sql changed outside the exporter"), 1)
			helpers.assert_eq(World.run(exporter), "idle")
			assert_each_row_once(world)
			helpers.assert_true(world.files[World.FILE]:find("intruder", 1, true) == nil)
		end)
	end)

	helpers.it("latches when the file it must write again cannot be started", function()
		published(function(world, exporter)
			World.add(world, 1)
			world.files[World.FILE] = "foreign"
			world.fail.write = true
			local reason = "cannot start the ledger regeneration"
			helpers.assert_eq({ exporter:step() }, { "failed", reason })
			helpers.assert_eq(exporter:status().failed, reason)
		end)
	end)

	helpers.it("latches a rewrite asked for that cannot start, and a retry that cannot either", function()
		published(function(world, exporter)
			world.fail.write = true
			exporter:request_rebuild()
			local reason = "cannot start the ledger regeneration"
			helpers.assert_eq({ exporter:step() }, { "failed", reason })
			exporter:retry()
			helpers.assert_eq(exporter:status().failed, reason)
			recovers(world, exporter)
		end)
	end)

	helpers.it("starts the file again on a rewrite asked for", function()
		published(function(world, exporter, lines)
			exporter:request_rebuild()
			helpers.assert_eq(exporter:status().rebuilding, true)
			helpers.assert_eq(Isolated.count(lines, "info", "stored rows were rewritten"), 1)
			helpers.assert_eq(exporter:status().failed, nil)
		end)
	end)
end)

helpers.describe("ledger export: a refusal while the file is written again", function()
	--- A first export of more rows than one slice holds.
	local function regenerating(body)
		World.with(function(world, exporter, lines)
			world.Ledger.ROWS_PER_STEP = 2
			assert(exporter:prepare())
			World.add(world, 3)
			body(world, exporter, lines)
		end)
	end

	helpers.it("takes a full slice, then the rest, then publishes and records the position", function()
		regenerating(function(world, exporter, lines)
			helpers.assert_eq(exporter:step(), "more")
			helpers.assert_eq(exporter:status().cursor, 2)
			helpers.assert_eq(world.files[World.FILE], nil, "not published yet")
			helpers.assert_eq(exporter:step(), "more")
			helpers.assert_eq(exporter:step(), "idle")
			helpers.assert_eq(exporter:status().rebuilding, false)
			helpers.assert_eq(exporter:status().cursor, 3)
			helpers.assert_eq(world.meta[world.Ledger.META.size], tostring(#world.files[World.FILE]))
			helpers.assert_eq(world.meta[world.Ledger.META.date], "2026-11-05")
			helpers.assert_eq(Isolated.count(lines, "info",
				"regenerated (" .. #world.files[World.FILE] .. " byte(s))."), 1)
			assert_each_row_once(world)
		end)
	end)

	for _, case in ipairs({
		{ "a new file changed under it", function(world) world.files[World.REBUILD] = "x" end,
			"the ledger regeneration file changed under the exporter" },
		{ "a digest that stops", function(world) world.fail.update = true end,
			"the ledger regeneration could not be hashed" },
		{ "a cut append", function(world) world.fail.short = true end, "the ledger append was not completely written" },
	}) do
		helpers.it("latches " .. case[1] .. " and publishes nothing", function()
			regenerating(function(world, exporter)
				case[2](world)
				helpers.assert_eq({ exporter:step() }, { "failed", case[3] })
				helpers.assert_eq(exporter:status().failed, case[3])
				helpers.assert_eq(world.files[World.FILE], nil)
				recovers(world, exporter)
			end)
		end)
	end

	for _, case in ipairs({
		{ "a refused flush", "sync", "the regenerated ledger could not be flushed to disk" },
		{ "a refused rename", "rename", "cannot publish the regenerated ledger" },
		{ "a refused commit", "commit", "the ledger cursor could not be committed" },
	}) do
		helpers.it("latches " .. case[1] .. " at publication", function()
			regenerating(function(world, exporter)
				world.fail[case[2]] = true
				helpers.assert_eq({ World.run(exporter) }, { "failed", case[3] })
				helpers.assert_eq(exporter:status().failed, case[3])
				recovers(world, exporter)
			end)
		end)
	end

	helpers.it("appends no row to a file being flushed, then adds the later ones after it", function()
		regenerating(function(world, exporter)
			world.hold_sync = true
			helpers.assert_eq(exporter:step(), "more")
			helpers.assert_eq(exporter:step(), "more")
			local size = #world.files[World.REBUILD]
			World.add(world, 1)
			helpers.assert_eq(exporter:step(), "more")
			helpers.assert_eq(#world.files[World.REBUILD], size)
			world.hold_sync = false
			world.flushes[1][2](true)
			helpers.assert_eq(World.run(exporter), "idle")
			assert_each_row_once(world)
		end)
	end)
end)
