--- tests/unit/metrics/engine/journal/id_repair/test_restarted_slices.lua

--- ==============================================================================
--- MODULE: A Repair While The Person Types
--- DESCRIPTION:
--- The repair works in short slices while rows are still appended. A row appended
--- at the wrong moment must be in the new file, a refusal must leave the former
--- one, and no slice may hold the keyboard for the length of the file.
--- ==============================================================================

local helpers = require("tests.helpers")
local Memory = require("tests.support.metrics.id_restarts_memory")

local typed, batch = Memory.typed, Memory.batch

--- Three old rows, then the numbers start again with four more.
local function damaged()
	return Memory.ledger(batch(typed(1, 1, "a1"), typed(2, 2, "a2"), typed(3, 3, "a3")),
		batch(typed(1, 3, "a3"), typed(2, 4, "a4")), batch(typed(3, 5, "a5"), typed(4, 6, "a6")))
end

local ALL = { "a1", "a2", "a3", "a4", "a5", "a6" }

helpers.describe("rows appended during a repair", function()
	helpers.it("are in the new file whatever the slice they arrive at", function()
		local quiet = Memory.run(damaged(), { budget_ms = 1 })
		helpers.assert_eq(Memory.shown(quiet.published), ALL)
		helpers.assert_true(quiet.steps > 20, "each slice is short: " .. quiet.steps)
		for at = 1, quiet.steps do
			local world = Memory.run(damaged(), { budget_ms = 1, before = function(world, number)
				if number == at then world.source = world.source .. batch(typed(5, 7, "b1")) end
			end })
			helpers.assert_eq({ world.status, world.reason }, { "done" }, "slice " .. at)
			helpers.assert_eq(Memory.shown(world.published), { "a1", "a2", "a3", "a4", "a5", "a6", "b1" }, "slice " .. at)
			helpers.assert_true(world.highest >= 8, "the next number is above them")
		end
	end)

	helpers.it("are read again as often as they come, while the new file waits for the disk", function()
		local waits = 0
		local world = Memory.run(damaged(), { publish = function(world)
			waits = waits + 1
			if waits > 4 then return nil end
			world.source = world.source .. batch(typed(4 + waits, 6 + waits, "b" .. waits))
			return "wait"
		end })
		helpers.assert_eq(Memory.shown(world.published), { "a1", "a2", "a3", "a4", "a5", "a6", "b1", "b2", "b3", "b4" })
		helpers.assert_eq({ waits, world.statuses.wait }, { 5, 4 })
	end)

	helpers.it("follow the last remark of the file, written once", function()
		local marker, waited = "\n-- === day rollover 2026-03-04 -> 2026-03-05 ===\n", false
		local world = Memory.run(damaged() .. marker, { publish = function(world)
			if waited then return nil end
			waited, world.source = true, world.source .. batch(typed(5, 7, "b1"))
			return "wait"
		end })
		local tail = marker .. batch(typed(8, 7, "b1"))
		helpers.assert_eq(world.published:sub(-#tail), tail)
		helpers.assert_eq(select(2, world.published:gsub("day rollover", "")), 1)
	end)

	helpers.it("stop the repair when their numbers start again too", function()
		local world = Memory.run(damaged(), { publish = function(world)
			world.source = world.source .. batch(typed(1, 9, "z"))
			return "wait"
		end })
		helpers.assert_eq({ world.status, world.reason, world.published }, { "failed", "the numbers restarted meanwhile" })
	end)

	helpers.it("keep the new file waiting until the batch is on the disk", function()
		local busy = 3
		local world = Memory.run(damaged(), { is_idle = function() busy = busy - 1 return busy < 0 end })
		helpers.assert_eq({ world.status, world.statuses.wait }, { "done", 3 })
	end)
end)

helpers.describe("a repair the files refuse", function()
	--- Refuses one kind of access from one slice on.
	local function refusing(kind, from)
		return Memory.run(damaged(), { before = function(world, number) world.refuse[kind] = number >= from end })
	end

	for name, case in pairs({ ["the first reading"] = { "read", 1, "the ledger could not be read" },
		["the copy"] = { "read", 2, "the ledger could not be read" },
		["the stage"] = { "write", 2, "the stage could not be written" },
		["the stage read back"] = { "read_stage", 3, "the stage could not be read" },
		["the last look at the file"] = { "read", 4, "the ledger could not be read" } }) do
		helpers.it("says which one failed: " .. name, function()
			local world = refusing(case[1], case[2])
			helpers.assert_eq({ world.status, world.reason, world.published }, { "failed", case[3] })
		end)
	end

	helpers.it("passes on why the replacement was refused", function()
		local world = Memory.run(damaged(), { publish = function() return "failed", "no room" end })
		helpers.assert_eq({ world.status, world.reason }, { "failed", "no room" })
	end)
end)

helpers.describe("the new file read back", function()
	--- Runs a repair whose stage reads back as `change` makes it.
	local function read_back(change)
		return Memory.run(damaged(), { before = function(world, number)
			if number >= 3 then world.staged = change(world.stage) end
		end })
	end
	local lost = typed(6, 5, "a5")

	for name, change in pairs({
		["a row is missing"] = function(stage) return (stage:gsub("[^\n]*'a5'[^\n]*", (" "):rep(#lost))) end,
		["a row is there under a number already given"] = function(stage) return (stage:gsub("%('mac%-a', 6,", "('mac-a', 2,")) end,
		["its end is missing"] = function(stage) return stage:sub(1, -9) end,
		["bytes follow it"] = function(stage) return stage .. "\n" end,
		["a row cannot be read"] = function(stage) return (stage:gsub("'a5'", "a5'", 1)) end,
	}) do
		helpers.it("replaces nothing when " .. name, function()
			local world = read_back(change)
			helpers.assert_eq({ world.status, world.reason, world.published }, { "failed", "the stage does not hold every row" })
		end)
	end
end)

helpers.describe("the slices of a repair", function()
	helpers.it("each go on until their time is over", function()
		helpers.assert_eq(Memory.run(damaged()).steps, 4, "read, copied, read back, replaced")
	end)

	helpers.it("each read at most one block of the file, and start where the last one ended", function()
		local world = Memory.run(damaged(), { budget_ms = 1 })
		local most = require("core.timing.engine.timings").count("limits", "ledger_rewrite_block_bytes")
		for _, read in ipairs(world.reads) do helpers.assert_true(read.count <= most, "a read of " .. read.count) end
		helpers.assert_eq(world.repair.has_started(), true)
	end)
end)
