--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_broken_cache.lua

--- ==============================================================================
--- MODULE: Regression - a purge is not held back by a cache that holds nothing
--- DESCRIPTION:
--- With the metrics off nothing repairs the cache. One left empty by a start that
--- was stopped, or no longer a database, holds no position to send back, yet it
--- refused the purge at every start: the text stayed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.purge_ledger_world")

local PURGED, row = World.PURGED, World.row

--- Rewrites the bytes of a device's cache.
local function break_cache(world, device, change)
	local path = world.temporary .. "/cache-" .. device .. "/" .. world.ids[device] .. "/db.sqlite"
	local content = change(World.read(path))
	local file = assert(io.open(path, "wb"))
	assert(file:write(content))
	assert(file:close())
end

helpers.describe("a purge with the metrics off over a cache", function()
	for name, change in pairs({
		["emptied to 0 byte"] = function() return "" end,
		["of bytes that are no database"] = function() return string.rep("no database ", 1000) end,
		["whose tables are all unreadable"] = function(content) return content:sub(1, 100) .. string.rep("\255", #content - 100) end,
	}) do
		helpers.it(name .. " still erases the text", function()
			World.with(function(world)
				world.run({ steps = { { "type", rows = { row(World.BEFORE, PURGED), row(World.LATER, "keptstored") } } } })
				world.run({ device = "b", steps = { { "purge" } } })
				break_cache(world, "a", change)
				local off = world.run({ off = true })
				helpers.assert_eq(world.holding(PURGED, world.folder("a")), {}, table.concat(off.logs, "\n"))
				helpers.assert_true(world.ledger("a"):find("keptstored", 1, true) ~= nil, "the later row stays")
				helpers.assert_eq(world.run({ off = true }).replacements, 0, "the pass was recorded")
			end)
		end)
	end
end)
