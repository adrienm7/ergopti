--- tests/unit/menu/ui/transactions/test_recoverable_move_phases_mut.lua

--- ==============================================================================
--- MODULE: Recoverable Move Capability Phases
--- DESCRIPTION:
--- Moves and restores a captured file through the hard-link capability. Each
--- case asserts the complete native call sequence, the phase the entry retains
--- and the log line it leaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local Move = require("tests.support.menu.ui.recoverable_move_world_mut")

local SOURCE, BACKUP, NATIVE, NATIVE_BACKUP = Move.SOURCE, Move.BACKUP, Move.NATIVE, Move.NATIVE_BACKUP
local ERROR, INFO, PAIR, LINK = Move.ERROR, Move.INFO, Move.PAIR, Move.LINK
local REMOVE, RELINK, REREMOVE, REFUSALS = Move.REMOVE, Move.RELINK, Move.REREMOVE, Move.REFUSALS
local file, build, captured, moved = Move.file, Move.build, Move.captured, Move.moved
local sequence, with = Move.sequence, Move.with

helpers.describe("recoverable move capability move admission", function()
	helpers.it("links, unlinks and proves each phase", function()
		local world = captured()
		helpers.assert_eq(world.mover.move(world.entry), true)
		helpers.assert_eq(world.journal, sequence(PAIR, LINK, PAIR, REMOVE, PAIR))
		helpers.assert_eq({ world.entry.phase, world.entry.moved }, { "moved", true })
		helpers.assert_eq(world.nodes, { [NATIVE_BACKUP] = file(101) })
		helpers.assert_eq(world.logs, { INFO .. "Configuration moved to recovery path '" .. BACKUP .. "'." })
		world.clear()
		world.entry.moved = false
		helpers.assert_eq(world.mover.move(world.entry), true, "a finished move is not repeated")
		helpers.assert_eq(world.journal, PAIR)
		helpers.assert_eq(world.entry.moved, true)
		helpers.assert_eq(world.logs, {})
	end)

	helpers.it("requires a captured entry", function()
		local world = build()
		for _, entry in ipairs({ 12, {}, { path = 12 } }) do
			world.clear()
			helpers.assert_eq(world.mover.move(entry), false)
			helpers.assert_eq(world.logs, { ERROR .. "Recoverable move requires a captured entry." })
			world.clear()
			helpers.assert_eq(world.mover.restore(entry), false)
			helpers.assert_eq(world.logs, { ERROR .. "Recoverable inverse requires a captured entry." })
			helpers.assert_eq(world.journal, {})
		end
	end)

	helpers.it("refuses a cleanup-only or released capture", function()
		local world = captured()
		world.entry.capture_valid, world.entry.failure_detail = false, "stuck"
		helpers.assert_eq(world.mover.move(world.entry), false)
		helpers.assert_eq(world.logs, { ERROR .. "Recoverable move capability for '" .. SOURCE
			.. "' is not admissible: stuck." })
		world = captured()
		helpers.assert_eq(world.mover.restore(world.entry), true)
		world.clear()
		helpers.assert_eq(world.mover.move(world.entry), false)
		helpers.assert_eq(world.logs, { ERROR .. "Recoverable move capability for '" .. SOURCE
			.. "' is not admissible: capture refused." })
		helpers.assert_eq(world.journal, {})
	end)

	helpers.it("accepts an absent capture only while both paths stay absent", function()
		local world = captured({ nodes = {} })
		helpers.assert_eq(world.mover.move(world.entry), true)
		helpers.assert_eq({ world.journal, world.entry.phase, world.entry.moved }, { PAIR, "original", false })
		for _, path in ipairs({ NATIVE, NATIVE_BACKUP }) do
			world.nodes = { [path] = file(5) }
			helpers.assert_eq(world.mover.move(world.entry), false)
			helpers.assert_eq(world.entry.phase, "conflict")
			world.clear()
			helpers.assert_eq(world.mover.restore(world.entry), false)
			helpers.assert_eq(world.logs, { ERROR .. "Recovery precondition changed for '" .. SOURCE
				.. "'; inode capability retained: an absent capture acquired a pathname." })
		end
	end)
end)

helpers.describe("recoverable move capability move precondition", function()
	helpers.it("refuses a source that no longer binds to the captured inode", function()
		local changed = "pathnames no longer bind to the captured inode"
		for _, case in ipairs({
			{ { [NATIVE] = file(102) }, changed }, { { [NATIVE] = file(101, "", "file", 8) }, changed },
			{ { [NATIVE] = file(101, "", "directory") }, changed }, { {}, changed },
			{ { [NATIVE] = file(101), [NATIVE_BACKUP] = file(102) }, changed },
			{ { [NATIVE] = file(102), [NATIVE_BACKUP] = file(101) }, changed },
			{ { [NATIVE] = file(101), [NATIVE_BACKUP] = file(101) }, "linked" },
		}) do
			local world = captured()
			world.nodes = case[1]
			helpers.assert_eq(world.mover.move(world.entry), false)
			helpers.assert_eq(world.journal, PAIR)
			helpers.assert_eq(world.logs, { ERROR .. "Recoverable move precondition changed for '" .. SOURCE
				.. "': " .. case[2] .. "." })
		end
		local world = captured()
		world.entry.identity = nil
		helpers.assert_eq(world.mover.move(world.entry), false)
		helpers.assert_eq(world.entry.phase, "conflict")
	end)

	helpers.it("treats an unreadable identity as a conflict", function()
		for _, case in ipairs({
			{ { { nil, "error", "source probe" } }, "source probe" },
			{ { [2] = { nil, "error", "backup probe" } }, "backup probe" },
		}) do
			local world = captured()
			world.probes = case[1]
			helpers.assert_eq(world.mover.move(world.entry), false)
			helpers.assert_eq(world.entry.phase, "conflict")
			helpers.assert_eq(world.logs, { ERROR .. "Recoverable move precondition changed for '" .. SOURCE
				.. "': " .. case[2] .. "." })
		end
	end)
end)

helpers.describe("recoverable move capability move refusals", function()
	helpers.it("reports a refused link and the phase it left", function()
		for _, refusal in ipairs(REFUSALS) do
			for _, act in ipairs({ false, true }) do
				local world = captured()
				world.links_replies = { with(refusal[1], { act = act }) }
				helpers.assert_eq(world.mover.move(world.entry), false)
				helpers.assert_eq(world.journal, sequence(PAIR, LINK, PAIR))
				helpers.assert_eq({ world.entry.phase, world.entry.moved }, { act and "linked" or "original", false })
				helpers.assert_eq(world.logs, { ERROR .. "Recoverable hard-link publication refused for '" .. SOURCE
					.. "': " .. refusal[2] })
			end
		end
		local world = captured()
		world.links_replies = { { value = false, act = true, hook = function() world.nodes[NATIVE] = nil end } }
		helpers.assert_eq(world.mover.move(world.entry), false)
		helpers.assert_eq({ world.entry.phase, world.entry.moved }, { "moved", true })
	end)

	helpers.it("accepts a link after which the source is already gone", function()
		local world = captured()
		world.links_replies = { { value = true, act = true, hook = function() world.nodes[NATIVE] = nil end } }
		helpers.assert_eq(world.mover.move(world.entry), true)
		helpers.assert_eq(world.journal, sequence(PAIR, LINK, PAIR))
		helpers.assert_eq({ world.entry.phase, world.entry.moved }, { "moved", true })
		helpers.assert_eq(world.logs, { INFO .. "Configuration moved to recovery path '" .. BACKUP .. "'." })
	end)

	helpers.it("refuses an acknowledged link that proves nothing", function()
		local world = captured()
		world.links_replies = { { value = true } }
		helpers.assert_eq(world.mover.move(world.entry), false)
		helpers.assert_eq(world.logs, { ERROR .. "Recoverable hard-link postcondition failed for '" .. SOURCE
			.. "': original." })
		world = captured()
		world.links_replies = { { value = true, hook = function() world.nodes[NATIVE] = file(9) end } }
		helpers.assert_eq(world.mover.move(world.entry), false)
		helpers.assert_eq(world.entry.phase, "conflict")
		helpers.assert_eq(world.logs, { ERROR .. "Recoverable hard-link postcondition failed for '" .. SOURCE
			.. "': pathnames no longer bind to the captured inode." })
	end)

	helpers.it("reports a refused unlink and the phase it left", function()
		for _, refusal in ipairs(REFUSALS) do
			for _, act in ipairs({ false, true }) do
				local world = captured()
				world.removes = { with(refusal[1], { act = act }) }
				helpers.assert_eq(world.mover.move(world.entry), false)
				helpers.assert_eq(world.journal, sequence(PAIR, LINK, PAIR, REMOVE, PAIR))
				helpers.assert_eq({ world.entry.phase, world.entry.moved }, { act and "moved" or "linked", act })
				helpers.assert_eq(world.logs, { ERROR .. "Recoverable source unlink did not commit for '" .. SOURCE
					.. "': " .. refusal[2] })
			end
		end
	end)

	helpers.it("refuses an acknowledged unlink that proves nothing", function()
		local world = captured()
		world.removes = { { value = true } }
		helpers.assert_eq(world.mover.move(world.entry), false)
		helpers.assert_eq(world.logs, { ERROR .. "Recoverable source unlink did not commit for '" .. SOURCE
			.. "': linked." })
		world = captured()
		world.removes = { { value = true, hook = function() world.nodes[NATIVE] = file(9) end } }
		helpers.assert_eq(world.mover.move(world.entry), false)
		helpers.assert_eq(world.logs, { ERROR .. "Recoverable source unlink did not commit for '" .. SOURCE
			.. "': pathnames no longer bind to the captured inode." })
	end)
end)

helpers.describe("recoverable move capability restore", function()
	helpers.it("relinks, unlinks the backup and releases the locks", function()
		local world = moved()
		helpers.assert_eq(world.mover.restore(world.entry), true)
		helpers.assert_eq(world.journal, sequence(PAIR, RELINK, PAIR, REREMOVE, PAIR, "unlock:true"))
		helpers.assert_eq(world.nodes, { [NATIVE] = file(101) })
		helpers.assert_eq({ world.entry.phase, world.entry.moved, world.entry.locks_released },
			{ "original", false, true })
		helpers.assert_eq(world.entry.locks, nil)
		helpers.assert_eq(world.logs, { INFO .. "Configuration restored from recovery path '" .. BACKUP .. "'." })
		world.clear()
		helpers.assert_eq(world.mover.restore(world.entry), true)
		helpers.assert_eq(world.journal, {}, "a settled entry is never probed again")
	end)

	helpers.it("only releases the locks of a file that never moved", function()
		local world = captured()
		world.entry.moved = true
		helpers.assert_eq(world.mover.restore(world.entry), true)
		helpers.assert_eq(world.journal, sequence(PAIR, "unlock:true"))
		helpers.assert_eq({ world.entry.phase, world.entry.moved }, { "original", false })
		helpers.assert_eq(world.logs, {})
		world = captured()
		world.entry.locks = nil
		helpers.assert_eq(world.mover.restore(world.entry), true)
		helpers.assert_eq(world.journal, PAIR, "no lock is left to release")
		helpers.assert_eq(world.entry.locks_released, true)
	end)

	helpers.it("finishes an inverse that stopped with both links", function()
		local world = captured()
		world.nodes[NATIVE_BACKUP] = world.nodes[NATIVE]
		helpers.assert_eq(world.mover.restore(world.entry), true)
		helpers.assert_eq(world.journal, sequence(PAIR, REREMOVE, PAIR, "unlock:true"))
		helpers.assert_eq(world.nodes, { [NATIVE] = file(101) })
	end)

	helpers.it("never overwrites a new source", function()
		local world = moved()
		world.nodes[NATIVE] = file(9)
		helpers.assert_eq(world.mover.restore(world.entry), false)
		helpers.assert_eq({ world.journal, world.entry.phase }, { PAIR, "conflict" })
		helpers.assert_eq(world.logs, { ERROR .. "Recovery precondition changed for '" .. SOURCE
			.. "'; inode capability retained: pathnames no longer bind to the captured inode." })
	end)
end)

helpers.describe("recoverable move capability restore refusals", function()
	helpers.it("reports a refused relink and the phase it left", function()
		for _, refusal in ipairs(REFUSALS) do
			for _, act in ipairs({ false, true }) do
				local world = moved()
				world.links_replies = { with(refusal[1], { act = act }) }
				helpers.assert_eq(world.mover.restore(world.entry), false)
				helpers.assert_eq(world.journal, sequence(PAIR, RELINK, PAIR))
				helpers.assert_eq({ world.entry.phase, world.entry.moved }, { act and "linked" or "moved", true })
				helpers.assert_eq(world.logs, { ERROR .. "Recoverable inverse hard-link refused for '" .. SOURCE
					.. "': " .. refusal[2] })
			end
		end
	end)

	helpers.it("accepts a relink after which the backup is already gone", function()
		local world = moved()
		world.links_replies = { { value = true, act = true, hook = function() world.nodes[NATIVE_BACKUP] = nil end } }
		helpers.assert_eq(world.mover.restore(world.entry), true)
		helpers.assert_eq(world.journal, sequence(PAIR, RELINK, PAIR, "unlock:true"))
		helpers.assert_eq({ world.entry.phase, world.entry.moved }, { "original", false })
		helpers.assert_eq(world.logs, {})
	end)

	helpers.it("refuses an acknowledged relink that proves nothing", function()
		local world = moved()
		world.links_replies = { { value = true } }
		helpers.assert_eq(world.mover.restore(world.entry), false)
		helpers.assert_eq(world.logs, { ERROR .. "Recoverable inverse hard-link postcondition failed for '" .. SOURCE
			.. "': moved." })
		world = moved()
		world.links_replies = { { value = true, hook = function() world.nodes[NATIVE] = file(9) end } }
		helpers.assert_eq(world.mover.restore(world.entry), false)
		helpers.assert_eq(world.logs, { ERROR .. "Recoverable inverse hard-link postcondition failed for '" .. SOURCE
			.. "': pathnames no longer bind to the captured inode." })
	end)

	helpers.it("reports a refused backup unlink and the phase it left", function()
		for _, refusal in ipairs(REFUSALS) do
			for _, act in ipairs({ false, true }) do
				local world = moved()
				world.removes = { with(refusal[1], { act = act }) }
				helpers.assert_eq(world.mover.restore(world.entry), false)
				helpers.assert_eq(world.journal, sequence(PAIR, RELINK, PAIR, REREMOVE, PAIR))
				helpers.assert_eq({ world.entry.phase, world.entry.moved }, { act and "original" or "linked", false })
				helpers.assert_eq(world.logs, { ERROR .. "Recoverable inverse unlink did not commit for '" .. SOURCE
					.. "': " .. refusal[2] })
				helpers.assert_eq(world.entry.locks_released, nil)
			end
		end
		local world = moved()
		world.removes = { { value = false, hook = function() world.nodes[NATIVE] = nil end } }
		helpers.assert_eq(world.mover.restore(world.entry), false)
		helpers.assert_eq({ world.entry.phase, world.entry.moved }, { "moved", true })
	end)

	helpers.it("refuses an acknowledged backup unlink that proves nothing", function()
		local world = moved()
		world.removes = { { value = true } }
		helpers.assert_eq(world.mover.restore(world.entry), false)
		helpers.assert_eq(world.logs, { ERROR .. "Recoverable inverse unlink did not commit for '" .. SOURCE
			.. "': linked." })
		world = moved()
		world.removes = { { value = true, hook = function() world.nodes[NATIVE] = file(9) end } }
		helpers.assert_eq(world.mover.restore(world.entry), false)
		helpers.assert_eq(world.logs, { ERROR .. "Recoverable inverse unlink did not commit for '" .. SOURCE
			.. "': pathnames no longer bind to the captured inode." })
	end)
end)

helpers.describe("recoverable move capability lock release", function()
	helpers.it("retains the locks a release refused, then retries only the release", function()
		for _, case in ipairs({
			{ { value = false, detail = "lock busy" }, "lock busy." },
			{ { value = false }, "false." },
			{ { value = 1 }, "1." },
			{ { raise = "release raise" }, "release raise <traceback>" },
			{ { raise = true }, "true." },
		}) do
			local world = moved({ releases = { case[1] } })
			helpers.assert_eq(world.mover.restore(world.entry), false)
			helpers.assert_eq(world.logs, { ERROR .. "Recoverable move lock release remains pending for '" .. SOURCE
				.. "': " .. case[2] })
			helpers.assert_true(rawequal(world.entry.locks, world.locks))
			helpers.assert_eq(world.entry.locks_released, nil)
			world.clear()
			helpers.assert_eq(world.mover.restore(world.entry), true)
			helpers.assert_eq(world.journal, sequence(PAIR, "unlock:true"))
		end
	end)

	helpers.it("acknowledges a restore that a nested restore already completed", function()
		local world = moved()
		local nested
		-- The native call can deliver a queued retry of the same inverse.
		world.links_replies = { { act = true, value = true,
			hook = function() nested = world.mover.restore(world.entry) end } }
		helpers.assert_eq(world.mover.restore(world.entry), true)
		helpers.assert_eq(nested, true)
		helpers.assert_eq({ world.entry.locks_released, world.entry.moved }, { true, false })
		helpers.assert_eq(world.journal, sequence(PAIR, RELINK, PAIR, REREMOVE, PAIR, "unlock:true", PAIR),
			"the locks are released once")
	end)
end)

return true
