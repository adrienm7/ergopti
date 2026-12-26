--- tests/unit/metrics/engine/journal/ingest/test_ledger_store_queries.lua

--- ==============================================================================
--- MODULE: Store Question Tests
--- DESCRIPTION:
--- The questions the manager asks its cache before a purge is answered or a walk
--- restarted, run by a real SQLite over rows that do and do not match.
---
--- FEATURES & RATIONALE:
--- 1. A question matching the wrong row reports an unpurged history as purged.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")

local function quoted(text)
	return "'" .. tostring(text):gsub("'", "''") .. "'"
end

--- Requests a purge over a store holding one system event.
--- @param stored function Receives the tombstone's instant; returns action, utc.
local function purge(stored, expected)
	World.with(nil, function(manager, world)
		local answers = {}
		World.answer_with_sqlite(world, "FROM events_system WHERE action=", function()
			local tombstone = world.appended[#world.appended]
			local action, utc = stored(tombstone.utc)
			return "CREATE TABLE events_system(action TEXT, metadata_json TEXT);\n"
				.. "INSERT INTO events_system VALUES(" .. quoted(action) .. ","
				.. quoted('{"utc":"' .. utc .. '"}') .. ");"
		end)
		manager.request_metrics_maintenance("purge", function(done) answers[#answers + 1] = done end)
		helpers.assert_eq(answers, { expected })
	end)
end

helpers.describe("the purge the dashboard asked for", function()
	helpers.it("is done when the store holds its own row", function()
		purge(function(utc) return "metrics_purge", utc end, true)
	end)

	helpers.it("is not done for an earlier purge's row", function()
		purge(function() return "metrics_purge", "2001-01-01 00:00:00.000" end, false)
	end)

	helpers.it("is not done for another event of the same instant", function()
		purge(function(utc) return "wake", utc end, false)
	end)
end)

--- Opens a vault over a store holding one unread mark.
local function reread(key, tried, started)
	World.with(nil, function(manager, world)
		World.answer_with_sqlite(world, "SELECT key FROM meta", function()
			return "CREATE TABLE meta(key TEXT, value TEXT);\nINSERT INTO meta VALUES("
				.. quoted(key) .. "," .. quoted(tried) .. ");"
		end)
		package.loaded["metrics.engine.privacy.text_cipher"].readable_keys = function() return "k1" end
		world.db.sql = {}
		manager.reread_sealed()
		manager.ingest_once()
		helpers.assert_eq(World.sent(world, "SET value='0' WHERE key='aggregate_cache_revision'"), started)
	end)
end

helpers.describe("the sealed rows a new key may open", function()
	helpers.it("are walked again when a mark was tried with other keys", function()
		reread("aggregate_unread:other", "k0", true)
	end)

	helpers.it("are left alone when the mark already tried these keys", function()
		reread("aggregate_unread:other", "k1", false)
	end)

	helpers.it("are left alone when only other settings differ", function()
		reread("ngram_ctx_json", "k0", false)
	end)

	helpers.it("do not delay the new rows when nothing is left to walk", function()
		World.with(nil, function(manager, world)
			world.turns = { World.turn(30, "eof", { type = "shortcut" }) }
			manager.reread_sealed()
			manager.ingest_once()
			helpers.assert_eq(world.offset, 30)
		end)
	end)

	helpers.it("are walked once per opened vault", function()
		World.with(nil, function(manager, world)
			world.rows["SELECT key FROM meta"] = { { key = "aggregate_unread:other" } }
			world.db.sql = {}
			manager.reread_sealed()
			manager.ingest_once()
			manager.ingest_once()
			helpers.assert_eq(World.count(world, "info A key was added"), 1)
		end)
	end)
end)
