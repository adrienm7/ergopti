--- tests/unit/hotstrings/engine/expander/owners/test_tap_copy_dance.lua

--- ==============================================================================
--- MODULE: Tap-hold copy around a dance
--- DESCRIPTION:
--- What the watch still holds after the second tap of a dance, which edges keep
--- the permission to send Cmd+C again, and what a stopped watch never asks.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapCopy = require("hotstrings.engine.expander.tap_copy")
local Fixture = require("tests.support.hotstrings.worlds.tap_copy_world")

local world = Fixture.world
local LEFT_SHIFT, LEFT_CONTROL, COMMAND, CAPS = Fixture.LEFT_SHIFT, Fixture.LEFT_CONTROL, Fixture.COMMAND,
	Fixture.CAPS

--- A copy by a tap on Left Shift, its deferred work done.
local function copied(w)
	w.tap_key(LEFT_SHIFT, 0)
	w.copy(52)
	w.run()
end

--- Taps a key and copies; answers how many copies the watch took.
local function copies_after(w, code, at)
	local before = #w.checks
	w.tap_key(code, at)
	w.copy(at + 52)
	w.run()
	return #w.checks - before
end

helpers.describe("tap copy: the second tap of a dance", function()
	helpers.it("keeps the key down, so another key pressed over it is no tap", function()
		local w = world()
		w.wait = 400
		copied(w)
		w.down(LEFT_SHIFT, 100)
		helpers.assert_eq(copies_after(w, LEFT_CONTROL, 120), 0)
		w.up(LEFT_SHIFT, 300)
		helpers.assert_eq(copies_after(w, LEFT_CONTROL, 1000), 1, "once released, a clean tap is watched again")
	end)

	helpers.it("watches a third press as a tap of its own", function()
		local w = world()
		w.wait = 400
		copied(w)
		w.tap_key(LEFT_SHIFT, 100)
		helpers.assert_eq(copies_after(w, LEFT_SHIFT, 200), 1)
	end)

	helpers.it("takes a press one millisecond into the wait for the dance", function()
		local w = world()
		w.wait = 1
		w.tap_key(LEFT_SHIFT, 0)
		w.down(LEFT_SHIFT, 60)
		helpers.assert_eq(copies_after(w, LEFT_CONTROL, 70), 0, "the key is still down")
		w.run()
		helpers.assert_eq(w.logged("sent no Cmd+C"), 0)
	end)
end)

helpers.describe("tap copy: what the retry permission survives", function()
	local function permission(w)
		return w.checks[1].current()
	end
	local function with_destination()
		local w = world({ capture_destination = function() return "field" end,
			destination_current = function() return true end })
		w.watch:modifier_edge(LEFT_SHIFT, { shift = true }, 0)
		w.watch:modifier_edge(LEFT_SHIFT, {}, 50)
		w.run()
		w.down(COMMAND, 51)
		w.copy(52)
		w.run()
		return w
	end

	helpers.it("keeps it through the release of the copy's own Command", function()
		local w = with_destination()
		w.up(COMMAND, 53)
		helpers.assert_eq(permission(w), true)
	end)

	helpers.it("withdraws it when the Command flag stays, or another modifier moves", function()
		local held = with_destination()
		held.watch:modifier_edge(COMMAND, { cmd = true }, 53)
		helpers.assert_eq(permission(held), false)
		local other = with_destination()
		other.up(LEFT_CONTROL, 53)
		helpers.assert_eq(permission(other), false)
		local bare = with_destination()
		bare.watch:modifier_edge(COMMAND, nil, 53)
		helpers.assert_eq(permission(bare), false)
	end)
end)

helpers.describe("tap copy: a watch with nothing pending", function()
	helpers.it("reports nothing for Caps Lock", function()
		local w = world()
		w.watch:modifier_edge(CAPS, {}, 10)
		w.run()
		helpers.assert_eq(#w.lines, 0)
	end)

	helpers.it("asks no wait of a release it dropped when stopped", function()
		local asked = 0
		local w = world({ tap_wait_ms = function() asked = asked + 1 return 0 end })
		w.down(LEFT_SHIFT, 0)
		w.up(LEFT_SHIFT, 50)
		w.watch:stop()
		w.run()
		helpers.assert_eq(asked, 0)
	end)

	helpers.it("names what is missing from its ports", function()
		local ok, failure = pcall(TapCopy.new, nil)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(failure, "tap_copy.new: ports must be a table")
		ok, failure = pcall(world, { log = false })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(failure, "tap_copy.new: port 'log' must be a function")
	end)
end)

helpers.describe("tap copy: two keys setting one modifier", function()
	local RIGHT_SHIFT, RIGHT_COMMAND = 60, 54

	--- Releases one key while its twin keeps the flag set, then the twin.
	local function release_both(w, first, second, flags)
		w.watch:modifier_edge(first, flags, 200)
		w.up(second, 210)
	end

	helpers.it("releases a key whose twin is still held", function()
		local w = world()
		w.down(LEFT_SHIFT, 0)
		w.down(RIGHT_SHIFT, 10)
		release_both(w, LEFT_SHIFT, RIGHT_SHIFT, { shift = true })
		helpers.assert_eq(copies_after(w, LEFT_CONTROL, 300), 1)
	end)

	helpers.it("watches no tap made while the second key is still held", function()
		local w = world()
		w.down(LEFT_SHIFT, 0)
		w.down(RIGHT_SHIFT, 10)
		w.watch:modifier_edge(LEFT_SHIFT, { shift = true }, 200)
		helpers.assert_eq(copies_after(w, LEFT_CONTROL, 300), 0)
	end)

	helpers.it("releases the second tap of a dance whose twin is held", function()
		local w = world()
		w.wait = 400
		copied(w)
		w.down(LEFT_SHIFT, 100)
		w.down(RIGHT_SHIFT, 110)
		release_both(w, LEFT_SHIFT, RIGHT_SHIFT, { shift = true })
		helpers.assert_eq(copies_after(w, LEFT_CONTROL, 1000), 1)
	end)

	helpers.it("releases the copy's own Command while the other Command is held", function()
		local w = world()
		w.tap_key(LEFT_SHIFT, 0)
		w.down(COMMAND, 51)
		w.down(RIGHT_COMMAND, 60)
		release_both(w, COMMAND, RIGHT_COMMAND, { cmd = true })
		w.run()
		helpers.assert_eq(copies_after(w, LEFT_CONTROL, 1000), 1)
	end)
end)

helpers.describe("tap copy: a dance and a held twin", function()
	local RIGHT_SHIFT = 60

	helpers.it("releases the waiting dance's second press while its twin is held", function()
		local w = world()
		w.wait = 400
		w.tap_key(LEFT_SHIFT, 0)
		w.down(LEFT_SHIFT, 100)
		w.down(RIGHT_SHIFT, 110)
		w.watch:modifier_edge(LEFT_SHIFT, { shift = true }, 200)
		w.up(RIGHT_SHIFT, 210)
		w.run()
		helpers.assert_eq(copies_after(w, LEFT_CONTROL, 1000), 1)
	end)

	helpers.it("watches no tap begun under a key still held", function()
		local w = world()
		w.down(LEFT_SHIFT, 0)
		w.down(RIGHT_SHIFT, 10)
		w.watch:modifier_edge(LEFT_SHIFT, { shift = true }, 20)
		w.down(LEFT_CONTROL, 30)
		w.up(RIGHT_SHIFT, 40)
		w.up(LEFT_CONTROL, 80)
		w.run()
		w.copy(82)
		w.run()
		helpers.assert_eq(#w.checks, 0)
	end)
end)
