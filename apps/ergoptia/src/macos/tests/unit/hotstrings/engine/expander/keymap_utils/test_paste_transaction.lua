--- tests/unit/hotstrings/engine/expander/keymap_utils/test_paste_transaction.lua

--- ==============================================================================
--- MODULE: Keymap Paste Transaction Tests
--- DESCRIPTION:
--- A paste inside an expansion restores the clipboard from the transaction's
--- own handoff and completion, never while the application may still read it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_output_fixture")

local USER = { text = "user copy" }

local function emit(setup)
	local utils, world = Fixture.new()
	if setup then setup(world) end
	local ok, err = pcall(utils.emit_tokens, { Fixture.paste("one") })
	return utils, world, world.transactions[1], ok, err
end

local function held(world)
	return world.borrowers.foreign_holder("probe") == "keymap_output"
end

local function restored(world)
	helpers.assert_eq(world.board.data, USER)
	helpers.assert_eq(held(world), false)
end

helpers.describe("keymap paste: inside a transaction", function()
	helpers.it("arms the restore only once the expansion completes", function()
		local _, world, tx = emit()
		helpers.assert_eq(Fixture.armed(world, "after"), 0)
		Fixture.complete(tx, "complete")
		helpers.assert_eq(world.timers[1].delay, 0.15)
		Fixture.complete(tx, "complete")
		helpers.assert_eq(#world.timers, 1)
		helpers.assert_eq(Fixture.logged(world, "error: "), false)
		Fixture.tick(world)
		restored(world)
	end)

	helpers.it("restores at once an expansion cancelled before the handoff", function()
		local _, world, tx = emit()
		Fixture.complete(tx, "cancelled")
		restored(world)
		helpers.assert_eq(Fixture.armed(world, "after"), 0)
	end)

	helpers.it("retries a rollback the clipboard refuses", function()
		local _, world, tx = emit()
		world.refuse.writeAllData = "false"
		Fixture.complete(tx, "cancelled")
		helpers.assert_true(Fixture.logged(world, "error: ", "rollback after cancelled", "returned false"))
		world.refuse.writeAllData = nil
		Fixture.tick(world)
		restored(world)
	end)

	helpers.it("leaves the application its settle time after a handoff", function()
		local _, world, tx = emit()
		Fixture.dispatch(tx, world.batches[1], "dispatched")
		Fixture.complete(tx, "cancelled")
		helpers.assert_eq(world.board.data, { text = "one" })
		helpers.assert_eq(Fixture.logged(world, "error: "), false)
		Fixture.tick(world, 0.079)
		helpers.assert_eq(world.board.data, { text = "one" })
		helpers.assert_true(Fixture.logged(world, "error: ", "native paste is still settling"))
		Fixture.tick(world, 0.002)
		restored(world)
	end)

	helpers.it("does not spin the lifecycle queue while the paste settles", function()
		local _, world, tx = emit()
		Fixture.dispatch(tx, world.batches[1], "dispatched")
		world.refuse.after = "throw"
		Fixture.complete(tx, "complete")
		helpers.assert_eq(#world.deferred, 0)
		helpers.assert_true(Fixture.logged(world, "error: ", "after Cmd+V handoff", "after allocation refused"))
		helpers.assert_true(Fixture.logged(world, "error: ", "post-handoff restore timer refusal"))
		helpers.assert_true(held(world))
	end)

	helpers.it("queues the recovery once the paste has settled", function()
		local _, world, tx = emit()
		world.refuse.after = "throw"
		Fixture.complete(tx, "complete")
		helpers.assert_eq(#world.deferred, 1)
		world.deferred[1].run()
		restored(world)
	end)

	helpers.it("keeps no settle time for a handoff that was refused", function()
		local _, world, tx = emit()
		Fixture.dispatch(tx, world.batches[1], "cancelled")
		Fixture.complete(tx, "cancelled")
		restored(world)
	end)
end)

helpers.describe("keymap paste: inside a transaction, continued", function()
	helpers.it("restores exactly when the settle time is over", function()
		local _, world, tx = emit()
		Fixture.dispatch(tx, world.batches[1], "dispatched")
		world.clock = world.clock + 0.08
		Fixture.complete(tx, "cancelled")
		Fixture.tick(world, 0)
		restored(world)
	end)

	helpers.it("queues the recovery from the moment the settle time is over", function()
		local _, world, tx = emit()
		Fixture.dispatch(tx, world.batches[1], "dispatched")
		world.clock = world.clock + 0.08
		world.refuse.after = "throw"
		Fixture.complete(tx, "complete")
		helpers.assert_eq(#world.deferred, 1)
	end)

	helpers.it("restores first after a cancelled paste already handed off", function()
		local utils, world, tx = emit()
		Fixture.dispatch(tx, world.batches[1], "dispatched")
		Fixture.complete(tx, "cancelled")
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(Fixture.logged(world, "error: ", "while recovery is pending"))
	end)

	helpers.it("restores first after a restore timer refused at completion", function()
		local utils, world, tx = emit()
		Fixture.dispatch(tx, world.batches[1], "dispatched")
		world.refuse.after = "throw"
		Fixture.complete(tx, "complete")
		world.refuse.after = nil
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(Fixture.logged(world, "error: ", "while recovery is pending"))
	end)

	helpers.it("does not restore on a completion that fired too early for its timer", function()
		local _, world, tx = emit()
		world.refuse.after = "early"
		Fixture.complete(tx, "complete")
		helpers.assert_eq(world.board.data, { text = "one" })
	end)

	helpers.it("ignores the completion and handoff of a replaced paste", function()
		local utils, world, tx = emit()
		local second = world.synthetic.begin("expansion", "replacement")
		world.synthetic.with_transaction(second, function() utils.emit_text(Fixture.LONG) end)
		Fixture.complete(tx, "cancelled")
		helpers.assert_eq(world.board.data, { text = Fixture.LONG })
		Fixture.dispatch(tx, world.batches[1], "dispatched")
		Fixture.complete(second, "cancelled")
		restored(world)
	end)

	helpers.it("forgets the settle time once the user copied over the paste", function()
		local utils, world, tx = emit()
		Fixture.dispatch(tx, world.batches[1], "dispatched")
		world.board.count, world.board.data = world.board.count + 1, { text = "newer" }
		Fixture.complete(tx, "cancelled")
		helpers.assert_eq(Fixture.logged(world, "error: "), false)
		helpers.assert_eq(world.board.data, { text = "newer" })
		world.refuse.setContents = "false"
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(Fixture.logged(world, "error: ", "payload was rejected", "(restore=nil)"))
		helpers.assert_eq(world.board.data, { text = "newer" })
	end)
end)

helpers.describe("keymap paste: inside a transaction, continued 2", function()
	helpers.it("ignores a completion after the clipboard was released", function()
		local _, world, tx = emit()
		Fixture.complete(tx, "cancelled")
		local calls = #world.calls
		Fixture.complete(tx, "complete")
		helpers.assert_eq(#world.calls, calls)
		helpers.assert_eq(Fixture.armed(world, "after"), 0)
	end)

	for name, case in pairs({
		["the completion cannot be observed"] = { "on_complete", "completion ownership was refused" },
		["the handoff cannot be observed"] = { "on_dispatched", "handoff ownership was refused" },
	}) do
		helpers.it("sends no paste when " .. name, function()
			local _, world, _, ok = emit(function(world) world.refuse[case[1]] = "throw" end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(world.pasted, {})
			restored(world)
			helpers.assert_true(Fixture.logged(world, "error: ", case[2], case[1] .. " refused", "restore=nil"))
		end)

		helpers.it("retries the restore when " .. name .. " and the clipboard refuses", function()
			local _, world = emit(function(world)
				world.refuse[case[1]], world.refuse.writeAllData = "throw", "false"
				world.refuse.after, world.refuse.defer = "throw", "false"
			end)
			helpers.assert_true(held(world))
			local reason = case[1] == "on_complete" and "completion registration refusal"
				or "handoff registration refusal"
			helpers.assert_true(Fixture.logged(world, "error: ", "could not be armed after " .. reason))
		end)
	end

	for name, mode in pairs({ refused = "false", ["raising"] = "throw", ["without a receipt"] = "nobatch" }) do
		helpers.it("restores at once when Cmd+V is " .. name, function()
			local _, world, _, ok = emit(function(world)
				world.refuse.stroke = mode == "nobatch"
					and function() return true end or mode
			end)
			helpers.assert_eq(ok, false)
			restored(world)
			helpers.assert_true(Fixture.logged(world, "error: ", "shortcut was refused",
				mode == "throw" and "stroke refused" or mode == "false" and "false" or "no batch receipt", "restore=nil"))
		end)
	end

	helpers.it("retries the restore a refused Cmd+V left owing", function()
		local _, world = emit(function(world)
			world.refuse.stroke, world.refuse.writeAllData = "false", "false"
			world.refuse.after, world.refuse.defer = "throw", "false"
		end)
		helpers.assert_true(held(world))
		helpers.assert_true(Fixture.logged(world, "error: ", "could not be armed after paste dispatch refusal"))
	end)
end)

--- Emits with `during(tx, batch)` running inside the Cmd+V post.
local function reentrant(during, accepted)
	local utils, world = Fixture.new()
	world.refuse.stroke = function(_, key)
		local batch = { key = key }
		during(world.transactions[1], batch, world)
		if accepted == false then return false end
		return true, batch
	end
	local ok = pcall(utils.emit_tokens, { Fixture.paste("one") })
	return world, world.transactions[1], ok
end

helpers.describe("keymap paste: a handoff delivered while Cmd+V is posted", function()
	helpers.it("adopts an early handoff and keeps the settle time", function()
		local world = reentrant(function(tx, batch)
			Fixture.dispatch(tx, batch, "dispatched")
			Fixture.complete(tx, "cancelled")
		end)
		helpers.assert_eq(world.board.data, { text = "one" })
		helpers.assert_eq(Fixture.armed(world, "after"), 1)
		Fixture.tick(world, 0.2)
		restored(world)
	end)

	helpers.it("rolls back an early cancellation without a handoff", function()
		local world = reentrant(function(tx) Fixture.complete(tx, "cancelled") end)
		restored(world)
		helpers.assert_eq(Fixture.armed(world, "after"), 0)
	end)

	helpers.it("does not wipe the clipboard it already restored when Cmd+V then fails", function()
		local world = reentrant(function(tx) Fixture.complete(tx, "cancelled") end, false)
		restored(world)
		helpers.assert_eq(world.calls, { "setContents", "writeAllData" })
	end)

	helpers.it("does not adopt the handoff of an unrelated batch", function()
		local world = reentrant(function(tx)
			Fixture.dispatch(tx, {}, "dispatched")
			Fixture.complete(tx, "cancelled")
		end)
		restored(world)
	end)

	helpers.it("keeps the settle time of an early handoff", function()
		local world = reentrant(function(tx, batch) Fixture.dispatch(tx, batch, "dispatched") end)
		Fixture.complete(world.transactions[1], "complete")
		Fixture.tick(world, 0.05)
		helpers.assert_eq(world.board.data, { text = "one" })
	end)

	helpers.it("keeps no settle time for an early refused handoff", function()
		local world = reentrant(function(tx, batch)
			Fixture.dispatch(tx, batch, "cancelled")
		end)
		Fixture.complete(world.transactions[1], "cancelled")
		restored(world)
	end)

	helpers.it("restores first after a refused Cmd+V left a restore owing", function()
		local utils, world = Fixture.new()
		world.refuse.stroke, world.refuse.writeAllData = "false", "false"
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(Fixture.logged(world, "error: ", "while recovery is pending"))
	end)

	helpers.it("queues a recovery when a refused Cmd+V leaves a timer that will not stop", function()
		local utils, world = Fixture.new()
		world.refuse.stroke, world.refuse.writeAllData, world.refuse.cancel = "false", "false", "false"
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_eq(#world.deferred, 1)
	end)

	helpers.it("lets an early completion arm the restore once", function()
		local world = reentrant(function(tx) Fixture.complete(tx, "complete") end)
		helpers.assert_eq(Fixture.armed(world, "after"), 1)
	end)
end)
