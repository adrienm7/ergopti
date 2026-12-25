--- tests/unit/menu/ui/transactions/test_remap_scope_participant_mut.lua

--- ==============================================================================
--- MODULE: Remap Scope Participant
--- DESCRIPTION:
--- Drives the participant the global scope registers for the remap file: the
--- request it sends, the snapshot and navigation-layer receipt its inverse
--- hands back, the deferral of every terminal, and each refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.global_scope_world_mut")

local NIL = World.NIL
local MISSING = "missing-navigation-layer-receipt"
local UNACKNOWLEDGED = "remap scope cannot release an unacknowledged cohort"

--- Registers one remap participant over a queue of deferred continuations.
--- @param scope string|nil "tap_holds" (default) or "shortcuts".
--- @return table participant
--- @return table remap
--- @return table world `run()` runs the oldest deferred continuation.
local function build(scope)
	local world, remap = World.load(), World.remap()
	world.deferred, world.defer_reply = {}, true
	function world.run() return table.remove(world.deferred, 1)() end
	world.module.new({ owners = {}, remap = remap, refresh = function() end,
		backup_path = function(id) return "/remap.toml.global-" .. id end,
		defer = function(continuation)
			if world.defer_reply == true then world.deferred[#world.deferred + 1] = continuation end
			return world.defer_reply
		end })
	local registry = world.composed.participants()
	if scope == "shortcuts" then return registry.shortcuts[1], remap, world end
	return registry.tap_holds, remap, world
end

--- Applies one mode and settles it as committed.
local function committed(scope, mode, receipt)
	local participant, remap, world = build(scope)
	participant.apply(mode, function() end)
	remap.terminal(true, "ready", 0, receipt)
	world.run()
	remap.calls = {}
	return participant, remap, world
end

helpers.describe("remap scope participant apply", function()
	helpers.it("sends the exact request and settles off the terminal's stack", function()
		local participant, remap, world = build("shortcuts")
		local done, settled = World.settlements()
		participant.apply("clear", done)
		helpers.assert_eq(remap.calls, { { "apply",
			{ scope = "shortcuts", mode = "clear", backup_path = "/remap.toml.global-shortcuts" } } })
		remap.terminal(true, "persisted-guardian-wait")
		helpers.assert_eq({ settled, #world.deferred }, { {}, 1 })
		world.run()
		helpers.assert_eq(settled, { { true, "persisted-guardian-wait" } })
		helpers.assert_eq({ #world.deferred, world.logs }, { 0, {} })
	end)

	helpers.it("settles in place when the continuation cannot be deferred", function()
		for _, reply in ipairs({ false, 1 }) do
			local participant, remap, world = build()
			world.defer_reply = reply
			local done, settled = World.settlements()
			participant.apply("clear", done)
			remap.terminal(true, "ready")
			helpers.assert_eq(settled, { { true, "ready" } })
			helpers.assert_eq(world.logs, { { "warn", { "menu.global_scope",
				"Remap %s continuation could not be deferred; settling in place.", "tap_holds" } } })
		end
	end)

	helpers.it("refuses while another transaction owns the settings", function()
		local participant, remap = build()
		remap.snapshot = false
		local done, settled = World.settlements()
		participant.apply("recommended", done)
		helpers.assert_eq(settled, { { false, "remap settings are owned by another transaction" } })
		helpers.assert_eq(remap.calls, {})
	end)

	helpers.it("commits on literal true alone", function()
		for _, reply in ipairs({ false, 1 }) do
			local participant, remap, world = build()
			local done, settled = World.settlements()
			participant.apply("recommended", done)
			remap.terminal(reply, "refused", 0, nil)
			world.run()
			helpers.assert_eq(settled, { { false, "refused" } })
			helpers.assert_eq(participant.pending(), false, "a refusal owes no receipt")
			participant.revert(done)
			helpers.assert_eq(settled[2], { false, "no committed remap scope to revert" })
		end
	end)

	helpers.it("starts each request without the state of the former one", function()
		local participant, remap, world = committed("tap_holds", "recommended", { layer = "kept" })
		local done, settled = World.settlements()
		participant.apply("clear", done)
		participant.revert(done)
		helpers.assert_eq(settled, { { false, "no committed remap scope to revert" } },
			"an unsettled request is not committed")
		remap.terminal(true, "ready", 0, { layer = "ignored" })
		world.run()
		remap.calls = {}
		participant.revert(done)
		helpers.assert_eq(remap.calls, { { "restore", { { marker = "before" }, NIL } } })
	end)
end)

helpers.describe("remap scope participant receipt", function()
	helpers.it("hands the snapshot and the receipt back to the inverse", function()
		local participant, remap, world = build()
		participant.apply("recommended", function() end)
		remap.terminal(true, "ready", 0, { layer = "kept" })
		world.run()
		remap.calls, remap.snapshot = {}, { marker = "after" }
		local done, settled = World.settlements()
		participant.revert(done)
		helpers.assert_eq(remap.calls, { { "restore", { { marker = "before" }, { layer = "kept" } } } })
		remap.terminal(true, "restored")
		helpers.assert_eq({ settled, #world.deferred }, { {}, 1 })
		world.run()
		helpers.assert_eq(settled, { { true, "restored" } })
		participant.revert(done)
		helpers.assert_eq(settled[2], { false, "no committed remap scope to revert" }, "one commit has one inverse")
	end)

	helpers.it("expects a receipt from the recommended tap-holds alone", function()
		for _, case in ipairs({ { "tap_holds", "clear" }, { "shortcuts", "recommended" } }) do
			for _, receipt in ipairs({ false, { layer = "ignored" } }) do
				local participant, remap, world = build(case[1])
				local done, settled = World.settlements()
				participant.apply(case[2], done)
				remap.terminal(true, "ready", 0, receipt or nil)
				world.run()
				helpers.assert_eq(settled, { { true, "ready" } }, case[1])
				helpers.assert_eq(participant.pending(), false)
				remap.calls = {}
				participant.revert(done)
				helpers.assert_eq(remap.calls, { { "restore", { { marker = "before" }, NIL } } })
			end
		end
	end)

	helpers.it("refuses and retains a recommended commit without its receipt", function()
		local participant, remap, world = build()
		local done, settled = World.settlements()
		participant.apply("recommended", done)
		remap.terminal(true, "ready", 0, "kept")
		helpers.assert_eq(#world.deferred, 1)
		world.run()
		helpers.assert_eq(settled, { { false, MISSING } })
		helpers.assert_eq(participant.pending(), true)
		remap.calls = {}
		participant.revert(done)
		participant.retry_restore(done)
		helpers.assert_eq(settled, { { false, MISSING }, { false, MISSING }, { false, MISSING } })
		helpers.assert_eq(remap.calls, {}, "nothing is restored without the receipt")
		World.assert_raises(UNACKNOWLEDGED, participant.release)
		participant.apply("clear", done)
		helpers.assert_eq(participant.pending(), false, "a new request owes no former receipt")
	end)
end)

helpers.describe("remap scope participant inverse and release", function()
	helpers.it("has nothing to undo before its first request", function()
		local participant, remap = build()
		local done, settled = World.settlements()
		helpers.assert_eq(participant.pending(), false)
		participant.revert(done)
		helpers.assert_eq(settled, { { false, "no committed remap scope to revert" } })
		World.assert_raises(UNACKNOWLEDGED, participant.release)
		helpers.assert_eq(remap.calls, {})
	end)

	helpers.it("keeps the inverse a restore refused", function()
		for _, reply in ipairs({ false, 1 }) do
			local participant, remap, world = committed("shortcuts", "clear")
			local done, settled = World.settlements()
			participant.revert(done)
			remap.terminal(reply, "busy")
			world.run()
			helpers.assert_eq(settled, { { false, "busy" } })
			participant.revert(done)
			helpers.assert_eq(#remap.calls, 2, "the same inverse is owed again")
		end
	end)

	helpers.it("releases only a settled commit, once", function()
		local participant, remap = committed("shortcuts", "clear")
		remap.pending = true
		World.assert_raises(UNACKNOWLEDGED, participant.release)
		remap.pending = nil
		World.assert_raises(UNACKNOWLEDGED, participant.release)
		remap.pending = false
		helpers.assert_eq(World.list(participant.release()), {})
		local done, settled = World.settlements()
		participant.revert(done)
		helpers.assert_eq(settled, { { false, "no committed remap scope to revert" } })
		helpers.assert_eq(remap.calls, {})
		World.assert_raises(UNACKNOWLEDGED, participant.release)
	end)

	helpers.it("is pending while the remap engine is", function()
		local participant, remap = build()
		for _, case in ipairs({ { true, true }, { false, false }, { 1, false } }) do
			remap.pending = case[1]
			helpers.assert_eq(participant.pending(), case[2])
		end
	end)
end)

helpers.describe("remap scope participant recovery", function()
	helpers.it("settles at once when nothing is committed", function()
		local participant, remap = build()
		local done, settled = World.settlements()
		participant.retry_restore(done)
		helpers.assert_eq(World.list(settled[1], #settled), { { true }, 1 })
		helpers.assert_eq(remap.calls, { { "recover" } })
	end)

	helpers.it("stays owed while the recovery is refused or unproved", function()
		for _, case in ipairs({ { false, false }, { 1, false }, { true, true }, { true, 1 } }) do
			local participant, remap = committed("shortcuts", "clear")
			remap.recovered, remap.pending = case[1], case[2]
			local done, settled = World.settlements()
			participant.retry_restore(done)
			helpers.assert_eq(settled, { { false, "remap settings recovery remains pending" } })
			helpers.assert_eq(remap.calls, { { "recover" } })
		end
	end)

	helpers.it("restores the committed scope once the recovery settled", function()
		local participant, remap, world = committed("tap_holds", "recommended", { layer = "kept" })
		local done, settled = World.settlements()
		participant.retry_restore(done)
		helpers.assert_eq(remap.calls, { { "recover" },
			{ "restore", { { marker = "before" }, { layer = "kept" } } } })
		helpers.assert_eq(settled, {})
		remap.terminal(true, "restored")
		world.run()
		helpers.assert_eq(settled, { { true, "restored" } })
	end)
end)

return true
