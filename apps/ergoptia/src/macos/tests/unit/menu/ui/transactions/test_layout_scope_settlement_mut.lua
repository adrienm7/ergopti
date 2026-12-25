--- tests/unit/menu/ui/transactions/test_layout_scope_settlement_mut.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Scope Settlement
--- DESCRIPTION:
--- Pins each phase of the keyboard-layout participant: the rows handed to the
--- live layout, the refusals of a request that overlaps another, the inverse
--- and its reload, and the line each settlement logs.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.global_scope_world_mut")

local NIL = World.NIL
local LOG = "menu.global_scope"
local SETTLING = { false, "the layout scope request is still settling" }
local NATIVE = { order = "native", edges = false }
local SYMBOLS = { order = "symbols", edges = false }
local EDGES = { order = "native", edges = true }

--- Builds one participant whose every port journals and waits for the test.
--- @param target table Rows the synchronous owner's commit stores.
local function build(target)
	local world = World.load()
	world.rows, world.journal, world.deferred, world.owed = NATIVE, {}, {}, false
	local function log(...) world.journal[#world.journal + 1] = { ... } end
	world.commit, world.reverted = { true }, { true }
	local synchronous = {
		pending = function() return world.owed end,
		apply = function(mode, done)
			log("apply", mode)
			if world.commit[1] then world.rows = target end
			done(world.commit[1], world.commit[2])
		end,
		revert = function(done)
			log("revert")
			if world.reverted[1] == true then world.rows = NATIVE end
			done(world.reverted[1], world.reverted[2])
		end,
		release = function() log("release"); return "released" end,
		retry_restore = function(done) log("retry"); return done(true, "retried") end,
	}
	world.defer_reply, world.reloaded = true, true
	world.participant = world.module.layout_participant(synchronous, {
		rows = function() return world.rows end,
		live = { REASON_NO_SOURCE = "no_source_layout", apply = function(rows, on_done)
			log("live", rows)
			world.answer = on_done
			return true
		end },
		emulation = { reload_if_started = function() log("reload"); return world.reloaded end },
	}, function(continuation)
		if world.defer_reply == true then world.deferred[#world.deferred + 1] = continuation end
		return world.defer_reply
	end)
	world.done, world.settled = World.settlements()
	--- Answers the live build, then runs its deferred continuation.
	function world.settle(applied, code)
		world.answer(applied, code)
		table.remove(world.deferred, 1)()
	end
	--- Empties the journals and settlements.
	function world.clear()
		for _, list in ipairs({ world.journal, world.settled, world.logs }) do
			for index = #list, 1, -1 do list[index] = nil end
		end
	end
	return world, world.participant
end

--- Commits changed rows whose layout is live, with empty journals.
local function committed()
	local world, participant = build(SYMBOLS)
	participant.apply("recommended", world.done)
	world.settle(true)
	world.clear()
	return world, participant
end

helpers.describe("keyboard layout scope settlement", function()
	helpers.it("loads the new rows and settles off the answer's stack", function()
		for _, target in ipairs({ SYMBOLS, EDGES }) do
			local world, participant = build(target)
			participant.apply("recommended", world.done)
			helpers.assert_eq(world.journal, { { "apply", "recommended" }, { "reload" }, { "live", target } })
			world.answer(true, "ignored")
			helpers.assert_eq({ world.settled, participant.pending() }, { {}, true })
			table.remove(world.deferred, 1)()
			helpers.assert_eq(world.settled, { { true, NIL } })
			helpers.assert_eq(participant.pending(), false)
			helpers.assert_eq(world.logs, { { "info", { LOG,
				"Keyboard layout scope settled on the typing layout (%s).", "built" } } })
		end
	end)

	helpers.it("names the reason of a choice without a layout of ours", function()
		local world, participant = build(SYMBOLS)
		participant.apply("clear", world.done)
		world.settle(false, "no_source_layout")
		helpers.assert_eq(world.settled, { { true, "no_source_layout" } })
		helpers.assert_eq(world.logs[1][2][3], "no_source_layout")
	end)

	helpers.it("answers in place when the answer cannot be deferred", function()
		for _, reply in ipairs({ false, 1 }) do
			local world, participant = build(SYMBOLS)
			world.defer_reply = reply
			participant.apply("clear", world.done)
			world.answer(true)
			helpers.assert_eq(world.settled, { { true, NIL } })
		end
	end)

	helpers.it("settles a refused commit and unchanged rows without a layout", function()
		local world, participant = build(SYMBOLS)
		world.commit = { false, "conflict" }
		participant.apply("clear", world.done)
		helpers.assert_eq(world.settled, { { false, "conflict" } })
		helpers.assert_eq(world.journal, { { "apply", "clear" } })
		helpers.assert_eq(participant.pending(), false)
		world, participant = build(NATIVE)
		participant.apply("clear", world.done)
		helpers.assert_eq(world.settled, { { true, "rows_unchanged" } })
		helpers.assert_eq(world.journal, { { "apply", "clear" }, { "reload" } })
		helpers.assert_eq(participant.pending(), false)
	end)

	helpers.it("keeps the rows and warns when the emulation did not reload them", function()
		local world, participant = build(NATIVE)
		world.reloaded = false
		participant.apply("clear", world.done)
		helpers.assert_eq(world.settled, { { true, "rows_unchanged" } })
		helpers.assert_eq(world.logs, { { "warn", { LOG,
			"The layout emulation did not reload the rows of the layout scope." } } })
	end)

	helpers.it("reverts the rows of a layout the system did not take", function()
		for _, case in ipairs({
			{ { true, "unused" }, "true", { { "revert" }, { "reload" } } },
			{ { false, "locked" }, "locked", { { "revert" } } },
			{ { 1, nil }, "nil", { { "revert" } } },
		}) do
			local world, participant = build(SYMBOLS)
			participant.apply("recommended", world.done)
			world.clear()
			world.reverted = case[1]
			world.settle(false, "readback_mismatch")
			helpers.assert_eq(world.journal, case[3])
			helpers.assert_eq(world.settled, { { false, "the system did not take the layout: readback_mismatch" } })
			helpers.assert_eq(participant.pending(), false)
			helpers.assert_eq(world.logs, { { "error", { LOG,
				"The layout rows were not loaded (%s); config.toml reverted: %s.", "readback_mismatch", case[2] } } })
		end
	end)
end)

helpers.describe("keyboard layout scope overlap", function()
	helpers.it("refuses every request while one settles", function()
		local world, participant = build(SYMBOLS)
		participant.apply("recommended", world.done)
		world.clear()
		participant.apply("clear", world.done)
		participant.revert(world.done)
		participant.retry_restore(world.done)
		helpers.assert_eq(world.settled, { SETTLING, SETTLING, SETTLING })
		helpers.assert_eq(World.list(participant.release()), { false })
		helpers.assert_eq(world.journal, {}, "no owner is asked")
		helpers.assert_eq(participant.pending(), true)
	end)

	helpers.it("hands an idle owner its release, recovery and debt", function()
		local world, participant = build(SYMBOLS)
		helpers.assert_eq(participant.pending(), false)
		world.owed = true
		helpers.assert_eq(participant.pending(), true)
		helpers.assert_eq(participant.release(), "released")
		helpers.assert_eq(participant.retry_restore(world.done), "settled")
		helpers.assert_eq(world.settled, { { true, "retried" } })
		helpers.assert_eq(world.journal, { { "release" }, { "retry" } })
	end)
end)

helpers.describe("keyboard layout scope inverse", function()
	helpers.it("reverts, reloads and loads the former rows once", function()
		local world, participant = committed()
		participant.revert(world.done)
		helpers.assert_eq(world.journal, { { "revert" }, { "reload" }, { "live", NATIVE } })
		helpers.assert_eq({ world.settled, participant.pending() }, { {}, true })
		world.settle(true)
		helpers.assert_eq(world.settled, { { true, NIL } })
		helpers.assert_eq(participant.pending(), false)
		world.clear()
		participant.revert(world.done)
		helpers.assert_eq(world.journal, { { "revert" }, { "reload" } }, "the former layout is already live")
		helpers.assert_eq(world.settled, { { true, NIL } })
	end)

	helpers.it("reports a former layout the system did not take", function()
		for _, case in ipairs({ { "readback_mismatch", "readback_mismatch" }, { nil, "nil" } }) do
			local world, participant = committed()
			participant.revert(world.done)
			world.settle(false, case[1])
			helpers.assert_eq(world.settled, { { false, case[2] } })
			helpers.assert_eq(participant.pending(), false)
		end
	end)

	helpers.it("loads nothing when the rows did not revert", function()
		for _, reply in ipairs({ { false, "locked" }, { nil, "unknown" } }) do
			local world, participant = committed()
			world.reverted = reply
			participant.revert(world.done)
			helpers.assert_eq(world.journal, { { "revert" } })
			helpers.assert_eq(world.settled, { { false, reply[2] } })
			world.reverted = { true }
			world.clear()
			participant.revert(world.done)
			helpers.assert_eq(world.journal, { { "revert" }, { "reload" }, { "live", NATIVE } },
				"the layout is still owed")
		end
	end)

	helpers.it("loads nothing before any request changed the rows", function()
		local world, participant = build(SYMBOLS)
		world.reverted = { true, "detail" }
		participant.revert(world.done)
		helpers.assert_eq(world.journal, { { "revert" }, { "reload" } })
		helpers.assert_eq(world.settled, { { true, "detail" } })
	end)
end)

return true
