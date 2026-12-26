--- tests/unit/gestures/engine/actions/clicks/test_key_release.lua

--- ==============================================================================
--- MODULE: A Key Releases The Held Click
--- DESCRIPTION:
--- Holds a click, presses a key and reads what the user is left with: the button
--- is up, the key still goes through after every older event, no tap runs on, and
--- a release that cannot be built keeps the hold instead of losing it. Nothing is
--- written to the log before the eventtap callback has returned.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.gestures.click_desk")

local TYPES = Desk.TYPES
local PARENT = "shortcut_bindings"
local HOLDS = {
	{ name = "the left click", sides = { "left" }, ups = { TYPES.leftMouseUp } },
	{ name = "the right click", sides = { "right" }, ups = { TYPES.rightMouseUp } },
	{ name = "both clicks", sides = { "left", "right" }, ups = { TYPES.leftMouseUp, TYPES.rightMouseUp } },
}

--- Holds the given sides and forgets the log of doing so.
local function hold(Click, desk, sides, parent)
	for _, side in ipairs(sides) do
		helpers.assert_eq(Click["toggle_" .. side .. "_click"](parent or PARENT), true)
		helpers.assert_eq(desk.down[side], true, "the " .. side .. " button is down")
	end
	desk.clear_log()
end

--- The types of a list of returned events; an older event has only a name.
local function names(events)
	local found = {}
	for index, event in ipairs(events or {}) do found[index] = event.type or event.older end
	return found
end

helpers.describe("a key releases the held click", function()
	for _, case in ipairs(HOLDS) do
		helpers.it("releases " .. case.name .. " and lets the key through", function()
			Desk.run(function(Click, desk)
				hold(Click, desk, case.sides)
				local swallowed, returned = desk.press_key()
				helpers.assert_eq(swallowed, false, "the key still reaches the application")
				helpers.assert_eq(names(returned), case.ups)
				for _, event in ipairs(returned) do
					helpers.assert_eq(event.owner, PARENT)
					helpers.assert_eq(event.position, { x = 120, y = 80 }, "released where the pointer is")
				end
				helpers.assert_eq(desk.consumers, { "gestures.click_key" })
				helpers.assert_eq(desk.log, {}, "nothing is written inside the callback")
				Desk.assert_released(desk, case.name)
				desk.flush()
				local lines = desk.lines("info")
				helpers.assert_eq(#lines, #case.sides)
				for index, side in ipairs(case.sides) do
					helpers.assert_contains(lines[index]:lower(), side .. "-click released by keydown")
					helpers.assert_eq(desk.log[index].source, "gestures.click")
				end
				helpers.assert_eq(desk.lines("error"), {})
				hold(Click, desk, case.sides, "gestures")
			end)
		end)
	end

	helpers.it("a key watcher that was replaced releases nothing", function()
		Desk.run(function(Click, desk)
			hold(Click, desk, { "left" })
			local old = desk.tap_for(TYPES.keyDown)
			desk.press_key()
			desk.flush()
			hold(Click, desk, { "left" })
			local swallowed, returned = desk.press_key(old)
			helpers.assert_eq(swallowed, false)
			helpers.assert_nil(returned)
			helpers.assert_eq(desk.down.left, true, "the newer hold is not the old watcher's")
			helpers.assert_eq(desk.held().left, true)
			helpers.assert_eq(#desk.consumers, 1, "a late callback does not even read the event")
		end)
	end)

	helpers.it("a key watcher macOS refused to stop releases nothing more", function()
		Desk.run(function(Click, desk)
			hold(Click, desk, { "left" })
			local watcher = desk.tap_for(TYPES.keyDown)
			desk.on["stop:" .. watcher.index] = function() return { false } end
			helpers.assert_eq(Click.toggle_left_click(PARENT), false, "the refused stop is told")
			local swallowed, returned = desk.press_key(watcher)
			helpers.assert_eq(swallowed, false)
			helpers.assert_nil(returned)
			helpers.assert_eq(desk.consumers, {})
		end)
	end)
end)

--- What the watcher answers for one classified key while a click is held.
--- `keeps` says whether the hold must survive the key.
local CLASSIFIED = {
	{ name = "a foreign key without a fence", keeps = false },
	{ name = "a foreign key with an empty fence", fence = { events = {} }, keeps = false },
	{ name = "a foreign key behind one older event", fence = { events = { { older = "a" } } }, keeps = false },
	{ name = "a foreign key behind two older events",
		fence = { events = { { older = "a" }, { older = "b" } } }, keeps = false },
	{ name = "a fence without a list", fence = {}, keeps = false },
	{ name = "a key the driver typed", provenance = { owner = "x" }, keeps = true },
	{ name = "a key the driver typed behind an older event", provenance = { owner = "x" },
		fence = { events = { { older = "a" } } }, keeps = true },
	{ name = "a key the driver typed behind two older events", provenance = { owner = "x" },
		fence = { events = { { older = "a" }, { older = "b" } } }, keeps = true },
	{ name = "an unreadable key", status = Desk.STATUS_UNREADABLE, keeps = true },
	{ name = "a key replayed later", fence = { events = {}, consume_original = true }, keeps = true, swallowed = true },
	{ name = "a key replayed later behind an older event",
		fence = { events = { { older = "a" } }, consume_original = true }, keeps = true, swallowed = true },
	{ name = "a fence that does not say plainly to take the key",
		fence = { events = {}, consume_original = "later" }, keeps = false },
}

helpers.describe("the key watcher keeps the order of events", function()
	for _, case in ipairs(CLASSIFIED) do
		helpers.it(case.name .. (case.keeps and " keeps the hold" or " releases it"), function()
			Desk.run(function(Click, desk)
				hold(Click, desk, { "right" })
				desk.classify = function() return case.provenance, case.status or "foreign", case.fence end
				local swallowed, returned = desk.press_key()
				local expected = {}
				for _, event in ipairs(case.fence and case.fence.events or {}) do expected[#expected + 1] = event.older end
				if not case.keeps then expected[#expected + 1] = TYPES.rightMouseUp end
				helpers.assert_eq(swallowed, case.swallowed == true)
				if #expected == 0 then
					helpers.assert_nil(returned, "no event list when there is none to add")
				else
					helpers.assert_eq(names(returned), expected, "older events come first")
				end
				helpers.assert_eq(desk.down.right, case.keeps)
				helpers.assert_eq(desk.held().right, case.keeps)
			end)
		end)
	end
end)

--- One release that cannot be built while both clicks are held.
local UNBUILT = {
	{ name = "the pointer cannot be read", at = "pointer", mode = "throw", words = { "construct", "no pointer" },
		detail = "no pointer" },
	{ name = "the pointer has no position", at = "pointer", mode = "nil",
		words = { "construct", "mouse position unavailable" } },
	{ name = "the pointer answers false", at = "pointer", mode = "false",
		words = { "construct", "mouse position unavailable" } },
	{ name = "the left release is refused", at = "prepare:up:left", mode = "nil", detail = "left refused",
		words = { "construct", "left refused" } },
	{ name = "the left release raises", at = "prepare:up:left", mode = "throw", detail = "left raised",
		words = { "construct", "left raised" } },
	{ name = "the right release is refused", at = "prepare:up:right", mode = "nil", detail = "right refused",
		words = { "construct", "right refused" }, discards = 1 },
	{ name = "the right release raises", at = "prepare:up:right", mode = "throw", detail = "right raised",
		words = { "construct", "right raised" }, discards = 1 },
	{ name = "the hand-over is refused", at = "handoff", mode = "nil", detail = "no hand-over",
		words = { "hand off", "no hand-over" }, discards = 2 },
}

helpers.describe("a release that cannot be built keeps both holds", function()
	for _, case in ipairs(UNBUILT) do
		for _, older in ipairs({ 0, 1, 2 }) do
			helpers.it(case.name .. ", behind " .. older .. " older event(s)", function()
				Desk.run(function(Click, desk)
					hold(Click, desk, { "left", "right" })
					local events = {}
					for index = 1, older do events[index] = { older = index } end
					desk.classify = function() return nil, "foreign", { events = events } end
					desk.on[case.at] = Desk.refusal(case.mode, case.detail)
					local swallowed, returned = desk.press_key()
					helpers.assert_eq(swallowed, false)
					if older == 0 then helpers.assert_nil(returned) else helpers.assert_eq(#returned, older) end
					helpers.assert_eq(desk.down, { left = true, right = true }, "no half release")
					helpers.assert_eq(desk.held(), { left = true, right = true })
					helpers.assert_eq(#desk.running(), 3, "every tap stays, to try again")
					helpers.assert_eq(desk.discards, case.discards or 0, "what was prepared is given back")
					helpers.assert_eq(desk.log, {}, "nothing is written inside the callback")
					desk.flush()
					Desk.assert_one_line(desk, "error", case.words, case.name)
					desk.on[case.at] = nil
					desk.press_key()
					Desk.assert_released(desk, "the next key")
				end)
			end)
		end
	end
end)

helpers.describe("a tap that refuses to stop after a key", function()
	helpers.it("never keeps the button down, is reported and is stopped by the next cleanup", function()
		-- Taps in the order they are built: the key watcher, then one drag tap a side.
		for index = 1, 3 do
			Desk.run(function(Click, desk)
				hold(Click, desk, { "left", "right" })
				desk.on["stop:" .. index] = Desk.refusal("throw", "tap " .. index .. " stuck")
				desk.press_key()
				helpers.assert_eq(desk.down, { left = false, right = false })
				helpers.assert_eq(desk.held(), { left = false, right = false })
				helpers.assert_eq(desk.running(), { index })
				desk.flush()
				Desk.assert_one_line(desk, "error", { "cleanup remains pending", "tap " .. index .. " stuck" }, "stuck tap")
				helpers.assert_eq(#desk.lines("info"), 2, "both releases are told all the same")
				desk.on["stop:" .. index] = nil
				helpers.assert_eq(Click.force_cleanup(PARENT), true)
				Desk.assert_released(desk, "cleanup")
			end)
		end
	end)

	helpers.it("reports each of the three taps when all refuse", function()
		Desk.run(function(Click, desk)
			hold(Click, desk, { "left", "right" })
			for index = 1, 3 do desk.on["stop:" .. index] = Desk.refusal("throw", "tap " .. index .. " stuck") end
			desk.press_key()
			desk.flush()
			local lines = desk.lines("error")
			helpers.assert_eq(#lines, 3)
			for position, index in ipairs({ 2, 3, 1 }) do
				helpers.assert_contains(lines[position], "tap " .. index .. " stuck")
			end
		end)
	end)
end)
