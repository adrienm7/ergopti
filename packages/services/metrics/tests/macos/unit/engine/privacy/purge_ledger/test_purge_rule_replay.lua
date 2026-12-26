--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_rule_replay.lua

--- ==============================================================================
--- MODULE: The Rewrite Of data.sql Follows The Shared Purge Rule
--- DESCRIPTION:
--- Each case of the shared vectors is written as a ledger, rewritten, and read
--- back: what is left of the file, in file order, is what the case says stays.
---
--- FEATURES & RATIONALE:
--- 1. Every item carries a word of its own, so its presence and its place in the
---    published file are both seen.
--- 2. This Mac's ledger is never a Linux one: a Linux case, whose rows are all in
---    UTC, is written with rows that carry the UTC offset.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local LedgerCursor = require("metrics.engine.journal.ledger_cursor")
local Rewrite = require("metrics.engine.journal.purge_rewrite")

local HEADER = "-- ergopti metrics — device d — schema_version 2\nPRAGMA foreign_keys = OFF;\n"

local function cases()
	local handle = assert(io.open(assert(Paths.shared("tests/corpus/keystats/purge_rewrite_vectors.json")), "rb"))
	local text = handle:read("a")
	handle:close()
	return Json.decode(text).cases
end

--- @return string statement One entry of a case, holding its word.
local function statement(entry, word, linux)
	if entry.unparsable then return "UPDATE events_typing SET text = '" .. word .. "';" end
	local row = entry.tombstone or entry
	local offset = row.utc_offset_min or (linux and 0) or "NULL"
	if entry.tombstone then
		return string.format("INSERT OR IGNORE INTO events_system (device_id, id, ts, date, app, action, metadata_json, "
			.. "utc_offset_min) VALUES ('d', 1, '%s', '%s', '%s', 'metrics_purge', '{\"utc\":\"%s\"}', %s);",
			row.ts, row.ts:sub(1, 10), word, row.utc, offset)
	end
	return string.format("INSERT OR IGNORE INTO events_typing (device_id, id, ts, date, text, utc_offset_min) VALUES "
		.. "('d', 1, '%s', '%s', '%s', %s);", row.ts, row.ts:sub(1, 10), word, offset)
end

--- @return string ledger The file of a case.
--- @return table marks { { text, stays } } in file order.
local function written(case)
	local parts, marks = { HEADER }, {}
	local function mark(text, stays) marks[#marks + 1] = { text = text, stays = stays } end
	for index, item in ipairs(case.items) do
		local stays, name = case.stays[index], "item" .. index .. "."
		if item.rollover then
			local line = string.format("-- === day rollover 2026-11-%02d -> 2026-11-%02d ===", index, index + 1)
			parts[#parts + 1] = "\n" .. line .. "\n"
			mark(line, stays)
		elseif item.batch then
			local line = string.format("-- === ingest batch 2026-12-26 11:00:0%d.000 (offset %d -> %d, %d entry(ies)) ===",
				index, item.batch.from, item.batch.to, #item.entries)
			mark(line, stays.batch)
			local lines = { "\n" .. line, "BEGIN TRANSACTION;" }
			for position, entry in ipairs(item.entries) do
				lines[#lines + 1] = statement(entry, name .. position .. ".", case.linux)
				mark(name .. position .. ".", stays.entries[position])
			end
			parts[#parts + 1] = table.concat(lines, "\n") .. "\nCOMMIT;\n"
		else
			parts[#parts + 1] = "\n" .. statement(item, name, case.linux) .. "\n"
			mark(name, stays)
		end
	end
	return table.concat(parts), marks
end

--- Rewrites a ledger to the end, one statement per slice.
--- @return string content What data.sql holds afterwards.
local function rewritten(ledger, purges)
	local source, stage, clock = ledger, "", 0
	local rewrite = Rewrite.new({ purges = purges, is_idle = function() return true end, budget_ms = 1,
		now_ms = function() clock = clock + 1; return clock end,
		files = {
			read = function(offset, count) return source:sub(offset + 1, offset + count) end,
			write = function(offset, text)
				stage = stage:sub(1, offset) .. text .. stage:sub(offset + #text + 1)
				return true
			end,
			discard = function() stage = "" end,
			publish = function() source = stage; return "done" end,
		} })
	local status
	for _ = 1, 1000 do
		status = rewrite.step()
		if status ~= "more" and status ~= "wait" then break end
	end
	helpers.assert_true(status == "done" or status == "unchanged", "the rewrite ended: " .. tostring(status))
	return source
end

--- Checks which marks stay, each after the one before it.
local function assert_stays(content, marks)
	local after = 1
	for _, mark in ipairs(marks) do
		local at, finish = content:find(mark.text, 1, true)
		helpers.assert_eq(at ~= nil, mark.stays, mark.text)
		if at then
			helpers.assert_true(at >= after, "out of file order: " .. mark.text)
			after = finish + 1
		end
	end
end

helpers.describe("data.sql rewritten by the shared purge rule", function()
	helpers.it("has cases to replay", function() helpers.assert_true(#cases() >= 19, "the shared vectors were not read") end)

	for _, case in ipairs(cases()) do
		helpers.it("keeps what the shared vectors say when " .. case.name, function()
			local ledger, marks = written(case)
			assert_stays(rewritten(ledger, case.purges), marks)
		end)
	end

	helpers.it("keeps the markers after the last batch, before a statement cut short", function()
		local purge = { ts = "2026-12-26 11:00:00.000", utc = "2026-12-26 10:00:00.000" }
		for ts, stays in pairs({ ["2026-12-26 09:00:00.000"] = false, ["2026-12-26 12:00:00.000"] = true }) do
			local ledger, marks = written({ items = {
				{ batch = { from = 0, to = 4 }, entries = { { ts = "2026-12-26 08:00:00.000", utc_offset_min = 0 } } },
				{ batch = { from = 4, to = 9 }, entries = { { ts = ts, utc_offset_min = 0 } } },
				{ rollover = true }, { rollover = true },
			}, stays = { { batch = false, entries = { false } }, { batch = true, entries = { stays } }, true, true } })
			marks[#marks + 1] = { text = "cutshort", stays = stays }
			assert_stays(rewritten(ledger .. "INSERT INTO events_typing VALUES ('cutshort", { purge }), marks)
		end
	end)

	helpers.it("keeps a batch never committed before the day rollover that follows it", function()
		local later = "2026-12-26 12:00:00.000"
		local ledger, marks = written({ items = {
			{ batch = { from = 0, to = 4 }, entries = { { ts = "2026-12-26 08:00:00.000", utc_offset_min = 0 } } },
			{ batch = { from = 4, to = 9 }, entries = { { ts = later, utc_offset_min = 0 } } },
			{ rollover = true },
			{ batch = { from = 0, to = 7 }, entries = { { ts = later, utc_offset_min = 0 } } },
		}, stays = { { batch = false, entries = { false } }, { batch = true, entries = { true } }, true,
			{ batch = true, entries = { true } } } })
		local torn, cut = ledger:gsub("COMMIT;\n(\n%-%- === day rollover)", "%1")
		helpers.assert_eq(cut, 1, "one batch lost its end")
		assert_stays(rewritten(torn, { { ts = "2026-12-26 11:00:00.000", utc = "2026-12-26 10:00:00.000" } }), marks)
	end)

	helpers.it("leaves the newest consumed position readable when offsets restarted with the day", function()
		local ledger = written({ items = {
			{ batch = { from = 0, to = 900 }, entries = { { ts = "2026-12-26 08:00:00.000", utc_offset_min = 0 } } },
			{ rollover = true },
			{ batch = { from = 0, to = 7 }, entries = { { ts = "2026-12-26 09:00:00.000", utc_offset_min = 0 } } },
		}, stays = { { entries = {} }, true, { entries = {} } } })
		local content = rewritten(ledger, { { ts = "2026-12-26 11:00:00.000", utc = "2026-12-26 10:00:00.000" } })
		helpers.assert_eq(LedgerCursor.cursor(content, #content).offset, 7)
	end)
end)
