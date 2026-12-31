--- tests/unit/hotstrings/engine/expander/keymap_utils/test_publication_clipboard.lua

--- ==============================================================================
--- MODULE: Keymap Publication Clipboard Tests
--- DESCRIPTION:
--- A programmable output that pastes is settled only once the user's clipboard
--- is back and every timer is stopped, and no other output borrows it meanwhile.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_output_fixture")

local USER = { text = "user copy" }

local function held(world)
	return world.borrowers.foreign_holder("probe") == "keymap_output"
end

local function publish(setup, current)
	local utils, world = Fixture.new()
	if setup then setup(world, utils) end
	local tx, result = Fixture.published(world, function() return utils.emit_text(Fixture.LONG) end, current)
	return utils, world, tx, result[1]
end

--- The clipboard debt transaction of the only paste.
local function debt(world)
	for _, tx in ipairs(world.transactions) do
		if tx.owner == "clipboard_restore" then return tx end
	end
end

helpers.describe("keymap publication: a paste", function()
	helpers.it("is settled once the clipboard is restored, and says so", function()
		local utils, world, tx, ok = publish()
		helpers.assert_true(ok)
		helpers.assert_eq(utils.publication_clipboard_settled(tx), false)
		local told = 0
		helpers.assert_eq(utils.observe_publication_clipboard(tx, function() told = told + 1 end), true)
		Fixture.complete(tx, "complete")
		Fixture.tick(world)
		helpers.assert_eq(world.board.data, USER)
		helpers.assert_true(told > 0)
		helpers.assert_eq(utils.publication_clipboard_settled(tx), true)
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.pasted, 2)
	end)

	helpers.it("has nothing to settle for a producer that never pasted", function()
		local utils = Fixture.new()
		helpers.assert_eq(utils.publication_clipboard_settled({}), true)
		helpers.assert_eq(utils.cancel_publication_clipboard({}), true)
		helpers.assert_eq(utils.observe_publication_clipboard({}, error), true)
	end)

	helpers.it("restores at once when canceled", function()
		local utils, world, tx = publish()
		helpers.assert_eq(utils.cancel_publication_clipboard(tx), true)
		helpers.assert_eq(world.board.data, USER)
		helpers.assert_eq(held(world), false)
		helpers.assert_eq(utils.publication_clipboard_settled(tx), true)
		local calls = #world.calls
		helpers.assert_eq(utils.cancel_publication_clipboard(tx), true)
		helpers.assert_eq(#world.calls, calls)
	end)

	helpers.it("stays unsettled while the restore is refused", function()
		local utils, world, tx = publish()
		world.refuse.writeAllData, world.refuse.after, world.refuse.defer = "false", "throw", "false"
		for _, handle in ipairs(world.timers) do handle.timer = nil end
		helpers.assert_eq(utils.cancel_publication_clipboard(tx), false)
		helpers.assert_true(held(world))
		helpers.assert_true(Fixture.logged(world, "error: ",
			"could not be armed after programmable publication cancellation"))
	end)

	helpers.it("leaves what the user copied and stays unsettled", function()
		local utils, world, tx = publish()
		world.board.count, world.board.data = world.board.count + 1, { text = "newer" }
		helpers.assert_eq(utils.cancel_publication_clipboard(tx), false)
		helpers.assert_eq(world.board.data, { text = "newer" })
		Fixture.complete(tx, "cancelled")
		helpers.assert_true(Fixture.logged(world, "error: ", "guarded clipboard ownership changed"))
		helpers.assert_eq(world.calls, { "setContents" })
	end)

	helpers.it("keeps other outputs off the clipboard until settled", function()
		local utils, world = publish()
		local ok = pcall(utils.emit_text, Fixture.LONG)
		helpers.assert_eq(ok, false)
		helpers.assert_true(Fixture.logged(world, "error: ", "another programmable producer retains ownership"))
		local other = Fixture.published(world, function() return pcall(utils.emit_text, Fixture.LONG) end)
		helpers.assert_eq(#world.pasted, 1)
		helpers.assert_eq(utils.publication_clipboard_settled(other), true)
	end)

	helpers.it("lets the same producer paste twice", function()
		local utils, world = Fixture.new()
		local tx = Fixture.published(world, function()
			utils.emit_text(Fixture.LONG)
			utils.emit_text(string.rep("y", 60))
		end)
		helpers.assert_eq(#world.pasted, 2)
		helpers.assert_eq(utils.cancel_publication_clipboard(tx), true)
		helpers.assert_eq(world.board.data, USER)
	end)
end)

helpers.describe("keymap publication: a second paste refused at its last check", function()
	--- The first paste of a producer, then a second one whose last look at the
	--- clipboard answers `last`.
	local function refused_second(last)
		local utils, world = Fixture.new()
		local reads = 0
		local tx = Fixture.published(world, function()
			utils.emit_text(Fixture.LONG)
			world.refuse.changeCount = function()
				reads = reads + 1
				if reads == 3 then return last(world) end
				return world.board.count
			end
			pcall(utils.emit_text, string.rep("y", 60))
			world.refuse.changeCount = nil
		end)
		helpers.assert_eq(reads, 3, "the refusal is the last look before the write")
		helpers.assert_eq(#world.pasted, 1)
		return utils, world, tx
	end

	for _, order in ipairs({ "canceled", "completed, then canceled" }) do
		helpers.it("gives the user's clipboard back once the output is " .. order, function()
			local utils, world, tx = refused_second(function() return nil end)
			if order ~= "canceled" then Fixture.complete(tx, "cancelled") end
			utils.cancel_publication_clipboard(tx)
			Fixture.tick(world)
			helpers.assert_eq(world.board.data, USER, "never emptied")
			helpers.assert_eq(utils.publication_clipboard_settled(tx), true)
			utils.emit_text(Fixture.LONG)
			helpers.assert_eq(#world.pasted, 2, "and the next output can paste")
		end)
	end

	helpers.it("still waits for the timer of the first paste to stop", function()
		local utils, world, tx = refused_second(function() return nil end)
		Fixture.complete(tx, "complete")
		helpers.assert_eq(Fixture.armed(world, "after"), 1)
		world.refuse.cancel = "false"
		utils.cancel_publication_clipboard(tx)
		helpers.assert_eq(utils.publication_clipboard_settled(tx), false)
		world.refuse.cancel = nil
		helpers.assert_eq(utils.cancel_publication_clipboard(tx), true)
	end)

	helpers.it("leaves what the user copied meanwhile", function()
		local utils, world, tx = refused_second(function(w)
			w.board.count, w.board.data = w.board.count + 1, { text = "newer" }
			return w.board.count
		end)
		utils.cancel_publication_clipboard(tx)
		Fixture.tick(world)
		helpers.assert_eq(world.board.data, { text = "newer" })
	end)
end)

helpers.describe("keymap publication: a paste, continued", function()
	helpers.it("does not take over a clipboard an ordinary output still owns", function()
		local utils, world = Fixture.new()
		utils.emit_text(Fixture.LONG)
		local _, result = Fixture.published(world, function() return utils.emit_text(Fixture.LONG) end)
		helpers.assert_eq(result[1], false)
		helpers.assert_eq(#world.pasted, 1)
		helpers.assert_true(Fixture.logged(world, "error: ", "builtin clipboard producer retains ownership"))
	end)

	helpers.it("can be canceled after its payload was never written", function()
		local utils, world = Fixture.new()
		world.refuse.on_complete = nil
		local tx = Fixture.published(world, function()
			local begin = world.synthetic.begin
			world.synthetic.begin = function(...)
				world.board.count = world.board.count + 1
				return begin(...)
			end
			return pcall(utils.emit_text, Fixture.LONG)
		end)
		helpers.assert_eq(world.calls, {})
		helpers.assert_eq(utils.publication_clipboard_settled(tx), true)
		helpers.assert_eq(debt(world).retains[1].active, false)
	end)
end)

helpers.describe("keymap publication: admission", function()
	for name, case in pairs({
		["its output is stale"] = { current = function() return false end },
		["the freshness check raises"] = { current = function() error("stale") end },
		["the change count is unreadable"] = { setup = function(world)
			world.refuse.changeCount = function() return nil end
		end },
		["the snapshot is of another generation"] = { setup = function(world)
			world.refuse.save = function() return USER, true, 3 end
		end },
		["the user copies during the snapshot"] = { setup = function(world)
			world.refuse.save = function()
				world.board.count = world.board.count + 1
				return USER, true, world.board.count - 1
			end
		end },
	}) do
		helpers.it("touches nothing when " .. name, function()
			local utils, world, tx, ok = publish(case.setup, case.current)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(world.calls, {})
			helpers.assert_eq(world.pasted, {})
			helpers.assert_eq(held(world), false)
			helpers.assert_eq(utils.publication_clipboard_settled(tx), true)
			helpers.assert_eq(debt(world), nil)
		end)
	end

	helpers.it("touches nothing when the user copies during the freshness check", function()
		local board
		local _, world, _, ok = publish(function(world) board = world.board end, function()
			board.count = board.count + 1
			return true
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(debt(world), nil)
	end)
end)

helpers.describe("keymap publication: the payload write", function()
	for name, case in pairs({
		["changes the clipboard twice"] = { steps = 2, result = true, restored = false },
		["claims success without a change"] = { steps = 0, result = true, restored = true },
		["is refused without a change"] = { steps = 0, result = false, restored = true },
		["is refused after one change"] = { steps = 1, result = false, restored = false },
	}) do
		helpers.it("types nothing when a write " .. name, function()
			local _, world, _, ok = publish(function(world)
				world.refuse.setContents = function()
					world.board.count = world.board.count + case.steps
					return case.result
				end
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(world.pasted, {})
			helpers.assert_eq(held(world), not case.restored)
			helpers.assert_eq(world.calls, case.restored and { "setContents", "writeAllData" } or { "setContents" })
			helpers.assert_true(Fixture.logged(world, "error: ", "guarded clipboard write ownership unproven"))
		end)
	end
end)

helpers.describe("keymap publication: a timer that will not stop", function()
	local function stuck()
		local utils, world, tx = publish()
		Fixture.complete(tx, "complete")
		helpers.assert_eq(Fixture.armed(world, "after"), 1)
		world.refuse.cancel = "false"
		return utils, world, tx
	end

	helpers.it("stays unsettled until the timer stops", function()
		local utils, world, tx = stuck()
		utils.cancel_publication_clipboard(tx)
		helpers.assert_eq(world.board.data, USER)
		helpers.assert_eq(utils.publication_clipboard_settled(tx), false)
		local told = 0
		utils.observe_publication_clipboard(tx, function() told = told + 1 end)
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		world.refuse.cancel = nil
		local before = told
		helpers.assert_eq(utils.cancel_publication_clipboard(tx), true)
		helpers.assert_true(told > before, "the observer hears the timer settle")
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.pasted, 2)
	end)

	helpers.it("frees the clipboard when the timer stops by itself", function()
		local utils, world, tx = stuck()
		utils.cancel_publication_clipboard(tx)
		world.refuse.cancel = nil
		for _, handle in ipairs(world.timers) do
			handle.timer = nil
			for _, observer in ipairs(handle.observers) do observer() end
		end
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.pasted, 2)
	end)

	helpers.it("says it cannot watch a timer that refuses observers", function()
		local utils, _, tx = publish(function(world) world.refuse.onSettled = true end)
		Fixture.complete(tx, "complete")
		helpers.assert_eq(utils.observe_publication_clipboard(tx, function() end), false)
	end)

	helpers.it("watches a publication whose restore timer could not be allocated", function()
		local utils, world, tx = publish()
		world.refuse.after = "throw"
		Fixture.complete(tx, "complete")
		helpers.assert_eq(utils.observe_publication_clipboard(tx, function() end), true)
	end)

	helpers.it("says it cannot watch a debt that refuses observers", function()
		local utils, world, tx = publish()
		world.refuse.on_complete = "throw"
		helpers.assert_eq(utils.observe_publication_clipboard(tx, function() end), false)
	end)
end)
