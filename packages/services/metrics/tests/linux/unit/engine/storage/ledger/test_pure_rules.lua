--- tests/unit/metrics/engine/storage/ledger/test_pure_rules.lua

--- ==============================================================================
--- MODULE: Ledger Rules Tests (Linux)
--- DESCRIPTION:
--- Answers for what names a device, how exported rows are read back and framed,
--- what the recorded position decodes to and what an export refuses to ask.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("metrics.engine.ledger")
local Json = require("core.text.engine.json")

local UUID = "f3c1a8e0-9b3d-4d2c-8a4f-2b6e1d9c0e3a"

local function hex(text)
	return (text:gsub(".", function(byte) return string.format("%02x", byte:byte()) end))
end

local function line(id, date, sql) return id .. " " .. hex(date) .. " " .. hex(sql) end

helpers.describe("ledger rules: device ids", function()
	helpers.it("formats sixteen bytes as a version 4 UUID", function()
		helpers.assert_eq(Ledger.format_uuid(string.rep("\0", 16)), "00000000-0000-4000-8000-000000000000")
		helpers.assert_eq(Ledger.format_uuid(string.rep("\255", 16)), "ffffffff-ffff-4fff-bfff-ffffffffffff")
		helpers.assert_eq(Ledger.format_uuid("\1\2\3\4\5\6\7\8\9\10\11\12\13\14\15\16"),
			"01020304-0506-4708-890a-0b0c0d0e0f10")
		for _, bytes in ipairs({ string.rep("a", 15), string.rep("a", 17), 16 }) do
			local ok, why = pcall(Ledger.format_uuid, bytes)
			helpers.assert_eq(ok, false)
			helpers.assert_true(why:find("16 random bytes", 1, true) ~= nil, why)
		end
	end)

	helpers.it("accepts a UUID or a linux-host name that is safe as a folder", function()
		for _, id in ipairs({ UUID, "linux-a", "linux-My.host_2-x", "linux-" .. string.rep("h", 249) }) do
			helpers.assert_eq(Ledger.is_device_id(id), true, id)
		end
		for _, id in ipairs({ "linux-", "linux-a/b", "linux-a b", "linux-" .. string.rep("h", 250), "other-host",
			"../" .. UUID, "" }) do
			helpers.assert_eq(Ledger.is_device_id(id), false, id)
		end
		helpers.assert_eq(Ledger.is_device_id(12), false)
		helpers.assert_eq(Ledger.is_device_id(nil), false)
	end)
end)

helpers.describe("ledger rules: exported rows", function()
	helpers.it("reads each line back as its id, date and statement", function()
		helpers.assert_eq(Ledger.decode_rows({ line(3, "2026-11-05", "A\nB"), line(12, "", "C") }),
			{ { id = 3, date = "2026-11-05", sql = "A\nB" }, { id = 12, date = "", sql = "C" } })
		helpers.assert_eq(Ledger.decode_rows({}), {})
	end)

	for label, bad in pairs({
		["no id"] = "x " .. hex("d") .. " " .. hex("s"), ["half a byte in the date"] = "1 abc " .. hex("s"),
		["half a byte in the statement"] = "1 " .. hex("d") .. " abc", ["no statement"] = "1 " .. hex("d") .. " ",
		["a NUL byte in the statement"] = line(1, "d", "a\0b"), ["no date field"] = "1 " .. hex("s"),
	}) do
		helpers.it("refuses the whole answer for a line with " .. label, function()
			helpers.assert_eq(Ledger.decode_rows({ line(1, "d", "s"), bad }), nil)
		end)
	end

	helpers.it("frames one batch per day, with a rollover marker between two days", function()
		local text, cursor, date = Ledger.frame({ { id = 5, date = "2026-11-05", sql = "A;" },
			{ id = 6, date = "", sql = "B;" }, { id = 8, date = "2026-11-06", sql = "C;" },
			{ id = 9, date = "2026-11-04", sql = "D;" } }, { cursor = 4, date = "" }, "NOW")
		helpers.assert_eq(text, "\n-- === ingest batch NOW (offset 4 -> 6, 2 entry(ies)) ===\nBEGIN TRANSACTION;\nA;\nB;\nCOMMIT;\n"
			.. "\n-- === day rollover 2026-11-05 -> 2026-11-06 ===\n"
			.. "\n-- === ingest batch NOW (offset 6 -> 9, 2 entry(ies)) ===\nBEGIN TRANSACTION;\nC;\nD;\nCOMMIT;\n")
		helpers.assert_eq({ cursor, date }, { 9, "2026-11-06" })
	end)

	helpers.it("marks a new day that starts a slice and frames nothing without rows", function()
		local text = Ledger.frame({ { id = 2, date = "2026-11-06", sql = "A;" } }, { cursor = 1, date = "2026-11-05" }, "N")
		helpers.assert_eq(text, "\n-- === day rollover 2026-11-05 -> 2026-11-06 ===\n"
			.. "\n-- === ingest batch N (offset 1 -> 2, 1 entry(ies)) ===\nBEGIN TRANSACTION;\nA;\nCOMMIT;\n")
		helpers.assert_eq({ Ledger.frame({}, { cursor = 7, date = "2026-11-05" }, "N") }, { "", 7, "2026-11-05" })
	end)

	helpers.it("refuses a row at or before the position already exported", function()
		for _, id in ipairs({ 4, 3 }) do
			local ok, why = pcall(Ledger.frame, { { id = id, date = "", sql = "A;" } }, { cursor = 4, date = "" }, "N")
			helpers.assert_eq(ok, false)
			helpers.assert_true(why:find("id order", 1, true) ~= nil, why)
		end
	end)

	helpers.it("asks for this device's rows only with a sound position and size", function()
		helpers.assert_true(Ledger.export_query(UUID, 0, 1):find("LIMIT 1;", 1, true) ~= nil)
		for _, case in ipairs({ { "bad id", 0, 1, "device id" }, { UUID, -1, 1, "cursor" }, { UUID, 1.5, 1, "cursor" },
			{ UUID, "1", 1, "cursor" }, { UUID, 0, 0, "limit" }, { UUID, 0, 1.5, "limit" }, { UUID, 0, "1", "limit" } }) do
			local ok, why = pcall(Ledger.export_query, case[1], case[2], case[3])
			helpers.assert_eq(ok, false)
			helpers.assert_true(why:find("invalid ledger " .. case[4], 1, true) ~= nil, why)
		end
	end)
end)

helpers.describe("ledger rules: the recorded position", function()
	local function row(field, value) return Json.encode(Ledger.META[field]) .. "\t" .. Json.encode(value) end

	helpers.it("reads each recorded field and counts what it cannot decode", function()
		local recorded, malformed = Ledger.decode_meta({ row("cursor", "12"), row("size", "90"), "",
			Json.encode(Ledger.META.date) .. "\t\"cut\\\"", Json.encode(Ledger.META.device) .. "\t" .. "7",
			"\"cut\\\"\t\"v\"", "junk " .. row("date", "x"), row("date", "x") .. " junk" })
		helpers.assert_eq(recorded, { cursor = "12", size = "90" })
		helpers.assert_eq(malformed, 5)
		helpers.assert_eq({ Ledger.decode_meta({}) }, { {}, 0 })
		helpers.assert_eq({ Ledger.decode_meta(nil) }, { {}, 0 })
	end)
end)

local function resolve(overrides, entries, files)
	local options = { metrics_dir = "/m", host_signature = "machine", hostname = "box",
		legacy_registered = function() return false end, recorded_id = function() return nil end, random_bytes = function(n) return string.rep("\1", n) end,
		now_ts = "NOW",
		list = function(path)
			assert(path == "/m/by_device", path)
			if entries == false then return nil, "denied" end
			return entries or {}
		end,
		read = function(path)
			local file = (files or {})[path]
			if not file then return nil, "absent" end
			return file[1], file[2] or "ok"
		end }
	for key, value in pairs(overrides) do options[key] = value end
	return Ledger.resolve_identity(options)
end

local function folder(name) return { { name = name, kind = "directory" } } end

local function json(name) return "/m/by_device/" .. name .. "/device.json" end

helpers.describe("ledger rules: whose folder this is", function()
	helpers.it("gives a new computer a complete identity", function()
		local identity, created = resolve({})
		helpers.assert_eq(created, true)
		helpers.assert_eq(identity, { device_id = "01010101-0101-4101-8101-010101010101", name = "box", os = "linux",
			os_version = "", host_signature = "machine", created_at = "NOW",
			schema_version = require("metrics.engine.journal.ledger_version").VERSION })
		helpers.assert_eq(resolve({ os_version = "6.8" }).os_version, "6.8")
	end)

	for label, case in pairs({
		["no host signature"] = { { host_signature = "" }, nil, nil, "host signature" },
		["a signature that is no text"] = { { host_signature = 5 }, nil, nil, "host signature" },
		["an unlistable folder"] = { {}, false, nil, "cannot list /m/by_device: denied" },
		["an unreadable identity"] = { {}, folder("x"), { [json("x")] = { nil, "error" } }, "unreadable: x" },
		["no JSON"] = { {}, folder("x"), { [json("x")] = { "{" } }, "malformed: x" },
		["a JSON number"] = { {}, folder("x"), { [json("x")] = { "3" } }, "malformed: x" },
		["no device id"] = { {}, folder("x"), { [json("x")] = { '{"host_signature":"m"}' } }, "malformed: x" },
		["an empty device id"] = { {}, folder("x"), { [json("x")] = { '{"device_id":"","host_signature":"m"}' } },
			"malformed: x" },
		["no signature"] = { {}, folder("x"), { [json("x")] = { '{"device_id":"x"}' } }, "malformed: x" },
		["an empty signature"] = { {}, folder("x"), { [json("x")] = { '{"device_id":"x","host_signature":""}' } },
			"malformed: x" },
		["another folder's id"] = { {}, folder("linux-a"),
			{ [json("linux-a")] = { '{"device_id":"linux-b","host_signature":"machine"}' } }, "does not match its folder: linux-a" },
		["an unsafe id"] = { {}, folder("x"), { [json("x")] = { '{"device_id":"x","host_signature":"machine"}' } },
			"does not match its folder: x" },
		["no random bytes"] = { { random_bytes = function() return nil end }, nil, nil, "no random bytes" },
		["too few random bytes"] = { { random_bytes = function() return "abc" end }, nil, nil, "no random bytes" },
	}) do
		helpers.it("refuses a ledger with " .. label, function()
			local identity, reason = resolve(case[1], case[2], case[3])
			helpers.assert_eq(identity, nil)
			helpers.assert_true(tostring(reason):find(case[4], 1, true) ~= nil, tostring(reason))
		end)
	end

	helpers.it("passes over files and folders that hold no identity", function()
		local identity, created = resolve({ hostname = "a" }, { { name = "note", kind = "file" },
			{ name = "empty", kind = "directory" } }, { [json("note")] = { "{" } })
		helpers.assert_eq(created, true)
		helpers.assert_eq(identity.name, "a")
	end)

	helpers.it("keeps linux-<host> only for a safe name the store recorded and no other host holds", function()
		local known = { legacy_registered = function(id) return id == "linux-box" end }
		helpers.assert_eq(resolve(known).device_id, "linux-box")
		helpers.assert_true(resolve(known, folder("linux-box"),
			{ [json("linux-box")] = { '{"device_id":"linux-box","host_signature":"other"}' } }).device_id ~= "linux-box")
		helpers.assert_true(resolve({ legacy_registered = function() return "yes" end }).device_id ~= "linux-box")
		local unsafe = resolve({ hostname = "a b", legacy_registered = function() return true end })
		helpers.assert_eq(unsafe.device_id, "01010101-0101-4101-8101-010101010101")
	end)
end)

helpers.describe("ledger rules: a device registered before its folder was whole", function()
	helpers.it("ledger-identity-half-made: a start that ended before device.json keeps the store's id", function()
		-- The folder was made and its device.json was not: another id split the history
		local known = { legacy_registered = function(id) return id == "linux-box" end }
		helpers.assert_eq(resolve(known, folder("linux-box")).device_id, "linux-box")
		local asked
		local recorded = { recorded_id = function(signature) asked = signature return UUID end }
		for _, entries in ipairs({ {}, folder(UUID) }) do
			local identity, created = resolve(recorded, entries)
			helpers.assert_eq({ identity.device_id, identity.host_signature, created }, { UUID, "machine", true })
		end
		helpers.assert_eq(asked, "machine")
		known.recorded_id = recorded.recorded_id
		helpers.assert_eq(resolve(known).device_id, "linux-box", "the id from before the ledger holds the older rows")
	end)

	helpers.it("ledger-identity-half-made: a recorded id is not taken from another host or when unsafe", function()
		local other = resolve({ recorded_id = function() return UUID end }, folder(UUID),
			{ [json(UUID)] = { Json.encode({ device_id = UUID, host_signature = "other" }) } })
		helpers.assert_eq(other.device_id, "01010101-0101-4101-8101-010101010101")
		helpers.assert_eq(resolve({ recorded_id = function() return "../x" end }).device_id,
			"01010101-0101-4101-8101-010101010101")
	end)
end)
