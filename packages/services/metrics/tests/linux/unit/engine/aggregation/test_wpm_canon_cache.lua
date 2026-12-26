--- tests/unit/metrics/engine/aggregation/test_wpm_canon_cache.lua

--- ==============================================================================
--- MODULE: Speed Readout Canon Cache
--- DESCRIPTION:
--- The shared canon the floating speed and the panel speed draw from is read
--- once, and a canon that cannot be read is reported and tried again.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")

local MODULE = "metrics.engine.wpm.constants"
local FILES = "core.fs.adapters.file_system"

--- The canon module over a file system that counts its reads and can be refused.
local function with_canon(body)
	local real = require(FILES)
	local world = { reads = 0, refuse = false }
	local files = setmetatable({ read = function(path, ...)
		world.reads = world.reads + 1
		if world.refuse then return nil, "injected refusal" end
		return real.read(path, ...)
	end }, { __index = real })
	World.with({ [FILES] = files }, { MODULE }, function(lines)
		local canon = require(MODULE)
		canon._reset()
		local ok, failure = pcall(body, canon, world, lines)
		canon._reset()
		if not ok then error(failure, 0) end
	end)
end

H.describe("speed readout canon", function()
	H.it("is read once and then answered from memory (canon-once)", function()
		with_canon(function(canon, world)
			local first = canon.load()
			H.assert_eq(type(first), "table")
			local reads = world.reads
			H.assert_true(rawequal(canon.load(), first), "the same canon is answered")
			H.assert_eq(world.reads, reads)
		end)
	end)

	H.it("is read again once forgotten, its ledger too (canon-forgotten)", function()
		with_canon(function(canon, world)
			local first, ledger = canon.load(), canon.ledger()
			H.assert_eq(type(ledger), "table")
			canon._reset()
			local reads = world.reads
			H.assert_true(not rawequal(canon.load(), first), "a canon read anew")
			H.assert_true(not rawequal(canon.ledger(), ledger), "a ledger read anew")
			H.assert_true(world.reads >= reads + 2, "both files are read again")
		end)
	end)

	H.it("that cannot be read is reported and tried again (canon-unreadable)", function()
		with_canon(function(canon, world, lines)
			world.refuse = true
			H.assert_nil(canon.load())
			H.assert_contains(World.said(lines, "error"), "readout canon is unusable")
			H.assert_eq(World.said(lines, "info"), "")
			world.refuse = false
			H.assert_eq(type(canon.load()), "table")
		end)
	end)
end)
