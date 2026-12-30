--- tests/unit/metrics/engine/journal/id_repair/test_ledger_statements.lua

--- ==============================================================================
--- MODULE: Reading The History File Statement By Statement
--- DESCRIPTION:
--- The purge and the repair write the history file again from what this reading
--- hands them. A statement skipped is a row lost, one handed cut is refused or
--- written broken, and a refused read taken for the end drops the rest of the file.
--- ==============================================================================

local helpers = require("tests.helpers")
local Statements = require("metrics.engine.journal.ledger_statements")

local BLOCK = require("core.timing.engine.timings").count("limits", "ledger_rewrite_block_bytes")

--- @return table world { job, pass, seen, reads } A reading of a text by a clock that moves at every look.
local function reading(text, budget)
	local world, clock = { seen = {}, reads = {}, text = text }, 0
	world.pass = { offset = 0, rest = "", each = function(_, statement) world.seen[#world.seen + 1] = statement end }
	world.job = { now_ms = function() clock = clock + 1 return clock end, files = { read = function(offset, count)
		world.reads[#world.reads + 1] = { offset, count }
		if world.refused then return nil end
		return world.text:sub(offset + 1, offset + count)
	end } }
	function world.step(limit)
		world.job.deadline = clock + (budget or math.huge)
		return Statements.read(world.job, world.pass, limit)
	end
	return world
end

helpers.describe("a statement of the history file", function()
	for text, expected in pairs({
		["COMMIT;"] = { "", "COMMIT;" },
		["\n-- one; 'two\n\t-- three\n  BEGIN;"] = { "\n-- one; 'two\n\t-- three\n  ", "BEGIN;" },
		["-- one\nCOMMIT;"] = { "-- one\n", "COMMIT;" },
		["- 1"] = { "", "- 1" },
		["\n-- a remark cut"] = { "\n-- a remark cut", "" },
		["\n \n"] = { "\n \n", "" },
		[""] = { "", "" },
		["x -- y\nz"] = { "", "x -- y\nz" },
	}) do
		helpers.it(string.format("is told from the remarks before it: %q", text), function()
			helpers.assert_eq({ Statements.split(text) }, expected)
		end)
	end
end)

helpers.describe("the reading of the history file", function()
	local TEXT = "-- a;\nA 'x;''y';\nB;C;\n-- end\n"
	local PARTS = { "-- a;\nA 'x;''y';", "\nB;", "C;" }

	helpers.it("hands over every statement once, then what follows the last one", function()
		local world = reading(TEXT)
		helpers.assert_eq({ world.step(), world.seen, world.pass.offset, world.pass.rest }, { "end", PARTS, #TEXT - 8, "\n-- end\n" })
	end)

	helpers.it("ends each slice at its time and goes on from there", function()
		local world, statuses = reading(TEXT, 1), {}
		repeat statuses[#statuses + 1] = world.step() until statuses[#statuses] ~= "more" or #statuses > 20
		helpers.assert_eq({ world.seen, statuses[#statuses], world.pass.offset + #world.pass.rest }, { PARTS, "end", #TEXT })
		helpers.assert_eq(#statuses, 4, "one statement a slice")
	end)

	helpers.it("ends a slice at the very moment its time is over", function()
		local world = reading(TEXT)
		world.job.now_ms, world.job.deadline = function() return 7 end, 7
		helpers.assert_eq({ Statements.read(world.job, world.pass), #world.reads, world.seen }, { "more", 1, { PARTS[1] } })
	end)

	helpers.it("goes on with what was appended since", function()
		local world = reading(TEXT)
		world.step()
		world.text = TEXT .. "D;"
		helpers.assert_eq({ world.step(), world.seen[4], world.pass.rest }, { "end", "\n-- end\nD;", "" })
	end)

	helpers.it("reads block after block, a statement longer than one included", function()
		local long = "L '" .. ("z"):rep(2 * BLOCK) .. "';"
		local world = reading(long .. "M;")
		helpers.assert_eq({ world.step(), world.seen[1] == long, world.seen[2] }, { "end", true, "M;" })
		local offset = 0
		for _, read in ipairs(world.reads) do
			helpers.assert_eq(read, { math.min(offset, #world.text), BLOCK })
			offset = offset + BLOCK
		end
		helpers.assert_eq(#world.reads, 4)
	end)

	helpers.it("reads nothing past its limit, and says it is at the end there", function()
		local world = reading(TEXT)
		local limit = #PARTS[1] + 2
		helpers.assert_eq({ world.step(limit), world.seen, world.pass.rest }, { "end", { PARTS[1] }, "\nB" })
		helpers.assert_eq(world.reads, { { 0, limit } })
		helpers.assert_eq({ world.step(#TEXT), world.seen }, { "end", PARTS })
		helpers.assert_eq(world.reads[2], { limit, #TEXT - limit })
		world.text = TEXT .. "\n"
		helpers.assert_eq({ world.step(#TEXT + 1), world.pass.rest }, { "end", "\n-- end\n\n" }, "a last single byte too")
	end)

	helpers.it("takes a refused read for a failure, never for the end", function()
		local world = reading(TEXT)
		world.refused = true
		helpers.assert_eq({ world.step(), world.pass.offset, world.pass.rest }, { "failed", 0, "" })
	end)
end)
