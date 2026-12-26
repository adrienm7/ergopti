--- tests/unit/shortcuts/engine/text_actions/wrap/test_plain_paste_stages.lua

--- ==============================================================================
--- MODULE: Plain Paste Stages And Refusals
--- DESCRIPTION:
--- Every stage of the plain paste: what reaches the application, when the rich
--- clipboard comes back, and how each refused timer, write, key stroke or
--- restore ends without losing the user's clipboard.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local DELAYS = World.DELAYS
local PLAIN = World.PLAIN_UTI
local logged = World.logged

--- Drives a started plain paste to its end.
local function finish(world)
	world.fire()
	world.complete("complete")
	world.fire()
end

local function assert_restored(world)
	helpers.assert_eq(world.clipboard, world.initial)
	helpers.assert_eq(world.text.has_pending_text_action(), false)
	helpers.assert_eq(#world.armed(), 0)
end

helpers.describe("plain paste: the healthy path", function()
	helpers.it("pastes the text flavor alone, then gives the rich clipboard back", function()
		World.run(nil, function(world)
			helpers.assert_eq(world.text.paste_as_plain_text(), true)
			helpers.assert_eq(world.clipboard, { [PLAIN] = "ORIGINAL" })
			helpers.assert_eq(#world.markers > 0, true, "the temporary payload is marked transient")
			helpers.assert_eq(#world.pasted, 0, "nothing is sent before the clipboard settles")
			helpers.assert_eq(world.fire(), DELAYS.clipboard_paste_settle_ms)
			helpers.assert_eq(world.pasted[1].stroke, "cmd+v")
			helpers.assert_eq(world.pasted[1].data, { [PLAIN] = "ORIGINAL" })
			helpers.assert_eq(world.transactions[1].sealed, true)
			helpers.assert_eq(#world.armed(), 0, "the grace starts only when the paste completes")
			world.complete("complete")
			helpers.assert_eq(world.fire(), DELAYS.clipboard_restore_ms)
			assert_restored(world)
			helpers.assert_eq(world.text.paste_as_plain_text(), true, "the next paste is admitted")
			finish(world)
			assert_restored(world)
		end)
	end)

	helpers.it("borrows the clipboard only while it works", function()
		World.run(nil, function(world)
			helpers.assert_eq(world.borrowers.foreign_holder("other"), nil)
			world.text.paste_as_plain_text()
			helpers.assert_eq(world.borrowers.foreign_holder("other"), "text")
			finish(world)
			helpers.assert_eq(world.borrowers.foreign_holder("other"), nil)
		end)
	end)

	helpers.it("is ignored while another family borrows the clipboard", function()
		World.run(nil, function(world)
			world.borrowers.register("apps", function() return true end)
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			helpers.assert_eq(world.calls.set, 0)
			helpers.assert_true(logged(world, "info", "apps borrows the clipboard"))
		end)
	end)

	helpers.it("is ignored, and says so, while a previous one owns the clipboard", function()
		World.run(nil, function(world)
			world.text.paste_as_plain_text()
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			helpers.assert_eq(world.calls.set, 1)
			helpers.assert_true(logged(world, "debug", "a previous action still owns the clipboard"))
			finish(world)
			assert_restored(world)
		end)
	end)

	helpers.it("is refused without a classified destination, and says why", function()
		World.run(nil, function(world)
			world.destination.revoke()
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			helpers.assert_eq(world.calls.set, 0)
			helpers.assert_true(logged(world, "warn", "destination is not classified"))
		end)
	end)

	helpers.it("answers false while paused", function()
		World.run(nil, function(world)
			world.text.pause_text_actions()
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			helpers.assert_eq(world.calls.set, 0)
		end)
	end)
end)

helpers.describe("plain paste: the healthy path, part 2", function()
	helpers.it("refuses a destination already gone at its first check", function()
		World.run(nil, function(world)
			local capture = world.destination.capture_text_destination
			local first = true
			world.destination.capture_text_destination = function()
				if first then first = false return capture() end
				return nil
			end
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			helpers.assert_eq(world.text.has_pending_text_action(), false)
			helpers.assert_eq(world.calls.set, 0)
		end)
	end)

	helpers.it("diagnoses a clipboard it cannot snapshot", function()
		World.run(nil, function(world)
			world.plan.read = { "nil" }
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			helpers.assert_eq(world.text.has_pending_text_action(), false)
			helpers.assert_true(logged(world, "error",
				"snapshot failed: clipboard snapshot incomplete or unavailable"))
		end)
	end)
end)

-- Each refusal of one stage: the clipboard comes back and the cause is named
local ABORTS = {
	{ name = "a changed focus before the paste",
		act = function(world) world.destination.revoke() world.fire() end,
		says = "aborted at destination: focus changed" },
	{ name = "a refused Cmd+V", plan = { paste = { "false" } },
		says = "aborted at paste shortcut" },
	{ name = "a raising Cmd+V", plan = { paste = { "throw" } },
		says = "aborted at paste shortcut" },
	{ name = "a refused seal", plan = { seal = { "false" } },
		says = "aborted at paste shortcut" },
	{ name = "a paste that failed natively",
		act = function(world) world.fire() world.complete("failed") end,
		says = "aborted at paste shortcut: failed" },
	{ name = "a refused restore timer",
		act = function(world)
			world.fire()
			world.plan.after = { "nil" }
			world.complete("complete")
			-- The paste was handed off: its grace still has to elapse
			while #world.armed() > 0 do world.fire() end
		end,
		says = "aborted at restore timer" },
	{ name = "a focus reading that raises",
		act = function(world)
			world.destination.owns_text_destination = function() error("AX lost") end
			world.fire()
		end,
		says = "aborted at destination" },
}

helpers.describe("plain paste: a refused stage restores the clipboard", function()
	for _, case in ipairs(ABORTS) do
		helpers.it(case.name, function()
			World.run(nil, function(world)
				world.plan = case.plan or {}
				helpers.assert_eq(world.text.paste_as_plain_text(), true)
				if case.act then case.act(world) else world.fire() end
				for _ = 1, 8 do
					if #world.armed() == 0 then break end
					world.fire()
				end
				assert_restored(world)
				helpers.assert_true(logged(world, "error", case.says), "missing: " .. case.says)
			end)
		end)
	end

	helpers.it("answers false when the first timer is refused, before any write", function()
		World.run(nil, function(world)
			world.plan.after = { "nil" }
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			helpers.assert_eq(world.calls.set, 0)
			assert_restored(world)
			helpers.assert_true(logged(world, "error", "Plain-text paste timer was refused"))
		end)
	end)

	for _, outcome in ipairs({ "false", "throw" }) do
		helpers.it("answers false when the clipboard write is " .. outcome, function()
			World.run(nil, function(world)
				world.plan.set = { outcome }
				helpers.assert_eq(world.text.paste_as_plain_text(), false)
				assert_restored(world)
				helpers.assert_eq(#world.pasted, 0)
				helpers.assert_true(logged(world, "error", "aborted at clipboard write"))
			end)
		end)
	end

	helpers.it("answers false when the focus moves during the clipboard write", function()
		World.run(nil, function(world)
			world.plan.set = { function() world.destination.revoke() return true end }
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			assert_restored(world)
			helpers.assert_eq(#world.pasted, 0)
			helpers.assert_true(logged(world, "error", "aborted at destination: focus changed"))
		end)
	end)

	helpers.it("writes nothing when the focus moves as the timer is armed", function()
		World.run(nil, function(world)
			world.plan.observe = { function()
				world.destination.revoke()
				return true
			end }
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			helpers.assert_eq(world.calls.set, 0)
			helpers.assert_eq(world.clipboard, world.initial)
			helpers.assert_eq(world.text.has_pending_text_action(), false)
			helpers.assert_true(logged(world, "error", "aborted at destination: focus changed"))
		end)
	end)
end)

helpers.describe("plain paste: a refused stage restores the clipboard, part 2", function()
	helpers.it("pastes nothing once the user copies over the temporary payload", function()
		World.run(nil, function(world)
			world.text.paste_as_plain_text()
			world.count = world.count + 1
			world.clipboard = { [PLAIN] = "NEW" }
			world.plan.paste = { function(tx)
				return tx.publication.current()
			end }
			world.fire()
			for _ = 1, 4 do if #world.armed() > 0 then world.fire() end end
			helpers.assert_eq(world.clipboard, { [PLAIN] = "NEW" })
			helpers.assert_eq(world.text.has_pending_text_action(), false)
		end)
	end)
end)
