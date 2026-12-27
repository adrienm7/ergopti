--- tests/unit/shortcuts/engine/text_actions/wrap/test_r2a_plain_paste_guards.lua

--- ==============================================================================
--- MODULE: Plain Paste Entry Guards And Publication
--- DESCRIPTION:
--- What the plain paste refuses before touching anything, what the native
--- adapter is told about a payload that may no longer be published, and which
--- stage and timer every diagnostic names.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.shortcuts.engine.text_actions.wrap.r2a_helpers")

local World = H.World
local PLAIN = World.PLAIN_UTI

--- Loses the destination from the next cached reading, after `kept` of them.
local function lose_destination(world, kept)
	local capture = world.destination.capture_text_destination
	world.destination.capture_text_destination = function()
		if kept > 0 then
			kept = kept - 1
			return capture()
		end
		return nil
	end
end

helpers.describe("plain paste: entry guards", function()
	helpers.it("refuses an image whose text flavor is empty", function()
		World.run({ clipboard = { ["public.png"] = "image" } }, function(world)
			world.plan.get = { function() return "" end }
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			helpers.assert_eq(world.clipboard, world.initial)
			helpers.assert_eq(world.calls.set, 0)
			H.assert_logged(world, "the clipboard holds no text")
		end)
	end)

	helpers.it("pastes an empty text over an empty clipboard", function()
		World.run({ clipboard = {} }, function(world)
			helpers.assert_eq(world.text.paste_as_plain_text(), true)
			world.fire()
			helpers.assert_eq(world.pasted[1].text, "")
		end)
	end)

	helpers.it("does not even look for a destination while paused", function()
		World.run(nil, function(world)
			world.text.pause_text_actions()
			world.destination.revoke()
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			H.assert_silent(world, "destination is not classified")
		end)
	end)

	helpers.it("leaves quietly when the destination is gone as soon as captured", function()
		World.run(nil, function(world)
			lose_destination(world, 1)
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			H.assert_silent(world, "aborted at destination")
		end)
	end)

	helpers.it("says nothing when a pause already settled the paste inside its focus check", function()
		World.run(nil, function(world)
			helpers.assert_eq(world.text.paste_as_plain_text(), true)
			world.destination.owns_text_destination = function()
				world.text.pause_text_actions()
				return false
			end
			world.fire()
			H.assert_restored(world)
			H.assert_silent(world, "aborted at")
		end)
	end)

	helpers.it("types no line selection while paused", function()
		World.run(nil, function(world)
			world.text.pause_text_actions()
			helpers.assert_eq(world.text.select_line(), false)
			helpers.assert_eq(world.typed, {})
		end)
	end)
end)

helpers.describe("plain paste: the publication told to the native adapter", function()
	helpers.it("is withdrawn as soon as the destination changes", function()
		World.run(nil, function(world)
			local seen = {}
			world.plan.paste = { function(tx)
				seen[1] = tx.publication.cached()
				lose_destination(world, 0)
				seen[2] = tx.publication.cached()
				return true
			end }
			world.text.paste_as_plain_text()
			world.fire()
			helpers.assert_eq(seen, { true, false })
		end)
	end)

	helpers.it("is withdrawn once the paste only owes its cleanup", function()
		World.run(nil, function(world)
			local publication
			world.plan.paste = { function(tx) publication = tx.publication return false end }
			world.plan.restore = { "false", "false" }
			world.text.paste_as_plain_text()
			world.fire()
			helpers.assert_eq(world.clipboard, { [PLAIN] = "ORIGINAL" })
			helpers.assert_eq(publication.cached(), false)
		end)
	end)
end)

-- Each timer of the plain paste, named when the scheduler cannot observe it
local TIMERS = {
	{ name = "the paste", observe = { "false" }, says = "Plain-text paste paste timer",
		act = function() end },
	{ name = "the restore", observe = { true, "false" }, says = "Plain-text paste clipboard restore timer",
		act = H.until_restore },
	{ name = "the restore retry", observe = { true, true, "false" },
		says = "Plain-text paste clipboard restore retry timer",
		act = function(world)
			H.until_restore(world)
			world.plan.restore = { "false" }
			world.fire()
		end },
	{ name = "the pause grace", observe = { true, true, "false" }, says = "Plain paste grace cleanup timer",
		act = function(world)
			H.until_restore(world)
			world.text.pause_text_actions()
		end },
}

helpers.describe("plain paste: diagnostics", function()
	for _, case in ipairs(TIMERS) do
		helpers.it("names " .. case.name .. " timer", function()
			World.run(nil, function(world)
				world.plan.observe = case.observe
				if case.name == "the paste" then world.text.paste_as_plain_text()
				else case.act(world) end
				H.assert_logged(world, case.says .. " settlement observer was refused")
			end)
		end)
	end

	helpers.it("reports a raising restore callback, then restores anyway", function()
		World.run(nil, function(world)
			H.until_restore(world)
			local scheduler = require("core.events.timer_scheduler")
			local clock = scheduler.awake_time
			scheduler.awake_time = function()
				scheduler.awake_time = clock
				error("clock lost")
			end
			world.fire()
			H.assert_logged(world, "Plain-text paste clipboard restore callback failed: ")
			H.assert_logged(world, "aborted at clipboard restore callback: ")
			H.assert_restored(world)
		end)
	end)

	helpers.it("names the paste shortcut when the dispatch cannot even be canceled", function()
		World.run(nil, function(world)
			world.plan.paste = { "false" }
			world.plan.input_cancel = { "false" }
			world.text.paste_as_plain_text()
			world.fire()
			H.assert_logged(world, "aborted at paste shortcut: ")
		end)
	end)

	helpers.it("repeats the pasteboard failure unchanged", function()
		World.run(nil, function(world)
			world.plan.set = { function() error("pasteboard down", 0) end }
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			H.assert_logged(world, "aborted at clipboard write: pasteboard down")
		end)
	end)

	helpers.it("gives the refusal of each restore attempt", function()
		World.run(nil, function(world)
			H.until_restore(world)
			world.plan.restore = { "false", "false" }
			world.fire()
			world.fire()
			H.assert_logged(world, "clipboard restore refused: false")
			H.assert_logged(world, "clipboard restore retry refused: false")
		end)
	end)
end)
