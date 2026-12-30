--- tests/unit/core/ui/tooltip_behaviour/hotstring/test_hotstring_events.lua

--- ==============================================================================
--- MODULE: Hotstring Tooltip Events
--- DESCRIPTION:
--- Proves what the hotstring tooltip does with each mouse and key event, and with
--- the wait it leaves a key to ask for the next preview.
---
--- WHY:
--- Hiding at once flashes the rows on every character; waiting for a key that asked
--- for nothing leaves rows that no longer match the text.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_interaction_world")

local MOUSE = 1
local KEYBOARD = 2

--- Runs a scenario on a fresh owner.
local function with_owner(callback) World.run(World.HOTSTRING, callback) end

--- Runs a scenario on a shown preview, with nothing recorded yet.
local function with_shown(callback)
	with_owner(function(owner, world)
		helpers.assert_eq(owner.show("text", false, true), true)
		world.take()
		callback(owner, world)
	end)
end

helpers.describe("hotstring tooltip: a mouse event", function()
	local FENCED = { "earlier" }

	local cases = {
		{ name = "a real click", event = {}, result = { false, nil }, dismisses = true },
		{ name = "a real click behind a fence", event = { fence = { events = FENCED } }, result = { false, FENCED }, dismisses = true },
		{ name = "a click the fence replays", event = { fence = { events = FENCED, consume_original = true } }, result = { true, FENCED } },
		{ name = "a fence that does not consume", event = { fence = { consume_original = 1 } }, result = { false, nil }, dismisses = true },
		{ name = "our own click", event = { provenance = { "ours" }, fence = { events = FENCED } }, result = { false, FENCED } },
		{ name = "an unreadable click", event = { status = "unreadable", fence = { events = FENCED } }, result = { false, FENCED } },
	}

	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			with_shown(function(owner, world)
				local results = table.pack(world.taps[MOUSE].fn(case.event))
				helpers.assert_eq({ results[1], results[2] }, case.result)
				helpers.assert_eq(world.classified, { "tooltip.hotstring_mouse" })
				helpers.assert_eq(world.take(), {}, "nothing is drawn inside the event tap")
				helpers.assert_eq(world.drain(), case.dismisses and { "hotstring tooltip mouse dismissal" } or {})
				helpers.assert_eq(owner.is_visible(), not case.dismisses)
			end)
		end)
	end

	helpers.it("dismisses only the tooltip it was aimed at", function()
		with_shown(function(owner, world)
			world.taps[MOUSE].fn({})
			owner.show("next", false, true)
			world.drain()
			helpers.assert_eq(owner.is_visible(), true)
			world.taps[MOUSE].fn({})
			owner.hide()
			world.take()
			world.drain()
			helpers.assert_eq(world.take(), {})
		end)
	end)
end)

helpers.describe("hotstring tooltip: an old event tap", function()
	helpers.it("answers false and reads nothing once its tooltip is gone or rebuilt", function()
		with_shown(function(owner, world)
			owner.hide()
			for index = 1, 2 do helpers.assert_eq(table.pack(world.taps[index].fn({})), table.pack(false)) end
			owner.show("next", false, true)
			for index = 1, 2 do helpers.assert_eq(table.pack(world.taps[index].fn({})), table.pack(false)) end
			helpers.assert_eq(world.classified, {})
		end)
	end)
end)

--- Types one key and lets its settle delay pass.
local function settle(world)
	for _, handle in ipairs(world.scheduled) do
		if handle.live then handle.live = false; handle.fn() end
	end
end

helpers.describe("hotstring tooltip: a key event", function()
	helpers.it("dismisses after the settle delay when no new preview was asked for", function()
		with_shown(function(owner, world)
			helpers.assert_eq(table.pack(world.taps[KEYBOARD].fn(World.key(4))), table.pack(false, nil))
			helpers.assert_eq(world.classified, { "tooltip.hotstring" })
			helpers.assert_eq({ #world.scheduled, world.scheduled[1].delay }, { 1, World.KEY_SETTLE_SEC })
			helpers.assert_eq({ #world.deferred, #world.take() }, { 0, 0 })
			settle(world)
			helpers.assert_eq(world.take(), { "hide", "hide_stacked" })
			helpers.assert_eq(owner.is_visible(), false)
		end)
	end)

	helpers.it("keeps the rows when the key asked for the next preview", function()
		with_shown(function(owner, world)
			world.taps[KEYBOARD].fn(World.key(4))
			require("core.ui.ui.tooltip.preview_requests").note()
			settle(world)
			helpers.assert_eq({ owner.is_visible(), #world.take() }, { true, 0 })
		end)
	end)

	helpers.it("waits once, for the newest key", function()
		with_shown(function(owner, world)
			world.taps[KEYBOARD].fn(World.key(4))
			world.taps[KEYBOARD].fn(World.key(5))
			helpers.assert_eq({ world.scheduled[1].live, world.scheduled[2].live }, { false, true })
			settle(world)
			helpers.assert_eq(owner.is_visible(), false)
			helpers.assert_eq(owner.show("next", false, true), true)
			world.taps[#world.taps].fn(World.key(4))
			helpers.assert_eq({ #world.scheduled, world.scheduled[2].live }, { 3, false })
		end)
	end)

	helpers.it("does not cancel a wait that is over", function()
		with_shown(function(owner, world)
			world.taps[KEYBOARD].fn(World.key(4))
			require("core.ui.ui.tooltip.preview_requests").note()
			world.scheduled[1].fn()
			world.scheduled[1].live = "over"
			helpers.assert_eq(owner.hide(), true)
			helpers.assert_eq(world.scheduled[1].live, "over")
		end)
	end)

	helpers.it("leaves a newer tooltip alone, and a hide cancels the wait", function()
		with_shown(function(owner, world)
			world.taps[KEYBOARD].fn(World.key(4))
			owner.show("next", false, true)
			world.take()
			world.scheduled[1].fn()
			helpers.assert_eq(world.take(), {})
			world.taps[KEYBOARD].fn(World.key(4))
			owner.hide()
			helpers.assert_eq(world.scheduled[2].live, false)
			world.take()
			world.scheduled[2].fn()
			helpers.assert_eq(world.take(), {})
		end)
	end)
end)

helpers.describe("hotstring tooltip: a key event (2)", function()
	helpers.it("reports a wait it cannot cancel, once, and cancels it later", function()
		with_shown(function(owner, world)
			world.taps[KEYBOARD].fn(World.key(4))
			world.refuse_cancel = true
			helpers.assert_eq(owner.hide(), true, "an inert wait holds nothing on screen")
			helpers.assert_eq(#world.logged("error"), 1)
			world.refuse_cancel = nil
			owner.hide()
			helpers.assert_eq(world.scheduled[1].live, false)
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("keeps the newest wait when an older one it could not cancel ends", function()
		with_shown(function(owner, world)
			world.taps[KEYBOARD].fn(World.key(4))
			world.refuse_cancel = true
			world.taps[KEYBOARD].fn(World.key(5))
			world.refuse_cancel = nil
			require("core.ui.ui.tooltip.preview_requests").note()
			world.scheduled[1].fn()
			owner.hide()
			helpers.assert_eq(world.scheduled[2].live, false, "the newest wait is still owned")
		end)
	end)

	helpers.it("cancels a wait once, whether or not the next one could be armed", function()
		with_shown(function(owner, world)
			world.taps[KEYBOARD].fn(World.key(4))
			world.refuse_schedule = true
			world.taps[KEYBOARD].fn(World.key(5))
			owner.hide()
			helpers.assert_eq(world.scheduled[1].cancels, 1)
		end)
	end)

	helpers.it("dismisses on the next turn when no delay can be armed", function()
		with_shown(function(owner, world)
			world.refuse_schedule = true
			world.taps[KEYBOARD].fn(World.key(4))
			helpers.assert_eq(world.logs, {}, "nothing is written inside the event tap")
			helpers.assert_eq(world.drain(), { "hotstring tooltip key dismissal" })
			helpers.assert_eq(owner.is_visible(), false)
			helpers.assert_eq(#world.logged("error"), 1)
			helpers.assert_eq(owner.hide(), true)
		end)
	end)

	helpers.it("ignores each modifier, sentinel and the trapped Escape", function()
		with_shown(function(_, world)
			for _, keycode in ipairs(World.IGNORED) do
				helpers.assert_eq(table.pack(world.taps[KEYBOARD].fn(World.key(keycode))), table.pack(false, nil))
				helpers.assert_eq({ #world.scheduled, #world.deferred }, { 0, 0 }, "key " .. keycode)
			end
			for _, keycode in ipairs({ 52, 57, 61, 0, 36, 48 }) do
				world.taps[KEYBOARD].fn(World.key(keycode))
			end
			helpers.assert_eq(#world.scheduled, 6)
		end)
	end)
end)

helpers.describe("hotstring tooltip: a key event (3)", function()
	helpers.it("passes on what is not a readable physical key", function()
		local FENCED = { "earlier" }
		for _, case in ipairs({
			{ event = { fence = { events = FENCED, consume_original = true } }, result = { true, FENCED } },
			{ event = { provenance = {}, fence = { events = FENCED } }, result = { false, FENCED } },
			{ event = { status = "unreadable", fence = { events = FENCED } }, result = { false, FENCED } },
			{ event = { fence = { events = FENCED, consume_original = 1 }, getKeyCode = function() return 54 end },
				result = { false, FENCED } },
		}) do
			with_shown(function(owner, world)
				helpers.assert_eq({ world.taps[KEYBOARD].fn(case.event) }, case.result)
				helpers.assert_eq({ #world.scheduled, #world.deferred, owner.is_visible() }, { 0, 0, true })
			end)
		end
	end)

	helpers.it("reports a key whose code it cannot read, outside the tap, and keeps the preview", function()
		for _, read in ipairs({ function() error("no code", 0) end, function() error(4, 0) end, function() return "4" end }) do
			with_shown(function(owner, world)
				helpers.assert_eq(table.pack(world.taps[KEYBOARD].fn({ getKeyCode = read })), table.pack(false, nil))
				helpers.assert_eq({ #world.logs, #world.scheduled }, { 0, 0 })
				helpers.assert_eq(world.drain(), { "hotstring tooltip key diagnostic" })
				helpers.assert_eq(#world.logged("error"), 1)
				helpers.assert_eq(owner.is_visible(), true)
			end)
		end
	end)
end)

return true
