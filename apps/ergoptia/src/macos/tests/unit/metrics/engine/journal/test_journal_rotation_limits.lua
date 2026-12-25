--- tests/unit/metrics/engine/journal/test_journal_rotation_limits.lua

--- ==============================================================================
--- MODULE: Journal Append And Tail Read Limits
--- DESCRIPTION:
--- What the journal accepts, what one tail read returns, and what it answers
--- when the file under it is shortened, removed or cannot be opened.
---
--- FEATURES & RATIONALE:
--- 1. A real temporary file and the real module; refusals are injected by
---    wrapping io.open for that file only.
--- ==============================================================================

local helpers = require("tests.helpers")

local SLOTS = { "metrics.engine.journal.rotation", "metrics.engine.journal.set_aside",
	"metrics.engine.privacy.text_cipher", "core.logger.engine.logger", "core.fs.adapters.ledger_append",
	"hs.fs", "hs.json", "hs.sqlite3", "hs.timer" }

local STAMP = "2026-03-04 10:00:00.000"

local function read_file(path)
	local fh = io.open(path, "rb")
	if not fh then return nil end
	local bytes = fh:read("a")
	fh:close()
	return bytes
end

local function write_file(path, bytes)
	local fh = assert(io.open(path, "wb"))
	assert(fh:write(bytes))
	assert(fh:close())
end

--- One journal line as a former session left it.
local function row(n)
	return '{"type":"shortcut","timestamp":"' .. STAMP .. '","key":"' .. n .. '"}\n'
end

--- Runs body with a fresh rotation over a temporary journal.
--- @param options table|nil { before = string, offset = integer, date = string, ledger = table }
local function with_rotation(options, body)
	options = options or {}
	helpers.with_stub_scope(SLOTS, function()
		helpers.load_with_stubs("core.logger.engine.logger")
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		for _, name in ipairs({ "fs", "json", "sqlite3", "timer" }) do package.loaded["hs." .. name] = _G.hs[name] end
		package.loaded["metrics.engine.privacy.text_cipher"] = {
			is_enabled = function() return false end, is_sealing = function() return false end,
			is_waiting = function() return false end, vault_state = function() return "absent" end,
			encrypt = function(_, _, text) return text end, decrypt = function(text) return text end,
		}
		if options.ledger then package.loaded["core.fs.adapters.ledger_append"] = options.ledger end
		local path = os.tmpname()
		if options.before then write_file(path, options.before) else os.remove(path) end
		local real_open, fault = io.open, {}
		io.open = function(target, mode)
			if target ~= path then return real_open(target, mode) end
			if fault.open and mode == "r" then return nil, "refused", 13 end
			return real_open(target, mode)
		end
		package.loaded["metrics.engine.journal.rotation"] = nil
		local rotation = require("metrics.engine.journal.rotation")
		rotation.init({ paths = { today_log_path = path }, state = {}, recovery_turn_bytes = 65536,
			today_log_offset = options.offset, today_log_date = options.date })
		local ok, failure = xpcall(body, debug.traceback, rotation, path, fault)
		io.open = real_open
		os.remove(path)
		if not ok then error(failure, 0) end
	end)
end

local function shortcut(key)
	return { type = "shortcut", timestamp = STAMP, key = key }
end

local function keys_of(items)
	local keys = {}
	for index, item in ipairs(items) do keys[index] = item.entry.key end
	return keys
end





-- ==================================
-- ==================================
-- ======= 1/ What Is Written =======
-- ==================================
-- ==================================

helpers.describe("journal appends: admitted rows", function()
	helpers.it("writes nothing for an empty batch or a batch holding an invalid row", function()
		with_rotation(nil, function(rotation, path)
			for _, batch in ipairs({ {}, "rows", { "row" }, { {} }, { shortcut("a"), { type = 3 } } }) do
				helpers.assert_eq(rotation.append_batch(batch), false)
			end
			helpers.assert_eq(rotation.append_log("row"), false)
			helpers.assert_eq(rotation.append_log({ key = "a" }), false)
			helpers.assert_eq(read_file(path), "")
			helpers.assert_nil(rotation.pending_entries())
		end)
	end)

	helpers.it("dates a row that carries no time, and keeps one line per row", function()
		with_rotation(nil, function(rotation, path)
			helpers.assert_eq(rotation.append_log({ type = "shortcut", key = "a" }), true)
			local disk = read_file(path)
			helpers.assert_true(disk:match('"timestamp":"%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d%.%d%d%d"') ~= nil)
			helpers.assert_eq(select(2, disk:gsub("\n", "")), 1)
			helpers.assert_eq(disk:sub(-1), "\n")
		end)
	end)

	helpers.it("writes no row of a batch when one of them cannot be encoded", function()
		with_rotation(nil, function(rotation, path)
			local broken = { type = "shortcut", timestamp = STAMP }
			broken.key = broken
			helpers.assert_eq(rotation.append_batch({ shortcut("a"), broken }), false)
			helpers.assert_eq(read_file(path), "")
			helpers.assert_eq(rotation.append_log(shortcut("b")), true)
			helpers.assert_eq(keys_of(rotation.read_new_entries()), { "b" })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Tail Reading =======
-- ===============================
-- ===============================

helpers.describe("journal tail read: limits", function()
	helpers.it("returns 5000 rows per turn and the rest on the next one", function()
		local lines = {}
		for i = 1, 5001 do lines[i] = row(i) end
		with_rotation({ before = table.concat(lines) }, function(rotation)
			local items, offset, status = rotation.read_new_entries()
			helpers.assert_eq({ #items, status }, { 5000, rotation.READ_STATUS_BATCH })
			helpers.assert_eq(offset, #table.concat(lines, "", 1, 5000))
			rotation.set_offset(offset, "2026-03-04")
			local rest, last, final = rotation.read_new_entries()
			helpers.assert_eq({ keys_of(rest)[1], #rest, final }, { "5001", 1, rotation.READ_STATUS_EOF })
			helpers.assert_eq(last, #table.concat(lines))
		end)
	end)

	helpers.it("passes over unreadable or incomplete lines and counts past them", function()
		local text = "torn{\n" .. '{"timestamp":"' .. STAMP .. '"}\n' .. '{"type":"shortcut"}\n'
			.. '{"type":1,"timestamp":"' .. STAMP .. '"}\n' .. '{"type":"shortcut","timestamp":1}\n' .. row("z")
		with_rotation({ before = text }, function(rotation)
			local items, offset, status = rotation.read_new_entries()
			helpers.assert_eq(keys_of(items), { "z" })
			helpers.assert_eq(items[1].raw, row("z"):sub(1, -2))
			helpers.assert_eq({ offset, status }, { #text, rotation.READ_STATUS_EOF })
		end)
	end)

	helpers.it("starts after the committed offset and answers EOF once there", function()
		local text = row("a") .. row("b")
		with_rotation({ before = text, offset = #row("a"), date = "2026-03-03" }, function(rotation)
			local items, offset = rotation.read_new_entries()
			helpers.assert_eq(keys_of(items), { "b" })
			helpers.assert_eq(offset, #text)
			helpers.assert_eq(rotation.get_date(), "2026-03-03", "an older day keeps its date until it rotates")
			rotation.set_offset(offset, "2026-03-03")
			local none, at, status = rotation.read_new_entries()
			helpers.assert_eq({ #none, at, status }, { 0, #text, rotation.READ_STATUS_EOF })
		end)
	end)

	helpers.it("dates an undated journal with today", function()
		with_rotation(nil, function(rotation)
			rotation.read_new_entries()
			helpers.assert_eq(rotation.get_date(), os.date("%Y-%m-%d"))
		end)
	end)

	helpers.it("fails and keeps the offset when the journal is shorter than it", function()
		with_rotation({ before = row("a"), offset = 4096 }, function(rotation)
			local items, offset, status = rotation.read_new_entries()
			helpers.assert_eq({ #items, offset, status }, { 0, 4096, rotation.READ_STATUS_FAILED })
		end)
	end)

	helpers.it("still accepts rows after a refused open that was not a missing file", function()
		with_rotation({ before = row("a") }, function(rotation, _, fault)
			fault.open = true
			local items, offset, status = rotation.read_new_entries()
			helpers.assert_eq({ #items, offset, status }, { 0, 0, rotation.READ_STATUS_FAILED })
			fault.open = false
			helpers.assert_eq(rotation.append_log(shortcut("b")), true)
			helpers.assert_eq(keys_of(rotation.read_new_entries()), { "a", "b" })
		end)
	end)

	helpers.it("refuses rows once a consumed journal has been removed", function()
		with_rotation({ before = row("a") }, function(rotation, path)
			local _, offset = rotation.read_new_entries()
			rotation.set_offset(offset, "2026-03-04")
			os.remove(path)
			local _, _, status = rotation.read_new_entries()
			helpers.assert_eq(status, rotation.READ_STATUS_FAILED)
			helpers.assert_eq(rotation.append_log(shortcut("b")), false)
			helpers.assert_nil(read_file(path))
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Day Rollover =======
-- ===============================
-- ===============================

--- A ledger owner that records each call and answers from a script.
local function ledger(answers)
	local log = {}
	local function take(name, ...)
		log[#log + 1] = { name, ... }
		return table.remove(answers, 1)(...)
	end
	return {
		rollover = function(...) return take("rollover", ...) end,
		recover = function(...) return take("recover", ...) end,
	}, log
end

helpers.describe("journal rollover: what the owner receives", function()
	helpers.it("archives under the old date and restarts empty from the new one", function()
		local owner, log = ledger({ function(_, _, _, _, next_date, reset) return reset(next_date, {}) end })
		with_rotation({ before = row("a"), offset = #row("a"), date = "2026-03-03", ledger = owner }, function(rotation)
			local today = os.date("%Y-%m-%d")
			helpers.assert_eq(rotation.rollover("/virtual/data.sql", rotation.READ_STATUS_EOF,
				function() return true end), true)
			helpers.assert_eq({ log[1][4], log[1][5], log[1][6] }, { #row("a"), "2026-03-03", today })
			helpers.assert_eq({ rotation.get_offset(), rotation.get_date() }, { 0, today })
		end)
	end)

	helpers.it("stays pending, and takes no row, while the cache reset is refused", function()
		local refuse = function(_, _, _, _, next_date, reset) return reset(next_date, {}) end
		local owner, log = ledger({ refuse, refuse })
		with_rotation({ date = "2026-03-03", ledger = owner }, function(rotation)
			local verdict = "done"
			local function reset() return verdict end
			helpers.assert_eq(rotation.rollover("/virtual/data.sql", rotation.READ_STATUS_EOF, reset), false)
			helpers.assert_eq(rotation.get_date(), "2026-03-03")
			helpers.assert_eq(rotation.append_log(shortcut("b")), false)
			verdict = true
			helpers.assert_eq(rotation.rollover("/virtual/data.sql", rotation.READ_STATUS_FAILED, reset), true)
			helpers.assert_eq(log[2][1], "rollover", "a refused reset is prepared again, not only cleaned")
		end)
	end)

	helpers.it("refuses a reset for another date than the one it captured", function()
		local owner = ledger({ function(_, _, _, _, _, reset) return reset("1999-01-01", {}) end })
		with_rotation({ date = "2026-03-03", ledger = owner }, function(rotation)
			local resets = 0
			helpers.assert_eq(rotation.rollover("/virtual/data.sql", rotation.READ_STATUS_EOF,
				function() resets = resets + 1; return true end), false)
			helpers.assert_eq(resets, 0)
			helpers.assert_eq(rotation.get_date(), "2026-03-03")
		end)
	end)

	helpers.it("does not start while a row is still waiting for the disk", function()
		local owner, log = ledger({})
		with_rotation({ ledger = owner }, function(rotation, path)
			helpers.assert_eq(rotation.append_log(shortcut("a")), true)
			local held = shortcut("b")
			local real_write = getmetatable(io.stdout).__index.write
			getmetatable(io.stdout).__index.write = function() return nil, "disk full" end
			local accepted = rotation.append_log(held)
			getmetatable(io.stdout).__index.write = real_write
			helpers.assert_eq(accepted, false)
			local waiting = rotation.pending_entries()
			helpers.assert_eq(#waiting, 1)
			helpers.assert_true(waiting[1] == held)
			waiting[1] = nil
			helpers.assert_eq(#rotation.pending_entries(), 1, "the caller gets a copy")
			helpers.assert_eq(rotation.rollover("/virtual/data.sql", rotation.READ_STATUS_EOF,
				function() return true end), false)
			helpers.assert_eq(#log, 0)
			helpers.assert_eq(rotation.append_batch({ held, shortcut("c") }), false)
			helpers.assert_eq(rotation.append_batch({ held }), true)
			helpers.assert_nil(rotation.pending_entries())
			helpers.assert_eq(select(2, read_file(path):gsub("\n", "")), 2)
		end)
	end)
end)
