--- tests/unit/metrics/engine/storage/ledger/test_import_replaced.lua

--- ==============================================================================
--- MODULE: A Foreign Ledger Replaced By Another (Linux)
--- DESCRIPTION:
--- Another device may write its whole history again, with its rows numbered anew.
--- The new file then stands for that device alone: nothing is counted twice,
--- nothing is lost to a number used before, no other device is touched and a
--- purge already applied is not applied again.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.ledger_store")
if not Store.available then return end

local Import = require("metrics.engine.ledger_import")
local Files = require("tests.support.metrics.engine.storage.import_files")

local FOREIGN, HEADER, EVENTS = Files.FOREIGN, Files.HEADER, Files.EVENTS
local THIRD = "5c0d1e2f-3a4b-4c5d-8e6f-7a8b9c0d1e2f"
local typing, batch, write, drain = Files.typing, Files.batch, Files.write, Files.drain

--- One system row of the foreign device; `ts` is within the day after its typing.
local function system(id, action, ts, metadata)
	return string.format("INSERT OR IGNORE INTO events_system (device_id, id, ts, date, action, metadata_json) VALUES "
		.. "('%s', %d, '2026-11-06 %s', '2026-11-06', '%s', %s);", FOREIGN, id, ts, action,
		metadata and "'" .. metadata .. "'" or "NULL")
end

local function purge(id) return system(id, "metrics_purge", "10:00:00.000", '{"utc":"2026-11-06 09:00:00.000"}') end

--- What the store holds of one device: its rows by number, and the characters shown.
local function held(f, device)
	local owner = "device_id='" .. (device or FOREIGN) .. "'"
	return {
		typing = Files.scalar(f.db, "SELECT coalesce(group_concat(id), '') FROM (SELECT id FROM events_typing WHERE "
			.. owner .. " ORDER BY id);"),
		system = Files.scalar(f.db, "SELECT coalesce(group_concat(action), '') FROM (SELECT action FROM events_system WHERE "
			.. owner .. " ORDER BY ts);"),
		chars = Files.scalar(f.db, "SELECT coalesce(sum(chars), 0) FROM agg_app_day WHERE " .. owner .. ";"),
	}
end

local function imported(options, ...)
	local f = Files.fixture(options)
	write(f.ledger, HEADER .. batch(...))
	drain(f)
	return f
end

helpers.describe("a foreign ledger written again with new numbers", function()
	helpers.it("import-replaced: counts a renumbered row once", function()
		local f = imported(nil, typing(1, EVENTS), typing(2, EVENTS), system(3, "wake", "08:00:00.000"))
		helpers.assert_eq(held(f), { typing = "1,2", system = "wake", chars = "12" })
		write(f.ledger, HEADER .. "-- repaired\n" .. batch(system(1, "wake", "08:00:00.000"), typing(2, EVENTS), typing(3, EVENTS)))
		drain(f)
		helpers.assert_eq(held(f), { typing = "2,3", system = "wake", chars = "12" })
	end)

	helpers.it("import-replaced: leaves the rows of every other device alone", function()
		local f = imported(nil, typing(1, EVENTS))
		assert(Store.sqlite(f.db, typing(1, EVENTS, THIRD) .. "\n" .. typing(2, EVENTS, Files.LOCAL)))
		write(f.ledger, HEADER .. "-- repaired\n" .. batch(typing(4, EVENTS)))
		drain(f)
		helpers.assert_eq({ held(f).typing, held(f, THIRD).typing, held(f, Files.LOCAL).typing }, { "4", "1", "2" })
	end)

	helpers.it("import-replaced: neither loses nor doubles a row when stopped between two slices", function()
		local f = imported(nil, typing(1, EVENTS), typing(2, EVENTS), typing(3, EVENTS))
		local first = HEADER .. "-- repaired\n" .. batch(typing(11, EVENTS))
		write(f.ledger, first .. batch(typing(12, EVENTS)) .. batch(typing(13, EVENTS)))
		local slice = Import.IMPORT_BYTES_PER_STEP
		Import.IMPORT_BYTES_PER_STEP = #first
		local ok, failure = pcall(function()
			helpers.assert_eq(f.importer:step(), "more")
			helpers.assert_eq(held(f).typing, "11")
			helpers.assert_eq(held(f).chars, "18", "the page keeps the former counts until the new ones are whole")
			-- A daemon started again knows only what the store holds
			f.restart()
			drain(f)
		end)
		Import.IMPORT_BYTES_PER_STEP = slice
		if not ok then error(failure, 0) end
		helpers.assert_eq(held(f), { typing = "11,12,13", system = "", chars = "18" })
	end)

	helpers.it("import-replaced: keeps the former rows when the first slice is refused", function()
		local f = imported(nil, typing(1, EVENTS), typing(2, EVENTS))
		write(f.ledger, HEADER .. "-- repaired\n" .. batch(typing(4, EVENTS), "DELETE FROM events_typing;"))
		drain(f)
		helpers.assert_eq(held(f), { typing = "1,2", system = "", chars = "12" })
		helpers.assert_eq(#f.warnings, 1)
	end)

	helpers.it("import-replaced: an ordinary addition removes nothing", function()
		local f = imported(nil, typing(1, EVENTS))
		assert(Store.sqlite(f.db, typing(9, EVENTS)))
		write(f.ledger, batch(typing(2, EVENTS)), "ab")
		drain(f)
		helpers.assert_eq(held(f).typing, "1,2,9")
	end)
end)

helpers.describe("a purge in a foreign ledger written again", function()
	for label, id in pairs({ ["under its former number"] = 2, ["under a new number"] = 5 }) do
		helpers.it("import-replaced: is not applied again " .. label, function()
			local f = imported({ purge = true }, typing(1, EVENTS), purge(2), system(3, "wake", "11:00:00.000"))
			helpers.assert_eq(held(f), { typing = "", system = "metrics_purge,wake", chars = "0" })
			-- What this computer counted later on the day of the purge.
			assert(Store.sqlite(f.db, "INSERT INTO agg_app_day (device_id, date, app, chars) VALUES ('" .. Files.LOCAL
				.. "', '2026-11-06', 'editor', 40);"))
			write(f.ledger, HEADER .. "-- repaired\n" .. batch(purge(id), system(id + 1, "wake", "11:00:00.000")))
			drain(f)
			helpers.assert_eq(held(f, Files.LOCAL).chars, "40", "the counts of the day of the purge were erased again")
			helpers.assert_eq(held(f).system, "metrics_purge,wake")
		end)
	end

	helpers.it("import-replaced: does not hide the row that took its number", function()
		local f = imported({ purge = true }, purge(2), system(3, "wake", "11:00:00.000"))
		for repair = 1, 2 do
			write(f.ledger, HEADER .. "-- repaired " .. repair .. "\n"
				.. batch(system(2, "wake", "11:00:00.000"), system(3, "sleep", "12:00:00.000"), purge(4)))
			drain(f)
			helpers.assert_eq(held(f).system, "metrics_purge,wake,sleep")
		end
	end)

	helpers.it("import-replaced: a purge that says no instant holds back nothing beside it", function()
		local f = imported({ purge = true }, "INSERT OR IGNORE INTO events_system (device_id, id, date, action) VALUES ('"
			.. FOREIGN .. "', 1, '2026-11-06', 'metrics_purge');", system(2, "wake", "11:00:00.000"))
		helpers.assert_eq(held(f).system, "wake")
		helpers.assert_eq(f.warnings, {})
	end)

	helpers.it("import-replaced: still applies a purge the former file did not hold", function()
		local f = imported({ purge = true }, typing(1, EVENTS))
		write(f.ledger, HEADER .. "-- repaired\n" .. batch(typing(1, EVENTS), purge(2)))
		drain(f)
		helpers.assert_eq(held(f), { typing = "", system = "metrics_purge", chars = "0" })
	end)
end)

helpers.describe("a foreign ledger cut short by the tool that copies it", function()
	local ROWS = { typing(1, EVENTS), typing(2, EVENTS), typing(3, EVENTS) }
	local WHOLE = HEADER .. batch(ROWS[1]) .. batch(ROWS[2]) .. batch(ROWS[3])
	local function rewritten(ending)
		return HEADER .. "-- repaired\n" .. batch(typing(11, EVENTS)) .. ending
	end

	--- What the page shows of the device after the file became `text`.
	local function after(f, text)
		write(f.ledger, text)
		drain(f)
		local now = held(f)
		return now.typing .. " " .. now.chars
	end

	helpers.it("import-cut: keeps its rows, says so once, and takes the whole file when it is back", function()
		local f = imported(nil, unpack(ROWS))
		write(f.ledger, WHOLE)
		drain(f)
		helpers.assert_eq(held(f).typing, "1,2,3")
		for _, size in ipairs({ #WHOLE - 1, #WHOLE - 9, #WHOLE - 40, #(HEADER .. batch(ROWS[1])) + 30 }) do
			helpers.assert_eq(after(f, WHOLE:sub(1, size)), "1,2,3 18", "cut at byte " .. size)
		end
		helpers.assert_eq(#f.warnings, 1)
		helpers.assert_contains(f.warnings[1], "cut short")
		helpers.assert_eq(after(f, WHOLE .. batch(typing(4, EVENTS))), "1,2,3,4 24")
	end)

	helpers.it("import-cut: waits for the end of a file that replaces the former one", function()
		for _, ending in ipairs({ "BEGIN TRANSACTION;\n", "\n-- === ingest batch", "\nBEGIN TRANSACTION;\n" .. typing(12, EVENTS):sub(1, -20) }) do
			local f = imported(nil, unpack(ROWS))
			helpers.assert_eq(after(f, rewritten(ending)), "1,2,3 18", ending)
			helpers.assert_eq(after(f, rewritten("")), "11 6")
		end
	end)

	helpers.it("import-cut: takes a whole file that ends with a day marker or blank lines", function()
		for _, ending in ipairs({ "\n-- === day rollover 2026-11-05 -> 2026-11-06 ===\n", ("\n"):rep(5000), " \r\n\n" }) do
			local slice = Import.IMPORT_BYTES_PER_STEP
			Import.IMPORT_BYTES_PER_STEP = 1024
			local f = imported(nil, unpack(ROWS))
			local ok, shown = pcall(after, f, rewritten(ending))
			Import.IMPORT_BYTES_PER_STEP = slice
			helpers.assert_eq({ ok, shown }, { true, "11 6" })
			helpers.assert_eq(f.warnings, {})
		end
	end)

	helpers.it("import-cut: keeps the rows when the end of the file cannot be read", function()
		local f = imported(nil, unpack(ROWS))
		write(f.ledger, rewritten(""))
		local real, refused = f.fs.read_range, 0
		f.fs.read_range = function(path, offset, length)
			if offset == 0 then return real(path, offset, length) end
			refused = refused + 1
			return nil
		end
		Import.IMPORT_BYTES_PER_STEP, f.slice = 64, Import.IMPORT_BYTES_PER_STEP
		local ok, failure = pcall(drain, f)
		Import.IMPORT_BYTES_PER_STEP = f.slice
		f.fs.read_range = real
		if not ok then error(failure, 0) end
		helpers.assert_true(refused > 0)
		helpers.assert_eq(held(f).typing, "1,2,3")
		drain(f)
		helpers.assert_eq(held(f).typing, "11")
	end)
end)
