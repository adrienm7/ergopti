--- tests/unit/metrics/engine/reader/test_rebuild_snapshot_pace.lua

--- ==============================================================================
--- MODULE: How Long The Copy Of The Cache May Hold The Keyboard (macOS)
--- DESCRIPTION:
--- A rebuild first copies the whole statistics cache on the main thread, which
--- also delivers the keys. The copy goes 128 pages at a time and gives the thread
--- back after each piece: a larger piece would be felt while typing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Snapshot = require("metrics.engine.reader.rebuild_snapshot")

local MAX_PAGES = 128

--- A connection whose revision never changes.
local function connection()
	return {
		nrows = function()
			local given = false
			return function()
				if given then return nil end
				given = true
				return { data_version = 1, n = 0 }
			end
		end,
		close = function() return 0 end,
	}
end

helpers.describe("the copy of the cache a rebuild starts from", function()
	helpers.it("pauses after every piece of 128 pages", function()
		local owner, order = connection(), {}
		local sqlite = { OK = 0, DONE = 101, open = connection, backup_init = function()
			return {
				step = function(_, pages)
					order[#order + 1] = pages
					return #order < 5 and 0 or 1
				end,
				finish = function() return 0 end,
			}
		end }
		local lease = { acquire = function() return true end, release = function() return true end }
		local snapshot, reason = Snapshot.open(owner, sqlite, {}, function() return owner end,
			function() order[#order + 1] = "pause" end, nil, nil, lease)
		helpers.assert_eq({ snapshot, reason }, { nil, "snapshot refused: source snapshot step refused" })
		helpers.assert_eq(order, { MAX_PAGES, "pause", MAX_PAGES, "pause", MAX_PAGES })
	end)
end)
