--- tests/unit/metrics/engine/storage/test_ledger.lua

--- ==============================================================================
--- MODULE: Linux Per-Device Metrics Ledger
--- DESCRIPTION:
--- Linux kept its metrics in one local metrics.sqlite and published no
--- by_device/<id>/data.sql, so a Mac or a PC syncing the metrics folder never
--- saw this device. These tests export a real store through the real sqlite3
--- CLI and the native file ports, then replay the ledger into an empty store:
--- the rows must come back byte for byte, in the canonical framing the macOS
--- scanner and the Windows frame index admit.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local Ledger = require("metrics.engine.ledger")
local LedgerVersion = require("metrics.engine.journal.ledger_version")
local Store = require("tests.support.metrics.ledger_store")
local DEVICE, TS = Store.DEVICE, Store.TS
local sqlite, new_store, insert_rows, dump = Store.sqlite, Store.new_store, Store.insert_rows, Store.dump
local make_ledger, run_to_idle, read, replay = Store.make_ledger, Store.run_to_idle, Store.read, Store.replay
local temp_dir = Store.temp_dir

helpers.describe("Linux metrics ledger export", function()
	if not Store.available then return end

	it("linux-ledger-roundtrip: every raw family replays byte for byte into an empty store", function()
		local dir = temp_dir()
		local db = dir .. "/metrics.sqlite"
		local store = new_store(db)
		insert_rows(db, 1, "2026-11-05")
		local ledger = make_ledger(dir, store)
		helpers.assert_true(ledger:prepare())
		run_to_idle(ledger)
		local text = read(ledger.path)
		helpers.assert_eq(text:sub(1, #LedgerVersion.header(DEVICE)), LedgerVersion.header(DEVICE))
		helpers.assert_eq(dump(replay(text)), dump(db))
	end)

	it("linux-ledger-framing: one canonical INSERT per statement line and a rollover between days", function()
		local dir = temp_dir()
		local db = dir .. "/metrics.sqlite"
		local store = new_store(db)
		local last = insert_rows(db, 1, "2026-11-05")
		local ledger = make_ledger(dir, store)
		assert(ledger:prepare())
		run_to_idle(ledger)
		insert_rows(db, last + 1, "2026-11-06")
		run_to_idle(ledger)
		local text = read(ledger.path)
		-- Outside literals, every line is a comment, a PRAGMA, BEGIN, COMMIT or one
		-- INSERT whose tuple starts with this device and its id (macOS scanner).
		local in_string, starts = false, {}
		local line_start = 1
		for i = 1, #text do
			local ch = text:sub(i, i)
			if ch == "'" then in_string = not in_string end
			if ch == "\n" then
				if not in_string then starts[#starts + 1] = line_start end
				line_start = i + 1
			end
		end
		local typing, rollovers = 0, 0
		for _, at in ipairs(starts) do
			local line = text:sub(at, (text:find("\n", at, true) or #text + 1) - 1)
			if line:match("^INSERT") then
				helpers.assert_true(line:match("^INSERT OR IGNORE INTO events_[%w_]+ %(device_id, id, ") ~= nil, line:sub(1, 80))
				helpers.assert_true(line:find("VALUES %('" .. DEVICE:gsub("%-", "%%-") .. "', %d+, ") ~= nil, line:sub(1, 120))
				if line:match("^INSERT OR IGNORE INTO events_typing ") then typing = typing + 1 end
			elseif line:match("^%-%- === day rollover ") then
				helpers.assert_eq(line, "-- === day rollover 2026-11-05 -> 2026-11-06 ===")
				rollovers = rollovers + 1
			else
				helpers.assert_true(line == "" or line == "BEGIN TRANSACTION;" or line == "COMMIT;"
					or line:match("^%-%- ") ~= nil or line == "PRAGMA foreign_keys = OFF;", "unexpected line: " .. line)
			end
		end
		helpers.assert_eq(typing, 2)
		helpers.assert_eq(rollovers, 1)
		helpers.assert_eq(dump(replay(text)), dump(db))
	end)

	it("linux-ledger-incremental: a later step appends only the new rows and commits its cursor", function()
		local dir = temp_dir()
		local db = dir .. "/metrics.sqlite"
		local store = new_store(db)
		local last = insert_rows(db, 1, "2026-11-05")
		local ledger = make_ledger(dir, store)
		assert(ledger:prepare())
		run_to_idle(ledger)
		local before = read(ledger.path)
		helpers.assert_eq(store.get_meta(Ledger.META.cursor), tostring(last))
		last = insert_rows(db, last + 1, "2026-11-05")
		run_to_idle(ledger)
		local after = read(ledger.path)
		helpers.assert_eq(after:sub(1, #before), before)
		helpers.assert_eq(store.get_meta(Ledger.META.cursor), tostring(last))
		helpers.assert_eq(store.get_meta(Ledger.META.size), tostring(#after))
		-- A fresh process extends the same file rather than regenerating it.
		local reopened = make_ledger(dir, store)
		assert(reopened:prepare())
		helpers.assert_eq(reopened:status().rebuilding, false)
	end)

	it("linux-ledger-meta-once: a fresh process reads its recorded position in one query", function()
		-- Each sqlite3 query is a process (about 4 ms at boot); the four meta
		-- keys used to be four get_meta calls on the boot path.
		local dir = temp_dir()
		local db = dir .. "/metrics.sqlite"
		local store = new_store(db)
		insert_rows(db, 1, "2026-11-05")
		local first = make_ledger(dir, store)
		assert(first:prepare())
		run_to_idle(first)
		local counted, meta_reads, queries = {}, 0, 0
		for name, fn in pairs(store) do counted[name] = fn end
		counted.get_meta = function(...) meta_reads = meta_reads + 1; return store.get_meta(...) end
		counted.query_rows = function(...) queries = queries + 1; return store.query_rows(...) end
		local reopened = make_ledger(dir, counted)
		assert(reopened:prepare())
		helpers.assert_eq(reopened:status().rebuilding, false, "the recorded position was read back")
		helpers.assert_eq(meta_reads, 0)
		helpers.assert_eq(queries, 1)
	end)

	it("linux-ledger-meta-decode: values survive the line framing and junk is counted", function()
		local Json = require("core.text.engine.json")
		local recorded, malformed = Ledger.decode_meta({
			Json.encode(Ledger.META.date) .. "\t" .. Json.encode("2026-11-05"),
			Json.encode(Ledger.META.device) .. "\t" .. Json.encode("dev\0ice\nx"),
			Json.encode("unrelated_key") .. "\t" .. Json.encode("v"),
			"not a row",
		})
		helpers.assert_eq(recorded.date, "2026-11-05")
		helpers.assert_eq(recorded.device, "dev\0ice\nx")
		helpers.assert_eq(malformed, 2)
		helpers.assert_eq(next((Ledger.decode_meta(nil))), nil, "a refused query records nothing")
		local _, broken = Ledger.decode_meta(true)
		helpers.assert_eq(broken, 1, "an answer that is not a list of lines is malformed, never iterated")
	end)

	it("linux-ledger-divergence: a size other than the recorded one regenerates the whole file", function()
		local dir = temp_dir()
		local db = dir .. "/metrics.sqlite"
		local store = new_store(db)
		insert_rows(db, 1, "2026-11-05")
		local ledger = make_ledger(dir, store)
		assert(ledger:prepare())
		run_to_idle(ledger)
		local good = read(ledger.path)
		-- A crash between an append and its cursor commit leaves extra bytes.
		local handle = assert(io.open(ledger.path, "ab"))
		handle:write("\n-- === ingest batch torn ===\nBEGIN TRANSACTION;\nINSERT OR IGNORE INTO events_sys")
		handle:close()
		local reopened = make_ledger(dir, store)
		assert(reopened:prepare())
		helpers.assert_eq(reopened:status().rebuilding, true)
		run_to_idle(reopened)
		helpers.assert_eq(read(ledger.path), good)
	end)

	it("linux-ledger-newer: a ledger of a newer app is neither extended nor regenerated", function()
		local dir = temp_dir()
		local db = dir .. "/metrics.sqlite"
		local store = new_store(db)
		insert_rows(db, 1, "2026-11-05")
		local ledger = make_ledger(dir, store)
		helpers.assert_true(ledger:prepare())
		run_to_idle(ledger)
		-- The digit changed in place, and a row of the newer format after it: the
		-- size no longer matches, which used to regenerate the file.
		local newer = read(ledger.path):gsub("schema_version %d+", "schema_version " .. (LedgerVersion.VERSION + 1), 1) .. "-- newer row\n"
		local file = assert(io.open(ledger.path, "wb"))
		file:write(newer)
		file:close()
		local again = make_ledger(dir, store)
		local ok, reason = again:prepare()
		helpers.assert_eq(ok, false)
		helpers.assert_true(reason:find("update the app", 1, true) ~= nil, reason)
		again:request_rebuild()
		helpers.assert_eq(again:step(), "failed")
		helpers.assert_eq(read(ledger.path), newer)
	end)

	it("linux-ledger-rewrite: rows rewritten in place reach the ledger after a requested rebuild", function()
		local dir = temp_dir()
		local db = dir .. "/metrics.sqlite"
		local store = new_store(db)
		insert_rows(db, 1, "2026-11-05")
		local ledger = make_ledger(dir, store)
		assert(ledger:prepare())
		run_to_idle(ledger)
		assert(sqlite(db, "UPDATE events_typing SET text='enc:v1:cipher';"))
		ledger:request_rebuild()
		run_to_idle(ledger)
		local text = read(ledger.path)
		helpers.assert_true(text:find("'enc:v1:cipher'", 1, true) ~= nil, "rewritten text exported")
		helpers.assert_eq(dump(replay(text)), dump(db))
	end)

	it("linux-ledger-layout: device.json and the Git exclusion are the ones macOS and Windows read", function()
		local dir = temp_dir()
		local store = new_store(dir .. "/metrics.sqlite")
		local ledger = make_ledger(dir, store)
		assert(ledger:prepare())
		local identity = require("core.text.engine.json").decode(read(dir .. "/metrics/by_device/" .. DEVICE .. "/device.json"))
		helpers.assert_eq(identity.device_id, DEVICE)
		helpers.assert_eq(identity.os, "linux")
		helpers.assert_eq(identity.host_signature, "machine")
		helpers.assert_eq(read(dir .. "/metrics/.gitignore"), Ledger.GITIGNORE)
	end)
end)

helpers.describe("Linux metrics ledger identity", function()
	local function resolve(entries, files, registered)
		return Ledger.resolve_identity({
			metrics_dir = "/m", host_signature = "machine-a", hostname = "box", os_version = "6.1",
			legacy_registered = function(id) return registered == id end, recorded_id = function() return nil end,
			random_bytes = function(n) return string.rep("\255", n) end, now_ts = TS,
			list = function() return entries end,
			read = function(path)
				if files[path] then return files[path], "ok" end
				return nil, "absent"
			end,
		})
	end

	it("linux-ledger-identity: this host's device.json wins over every other folder", function()
		local identity, created = resolve({ { name = "linux-box", kind = "directory" },
			{ name = "5f0e0000-0000-4000-8000-000000000000", kind = "directory" } }, {
			["/m/by_device/linux-box/device.json"] = '{"device_id":"linux-box","host_signature":"machine-b"}',
			["/m/by_device/5f0e0000-0000-4000-8000-000000000000/device.json"] =
				'{"device_id":"5f0e0000-0000-4000-8000-000000000000","host_signature":"machine-a"}',
		})
		helpers.assert_eq(identity.device_id, "5f0e0000-0000-4000-8000-000000000000")
		helpers.assert_eq(created, false)
	end)

	it("linux-ledger-identity: a store recorded before the ledger keeps its linux-<host> id", function()
		local identity, created = resolve({}, {}, "linux-box")
		helpers.assert_eq(identity.device_id, "linux-box")
		helpers.assert_eq(created, true)
		helpers.assert_eq(identity.host_signature, "machine-a")
	end)

	it("linux-ledger-identity: a new store, or a hostname another host owns, gets a UUID v4", function()
		helpers.assert_eq(resolve({}, {}).device_id, "ffffffff-ffff-4fff-bfff-ffffffffffff")
		local taken = resolve({ { name = "linux-box", kind = "directory" } },
			{ ["/m/by_device/linux-box/device.json"] = '{"device_id":"linux-box","host_signature":"machine-b"}' }, "linux-box")
		helpers.assert_eq(taken.device_id, "ffffffff-ffff-4fff-bfff-ffffffffffff")
	end)

	it("linux-ledger-identity: an unreadable or mismatched identity refuses instead of minting another", function()
		local identity, reason = resolve({ { name = "x", kind = "directory" } }, { ["/m/by_device/x/device.json"] = "{" })
		helpers.assert_nil(identity)
		helpers.assert_contains(reason, "malformed")
		identity, reason = resolve({ { name = "linux-other", kind = "directory" } },
			{ ["/m/by_device/linux-other/device.json"] = '{"device_id":"linux-box","host_signature":"machine-a"}' })
		helpers.assert_nil(identity)
		helpers.assert_contains(reason, "does not match its folder")
		identity = Ledger.resolve_identity({ host_signature = "" })
		helpers.assert_nil(identity)
	end)
end)

-- The macOS suite replays this exact ledger through its foreign-ledger scanner
-- (test_linux_ledger_admission.lua), so the two drivers are pinned together.
local FIXTURE = "/../common/tests/fixtures/keystats/linux_ledger.sql"

helpers.describe("Linux metrics ledger cross-driver fixture", function()
	if not Store.available then return end

	it("linux-ledger-fixture: the exporter still writes the ledger the macOS scanner is tested on", function()
		local dir = temp_dir()
		local db = dir .. "/metrics.sqlite"
		local store = new_store(db)
		local last = insert_rows(db, 1, "2026-11-05")
		local ledger = make_ledger(dir, store)
		assert(ledger:prepare())
		run_to_idle(ledger)
		insert_rows(db, last + 1, "2026-11-06")
		run_to_idle(ledger)
		local produced = read(ledger.path)
		local path = helpers.driver_root() .. FIXTURE
		if os.getenv("ERGOPTI_UPDATE_LEDGER_FIXTURE") == "1" then
			local handle = assert(io.open(path, "wb"))
			handle:write(produced)
			handle:close()
		end
		helpers.assert_eq(produced, read(path),
			"regenerate with ERGOPTI_UPDATE_LEDGER_FIXTURE=1 and rerun the macOS admission test")
	end)
end)
