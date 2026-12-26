--- tests/unit/metrics/engine/storage/ledger/test_released_files_update.lua

--- ==============================================================================
--- MODULE: Update Of Released Metrics Files (macOS)
--- DESCRIPTION:
--- Seals copies of the ledger that the released 1.2.0 wrote
--- (_shared/tests/corpus/keystats/released_files) with the real cipher, the real
--- log manager and real files: never encrypted, encrypted from the start, and
--- half of each. The process is stopped after every step, with and without a
--- saved resume point. Then the journal rows it had not read yet are read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keystats.ledger_append_fixture")
local Sha256 = require("core.crypto.engine.sha256")
local Released = require("tests.lua.metrics.released_files")

local SHARED = helpers.driver_root() .. "/../_shared"
local DEVICE = "00000000-0000-4000-8000-00000000000b"
local FORMER_MARKER = "'ergopti-enc-v1:"
local MOST_STOPS = 200
-- The last text is in the journal only.
local JOURNALED = 1

-- Prints every column the vault seals, one hexadecimal line per value.
local READER = [[
import sqlite3, sys
db = sqlite3.connect(":memory:")
db.executescript(open(sys.argv[1], encoding="utf-8").read())
db.executescript(open(sys.argv[2], encoding="utf-8").read())
fields = {"typing": ["text", "events_json"], "hotstring": ["trigger", "replacement"],
	"llm": ["context", "prediction", "deleted_text", "predictions_json"]}
for kind, names in fields.items():
	for name in names:
		for index, (value,) in enumerate(db.execute(f"SELECT {name} FROM events_{kind} ORDER BY id")):
			print(kind, name, index + 1, value.encode().hex())
]]

local function quote(text) return "'" .. text:gsub("'", "'\\''") .. "'" end

--- Loads the rows of one ledger into a real SQLite database.
local function stored_rows(path)
	local pipe = assert(io.popen("python3 -c " .. quote(READER) .. " " .. quote(SHARED .. "/metrics/data/db/schema.sql")
		.. " " .. quote(path)))
	local rows = { typing = {}, hotstring = {}, llm = {} }
	for line in pipe:lines() do
		local kind, name, index, hex = line:match("^(%a+) ([%a_]+) (%d+) (%x*)$")
		index = tonumber(index)
		rows[kind][index] = rows[kind][index] or {}
		rows[kind][index][name] = hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end)
	end
	assert(pipe:close(), "the ledger is not valid SQL")
	return rows
end

--- The driver's cipher over a vault that is open, on the Mac of the files.
local function updated_cipher(machine_id)
	local Crypto = require("core.crypto.crypto")
	Crypto.sha256 = Sha256.hex
	package.loaded["core.process.adapters.shell_runner"] = {
		exec = function() return machine_id .. "\n" end,
		exec_private_stdin = function(command, input)
			local pipe = assert(io.popen("printf %s " .. quote(input) .. " | " .. command .. " 2>/dev/null"))
			local output = pipe:read("a")
			pipe:close()
			return output
		end,
	}
	package.loaded["metrics.engine.privacy.text_cipher"] = nil
	local cipher = require("metrics.engine.privacy.text_cipher")
	require("tests.lua.metrics.open_vault").attach(cipher)
	return cipher
end

--- A rewrite that copies one statement a step, its flush done at once.
local function rewrite_of(manager, cipher, resumed)
	package.loaded["core.process.adapters.shell_runner"] = { spawn = function(_, _, on_exit)
		return { start = function() on_exit(0) return true end }
	end }
	package.loaded["core.fs.adapters.ledger_rewrite_files"] = nil
	local ledger = manager.ledger_for_rewrite()
	return require("metrics.engine.journal.ledger_rewrite").new({
		device_id = DEVICE, cipher = cipher, state = resumed,
		files = require("core.fs.adapters.ledger_rewrite_files").new(ledger.path, ledger.is_idle),
		now_ms = function() return 0 end, budget_ms = 0,
	})
end

--- Stops the process after 1, 2, 3… steps until the ledger is replaced. With a
--- resume point the copy goes on from it, so only what follows the copy (its check,
--- the flush, the replacement) needs a longer run each time.
--- @param saves boolean Whether a stopped process left its resume point.
local function seal(manager, state, cipher, content, saves)
	local resumed, original, stops, steps = nil, state.bytes(), 0, 1
	repeat
		stops = stops + 1
		assert(stops <= MOST_STOPS, "the update never ends")
		local rewrite, status, reason = rewrite_of(manager, cipher, resumed), nil, nil
		for _ = 1, steps do
			status, reason = rewrite.step()
			if status ~= "more" then break end
		end
		helpers.assert_true(status ~= "failed", tostring(reason))
		if status == "more" then
			helpers.assert_true(state.bytes() == original, "data.sql is untouched before the replacement, stop " .. stops)
		end
		local reached = rewrite.state()
		if not (saves and reached.source > (resumed and resumed.source or 0)) then steps = steps + 1 end
		resumed = saves and reached or nil
	until status == "done"
	helpers.assert_true(stops > 3 * #content.texts, "a stop fell after every statement")
end

local function update_of(name, content, saves)
	helpers.with_stub_scope({ "core.process.adapters.shell_runner", "core.fs.adapters.ledger_rewrite_files", "core.crypto.crypto",
		"metrics.engine.privacy.text_cipher" }, function()
		local cipher = updated_cipher(content.machine_id)
		Fixture.with_manager(function(manager, state)
			state.outbox = ""
			state.write(Released.read(SHARED, "macos/" .. name .. "/ledger.sql"))
			seal(manager, state, cipher, content, saves)
			local count = #content.texts - JOURNALED
			Released.check(content, count, stored_rows(state.path), cipher.decrypt, name)
			local bytes = state.bytes()
			for index = 1, count do
				helpers.assert_nil(bytes:find(content.texts[index]:match("[^\n']+$"), 1, true), name .. ": text " .. index .. " is left in clear")
			end
			helpers.assert_nil(bytes:find(FORMER_MARKER, 1, true), "no former value is left")
		end)
	end)
end

--- Reads what the released driver had journaled and not stored yet.
local function journal_of(name, content)
	helpers.with_stub_scope({ "core.process.adapters.shell_runner", "core.crypto.crypto", "metrics.engine.privacy.text_cipher",
		"metrics.engine.journal.rotation", "metrics.engine.journal.set_aside", "hs.json", "hs.fs", "hs.timer", "hs.sqlite3" }, function()
		updated_cipher(content.machine_id)
		for _, module in ipairs({ "fs", "timer", "sqlite3" }) do package.loaded["hs." .. module] = require("tests.stubs.hs")[module] end
		package.loaded["hs.json"] = require("core.text.engine.json")
		package.loaded["metrics.engine.journal.rotation"] = nil
		package.loaded["metrics.engine.journal.set_aside"] = nil
		local path = os.tmpname()
		local file = assert(io.open(path, "wb"))
		assert(file:write(Released.read(SHARED, "macos/" .. name .. "/journal.txt")))
		file:close()
		local rotation = require("metrics.engine.journal.rotation")
		rotation.init({ paths = { today_log_path = path }, state = {}, recovery_turn_bytes = 65536,
			today_log_offset = tonumber(Released.read(SHARED, "macos/" .. name .. "/journal_offset.txt")), today_log_date = "2026-12-24" })
		local entries = rotation.read_new_entries()
		os.remove(path)
		helpers.assert_eq(#entries, 3, name .. ": the rows that were not stored yet are read once")
		local text = content.texts[#content.texts]
		helpers.assert_eq(entries[1].entry.text, text)
		helpers.assert_eq(entries[1].entry.events[1][1], text)
		helpers.assert_eq(entries[2].entry.trigger, text)
		helpers.assert_eq(entries[3].entry.prediction, text)
	end)
end

helpers.describe("update of the released metrics files (macOS)", function()
	local content = Released.content(SHARED)
	for _, name in ipairs(content.states) do
		helpers.it("(vault-released) seals the ledger of 1.2.0 through a stop after every step: " .. name, function()
			update_of(name, content, true)
			update_of(name, content, false)
		end)
		helpers.it("(vault-released) reads the journal 1.2.0 left: " .. name, function() journal_of(name, content) end)
	end
end)
