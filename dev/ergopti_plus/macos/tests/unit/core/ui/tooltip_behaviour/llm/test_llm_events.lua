--- tests/unit/core/ui/tooltip_behaviour/llm/test_llm_events.lua

--- ==============================================================================
--- MODULE: Prediction Tooltip Events
--- DESCRIPTION:
--- Proves what the prediction tooltip does with every other key, with the events
--- that are not the user's, with each Shift key, and with an action whose tooltip
--- or epoch ended before it could run.
---
--- WHY:
--- An event the driver itself posted must never dismiss or accept, and a queued
--- action must never reach the tooltip that replaced the one it was aimed at.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_interaction_world")
local Scenarios = require("tests.support.core.ui.tooltip_prediction_scenarios")

local reported = Scenarios.reported
local assert_key = Scenarios.assert_key
local dismissed = Scenarios.dismissed
local MOUSE = Scenarios.MOUSE
local FLAGS = Scenarios.FLAGS
local KEYBOARD = Scenarios.KEYBOARD
local DISMISSAL = Scenarios.DISMISSAL
local KEYS = World.KEYS
local TYPES = World.TYPES
local TAG = "tooltip_llm"
local FENCED = { "earlier" }
local with_shown = Scenarios.with_count

helpers.describe("prediction tooltip input: the other keys", function()
	helpers.it("ignores each modifier, sentinel and the trapped Escape", function()
		with_shown({}, function(owner, world)
			for _, keycode in ipairs(World.IGNORED) do assert_key(world, World.key(keycode), { consumed = false }) end
			helpers.assert_eq(owner.is_visible(), true)
		end)
		for _, keycode in ipairs({ 52, 57, 61, 0, 24, 27 }) do
			with_shown({}, function(_, world) assert_key(world, World.key(keycode), dismissed("keystroke")) end)
		end
	end)

	helpers.it("hides without cancelling when the epoch ended before the dismissal ran", function()
		with_shown({}, function(owner, world)
			local open = true
			owner.set_runtime_guard(function() return open end)
			world.taps[KEYBOARD].fn(World.key(4))
			open = false
			world.drain()
			helpers.assert_eq(world.take(), { "hide" })
		end)
	end)

	helpers.it("runs no queued action on another tooltip or after the epoch", function()
		local presses = {
			{ KEYBOARD, World.key(4), errors = 0 }, { KEYBOARD, World.key(KEYS.DOWN_ARROW), errors = 0 },
			{ KEYBOARD, World.key(KEYS.TAB), errors = 1 }, { MOUSE, {}, errors = 0 },
		}
		for _, press in ipairs(presses) do
			for _, change in ipairs({ "replaced", "closed" }) do
				with_shown({}, function(owner, world)
					world.taps[press[1]].fn(press[2])
					if change == "replaced" then
						owner.show_predictions({ { nw = "a" }, { nw = "b" } }, 1, true)
					else
						owner.hide()
					end
					world.take()
					world.logs = {}
					world.drain()
					helpers.assert_eq(world.take(), {})
					helpers.assert_eq(#world.logged("error"), press.errors, "only a key already taken is a loss to report")
				end)
			end
		end
		for _, press in ipairs({ presses[2], presses[3] }) do
			with_shown({}, function(owner, world)
				local open = true
				owner.set_runtime_guard(function() return open end)
				world.taps[KEYBOARD].fn(press[2])
				open = false
				world.drain()
				helpers.assert_eq(world.take(), {})
				helpers.assert_eq(#world.logged("error"), press.errors)
			end)
		end
	end)
end)

helpers.describe("prediction tooltip input: the other keys (2)", function()
	helpers.it("answers a taken action's own result to the queue", function()
		with_shown({}, function(_, world)
			world.taps[KEYBOARD].fn(World.key(KEYS.TAB))
			helpers.assert_eq(world.deferred[1].fn(), true)
			world.accept_answer = false
			helpers.assert_eq(world.deferred[1].fn(), false)
			helpers.assert_eq(world.deferred[1].fn(), false, "an ended tooltip takes no action")
			helpers.assert_eq(world.deferred[1].consumed, true)
		end)
		with_shown({}, function(_, world)
			world.taps[KEYBOARD].fn(World.key(KEYS.DOWN_ARROW))
			world.taps[KEYBOARD].fn(World.key(KEYS.DOWN_ARROW))
			helpers.assert_eq(world.deferred[1].fn(), true, "a superseded move is done")
			helpers.assert_eq(world.take(), {})
			helpers.assert_eq(world.deferred[2].fn(), true)
			helpers.assert_eq(world.deferred[1].consumed, nil)
		end)
	end)

	helpers.it("dismisses when an acceptance does not commit", function()
		for _, refusal in ipairs({ "refused", "raised" }) do
			with_shown({}, function(owner, world)
				if refusal == "refused" then world.accept_answer = 1
				else owner.set_accept_callback(function() world.note("accept", 1); error("apply failed") end) end
				world.taps[KEYBOARD].fn(World.key(KEYS.TAB))
				world.drain()
				helpers.assert_eq(world.take(), { { "accept", 1 }, "cancel", "hide" })
				local errors = world.logged("error")
				helpers.assert_eq({ #errors, errors[1].tag, errors[1][1] }, { 1, TAG, "Prediction acceptance" })
				helpers.assert_eq(reported(world, "acceptance callback failure"), true)
			end)
		end
	end)

	helpers.it("dismisses a tooltip whose key it cannot read", function()
		for _, broken in ipairs({ "getKeyCode", "getFlags", "getCharacters" }) do
			with_shown({}, function(owner, world)
				local event = World.key(4)
				event[broken] = function() error("dead event") end
				helpers.assert_eq(table.pack(world.taps[KEYBOARD].fn(event)), table.pack(false, nil))
				helpers.assert_eq(world.logs, {})
				helpers.assert_eq(world.drain(), { "LLM tooltip watcher failure" })
				local errors = world.logged("error")
				helpers.assert_eq({ #errors, errors[1][1] }, { 1, "keyboard" })
				helpers.assert_contains(errors[1][2], "dead event")
				helpers.assert_eq(reported(world, "keyboard failure"), true)
				helpers.assert_eq(world.take(), { "cancel", "hide" })
				helpers.assert_eq(owner.is_visible(), false)
			end)
		end
	end)

	helpers.it("reports a failed watcher but touches no other tooltip", function()
		for _, change in ipairs({ "replaced", "hidden", "stale" }) do
			with_shown({}, function(owner, world)
				local open = true
				owner.set_runtime_guard(function() return open end)
				world.taps[KEYBOARD].fn({})
				if change == "replaced" then owner.show_predictions({ { nw = "a" } }, 1, true) end
				if change == "hidden" then owner.hide() end
				if change == "stale" then open = false end
				world.take()
				world.drain()
				helpers.assert_eq(#world.logged("error"), 1)
				helpers.assert_eq(world.take(), change == "stale" and { "hide" } or {})
			end)
		end
	end)
end)

helpers.describe("prediction tooltip input: events that are not the user's", function()
	local cases = {
		{ name = "replayed by the fence", event = { fence = { events = FENCED, consume_original = true } }, consumed = true },
		{ name = "our own", event = { provenance = { "ours" }, fence = { events = FENCED } }, consumed = false },
		{ name = "our own, without a fence", event = { provenance = { "ours" } }, consumed = false, unfenced = true },
		{ name = "unreadable", event = { status = "unreadable", fence = { events = FENCED, consume_original = 1 } },
			consumed = false, dismisses = { "unreadable mouse provenance", nil, "unreadable keyboard provenance" } },
		{ name = "seen after the epoch", event = { fence = { events = FENCED } }, consumed = false, closed = true },
	}

	local CONSUMERS = { "tooltip.llm_mouse", "tooltip.llm_flags", "tooltip.llm_key" }

	for _, case in ipairs(cases) do
		for index, consumer in ipairs(CONSUMERS) do
			helpers.it(consumer .. " passes on an event " .. case.name, function()
				with_shown({}, function(owner, world)
					local open = true
					owner.set_runtime_guard(function() return open end)
					-- The epoch ends during the classification, as a fenced action ends it.
					local event = {}
					for key, value in pairs(case.event) do event[key] = value end
					event.on_classify = function() open = not case.closed end
					local results = table.pack(world.taps[index].fn(event))
					helpers.assert_eq({ results[1], results[2] }, { case.consumed, not case.unfenced and FENCED or nil })
					helpers.assert_eq(world.classified, { consumer })
					local reason = case.dismisses and case.dismisses[index]
					helpers.assert_eq(#world.deferred, reason and 1 or 0)
					world.drain()
					if reason then helpers.assert_eq(reported(world, reason), true) end
					helpers.assert_eq(world.take(), reason and { "cancel", "hide" } or {})
				end)
			end)
		end
	end

	helpers.it("an old tap answers false and reads nothing", function()
		with_shown({}, function(owner, world)
			owner.hide()
			for index = 1, 3 do helpers.assert_eq(table.pack(world.taps[index].fn({})), table.pack(false)) end
			owner.show_predictions({ { nw = "a" } }, 1, true)
			for index = 1, 3 do helpers.assert_eq(table.pack(world.taps[index].fn({})), table.pack(false)) end
			helpers.assert_eq(world.classified, {})
		end)
	end)

	helpers.it("a real click dismisses after the tap returned, with the fence's events", function()
		with_shown({}, function(owner, world)
			helpers.assert_eq({ world.taps[MOUSE].fn({ fence = { events = FENCED } }) }, { false, FENCED })
			helpers.assert_eq(world.drain(), { DISMISSAL })
			helpers.assert_eq(reported(world, "mouse activity"), true)
			helpers.assert_eq(world.take(), { "cancel", "hide" })
			helpers.assert_eq(owner.is_visible(), false)
		end)
	end)

	helpers.it("keys carry the fence's events whatever they do", function()
		for _, case in ipairs({ { 4, false }, { KEYS.TAB, true }, { 54, false } }) do
			with_shown({}, function(_, world)
				local event = World.key(case[1])
				event.fence = { events = FENCED }
				helpers.assert_eq({ world.taps[KEYBOARD].fn(event) }, { case[2], FENCED })
			end)
		end
	end)
end)

helpers.describe("prediction tooltip input: which Shift is held", function()
	--- The row Shift-Tab goes to from the first of three.
	local function shift_tab(owner, world)
		world.taps[KEYBOARD].fn(World.key(KEYS.TAB, { shift = true }))
		return owner.get_current_index()
	end

	local FORWARD, BACK = 2, 3

	helpers.it("follows the flags events", function()
		for _, case in ipairs({
			{ { { 60, { shift = true } } }, FORWARD }, { { { 56, { shift = true } } }, BACK },
			{ { { 60, { shift = true } }, { 56, { shift = true } } }, BACK },
			{ { { 60, { shift = true } }, { 60, {} } }, BACK },
			{ { { 60, { shift = true } }, { 55, { shift = true, cmd = true } } }, FORWARD },
			{ { { 56, { shift = true } }, { 55, { shift = true, cmd = true } } }, BACK },
			{ { { 60, {} } }, BACK },
		}) do
			with_shown({}, function(owner, world)
				for _, change in ipairs(case[1]) do
					helpers.assert_eq(table.pack(world.taps[FLAGS].fn(World.key(change[1], change[2]))), table.pack(false, nil))
				end
				helpers.assert_eq(shift_tab(owner, world), case[2])
			end)
		end
	end)

	helpers.it("starts from the key held when the tooltip appears", function()
		World.run(World.LLM, function(owner, world)
			world.shift_side = "right"
			owner.show_predictions({ { nw = "a" }, { nw = "b" }, { nw = "c" } }, 1, true)
			helpers.assert_eq(shift_tab(owner, world), FORWARD)
		end)
	end)

	helpers.it("is forgotten by an event it cannot read", function()
		with_shown({}, function(owner, world)
			world.taps[FLAGS].fn(World.key(60, { shift = true }))
			world.taps[FLAGS].fn({ status = "unreadable" })
			helpers.assert_eq(shift_tab(owner, world), BACK)
		end)
		with_shown({}, function(owner, world)
			world.taps[FLAGS].fn(World.key(60, { shift = true }))
			helpers.assert_eq(table.pack(world.taps[FLAGS].fn({ getKeyCode = function() error("dead event") end })),
				table.pack(false, nil))
			helpers.assert_eq(shift_tab(owner, world), BACK)
			helpers.assert_eq(world.drain()[1], "LLM tooltip watcher failure")
			local errors = world.logged("error")
			helpers.assert_eq({ #errors, errors[1][1] }, { 1, "modifier" })
			helpers.assert_eq(reported(world, "modifier failure"), true)
		end)
	end)

	helpers.it("listens to exactly the events it needs", function()
		with_shown({}, function(_, world)
			helpers.assert_eq({ world.taps[MOUSE].types, world.taps[FLAGS].types, world.taps[KEYBOARD].types },
				{ { TYPES.leftMouseDown, TYPES.rightMouseDown, TYPES.scrollWheel }, { TYPES.flagsChanged }, { TYPES.keyDown } })
		end)
	end)
end)

return true
