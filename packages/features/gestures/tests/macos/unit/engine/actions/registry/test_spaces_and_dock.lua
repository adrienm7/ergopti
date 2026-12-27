--- tests/unit/gestures/engine/actions/registry/test_spaces_and_dock.lua

--- ==============================================================================
--- MODULE: Wrapping between Spaces, and the Dock's own actions
--- DESCRIPTION:
--- What next and previous Space do at the edges of a screen, what they fall
--- back to and report when the Spaces binding, the layout or the jump fails,
--- how long the layout is trusted, and Mission Control and App Exposé without a
--- usable Dock.
--- ==============================================================================

local helpers = require("tests.helpers")
local Registry = require("tests.support.gestures.registry_fixture")
local eq = helpers.assert_eq

local LEFT, RIGHT = "ctrl:123", "ctrl:124"
local START = 1000

--- A registry over a scripted Spaces binding.
--- @param open function
--- @param layout table Ordered Space ids of the one screen.
--- @param focused integer
--- @param options table|nil
--- @return table world, table desk { layout, focused, now, reads, jumps, jump = fn }
local function open_desk(open, layout, focused, options)
	local world = open(options)
	local desk = { layout = { screen = layout }, focused = focused, now = START, reads = 0, jumps = {} }
	desk.jump = function() return true end
	desk.binding = {
		allSpaces = function() desk.reads = desk.reads + 1; return desk.layout end,
		focusedSpace = function() return desk.focused end,
		gotoSpace = function(id) desk.jumps[#desk.jumps + 1] = id; return desk.jump() end,
	}
	package.loaded["hs.spaces"] = desk.binding
	world.calls.hs.timer.secondsSinceEpoch = function() return desk.now end
	return world, desk
end

--- Runs the one deferred jump and returns its answer.
local function jump(world)
	eq(#world.calls.after, 1, "one deferred jump")
	return table.remove(world.calls.after).callback()
end

--- A refused jump at the far edge of four Spaces.
local function refused_walk(open, action, focused, refusal, options)
	local world, desk = open_desk(open, { 11, 12, 13, 14 }, focused, options)
	desk.jump = refusal
	eq(world.run(action), true)
	return world, jump(world)
end

helpers.describe("wrapping at the edge of a screen", function()
	Registry.it("jumps to the other end outside the callback, under the asking parent", function(open)
		local world, desk = open_desk(open, { 11, 12, 13 }, 13)
		eq(world.run("space_next_wrap", Registry.KEYBOARD), true)
		local entry = world.calls.after[1]
		eq({ entry.delay, entry.label, entry.parent }, { 0, "space wrap", "shortcut_bindings" })
		world.expect_line("debug", "Space 13", "Space 11")
		eq(jump(world), true)
		eq(desk.jumps, { 11 })
		world.expect_line("debug", "Space 11")
		desk.focused = 11
		eq(world.run("space_prev_wrap"), true)
		world.expect_line("debug", "Space 11", "Space 13")
		eq(jump(world), true)
		eq(desk.jumps, { 11, 13 })
		eq(world.take_keys(), {})
		world.expect_quiet()
	end)

	Registry.it("answers nothing done when the jump cannot be scheduled", function(open)
		local world, desk = open_desk(open, { 11, 12, 13 }, 13, { prepare_mode = "false" })
		eq(world.run("space_next_wrap"), false)
		eq(desk.jumps, {})
	end)

	Registry.it("walks the whole way back when the jump is refused, and says why", function(open)
		local refusals = {
			["no such button"] = function() return nil, "no such button" end,
			["Dock is gone"] = function() error("Dock is gone", 0) end,
		}
		for cause, refusal in pairs(refusals) do
			local world, arrived = refused_walk(open, "space_next_wrap", 14, refusal)
			eq(arrived, true)
			eq(world.take_keys(), { LEFT, LEFT, LEFT })
			world.expect_line("warn", "Space 11", cause, "3 Space")
			world, arrived = refused_walk(open, "space_prev_wrap", 11, refusal)
			eq(arrived, true)
			eq(world.take_keys(), { RIGHT, RIGHT, RIGHT })
			world.expect_line("warn", "Space 14", cause, "3 Space")
		end
	end)

	Registry.it("stops walking at the first refused key", function(open)
		local world, arrived = refused_walk(open, "space_next_wrap", 14, function() return nil, "no" end,
			{ key_post_mode = "false" })
		eq(arrived, false)
		eq(#world.log.error, 1, "one refused key, no other pressed")
	end)

	Registry.it("steps to a neighbor with one key, whichever way the wrap points", function(open)
		for _, case in ipairs({
			{ { 11, 12, 13 }, 12, "space_next_wrap", RIGHT }, { { 11, 12, 13 }, 12, "space_prev_wrap", LEFT },
			{ { 11, 12 }, 12, "space_next_wrap", LEFT }, { { 11, 12 }, 11, "space_prev_wrap", RIGHT },
		}) do
			local world = open_desk(open, case[1], case[2])
			eq(world.run(case[3]), true)
			eq(world.take_keys(), { case[4] })
			eq(#world.calls.after, 0, "a neighbor needs no jump")
		end
		local world = open_desk(open, { 11, 12 }, 12, { key_post_mode = "false" })
		eq(world.run("space_next_wrap"), false, "a refused key moved nothing")
	end)

	Registry.it("has nothing to do on a screen with one Space", function(open)
		local world, desk = open_desk(open, { 11 }, 11)
		eq(world.run("space_next_wrap"), true)
		eq({ world.take_keys(), #world.calls.after, desk.jumps }, { {}, 0, {} })
		world.expect_line("debug", "single Space")
	end)
end)

helpers.describe("wrapping without a readable layout", function()
	--- One unreadable desk: the plain step, its answer, and the reason logged.
	local function expect_plain_step(open, spoil, ...)
		for mode, answer in pairs({ ["true"] = true, ["false"] = false }) do
			local world, desk = open_desk(open, { 11, 12, 13 }, 13, { key_post_mode = mode })
			spoil(desk)
			eq(world.run("space_next_wrap"), answer, "the answer is the plain step's")
			eq(world.take_keys(), answer and { RIGHT } or {})
			eq(desk.jumps, {})
			world.expect_line("warn", ...)
		end
	end

	Registry.it("steps once and says which part could not be read", function(open)
		expect_plain_step(open, function(desk) desk.binding.focusedSpace = function() error("denied", 0) end end,
			"the focused Space is unreadable (denied)")
		expect_plain_step(open, function(desk) desk.focused = nil end,
			"the focused Space is unreadable (nil)")
		expect_plain_step(open, function(desk) desk.binding.allSpaces = function() error("denied", 0) end end,
			"the Space layout is unreadable (denied)")
		expect_plain_step(open, function(desk) desk.layout = "refused" end,
			"the Space layout is unreadable (refused)")
		expect_plain_step(open, function(desk) desk.focused = 99 end,
			"the focused Space 99 is on no screen")
	end)

	Registry.it("steps once when the Spaces binding is missing, and looks for it only once", function(open)
		local world = open_desk(open, { 11, 12, 13 }, 13)
		local loads = 0
		Registry.set_loader("hs.spaces", function() loads = loads + 1; error("not installed", 0) end)
		for _ = 1, 2 do
			eq(world.run("space_next_wrap"), true)
			eq(world.take_keys(), { RIGHT })
			world.expect_line("warn", "Spaces binding is unavailable")
		end
		eq(loads, 1, "loading the binding is slow: a missing one is not searched again")
		world, _ = open_desk(open, { 11, 12, 13 }, 13, { key_post_mode = "false" })
		Registry.set_loader("hs.spaces", Registry.BROKEN[1].loader)
		eq(world.run("space_next_wrap"), false)
	end)

	Registry.it("keeps the binding it loaded first", function(open)
		local world, desk = open_desk(open, { 11, 12, 13 }, 13)
		world.run("space_next_wrap")
		package.loaded["hs.spaces"] = { focusedSpace = function() error("a second copy was used", 0) end }
		eq(world.run("space_next_wrap"), true)
		world.expect_quiet()
		eq(desk.reads, 1)
	end)
end)

helpers.describe("the trusted Space layout", function()
	Registry.it("is read again after five seconds, not before", function(open)
		local world, desk = open_desk(open, { 11, 12, 13 }, 13)
		for _, step in ipairs({ { 0, 1 }, { 4.9, 1 }, { 5, 2 }, { 9.9, 2 }, { 10, 3 } }) do
			desk.now = START + step[1]
			world.run("space_next_wrap")
			eq(#world.calls.after, 1, "the edge is still seen from the trusted layout")
			world.calls.after[1] = nil
			eq(desk.reads, step[2], "layout reads after " .. step[1] .. " s")
		end
	end)

	Registry.it("is never a failed read", function(open)
		for _, bad in ipairs({ "refused", 42 }) do
			local world, desk = open_desk(open, { 11, 12, 13 }, 13)
			local layout = desk.layout
			desk.layout = bad
			world.run("space_next_wrap")
			world.expect_line("warn", "layout is unreadable")
			desk.layout = layout
			world.take_keys()
			eq(world.run("space_next_wrap"), true)
			eq(jump(world), true)
			eq(desk.jumps, { 11 }, "the wrap works again as soon as the layout is readable")
		end
	end)

	Registry.it("is read once more when a desktop was just added", function(open)
		local world, desk = open_desk(open, { 11, 12, 13 }, 13)
		world.run("space_next_wrap")
		jump(world)
		desk.layout, desk.focused = { screen = { 11, 12, 13, 14 } }, 14
		eq(world.run("space_next_wrap"), true)
		eq(jump(world), true)
		eq(desk.jumps, { 11, 11 })
		eq(desk.reads, 2)
	end)
end)

helpers.describe("Mission Control and App Exposé", function()
	local TOGGLES = { mission_control = "toggleMissionControl", app_expose = "toggleAppExpose" }

	Registry.it("ask the Dock, and say what the Dock cannot do", function(open)
		for action, method in pairs(TOGGLES) do
			local world, desk = open_desk(open, { 11 }, 11)
			eq(world.run(action), false)
			world.expect_line("error", "has no " .. method)
			local toggled = 0
			desk.binding[method] = function() toggled = toggled + 1 end
			eq(world.run(action), true)
			eq(toggled, 1)
			world.expect_quiet()
			desk.binding[method] = function() error("Dock is gone", 0) end
			eq(world.run(action), false)
			world.expect_line("error", method, "Dock is gone")
		end
	end)

	Registry.it("answer nothing done without the Spaces binding", function(open)
		for action, method in pairs(TOGGLES) do
			local world = open()
			Registry.set_loader("hs.spaces", Registry.BROKEN[1].loader)
			eq(world.run(action), false)
			world.expect_line("error", method)
			eq(world.take_keys(), {})
		end
	end)
end)
