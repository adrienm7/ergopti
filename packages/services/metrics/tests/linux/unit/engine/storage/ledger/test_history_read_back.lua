--- tests/unit/metrics/engine/storage/ledger/test_history_read_back.lua

--- ==============================================================================
--- MODULE: A Store That Lost Its Rows Reads Them Back From data.sql (Linux)
--- DESCRIPTION:
--- The store of this computer can be deleted, or replaced by an empty one, while
--- its own data.sql stays in the metrics folder. The daemon then reads the file
--- back before it writes it again: nothing the file holds is lost, nothing
--- recorded since is lost or counted twice, and a stop at any point resumes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Real = require("tests.support.metrics.engine.storage.real_store")
local Store = require("tests.support.metrics.ledger_store")
if not Store.available then return end

local Files = require("tests.support.metrics.engine.storage.import_files")
local Import = require("metrics.engine.ledger_import")
local Isolated = require("tests.support.metrics.mutation.isolated")
local Json = require("core.text.engine.json")

local DEVICE = "linux-lost-store"
local IDENTITY = { device_id = DEVICE, name = "host", os = "linux", os_version = "6.1", host_signature = "machine",
	created_at = "2026-11-01 08:00:00.000", schema_version = 1 }
local PURGED = "2026-11-06 09:00:00.000"

local function typing(id) return Files.typing(id, Files.EVENTS, DEVICE) end
local function batch(from, to, ...)
	return string.format("\n-- === ingest batch 2026-11-06 09:00:00 (offset %d -> %d, %d entry(ies)) ===\nBEGIN TRANSACTION;\n%s\nCOMMIT;\n",
		from, to, select("#", ...), table.concat({ ... }, "\n"))
end
local function system(id, action, ts, metadata)
	return string.format("INSERT OR IGNORE INTO events_system (device_id, id, ts, date, utc_offset_min, action, metadata_json) VALUES "
		.. "('%s', %d, '%s', '%s', 0, '%s', '%s');", DEVICE, id, ts, ts:sub(1, 10), action, metadata or "{}")
end
local HEADER = require("metrics.engine.journal.ledger_version").header(DEVICE)
local HISTORY = HEADER .. batch(0, 2, typing(1), typing(2)) .. batch(2, 7, typing(5), typing(7))

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	handle:close()
end

--- What the tests replace around the real daemon parts.
local function stubs(world)
	return {
		["core.events.input_activity"] = { config_folder_quiet = function() return not world.busy end },
		["core.logger.engine.monotonic"] = { now_ms = function() world.now = world.now + 1 return world.now end },
		["metrics.engine.transfer.host"] = { service = function()
			return { backup = { purged = function() return true end, daily = function() end } }
		end },
	}
end

--- A new store beside a data.sql, and the daemon part that owns both.
--- @param history string The file left in the metrics folder.
--- @param body function (world)
local function lost(history, body)
	local world = { now = 0 }
	local slice = Import.IMPORT_BYTES_PER_STEP
	local ok, failure = pcall(Isolated.with, "metrics.engine.journal.device_ledger", stubs(world), function(DeviceLedger, lines)
		world.Ledger, world.lines = DeviceLedger, lines
		Real.with({}, function(writer, db, dir)
			assert(writer.register_device(DEVICE, "host", "linux", "6.1", "machine"))
			local folder = dir .. "/metrics/by_device/" .. DEVICE
			assert(os.execute("mkdir -p '" .. folder .. "'"))
			write(folder .. "/device.json", Json.encode(IDENTITY) .. "\n")
			world.file, world.db, world.writer = folder .. "/data.sql", db, writer
			write(world.file, history)
			--- Starts the daemon part as a new process would.
			function world.start()
				world.Ledger.reset(writer, function() return true end)
				world.Ledger.start(IDENTITY, dir .. "/metrics")
			end
			function world.pump(count)
				for _ = 1, count or 60 do
					world.now = world.now + 1000000
					world.Ledger.pump()
					-- The new file is flushed on the event loop before it takes its place
					if world.Ledger.status(DEVICE).rebuilding then require("luv").run("once") end
				end
			end
			function world.value(sql) return Real.value(db, sql) end
			function world.held()
				return world.value("SELECT coalesce(group_concat(id), '') FROM (SELECT id FROM events_typing WHERE device_id='"
					.. DEVICE .. "' ORDER BY id);")
			end
			function world.chars()
				return world.value("SELECT coalesce(sum(chars), 0) FROM agg_app_day WHERE device_id='" .. DEVICE .. "';")
			end
			--- What another computer would read in the file.
			function world.exported()
				return Real.value(Store.replay(Store.read(world.file)), "SELECT coalesce(group_concat(id), '') FROM "
					.. "(SELECT id FROM events_typing ORDER BY id);")
			end
			body(world)
		end)
	end)
	Import.IMPORT_BYTES_PER_STEP = slice
	if not ok then error(failure, 0) end
end

--- Types one row in the new store, with what the page counts of it.
local function type_since(world, chars)
	local id = world.value("SELECT coalesce((SELECT value FROM meta WHERE key='linux_next_event_id'), '1');")
	-- Another instant than the first row of the file, as two rows typed in two lives have
	assert(world.writer.exec_sql(typing(tonumber(id)):gsub("09:15:00", "11:00:00") .. "\nINSERT OR REPLACE INTO meta (key, value) VALUES "
		.. "('linux_next_event_id', " .. (id + 1) .. ");\nINSERT INTO agg_app_day (device_id, date, app, chars) VALUES ('"
		.. DEVICE .. "', '2026-11-05', 'Safari', " .. chars .. ") ON CONFLICT(device_id, date, app) DO UPDATE SET chars=chars+"
		.. chars .. ";"))
end

helpers.describe("a store that lost its rows while data.sql stayed", function()
	helpers.it("history-read-back: takes its rows, its counts and its media keys back, and keeps the file", function()
		lost(HISTORY .. batch(7, 9, system(8, "physical_media_press", "2026-11-05 09:00:00.000",
			'{"capture":"linux_evdev","device":"1","app":"kate","media_id":"media.play_pause"}'),
			system(9, "wifi_change", "2026-11-05 09:00:00.000")), function(world)
			world.start()
			world.pump()
			helpers.assert_eq({ world.held(), world.chars(), world.exported() }, { "1,2,5,7", "24", "1,2,5,7" })
			helpers.assert_eq(world.value("SELECT sum(c) FROM ngram_media_keys;"), "1")
			helpers.assert_eq(world.value("SELECT wifi_changes FROM agg_system_day;"), "1")
			local status = world.Ledger.status(DEVICE)
			helpers.assert_eq({ status.available, status.refusal }, { true })
		end)
	end)

	helpers.it("history-read-back: gives new numbers to what was typed since, and counts it once", function()
		lost(HISTORY, function(world)
			type_since(world, 40)
			type_since(world, 2)
			world.start()
			world.pump()
			helpers.assert_eq({ world.held(), world.chars(), world.exported() }, { "1,2,5,7,8,9", "66", "1,2,5,7,8,9" })
			type_since(world, 1)
			world.Ledger.request_export()
			world.pump()
			helpers.assert_eq({ world.held(), world.chars(), world.exported() }, { "1,2,5,7,8,9,10", "67", "1,2,5,7,8,9,10" })
		end)
	end)

	helpers.it("history-read-back: resumes after a stop between any two slices, and never writes half a file", function()
		for stop = 0, 6 do
			lost(HISTORY, function(world)
				type_since(world, 40)
				Import.IMPORT_BYTES_PER_STEP = 200
				world.start()
				world.pump(stop)
				helpers.assert_eq(Store.read(world.file) == HISTORY or world.held() == "1,2,5,7,8", true,
					"the file stays as it is until every row is back (" .. stop .. ")")
				type_since(world, 2)
				world.start()
				world.pump()
				helpers.assert_eq({ world.held(), world.chars(), world.exported() },
					{ "1,2,5,7,8,9", "66", "1,2,5,7,8,9" }, "stopped after " .. stop)
			end)
		end
	end)
end)

helpers.describe("what a reading back leaves alone", function()
	helpers.it("history-read-back: waits for a quiet keyboard", function()
		lost(HISTORY, function(world)
			world.busy = true
			world.start()
			world.pump()
			helpers.assert_eq(world.held(), "")
			world.busy = false
			world.pump()
			helpers.assert_eq(world.held(), "1,2,5,7")
		end)
	end)

	helpers.it("history-read-back: answers that a purge is not finished meanwhile, and brings back nothing it erased", function()
		lost(HISTORY .. batch(7, 8, system(8, "wake", "2026-11-07 10:00:00.000")), function(world)
			world.start()
			assert(world.writer.exec_sql(system(1, "metrics_purge", "2026-11-06 09:00:00.000", '{"utc":"' .. PURGED .. '"}')))
			local answers = {}
			world.Ledger.erase(function(erased) answers[#answers + 1] = erased end)
			helpers.assert_eq(answers, { false })
			world.pump()
			helpers.assert_eq({ world.held(), world.chars(), world.exported() }, { "", "0", "" })
			helpers.assert_eq(world.value("SELECT group_concat(action) FROM (SELECT action FROM events_system ORDER BY ts);"),
				"metrics_purge,wake")
		end)
	end)

	helpers.it("history-read-back: leaves a file it cannot read, says why once, and tries it again only at the pace of the other devices", function()
		local foreign = Files.typing(3, Files.EVENTS, "another-device")
		for why, broken in pairs({ ["a row of another device"] = HISTORY .. batch(7, 8, foreign),
			["no batch states its last row"] = HISTORY:gsub("ingest batch", "batch") }) do
			lost(broken, function(world)
				world.start()
				world.pump()
				helpers.assert_eq(Store.read(world.file), broken)
				helpers.assert_eq(world.Ledger.status(DEVICE).available, false)
				local _, said = table.concat(world.lines, "\n"):gsub("not imported: [^\n]*" .. why, "")
				helpers.assert_eq(said, 1, why)
			end)
		end
	end)
end)
