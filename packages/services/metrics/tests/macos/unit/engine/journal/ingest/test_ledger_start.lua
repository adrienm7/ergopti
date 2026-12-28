--- tests/unit/metrics/engine/journal/ingest/test_ledger_start.lua

--- ==============================================================================
--- MODULE: Log Manager Start Tests
--- DESCRIPTION:
--- What a start writes, hands to its parts, refuses and reports.
---
--- FEATURES & RATIONALE:
--- 1. A start that half succeeds counts into a store nothing reads.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")
local Recovery = require("tests.support.metrics.log_manager_recovery_world")

--- Records what one port's init received.
local function spy(world, module, name)
	local port = package.loaded[module]
	port.init = function(options) world[name] = options end
end

--- Starts a computer with no identity yet and records what its parts received.
local function first_start(before, body)
	World.with(function(world)
		world.commands = {}
		world.hs = { execute = function(command)
			world.commands[#world.commands + 1] = command
			return "HOST-UUID-1234\n"
		end }
		world.attributes = function() return nil end
		spy(world, "metrics.engine.journal.sqlite_writer", "writer")
		spy(world, "metrics.engine.aggregator.aggregator", "walker")
		spy(world, "metrics.engine.reader.export", "export")
		if before then before(world) end
	end, body)
end

local function created(world, ending)
	for _, file in ipairs(world.created) do
		if file.path:sub(-#ending) == ending then return file end
	end
end

helpers.describe("a first start", function()
	helpers.it("creates its folders and hands one identity to every part", function()
		first_start(nil, function(_, world)
			local device = world.writer.device_id
			helpers.assert_eq({ world.writer.device_obj.device_id, world.walker.device_id, world.export.device_id },
				{ device, device, device })
			local commands = table.concat(world.commands, "\n")
			for _, folder in ipairs({ "/virtual/metrics/'", "/virtual/metrics/by_device/" .. device .. "/'" }) do
				helpers.assert_true(commands:find(folder, 1, true) ~= nil, folder .. " in " .. commands)
			end
			World.says(world, "start Initializing log manager…")
		end)
	end)

	helpers.it("keeps the hot-path log out of Git", function()
		first_start(function()
			package.loaded["core.fs.adapters.file_system"].path_status = function() return "absent" end
		end, function(_, world)
			local body = created(world, ".gitignore").body
			helpers.assert_true(body:match("^#[^\n]+\n") ~= nil, body)
			helpers.assert_true(body:find("\ntoday.log\n", 1, true) ~= nil, body)
		end)
	end)

	helpers.it("takes the identity another starter published first", function()
		first_start(function(world)
			world.create = function(path, body)
				if not path:find("device.json", 1, true) then return true, "created" end
				local winner = require("hs.json").decode(body)
				winner.name = "Winner"
				world.files[path] = require("hs.json").encode(winner)
				return false, "exists"
			end
		end, function(_, world)
			helpers.assert_eq(world.writer.device_obj.name, "Winner")
		end)
	end)

	helpers.it("refuses to start without a published identity", function()
		first_start(function(world)
			world.create = function(path)
				if path:find("device.json", 1, true) then return false, "error" end
				return true, "created"
			end
		end, function(_, world)
			helpers.assert_eq(world.initialised, false)
			helpers.assert_nil(World.logged(world, "M.init() raised"))
		end)
	end)

	helpers.it("names the Git exclusion whose publication stays incomplete", function()
		first_start(function(world)
			package.loaded["core.fs.adapters.file_system"].path_status = function() return "absent" end
			world.create = function() return false, "error", "read-only" end
		end, function(_, world)
			World.says(world, "error M.init(): metrics Git exclusion publication remains incomplete")
		end)
	end)
end)

helpers.describe("a start without a usable configuration", function()
	for _, case in ipairs({ { "nothing" }, { "no cache folder", { LOG_DIR = "/virtual/metrics" } } }) do
		helpers.it("is refused with " .. case[1], function()
			World.with(function(world) spy(world, "metrics.engine.journal.sqlite_writer", "writer") end,
				function(manager, world)
					manager.stop()
					package.loaded["metrics.engine.journal.log_manager"] = nil
					local fresh = require("metrics.engine.journal.log_manager")
					world.logs = {}
					helpers.assert_eq(fresh.init(case[2]), false)
					World.says(world, "error M.init(): invalid core_state")
					helpers.assert_nil(World.logged(world, "M.init() raised"))
					helpers.assert_eq(fresh.kept_cache_copies(), {})
					helpers.assert_nil(fresh.ledger_for_rewrite())
				end)
		end)
	end
end)

--- Starts with the cache port changed by `shape`.
local function broken(shape, cause)
	first_start(function(world) shape(world, package.loaded["metrics.engine.journal.sqlite_writer"]) end,
		function(manager, world)
			helpers.assert_eq(world.initialised, false)
			World.says(world, "M.init() raised; initialization was rejected: " .. cause)
			helpers.assert_eq(manager.kept_cache_copies(), {})
			helpers.assert_nil(manager.ledger_for_rewrite())
		end)
end

helpers.describe("a start that cannot recover its ledger", function()
	local function refusing_recovery()
		package.loaded["core.fs.adapters.ledger_append"].recover = function() return false end
	end

	helpers.it("needs the cache for a pending recovery", function()
		broken(function(_, writer)
			writer.open_db = function() return false end
			refusing_recovery()
		end, "pending canonical ledger recovery requires the SQLite cache")
	end)

	helpers.it("stops when the recovery is refused", function()
		broken(function() refusing_recovery() end, "pending canonical ledger recovery was refused")
	end)

	helpers.it("stops when a fresh cache cannot record its replay", function()
		broken(function(world) world.refuse = "local_ledger_replay" end,
			"the fresh cache cannot record its pending ledger replay")
	end)

	helpers.it("warns when only the journal can be written", function()
		first_start(function()
			package.loaded["metrics.engine.journal.sqlite_writer"].open_db = function() return false end
			package.loaded["metrics.engine.journal.rotation"].is_initialized = function() return false end
		end, function(_, world)
			World.says(world, "warn SQLite cache unavailable")
			helpers.assert_eq(world.initialised, true)
		end)
	end)
end)

helpers.describe("what a start restores", function()
	for _, case in ipairs({ { "no row", {} }, { "an unreadable row", { { value = "x" } } } }) do
		helpers.it("reads the journal from its start with " .. case[1], function()
			World.with(function(world)
				world.rows["key='today_log_offset'"] = case[2]
			end, function(_, world)
				helpers.assert_eq(world.rotation_init.today_log_offset, 0)
			end)
		end)
	end

	helpers.it("ignores a stored context that is not a table", function()
		World.with(function(world) world.rows["key='ngram_ctx_json'"] = { { value = "5" } } end,
			function(_, world) helpers.assert_eq(world.ctx, {}) end)
	end)

	helpers.it("gives empty totals to a state without any and keeps existing ones", function()
		World.with(function(_, state) state.today_idx, state.manifest = nil, nil end, function(_, _, state)
			helpers.assert_eq({ state.today_idx, state.manifest }, { {}, {} })
		end)
		World.with(function(_, state) state.today_idx, state.manifest = { a = 1 }, { b = 2 } end,
			function(_, _, state) helpers.assert_eq({ state.today_idx, state.manifest }, { { a = 1 }, { b = 2 } }) end)
	end)

	for _, case in ipairs({ { "removed", true, 0 }, { "not removed", false, 1 } }) do
		helpers.it("reports a saved Studio read " .. case[1], function()
			World.with(function(world)
				world.attributes = function() return nil end
				package.loaded["metrics.engine.studio_snapshot"].retire = function() return case[2] end
			end, function(_, world)
				helpers.assert_eq(World.count(world, "SQLite cache could not be removed."), case[3])
			end)
		end)
	end

	helpers.it("keeps the copy of an old token cache only once", function()
		for _, present in ipairs({ false, true }) do
			World.with(function(world)
				Recovery.known_device(world)
				world.rows.aggregate_cache_revision = { { value = "2" } }
				world.attributes = function(path)
					if path:find(".pre-ngram", 1, true) and not present then return nil end
					return { mode = "file", size = 1 }
				end
				local writer = package.loaded["metrics.engine.journal.sqlite_writer"]
				local open = writer.open_db
				writer.open_db = function()
					local exec = world.db.exec
					function world.db:exec(sql)
						if sql:find("VACUUM INTO", 1, true) then world.copied = true end
						return exec(self, sql)
					end
					return open()
				end
			end, function(_, world) helpers.assert_eq(world.copied == true, not present) end)
		end
	end)
end)
