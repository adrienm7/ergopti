--- tests/unit/metrics/engine/journal/test_log_manager_repair_hooks.lua

--- ==============================================================================
--- MODULE: History Repair Asked By The Log Manager
--- DESCRIPTION:
--- The repair of the history file rewrites the only lasting copy of the
--- statistics: it must start only between two ingests, never beside a purge, and
--- stop with the metrics.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

--- Records what the log manager asks of the repair.
local function repair()
	local asked = {}
	local port = package.loaded["metrics.engine.journal.id_repair"]
	for _, name in ipairs({ "advance", "cancel" }) do
		port[name] = function() asked[#asked + 1] = name return "done" end
	end
	return asked
end

helpers.describe("the repair of the history file", function()
	helpers.it("goes on once the journal is read to its end", function()
		World.with(nil, function(manager)
			local asked = repair()
			manager.ingest_once()
			helpers.assert_eq(asked, { "advance" })
		end)
	end)

	helpers.it("waits while lines of the journal are still to be read", function()
		World.with(nil, function(manager, world)
			local asked = repair()
			world.turns = { { { { entry = { type = "app_switch" } } }, 42, "more" } }
			manager.ingest_once()
			helpers.assert_eq(asked, {})
		end)
	end)

	helpers.it("waits while a purge writes the same file", function()
		World.with(nil, function(manager, world)
			local asked = repair()
			world.history_rewrite = "running"
			manager.ingest_once()
			helpers.assert_eq(asked, {})
		end)
	end)

	helpers.it("clears at a start what a repair cut short left beside the file", function()
		local swept = {}
		World.with(function(world)
			World.known_device(world)
			package.loaded["metrics.engine.journal.id_repair"].sweep = function(path) swept[#swept + 1] = path end
		end, function() end)
		helpers.assert_eq(swept, { "/virtual/metrics/by_device/mine/data.sql" })
	end)

	helpers.it("ends with the metrics", function()
		World.with(nil, function(manager)
			local asked = repair()
			helpers.assert_eq(manager.stop(), true)
			helpers.assert_eq(asked[#asked], "cancel")
		end)
	end)
end)

helpers.describe("an empty history file", function()
	--- @param offset integer What an earlier start said it had replayed.
	local function replayed(offset)
		local ok
		World.with(function(world)
			world.attributes = function() return { size = 0, mode = "file" } end
		end, function(manager)
			local db = package.loaded["metrics.engine.journal.sqlite_writer"].get_db()
			ok = manager._replay_local_data_sql(db, { version = 1, offset = offset })
		end)
		return ok
	end

	helpers.it("has nothing to replay, unless a start had already read some of it", function()
		helpers.assert_eq({ replayed(0), replayed(1) }, { true, false })
	end)
end)

helpers.describe("a replay that goes on over another history file", function()
	--- @return integer from The byte the replay goes on from.
	local function from(offset, size)
		local read_from
		World.with(function(world)
			world.attributes = function() return { size = size, mode = "file" } end
		end, function(manager, world)
			world.steps = { function(options)
				read_from = options.state.offset
				return "done", world.cursor
			end }
			local db = package.loaded["metrics.engine.journal.sqlite_writer"].get_db()
			helpers.assert_eq(manager._replay_local_data_sql(db, { version = 1, offset = offset }), true)
		end)
		return read_from
	end

	helpers.it("reads a shorter file from its first byte, and one read to its end no more", function()
		helpers.assert_eq({ from(11, 10), from(10, 10), from(4, 10) }, { 0, 10, 4 })
	end)
end)
