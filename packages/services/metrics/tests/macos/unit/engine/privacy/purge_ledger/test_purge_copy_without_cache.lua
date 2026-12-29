--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_copy_without_cache.lua

--- ==============================================================================
--- MODULE: Regression - the safety copy is refreshed without a cache to ask
--- DESCRIPTION:
--- With the metrics off, only the cache said that data.sql is sealed. A cache that
--- was gone or broken said nothing, and the copy kept the purged text until the
--- metrics were switched on again. data.sql itself now answers, and one text left
--- in clear in it still keeps it out of the user's folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.purge_ledger_world")

local PURGED, KEPT = World.PURGED, "keptstored"
local LOST = {
	["gone"] = function(path) assert(os.remove(path)) end,
	["empty"] = function(path) assert(io.open(path, "wb")):close() end,
	["no database"] = function(path)
		local file = assert(io.open(path, "wb"))
		assert(file:write(("no database "):rep(1000)))
		assert(file:close())
	end,
}

--- Runs a case whose copy holds a text another device purged since.
--- @param sealing boolean Whether the rows were stored sealed.
local function with_stale_copy(sealing, body)
	World.with(function(world)
		assert(os.execute("mkdir '" .. world.temporary .. "/cloud'"))
		world.run({ copy = true, sealing = sealing, steps = { { "type",
			rows = { World.row(World.BEFORE, PURGED), World.row(World.LATER, KEPT) } }, { "copy" } } })
		world.run({ device = "b", steps = { { "purge" } } })
		function world.cache() return world.temporary .. "/cache-a/" .. world.ids.a .. "/db.sqlite" end
		function world.copied()
			return World.read(world.temporary .. "/cloud/metrics/by_device/" .. world.ids.a .. "/data.sql")
		end
		helpers.assert_true(world.copied():find(PURGED, 1, true) ~= nil, "the copy holds the text before the purge")
		body(world)
	end)
end

local function assert_refreshed(world, outcome)
	helpers.assert_true(world.ledger():find(PURGED, 1, true) == nil, "data.sql holds the purged text")
	helpers.assert_true(world.ledger():find(KEPT, 1, true) ~= nil, "the later row stays")
	helpers.assert_eq({ world.copied() == world.ledger(), outcome.owed }, { true, false }, table.concat(outcome.logs, "\n"))
end

--- Checks that nothing left for the folder, and that it is still owed.
local function assert_held(world, outcome, before)
	helpers.assert_eq({ world.copied() == before, outcome.owed, outcome.copies }, { true, true, 0 })
end

helpers.describe("the safety copy after a purge, with the metrics off", function()
	for name, lose in pairs(LOST) do
		helpers.it("is refreshed from a sealed ledger when the cache is " .. name, function()
			with_stale_copy(true, function(world)
				lose(world.cache())
				assert_refreshed(world, world.run({ copy = true, off = true, later = true }))
			end)
		end)

		helpers.it("keeps a ledger in clear out of the folder when the cache is " .. name, function()
			with_stale_copy(false, function(world)
				local before = world.copied()
				lose(world.cache())
				assert_held(world, world.run({ copy = true, off = true, later = true }), before)
			end)
		end)
	end

	helpers.it("is refreshed by a later start when the first one ended too soon", function()
		with_stale_copy(true, function(world)
			LOST.gone(world.cache())
			helpers.assert_eq(world.run({ copy = true, off = true }).owed, true)
			assert_refreshed(world, world.run({ copy = true, off = true, later = true }))
		end)
	end)

	helpers.it("waits for the open vault, whatever the ledger holds", function()
		with_stale_copy(true, function(world)
			local before = world.copied()
			LOST.gone(world.cache())
			assert_held(world, world.run({ copy = true, off = true, later = true, vault_locked = true }), before)
		end)
	end)

	for name, clear in pairs({
		["a row in clear"] = "INSERT OR IGNORE INTO events_hotstring (device_id, id, trigger) VALUES ('%s', 9, 'inclear');\n",
		["a formatted copy of a text"] = "INSERT OR IGNORE INTO events_typing (device_id, id, rich_text) VALUES ('%s', 9, 'inclear');\n",
		["a statement cut short"] = "INSERT OR IGNORE INTO events_typing (device_id, id, text) VALUES ('%s', 9, 'inclear",
		["a statement of another form"] = "UPDATE events_typing SET text='inclear' WHERE device_id='%s';\n",
		["a row of another device"] = "INSERT OR IGNORE INTO events_typing (device_id, id, text) VALUES ('x%s', 9, 'inclear');\n",
	}) do
		helpers.it("keeps out of the folder a sealed ledger with " .. name, function()
			with_stale_copy(true, function(world)
				local before = world.copied()
				-- After the last row, all later than the purge, so that it stays
				World.append(world.folder("a") .. "data.sql", (clear:format(world.ids.a)))
				LOST.gone(world.cache())
				local outcome = world.run({ copy = true, off = true, later = true })
				helpers.assert_true(world.ledger():find("inclear", 1, true) ~= nil, "the rewrite kept it")
				assert_held(world, outcome, before)
			end)
		end)
	end
end)
