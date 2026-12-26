--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_interrupted.lua

--- ==============================================================================
--- MODULE: An Interrupted Or Refused Purge
--- DESCRIPTION:
--- The tombstone is durable before data.sql is rewritten: a stop or a refused
--- replacement loses nothing, and the next start finishes the rewrite.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.purge_ledger_world")

local PURGED, row = World.PURGED, World.row

--- A complete batch holding a row whose shape names no value list.
local function odd_batch(device_id, id, ts, text)
	return "\n-- === ingest batch 2020-01-01 00:00:00.000 (offset 0 -> 0, 1 entry(ies)) ===\nBEGIN TRANSACTION;\n"
		.. "INSERT OR IGNORE INTO events_typing(device_id,id,ts,date,app,text) SELECT '" .. device_id .. "'," .. id
		.. ",'" .. ts .. "','" .. ts:sub(1, 10) .. "','Editor','" .. text .. "';\nCOMMIT;\n"
end

helpers.describe("a purge stopped between its tombstone and the rewrite", function()
	helpers.it("is finished by the next start, losing no later row", function()
		World.with(function(world)
			-- The unreadable row follows a purged one: the rule judges it by that row
			world.run({ steps = { { "type", rows = { row(World.LATER, "keptstored"), row(World.BEFORE, PURGED) } } } })
			local folder = world.folder()
			World.append(folder .. "data.sql", odd_batch(world.ids.a, 9001, World.BEFORE, PURGED .. " odd"))
			local stopped = world.run({ stop_at_replace = true, steps = { { "purge" } } })
			helpers.assert_eq(stopped.stopped, true)
			local ledger = world.ledger()
			helpers.assert_true(ledger:find("'metrics_purge'", 1, true) ~= nil, "the tombstone is durable first")
			helpers.assert_true(ledger:find("keptstored", 1, true) ~= nil, "the stop loses nothing")
			World.append(folder .. "data.sql", odd_batch(world.ids.a, 9002, World.LATER, "keptodd"))
			World.append(folder .. "today.log", World.journal_line(World.BEFORE, PURGED .. " pending")
				.. World.journal_line(World.LATER, "keptpending"))

			local resumed = world.run({})
			helpers.assert_eq(world.holding(PURGED), {}, "files still holding the purged word")
			helpers.assert_true(world.ledger():find("keptodd", 1, true) ~= nil, "a later unreadable row is kept")
			World.assert_framed(world.ledger())
			local texts = table.concat(resumed.rows, " ")
			for _, kept in ipairs({ "keptstored", "keptpending" }) do
				local _, count = texts:gsub(kept, "")
				helpers.assert_eq(count, 1, kept)
			end
			helpers.assert_true(texts:find(PURGED, 1, true) == nil, "a purged row came back")
		end)
	end)
end)

helpers.describe("a purge whose rewrite is refused", function()
	helpers.it("says it is not finished, leaves no copy of the text, and the next start finishes it", function()
		World.with(function(world)
			world.run({ steps = { { "type", rows = { row(World.BEFORE, PURGED) } } } })
			local refused = world.run({ refuse_replace = true, steps = { { "purge" } } })
			helpers.assert_eq(#refused.replies, 1, "the page gets one answer")
			local reply = refused.replies[1]
			helpers.assert_true(not (reply.ok == true and reply.state == nil), "the purge is not reported finished")
			local ledger_name = "by_device/" .. world.ids.a .. "/data.sql"
			for _, name in ipairs(world.holding(PURGED)) do
				helpers.assert_eq(name, ledger_name, "a copy of the text stays after the failure")
			end
			world.run({})
			helpers.assert_eq(world.holding(PURGED), {}, "files still holding the purged word")
		end)
	end)
end)
