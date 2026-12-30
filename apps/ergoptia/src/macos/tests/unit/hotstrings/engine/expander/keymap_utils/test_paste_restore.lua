--- tests/unit/hotstrings/engine/expander/keymap_utils/test_paste_restore.lua

--- ==============================================================================
--- MODULE: Keymap Paste Restore Tests
--- DESCRIPTION:
--- The user's clipboard comes back after a paste, survives a user copy made in
--- the meantime, and is never given up while a restore is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_output_fixture")

local USER = { text = "user copy" }

local function pasted(options)
	local utils, world = Fixture.new(options)
	utils.emit_text(Fixture.LONG)
	return utils, world
end

local function held(world)
	return world.borrowers.foreign_holder("probe") == "keymap_output"
end

helpers.describe("keymap paste: the restore", function()
	helpers.it("puts the user's clipboard back after the restore delay", function()
		local utils, world = pasted()
		helpers.assert_true(held(world))
		helpers.assert_eq(world.timers[1].delay, 0.15)
		helpers.assert_true(world.transactions[1].sealed)
		helpers.assert_eq(world.transactions[1].owner, "clipboard_restore")
		Fixture.tick(world)
		helpers.assert_eq(world.board.data, USER)
		helpers.assert_eq(held(world), false)
		helpers.assert_eq(world.transactions[1].retains[1].active, false)
		helpers.assert_eq(Fixture.armed(world, "after"), 0)
		helpers.assert_eq(Fixture.logged(world, "error: "), false)
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.transactions, 2, "a settled debt is not reused")
	end)

	helpers.it("empties a clipboard that was empty", function()
		local utils, world = Fixture.new()
		world.board.data = {}
		utils.emit_text(Fixture.LONG)
		Fixture.tick(world)
		helpers.assert_eq(world.calls, { "setContents", "clearContents" })
		helpers.assert_eq(world.board.data, {})
		helpers.assert_eq(held(world), false)
	end)

	helpers.it("keeps the first snapshot across a second paste", function()
		local utils, world = pasted()
		utils.emit_text(string.rep("y", 60))
		helpers.assert_eq(#world.transactions, 1)
		Fixture.tick(world)
		helpers.assert_eq(world.board.data, USER)
	end)

	helpers.it("leaves what the user copied during the delay", function()
		local _, world = pasted()
		world.board.count, world.board.data = world.board.count + 1, { text = "newer" }
		Fixture.tick(world)
		helpers.assert_eq(world.board.data, { text = "newer" })
		helpers.assert_eq(held(world), false)
		helpers.assert_eq(world.calls, { "setContents" })
	end)

	for name, case in pairs({
		["writeAllData refusing"] = { key = "writeAllData", mode = "false", detail = "writeAllData returned false" },
		["writeAllData raising"] = { key = "writeAllData", mode = "throw", detail = "writeAllData refused" },
		["clearContents raising"] = {
			key = "clearContents", mode = "throw", detail = "clearContents refused", empty = true,
		},
	}) do
		helpers.it("retries until it succeeds after " .. name, function()
			local utils, world = Fixture.new()
			if case.empty then world.board.data = {} end
			local original = world.board.data
			utils.emit_text(Fixture.LONG)
			world.refuse[case.key] = case.mode
			Fixture.tick(world)
			helpers.assert_true(held(world))
			helpers.assert_true(Fixture.logged(world, "error: ", "ownership retained for retry", case.detail))
			helpers.assert_eq(Fixture.armed(world, "after"), 1)
			helpers.assert_eq(#world.deferred, 0, "a timer retries, not the lifecycle queue")
			world.refuse[case.key] = nil
			Fixture.tick(world)
			helpers.assert_eq(world.board.data, original)
			helpers.assert_eq(held(world), false)
		end)
	end
end)

helpers.describe("keymap paste: the restore, continued", function()
	for name, mode in pairs({ refuses = "false", raises = "throw" }) do
		helpers.it("reuses the drain debt it could not release when release " .. name, function()
			local utils, world = pasted()
			world.refuse.release = mode
			Fixture.tick(world)
			helpers.assert_eq(world.board.data, USER)
			helpers.assert_true(Fixture.logged(world, "error: ", "drain debt release failed",
				mode == "throw" and "release refused" or "false"))
			world.refuse.release = nil
			utils.emit_text(Fixture.LONG)
			helpers.assert_eq(#world.transactions, 1)
			Fixture.tick(world)
			helpers.assert_eq(world.transactions[1].retains[1].active, false)
		end)
	end

	for name, case in pairs({
		["writeAllData"] = { message = "builtin clipboard restore ownership unproven" },
		["clearContents"] = { message = "builtin clipboard clear ownership unproven", empty = true },
	}) do
		helpers.it("keeps ownership when " .. name .. " cannot be proven", function()
			local utils, world = Fixture.new()
			if case.empty then world.board.data = {} end
			utils.emit_text(Fixture.LONG)
			world.refuse[name] = function()
				world.board.count = world.board.count + 2
				return true
			end
			Fixture.tick(world)
			helpers.assert_true(held(world))
			helpers.assert_true(Fixture.logged(world, "error: ", case.message))
			-- The unproven receipt is forgotten, so the retry cannot take the user's
			-- later copy for a newer owner and give the snapshot up.
			local calls = #world.calls
			Fixture.tick(world)
			helpers.assert_true(held(world), "the retry still keeps ownership")
			helpers.assert_eq(#world.calls, calls, "the retry writes nothing")
			helpers.assert_true(Fixture.logged(world, "error: ", "builtin clipboard ownership unproven"))
		end)
	end

	helpers.it("ignores a late timer of an earlier paste", function()
		local utils, world = pasted()
		local late = world.timers[1]
		utils.emit_text(Fixture.LONG)
		late.fn()
		helpers.assert_true(held(world))
		helpers.assert_eq(world.calls, { "setContents", "setContents" })
	end)

	helpers.it("retains a timer that fires without stopping", function()
		local utils, world = pasted()
		world.refuse.cancel = "false"
		world.timers[1].fn()
		helpers.assert_eq(world.board.data, USER)
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_eq(#world.pasted, 1)
		helpers.assert_true(rawequal(world.cancels[#world.cancels], world.timers[1]))
		world.refuse.cancel = nil
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.pasted, 2)
	end)

	helpers.it("stops nothing for a timer that fired and stopped", function()
		local utils, world = pasted()
		Fixture.tick(world)
		local cancels = #world.cancels
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.cancels, cancels)
	end)
end)

helpers.describe("keymap paste: the restore, continued 2", function()
	helpers.it("retries a second stuck timer only after the first", function()
		local utils, world = pasted()
		local first = world.timers[1]
		world.refuse.cancel = "false"
		first.fn()
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		world.refuse.cancel = nil
		utils.emit_text(Fixture.LONG)
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(first.timer, nil)
		helpers.assert_eq(Fixture.armed(world, "after"), 1)
	end)

	helpers.it("restores before the next paste when a restore is still owed", function()
		local utils, world = pasted()
		world.refuse.writeAllData = "false"
		Fixture.tick(world)
		local ok = pcall(utils.emit_text, Fixture.LONG)
		helpers.assert_eq(ok, false)
		helpers.assert_true(Fixture.logged(world, "error: ", "while recovery is pending", "returned false"))
		world.refuse.writeAllData = nil
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.pasted, 2)
		Fixture.tick(world)
		helpers.assert_eq(world.board.data, USER)
		helpers.assert_eq(held(world), false)
	end)
end)

local function owing(options)
	local utils, world = Fixture.new(options)
	world.refuse.after, world.refuse.writeAllData = "throw", "false"
	helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
	return utils, world
end

helpers.describe("keymap paste: a restore timer that cannot be armed", function()
	for name, case in pairs({
		uncommitted = { detail = "returned no committed handle", cancels = true },
		dead = { detail = "returned no committed handle", cancels = true },
		early = { detail = "timer fired before commit", cancels = true },
		throw = { detail = "after allocation refused" },
	}) do
		helpers.it("refuses the paste and restores at once (" .. name .. " timer)", function()
			local utils, world = Fixture.new()
			world.refuse.after = name
			local ok = pcall(utils.emit_text, Fixture.LONG)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(world.pasted, {})
			helpers.assert_eq(world.board.data, USER)
			helpers.assert_eq(held(world), false)
			helpers.assert_true(Fixture.logged(world, "error: ", "restore timer was refused", case.detail, "restore=nil"))
			helpers.assert_eq(#world.cancels > 0, case.cancels == true)
		end)
	end

	helpers.it("falls back to the lifecycle queue", function()
		local _, world = owing()
		helpers.assert_eq(world.deferred[1].label, "clipboard restore recovery")
		world.refuse.writeAllData = nil
		world.deferred[1].run()
		helpers.assert_eq(world.board.data, USER)
		helpers.assert_eq(held(world), false)
	end)

	helpers.it("restores before the next paste once the deferred restore failed", function()
		local utils, world = owing()
		world.deferred[1].run()
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(Fixture.logged(world, "error: ", "while recovery is pending"))
		helpers.assert_eq(Fixture.logged(world, "error: ", "could not be armed"), false)
	end)

	helpers.it("says why a deferred recovery could not queue again", function()
		local _, world = owing()
		world.refuse.defer = "false"
		world.deferred[1].run()
		helpers.assert_true(Fixture.logged(world, "error: ", "could not be armed after deferred restore refusal"))
	end)

	helpers.it("says why a timed restore could not queue again", function()
		local utils, world = Fixture.new()
		utils.emit_text(Fixture.LONG)
		world.refuse.writeAllData, world.refuse.after, world.refuse.defer = "false", "throw", "false"
		Fixture.tick(world)
		helpers.assert_true(Fixture.logged(world, "error: ", "could not be armed after native restore refusal"))
	end)

	helpers.it("says why a pending recovery could not queue", function()
		local utils, world = Fixture.new()
		utils.emit_text(Fixture.LONG)
		world.refuse.writeAllData, world.refuse.after, world.refuse.defer = "false", "throw", "false"
		Fixture.tick(world)
		world.logs = {}
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(Fixture.logged(world, "error: ", "could not be armed after new paste while recovery"))
	end)

	helpers.it("says why unproven ownership could not queue", function()
		local utils, world = Fixture.new()
		world.refuse.setContents = function()
			world.board.count = world.board.count + 2
			return true
		end
		world.refuse.after, world.refuse.defer = "throw", "false"
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(Fixture.logged(world, "error: ", "could not be armed after payload write refusal"))
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(Fixture.logged(world, "error: ", "could not be armed after new paste while ownership"))
	end)
end)

helpers.describe("keymap paste: a restore timer that cannot be armed, continued", function()
	helpers.it("does not recover before the queued callback is due", function()
		local utils, world = Fixture.new()
		local refusals = 1
		world.refuse.after, world.refuse.defer = "throw", "early"
		world.refuse.writeAllData = function(value)
			refusals = refusals - 1
			if refusals >= 0 then return false end
			world.board.data, world.board.count = value, world.board.count + 1
			return true
		end
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(held(world))
		helpers.assert_eq(#world.calls, 2, "the payload and one restore attempt")
	end)

	helpers.it("queues again while the deferred restore is refused", function()
		local _, world = owing()
		world.deferred[1].run()
		helpers.assert_true(held(world))
		helpers.assert_true(Fixture.logged(world, "error: ", "Deferred clipboard restore failed", "returned false"))
		helpers.assert_eq(#world.deferred, 2)
	end)

	helpers.it("does nothing when a later paste replaced the owner", function()
		local utils, world = owing()
		world.refuse.after, world.refuse.writeAllData = nil, nil
		utils.emit_text(Fixture.LONG)
		local calls = #world.calls
		world.deferred[1].run()
		helpers.assert_eq(#world.calls, calls)
		helpers.assert_true(held(world))
	end)

	for name, setup in pairs({
		["refuses"] = { mode = "false" },
		["raises"] = { mode = "throw" },
		["is absent"] = { options = { no_defer = true } },
		["runs before it answers"] = { mode = "early" },
	}) do
		helpers.it("keeps the snapshot and says why when the queue " .. name, function()
			local utils, world = Fixture.new(setup.options)
			world.refuse.after, world.refuse.writeAllData = "throw", "false"
			world.refuse.defer = setup.mode
			helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
			helpers.assert_true(held(world))
			helpers.assert_true(Fixture.logged(world, "error: ",
				"could not be armed after restore timer refusal", "after allocation refused"))
		end)
	end
end)

helpers.describe("keymap paste: a timer that will not stop", function()
	for name, mode in pairs({ refuses = "false", raises = "throw" }) do
		helpers.it("types nothing new until the old timer stops when stop " .. name, function()
			local utils, world = pasted()
			world.refuse.cancel = mode
			helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
			helpers.assert_eq(#world.pasted, 1)
			helpers.assert_true(Fixture.logged(world, "error: ", "Clipboard timer cleanup remains pending",
				mode == "throw" and "cancel refused" or "false"))
			helpers.assert_eq(world.board.data, USER)
			world.refuse.cancel = nil
			utils.emit_text(Fixture.LONG)
			helpers.assert_eq(#world.pasted, 2)
			Fixture.tick(world)
			helpers.assert_eq(held(world), false)
		end)
	end

	helpers.it("keeps the clipboard owned when neither stop nor restore works", function()
		local utils, world = pasted({ no_defer = true })
		world.refuse.cancel, world.refuse.writeAllData = "false", "false"
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(held(world))
		helpers.assert_true(Fixture.logged(world, "error: ", "prior timer cleanup remains pending", "returned false"))
		helpers.assert_true(Fixture.logged(world, "error: ",
			"after prior paste timer cleanup refusal", "cleanup remains unsettled"))
	end)
end)
