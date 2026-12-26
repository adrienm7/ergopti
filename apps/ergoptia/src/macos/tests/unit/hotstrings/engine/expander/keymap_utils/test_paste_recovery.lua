--- tests/unit/hotstrings/engine/expander/keymap_utils/test_paste_recovery.lua

--- ==============================================================================
--- MODULE: Keymap Paste Recovery Tests
--- DESCRIPTION:
--- Refusals that leave a restore owing, met by the next output, a publication
--- or a late callback.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_output_fixture")

local USER = { text = "user copy" }

local function held(world)
	return world.borrowers.foreign_holder("probe") == "keymap_output"
end

local function errors(world)
	return Fixture.logged(world, "error: ")
end

--- A paste inside an expansion transaction, its restore not yet armed.
local function expansion()
	local utils, world = Fixture.new()
	utils.emit_tokens({ Fixture.paste("one") })
	return utils, world, world.transactions[1]
end

helpers.describe("keymap recovery: quiet success", function()
	helpers.it("logs no failure when a deferred restore succeeds", function()
		local utils, world = Fixture.new()
		world.refuse.after, world.refuse.writeAllData = "throw", "false"
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		world.refuse.writeAllData, world.logs = nil, {}
		world.deferred[1].run()
		helpers.assert_eq(world.board.data, USER)
		helpers.assert_eq(errors(world), false)
	end)

	helpers.it("logs no failure when a cancelled expansion restores", function()
		local _, world, tx = expansion()
		Fixture.complete(tx, "cancelled")
		helpers.assert_eq(errors(world), false)
	end)

	helpers.it("logs no failure when the user copied over a cancelled paste", function()
		local _, world, tx = expansion()
		world.board.count, world.board.data = world.board.count + 1, { text = "newer" }
		Fixture.complete(tx, "cancelled")
		helpers.assert_eq(errors(world), false)
		helpers.assert_eq(world.board.data, { text = "newer" })
	end)

	helpers.it("keeps the snapshot for a next output after a completed paste", function()
		local utils, world, tx = expansion()
		Fixture.complete(tx, "complete")
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(world.calls, { "setContents", "setContents" })
	end)

	helpers.it("pastes on its own clipboard while another feature asks to borrow", function()
		local utils, world = Fixture.new()
		utils.emit_text(Fixture.LONG)
		world.borrowers.register("search", function() return true end)
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.pasted, 2)
	end)
end)

helpers.describe("keymap recovery: a failed retry", function()
	helpers.it("restores first once a retry after a stuck timer failed too", function()
		local utils, world = Fixture.new()
		utils.emit_text(Fixture.LONG)
		world.refuse.cancel, world.refuse.writeAllData = "false", "false"
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		world.deferred[1].run()
		world.refuse.cancel = nil
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(Fixture.logged(world, "error: ", "while recovery is pending"))
		helpers.assert_eq(#world.pasted, 1)
	end)

	helpers.it("sends nothing while a timer of a released clipboard will not stop", function()
		local utils, world = Fixture.new()
		utils.emit_text(Fixture.LONG)
		world.refuse.cancel = "false"
		world.board.count, world.board.data = world.board.count + 1, { text = "newer" }
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_eq(world.calls, { "setContents" })
		helpers.assert_eq(world.board.data, { text = "newer" })
	end)

	helpers.it("says why a cancelled rollback could not queue", function()
		local _, world, tx = expansion()
		world.refuse.writeAllData, world.refuse.after, world.refuse.defer = "false", "throw", "false"
		Fixture.complete(tx, "cancelled")
		helpers.assert_true(Fixture.logged(world, "error: ", "could not be armed after cancelled paste transaction"))
	end)

	helpers.it("says why an unreadable receipt could not queue", function()
		local utils, world = expansion()
		local reads = 0
		world.refuse.changeCount = function()
			reads = reads + 1
			if reads == 2 then return nil end
			return world.board.count
		end
		world.refuse.after, world.refuse.defer = "throw", "false"
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(Fixture.logged(world, "error: ",
			"could not be armed after payload ownership receipt unavailable"))
	end)

	helpers.it("queues a recovery when Cmd+V fails after completion and no timer stops", function()
		local utils, world = Fixture.new()
		world.refuse.stroke = function()
			world.refuse.cancel, world.refuse.writeAllData = "false", "false"
			Fixture.complete(world.transactions[1], "complete")
			return false
		end
		helpers.assert_eq(pcall(utils.emit_tokens, { Fixture.paste("one") }), false)
		helpers.assert_true(held(world))
		helpers.assert_eq(#world.deferred, 0, "the armed restore timer is kept")
	end)
end)

local function publish(setup)
	local utils, world = Fixture.new()
	if setup then setup(world) end
	local tx, result = Fixture.published(world, function() return utils.emit_text(Fixture.LONG) end)
	return utils, world, tx, result[1]
end


local function copy_during_begin(world)
	local begin = world.synthetic.begin
	world.begin = begin
	world.synthetic.begin = function(...)
		local tx = begin(...)
		if tx.owner == "clipboard_restore" then world.board.count = world.board.count + 1 end
		return tx
	end
end

helpers.describe("keymap recovery: a publication", function()
	helpers.it("can cancel a paste never written whose debt stayed", function()
		local utils, world, tx, ok = publish(function(world)
			copy_during_begin(world)
			world.refuse.release = "false"
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(utils.cancel_publication_clipboard(tx), false)
		world.synthetic.begin = world.begin
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false, "the owed debt keeps others out")
		world.refuse.release = nil
		helpers.assert_eq(utils.cancel_publication_clipboard(tx), true)
		helpers.assert_eq(world.calls, {})
		world.synthetic.begin = world.begin
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.pasted, 1)
	end)

	helpers.it("frees the clipboard at once after a paste never written", function()
		local utils, world = publish(copy_during_begin)
		world.synthetic.begin = world.begin
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.pasted, 1)
	end)

	helpers.it("stays unsettled and keeps others out until its debt is released", function()
		local utils, world, tx = publish()
		world.refuse.release = "false"
		helpers.assert_eq(utils.cancel_publication_clipboard(tx), false)
		helpers.assert_eq(world.board.data, USER)
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(Fixture.logged(world, "error: ", "another programmable producer"))
		world.refuse.release = nil
		helpers.assert_eq(utils.cancel_publication_clipboard(tx), true)
		helpers.assert_eq(world.calls, { "setContents", "writeAllData" })
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.pasted, 2)
	end)

	helpers.it("retries a stuck timer while its debt is still owed", function()
		local utils, world, tx = publish()
		Fixture.complete(tx, "complete")
		world.refuse.cancel, world.refuse.release = "false", "false"
		utils.cancel_publication_clipboard(tx)
		world.refuse.cancel, world.refuse.release = nil, nil
		helpers.assert_eq(utils.cancel_publication_clipboard(tx), true)
	end)

	helpers.it("frees the clipboard after a cancelled expansion restored it", function()
		local utils, world, tx = publish()
		Fixture.complete(tx, "cancelled")
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.pasted, 2)
	end)

	helpers.it("frees the clipboard from a settled query when no observer could", function()
		local utils, world, tx = publish(function(world) world.refuse.onSettled = true end)
		Fixture.complete(tx, "complete")
		world.refuse.cancel = "false"
		utils.cancel_publication_clipboard(tx)
		helpers.assert_eq(utils.publication_clipboard_settled(tx), false)
		for _, handle in ipairs(world.timers) do handle.timer = nil end
		world.refuse.cancel = nil
		helpers.assert_eq(utils.publication_clipboard_settled(tx), true)
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.pasted, 2)
	end)
end)

helpers.describe("keymap recovery: a publication, continued", function()
	helpers.it("keeps the current publication when an old one is queried again", function()
		local utils, world, first = publish()
		utils.cancel_publication_clipboard(first)
		Fixture.published(world, function() return utils.emit_text(Fixture.LONG) end)
		helpers.assert_eq(utils.publication_clipboard_settled(first), true)
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(Fixture.logged(world, "error: ", "another programmable producer"))
		helpers.assert_eq(#world.pasted, 2)
	end)

	helpers.it("leaves a later publication alone when an old one is cancelled again", function()
		local utils, world, first = publish()
		utils.cancel_publication_clipboard(first)
		local second = Fixture.published(world, function() return utils.emit_text(Fixture.LONG) end)
		helpers.assert_eq(utils.cancel_publication_clipboard(first), true)
		helpers.assert_eq(utils.publication_clipboard_settled(second), false)
		helpers.assert_eq(utils.cancel_publication_clipboard(second), true)
		helpers.assert_eq(world.board.data, USER)
	end)

	helpers.it("hears each stuck timer settle once", function()
		local utils, world, tx = publish()
		Fixture.complete(tx, "complete")
		helpers.assert_eq(utils.observe_publication_clipboard(tx, function() end), true)
		world.refuse.cancel = "false"
		utils.cancel_publication_clipboard(tx)
		utils.cancel_publication_clipboard(tx)
		local told = 0
		utils.observe_publication_clipboard(tx, function() told = told + 1 end)
		local before = told
		world.refuse.cancel = nil
		utils.cancel_publication_clipboard(tx)
		helpers.assert_eq(told - before, 1)
	end)

	helpers.it("raises when the clipboard changes just before the write", function()
		local _, world, _, ok = publish(copy_during_begin)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(world.pasted, {})
	end)

	helpers.it("sends nothing on a second paste it cannot verify", function()
		local utils, world = Fixture.new()
		local _, result = Fixture.published(world, function()
			utils.emit_text(Fixture.LONG)
			world.refuse.changeCount = function() return nil end
			local ok, err = pcall(utils.emit_text, Fixture.LONG)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "clipboard text paste could not be dispatched")
		end)
		helpers.assert_true(result[1], tostring(result[2]))
		helpers.assert_eq(world.calls, { "setContents" })
	end)

	helpers.it("keeps the snapshot when a refused write cannot be read back", function()
		local utils, world = publish(function(world)
			world.refuse.setContents = function()
				world.refuse.changeCount = function()
					world.refuse.changeCount = nil
					return nil
				end
				return false
			end
		end)
		helpers.assert_true(held(world))
		helpers.assert_eq(world.calls, { "setContents" })
		helpers.assert_eq(utils.publication_clipboard_settled(world.transactions[1]), false)
	end)
end)
