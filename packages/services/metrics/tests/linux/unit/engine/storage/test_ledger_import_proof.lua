--- tests/unit/metrics/engine/storage/test_ledger_import_proof.lua

--- ==============================================================================
--- MODULE: Proving The Part Of A Ledger Already Imported
--- DESCRIPTION:
--- A sync tool touches files without changing them, a watermark can move while a
--- proof is under way, and a read can fail in its middle. These cases state when
--- a ledger is read again from its start and when it is left alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local World = require("tests.support.metrics.engine.storage.import_world")
if not World.available then return end

local Import = require("metrics.engine.ledger_import")
local Digest = require("core.network.engine.openssl_digest")

local OTHER, row, batch = World.OTHER, World.row, World.batch
local LEDGER = World.ROOT .. "/" .. OTHER .. "/data.sql"

local function caught_up(options)
	local world = World.new(options)
	world.disk.add_device(OTHER)
	world.disk.ledger(OTHER, World.HEADER .. batch(row(1)) .. batch(row(2)))
	world.drain()
	world.disk.reads = {}
	return world
end

local function replays(world)
	local found = 0
	for _, line in ipairs(world.infos) do
		if line:find("replaying from byte 0", 1, true) then found = found + 1 end
	end
	return found
end

--- Runs a body while a ledger is proved a hundred bytes a step.
local function in_slices(body)
	local saved = Import.VERIFY_BYTES_PER_STEP
	Import.VERIFY_BYTES_PER_STEP = 100
	local ok, reason = xpcall(body, debug.traceback)
	Import.VERIFY_BYTES_PER_STEP = saved
	if not ok then error(reason, 0) end
end

helpers.describe("Proving an imported prefix", function()
	it("proves a touched ledger once, without replaying it", function()
		local world = caught_up()
		world.disk.put(LEDGER, world.disk.files[LEDGER])
		helpers.assert_eq(world.step(), "idle")
		helpers.assert_eq(#world.disk.reads, 1)
		helpers.assert_eq(world.step(), "idle")
		helpers.assert_eq(#world.disk.reads, 1, "a proved file is not read again")
		helpers.assert_eq(replays(world), 0)
		helpers.assert_eq(#world.debugs, 1, "nothing was applied again")
	end)

	it("starts over when the stored digest moves during the proof", function()
		local world = caught_up()
		world.disk.put(LEDGER, world.disk.files[LEDGER])
		in_slices(function()
			helpers.assert_eq(world.step(), "more")
			assert(World.sqlite(world.db, "UPDATE devices SET imported_data_sql_sha256='" .. string.rep("a", 64) .. "';"))
			world.drain()
		end)
		helpers.assert_eq(replays(world), 1)
		helpers.assert_eq(world.watermark(), world.expected())
	end)

	it("starts over when the stored offset moves during the proof", function()
		local world = caught_up()
		world.disk.put(LEDGER, world.disk.files[LEDGER])
		local shorter = #(World.HEADER .. batch(row(1)))
		in_slices(function()
			helpers.assert_eq(world.step(), "more")
			assert(World.sqlite(world.db, "UPDATE devices SET imported_data_sql_size=" .. shorter
				.. ", imported_data_sql_sha256='" .. Digest.sha256(world.disk.files[LEDGER]:sub(1, shorter)) .. "';"))
			world.disk.reads = {}
			world.drain()
		end)
		helpers.assert_eq(world.disk.reads[1].offset, 0)
		helpers.assert_eq(replays(world), 0)
		helpers.assert_eq(world.watermark(), world.expected())
	end)

	it("starts over when only the stored size moves during the proof", function()
		local world = caught_up()
		world.disk.put(LEDGER, world.disk.files[LEDGER])
		local shorter = #(World.HEADER .. batch(row(1)))
		in_slices(function()
			helpers.assert_eq(world.step(), "more")
			assert(World.sqlite(world.db, "UPDATE devices SET imported_data_sql_size=" .. shorter .. ";"))
			world.drain()
		end)
		helpers.assert_eq(replays(world), 1)
		helpers.assert_eq(world.watermark(), world.expected())
	end)

	it("starts the proof over after a failed read", function()
		local world = caught_up()
		world.disk.put(LEDGER, world.disk.files[LEDGER])
		in_slices(function()
			helpers.assert_eq(world.step(), "more")
			world.disk.fail.range = function() return nil end
			helpers.assert_eq(world.step(), "idle")
			world.disk.fail.range, world.disk.reads = nil, {}
			helpers.assert_eq(world.step(), "more")
			helpers.assert_eq(world.disk.reads[1].offset, 0)
		end)
	end)
end)

helpers.describe("Proving an imported prefix, continued", function()
	it("reads nothing before replaying over a digest of the wrong length", function()
		local hex = string.rep("a", 64)
		for _, stored in ipairs({ "z" .. hex, hex .. "z" }) do
			local world = caught_up()
			assert(World.sqlite(world.db, "UPDATE devices SET imported_data_sql_sha256='" .. stored .. "';"))
			world.disk.put(LEDGER, world.disk.files[LEDGER])
			local size = #world.disk.files[LEDGER]
			world.drain()
			helpers.assert_eq(replays(world), 1)
			local total = 0
			for _, read in ipairs(world.disk.reads) do total = total + read.length end
			helpers.assert_eq(total, size, "the file is read once, by the replay")
		end
	end)
end)

helpers.describe("Proving an imported prefix after the store went back in time", function()
	local function put_back(world, watermark)
		local size, digest = watermark:match("^(%d+) (%x+)$")
		assert(World.sqlite(world.db, "UPDATE devices SET imported_data_sql_size=" .. size
			.. ", imported_data_sql_sha256='" .. digest .. "';"))
	end

	it("trusts no finished proof: the bytes of the file are read again", function()
		local world = caught_up()
		local older = world.watermark()
		world.disk.append(OTHER, batch(row(3)))
		world.drain()
		put_back(world, older)
		-- Rewritten at the same length, on a file system too coarse to date it
		world.disk.files[LEDGER] = World.HEADER .. batch(row(7)) .. batch(row(8)) .. batch(row(9))
		world.drain()
		helpers.assert_eq(replays(world), 1)
		helpers.assert_eq(world.ids(), "1,2,3,7,8,9")
		helpers.assert_eq(world.watermark(), world.expected())
	end)

	it("goes on with no proof begun before a replay", function()
		local world = caught_up()
		local right = world.watermark()
		world.disk.put(LEDGER, world.disk.files[LEDGER])
		in_slices(function()
			helpers.assert_eq(world.step(), "more")
			put_back(world, #world.disk.files[LEDGER] .. " abc")
			world.fail.exec = "INSERT OR IGNORE INTO events_system"
			helpers.assert_eq(world.step(), "idle")
			helpers.assert_eq(replays(world), 1)
			world.fail.exec, world.disk.reads = nil, {}
			put_back(world, right)
			helpers.assert_eq(world.step(), "more")
			helpers.assert_eq(world.disk.reads[1].offset, 0)
		end)
	end)
end)

helpers.describe("Reading the edges of a ledger", function()
	it("keeps the last column of a table whose definition ends with it", function()
		local columns = Import.raw_columns("CREATE TABLE IF NOT EXISTS events_b (\n  device_id TEXT,\n  id INTEGER,\n  last TEXT\n);")
		helpers.assert_eq(columns.events_b.last, true)
	end)

	it("says which schema it cannot work from", function()
		for schema, why in pairs({
			[""] = "names no raw table",
			["CREATE TABLE IF NOT EXISTS events_b (\n  id INTEGER\n);"] = "a raw table without device_id and id: events_b",
		}) do
			local ok, reason = pcall(Import.raw_columns, schema)
			helpers.assert_eq(ok, false)
			helpers.assert_true(reason:find(why, 1, true) ~= nil, reason)
		end
	end)

	it("ends a comment at its own line break, however short it is", function()
		local text = "--\n\nCOMMIT;\n"
		helpers.assert_eq(Import.last_complete_batch(text), #text)
	end)

	it("refuses a last stray character and a concatenation of no literal", function()
		local columns = { events_a = { device_id = true, id = true, body = true } }
		helpers.assert_nil((Import.admit("COMMIT;x", "d", columns)))
		helpers.assert_nil((Import.admit(
			"INSERT OR IGNORE INTO events_a (device_id, id, body) VALUES ('d', 1, 'a'||xy');", "d", columns)))
	end)

	it("never reads past the end while it widens a batch that barely misses the step", function()
		local world = caught_up()
		local added = batch(row(3), row(4))
		world.disk.append(OTHER, added)
		local size = #world.disk.files[LEDGER]
		local saved = Import.IMPORT_BYTES_PER_STEP
		Import.IMPORT_BYTES_PER_STEP = #added - 5
		local ok, reason = pcall(world.drain)
		Import.IMPORT_BYTES_PER_STEP = saved
		assert(ok, reason)
		helpers.assert_eq(world.ids(), "1,2,3,4")
		for _, read in ipairs(world.disk.reads) do helpers.assert_true(read.offset + read.length <= size) end
		helpers.assert_eq(world.watermark(), world.expected())
	end)

	it("says why even a one-byte ledger is left out", function()
		local world = World.new()
		world.disk.add_device(OTHER, { os = '"beos"' })
		world.disk.ledger(OTHER, "x")
		world.step()
		helpers.assert_eq(#world.warnings, 1)
	end)

	it("logs under the importer's own tag", function()
		local world = World.new()
		world.disk.add_device(OTHER)
		world.disk.ledger(OTHER, World.HEADER .. batch("DELETE FROM meta;"))
		world.step()
		helpers.assert_eq(world.tags[1], "keystats.ledger_import")
	end)

	it("rebuilds devices in name order, whatever order the folder lists them in", function()
		local world = World.new()
		for _, id in ipairs({ "d01", "d04", "d02", "d03" }) do
			world.disk.add_device(id)
			world.disk.ledger(id, World.HEADER .. batch(row(1, id)))
		end
		local _, rebuilt = world.step()
		helpers.assert_eq(table.concat(rebuilt, ","), "d01,d02,d03,d04")
	end)
end)
