--- tests/unit/metrics/engine/storage/ledger/test_purge_rewrite_file.lua

--- ==============================================================================
--- MODULE: A Purge Erases The Text From data.sql
--- DESCRIPTION:
--- After a purge the exporter replaces this device's file: nothing the purge
--- erased stays in it or beside it, rows written since are all there, a stop or a
--- refused replacement is finished later, and another device reading the file
--- imports nothing twice. A real store, real files and the real importer run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Ledger = require("metrics.engine.ledger")
local Queries = require("metrics.engine.queries")
local Store = require("tests.support.metrics.ledger_store")
local Import = require("metrics.engine.ledger_import")

local DEVICE = Store.DEVICE
local OTHER = "0b6f4c1e-3a2d-4f5b-9c8e-1d2e3f4a5b6c"
local MARKER = "second line"
local AFTER = "zorglub-after"
local PURGED_AT, LATER = "2026-11-06 12:00:00.000", "2026-11-06 13:00:00.000"

local function shared(relative)
	local handle = assert(io.open(assert(require("core.fs.engine.paths").shared(relative)), "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- A store with the purge triggers, one row of every family and an exported file.
local function exported()
	local dir = Store.temp_dir()
	local db = dir .. "/metrics.sqlite"
	local store = Store.new_store(db)
	assert(Store.sqlite(db, shared("metrics/data/db/media_schema.sql") .. "\n" .. shared("metrics/data/db/purge_schema.sql")))
	local last = Store.insert_rows(db, 1, "2026-11-06")
	local ledger = Store.make_ledger(dir, store)
	assert(ledger:prepare())
	Store.run_to_idle(ledger)
	helpers.assert_true(Store.read(ledger.path):find(MARKER, 1, true) ~= nil, "the text is exported before the purge")
	return { dir = dir, db = db, store = store, ledger = ledger, last = last }
end

local function system_row(world, id, ts, action, device)
	assert(Store.sqlite(world.db, Queries.render("events.system", "cli_json", { device_id = device or DEVICE, id = id,
		ts = ts, date = ts:sub(1, 10), action = action,
		metadata_json = action == "metrics_purge" and Json.encode({ utc = ts }) or "{}" })))
end

--- A purge, then the rewrite the daemon asks for as soon as it applies one.
local function purge(world, device)
	world.last = world.last + 1
	system_row(world, world.last, PURGED_AT, "metrics_purge", device)
	if world.ledger then world.ledger:request_rebuild() end
end

local function type_after(world)
	world.last = world.last + 1
	system_row(world, world.last, LATER, AFTER)
end

local function present(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

local function occurrences(text, needle)
	local count, from = 0, 1
	while true do
		local at = text:find(needle, from, true)
		if not at then return count end
		count, from = count + 1, at + 1
	end
end

--- Nothing erased stays in the file or beside it, and what came after is there once.
local function assert_erased(world)
	local text = Store.read(world.ledger.path)
	helpers.assert_nil(text:find(MARKER, 1, true), "the purged text is still in data.sql")
	helpers.assert_nil((present(world.ledger.rebuild_path) or ""):find(MARKER, 1, true), "a temporary keeps the old text")
	helpers.assert_eq(occurrences(text, AFTER), 1, "the row written since the purge")
	helpers.assert_eq(occurrences(text, "'metrics_purge'"), 1, "the newest tombstone alone")
end

helpers.describe("data.sql after a purge", function()
	for label, device in pairs({ ["asked here"] = DEVICE, ["asked on another device"] = OTHER }) do
		helpers.it("holds nothing the purge erased when the purge was " .. label, function()
			local world = exported()
			purge(world, device)
			type_after(world)
			Store.run_to_idle(world.ledger)
			local text = Store.read(world.ledger.path)
			helpers.assert_nil(text:find(MARKER, 1, true), "the purged text is still in data.sql")
			helpers.assert_eq(occurrences(text, AFTER), 1)
			helpers.assert_eq(occurrences(text, "'metrics_purge'"), device == DEVICE and 1 or 0)
		end)
	end

	helpers.it("keeps the newest of two tombstones alone", function()
		local world = exported()
		purge(world)
		Store.run_to_idle(world.ledger)
		purge(world)
		type_after(world)
		Store.run_to_idle(world.ledger)
		assert_erased(world)
	end)
end)

helpers.describe("data.sql a purge replaced, told to the safety copy", function()
	--- An exporter that records what the safety copy would be given.
	local function watched(world)
		local seen = { told = 0, answer = true }
		seen.ledger = Store.make_ledger(world.dir, world.store, nil, nil, function()
			seen.told = seen.told + 1
			seen.purged_text = Store.read(seen.ledger.path):find(MARKER, 1, true) ~= nil
			return seen.answer
		end)
		assert(seen.ledger:prepare())
		world.ledger = seen.ledger
		return seen
	end

	helpers.it("is told once the file holds none of it, and for nothing else", function()
		local world = exported()
		local seen = watched(world)
		type_after(world)
		seen.ledger:request_rebuild()
		Store.run_to_idle(seen.ledger)
		helpers.assert_eq(seen.told, 0, "a rewrite without a purge")
		purge(world)
		Store.run_to_idle(seen.ledger)
		helpers.assert_eq({ seen.told, seen.purged_text }, { 1, false })
		seen.ledger:request_rebuild()
		Store.run_to_idle(seen.ledger)
		helpers.assert_eq(seen.told, 1, "the same purge is told once")
	end)

	helpers.it("answers that the replacement is unfinished while the copy cannot record it", function()
		local world = exported()
		local seen = watched(world)
		seen.answer = false
		purge(world)
		local status
		for _ = 1, 20 do
			status = seen.ledger:step()
			if status ~= "more" then break end
			require("luv").run("once")
		end
		helpers.assert_eq(status, "failed")
		seen.answer = true
		seen.ledger:retry()
		Store.run_to_idle(seen.ledger)
		helpers.assert_eq(seen.told, 2, "told again until it is recorded")
	end)
end)

helpers.describe("data.sql a purge could not replace at once", function()
	helpers.it("finishes at the next start whatever step the daemon stopped after", function()
		for cut = 0, 5 do
			local world = exported()
			purge(world)
			type_after(world)
			for _ = 1, cut do
				world.ledger:step()
				require("luv").run("once")
			end
			local again = Store.make_ledger(world.dir, world.store)
			assert(again:prepare())
			Store.run_to_idle(again)
			world.ledger = again
			assert_erased(world)
		end
	end)

	helpers.it("keeps the rows written while the file is being replaced", function()
		local world = exported()
		purge(world)
		world.ledger:step()
		type_after(world)
		Store.run_to_idle(world.ledger)
		assert_erased(world)
	end)

	helpers.it("answers that the replacement was refused, and makes it at the next start", function()
		local world = exported()
		local ports = Ledger.native_ports()
		ports.rename = function() return false end
		local stuck = Store.make_ledger(world.dir, world.store, nil, ports)
		assert(stuck:prepare())
		world.ledger = stuck
		purge(world)
		type_after(world)
		local status
		for _ = 1, 20 do
			status = stuck:step()
			if status == "failed" then break end
			require("luv").run("once")
		end
		helpers.assert_eq(status, "failed")
		helpers.assert_nil((present(stuck.rebuild_path) or ""):find(MARKER, 1, true), "the temporary keeps the old text")
		local again = Store.make_ledger(world.dir, world.store)
		assert(again:prepare())
		Store.run_to_idle(again)
		world.ledger = again
		assert_erased(world)
	end)

	helpers.it("rewrites once a file written before purges were erased from it", function()
		local world = exported()
		purge(world)
		type_after(world)
		assert(Store.sqlite(world.db, "DELETE FROM meta WHERE key='linux_ledger_purges';"))
		world.ledger = nil
		local renames = 0
		local ports = Ledger.native_ports()
		local rename = ports.rename
		ports.rename = function(a, b) renames = renames + 1 return rename(a, b) end
		for _ = 1, 2 do
			local ledger = Store.make_ledger(world.dir, world.store, nil, ports)
			assert(ledger:prepare())
			Store.run_to_idle(ledger)
			world.ledger = ledger
		end
		helpers.assert_eq(renames, 1)
		assert_erased(world)
	end)
end)

helpers.describe("data.sql beside a store that lost it", function()
	for label, lose in pairs({
		["is new"] = function(world)
			os.remove(world.db)
			world.store = Store.new_store(world.db)
		end,
		["cannot be read"] = function(world)
			local file = assert(io.open(world.db, "wb"))
			assert(file:write("not a database") and file:close())
		end,
	}) do
		helpers.it("is never replaced when the store " .. label, function()
			local world = exported()
			local before = Store.read(world.ledger.path)
			lose(world)
			local ledger = Store.make_ledger(world.dir, world.store)
			helpers.assert_eq((ledger:prepare()), false)
			ledger:step()
			require("luv").run("nowait")
			helpers.assert_eq(Store.read(world.ledger.path), before)
		end)
	end

	helpers.it("is completed when a stop fell between its first replacement and the record", function()
		local world = exported()
		assert(Store.sqlite(world.db, "DELETE FROM meta WHERE key LIKE 'linux_ledger_%';"))
		local ledger = Store.make_ledger(world.dir, world.store)
		helpers.assert_eq(ledger:prepare(), true)
		Store.run_to_idle(ledger)
		helpers.assert_true(Store.read(ledger.path):find(MARKER, 1, true) ~= nil)
	end)
end)

--- Another device that reads the first one's file.
local function reader(world)
	local db = Store.temp_dir() .. "/reader.sqlite"
	local store = Store.new_store(db)
	assert(Store.sqlite(db, shared("metrics/data/db/media_schema.sql") .. "\n" .. shared("metrics/data/db/purge_schema.sql")))
	local file = assert(io.open(world.dir .. "/metrics/by_device/" .. DEVICE .. "/device.json", "wb"))
	assert(file:write(Json.encode({ device_id = DEVICE, name = "host", os = "linux", os_version = "",
		host_signature = "machine", created_at = Store.TS, schema_version = 1 })))
	file:close()
	local failures = {}
	local function note(_, format) failures[#failures + 1] = format end
	local importer = Import.new({ metrics_dir = world.dir .. "/metrics", local_device_id = OTHER,
		schema = Store.schema_sql(), store = store, fs = Import.native_ports(),
		digest_stream = require("core.network.engine.openssl_digest").stream,
		rebuild = function() return "", 0 end, media_rebuild = function() return "" end, readable_keys = function() return "" end,
		now_ts = function() return Store.TS end,
		logger = { info = function() end, debug = function() end, warn = note, error = note } })
	return function()
		for _ = 1, 50 do
			if importer:step() == "idle" then break end
		end
		helpers.assert_eq(failures, {})
		return tonumber((Store.sqlite(db, "SELECT count(*) FROM events_typing;"))),
			tonumber((Store.sqlite(db, "SELECT count(*) FROM events_system WHERE action='" .. AFTER .. "';")))
	end
end

helpers.describe("another device reading a replaced, shorter data.sql", function()
	helpers.it("drops what was purged and imports the later row once", function()
		local world = exported()
		local read = reader(world)
		helpers.assert_eq({ read() }, { 1, 0 })
		local size = #Store.read(world.ledger.path)
		purge(world)
		type_after(world)
		Store.run_to_idle(world.ledger)
		helpers.assert_true(#Store.read(world.ledger.path) < size, "the file is shorter")
		helpers.assert_eq({ read() }, { 0, 1 })
		helpers.assert_eq({ read() }, { 0, 1 })
	end)

	helpers.it("sees a replaced file that has grown past its old position before the next read", function()
		local world = exported()
		local read = reader(world)
		helpers.assert_eq({ read() }, { 1, 0 })
		local size = #Store.read(world.ledger.path)
		purge(world)
		for _ = 1, 60 do type_after(world) end
		Store.run_to_idle(world.ledger)
		helpers.assert_true(#Store.read(world.ledger.path) > size, "the file is longer than before the purge")
		helpers.assert_eq({ read() }, { 0, 60 })
		helpers.assert_eq({ read() }, { 0, 60 })
	end)
end)
