--- tests/unit/platform/input/synthetic_input/test_system_switcher_input_spoiled.lua

--- ==============================================================================
--- MODULE: System Switcher Input Spoiled Event Tests
--- DESCRIPTION:
--- An event whose factory raised is never posted, whatever was raised with it, and
--- a release that a user's key has outdated asks macOS nothing more in that poll.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.switcher_input_world")
local eq = helpers.assert_eq

helpers.describe("switcher input: an event it may not post (system-switcher-spoiled)", function()
	helpers.it("refuses the event of a factory that raised", function()
		World.run(function(world)
			world.prepare()
			world.on.create = function(event) error(event, 0) end
			world.owner.post(world.cap, 1)
			world.turn(3)
			eq({ world.posts, world.tags }, { {}, 0 })
			world.on = {}
			eq(world.owner.post(world.cap, 2), false, "the switch is over")
			eq(world.owner.retire(world.cap), true)
		end)
	end)

	helpers.it("ends the switch at the first check that fails, even one that would hold again", function()
		-- What answers false once: the source as the event is about to be built, the
		-- source as it is about to be posted, and the tap as the poll begins.
		local blinks = {
			["before the event is built"] = function(world)
				local asked = 0
				world.on.admission = function() asked = asked + 1; return asked ~= 2 end
			end,
			["before the event is posted"] = function(world)
				local tagged = false
				world.on.tag = function() tagged = true; return 1001 end
				world.on.admission = function()
					local lost = tagged
					tagged = false
					return not lost
				end
			end,
			["of the tap alone"] = function(world)
				local asked = 0
				world.on.tap_enabled = function(tap) asked = asked + 1; return asked ~= 2 and tap.enabled end
			end,
		}
		for label, blink in pairs(blinks) do
			World.run(function(world)
				world.prepare()
				world.owner.post(world.cap, 1)
				world.turn(1)
				blink(world)
				world.turn(1)
				world.on = {}
				eq(world.posts, {}, label)
				world.turn(4)
				eq(world.posts, {}, label .. ": nothing is posted later")
				eq(world.owner.post(world.cap, 2), false, label .. ": no edge is accepted")
				eq(world.owner.retire(world.cap), true, label)
			end)
		end
	end)

	helpers.it("reads its tap no more once a key has outdated the release", function()
		World.run(function(world)
			world.prepare()
			world.edges(1)
			world.owner.cancel(world.cap)
			local tagged, reads = false, 0
			world.on.tag = function() tagged = true; world.foreign(); return 2000 end
			world.on.tap_enabled = function(tap)
				if tagged then reads = reads + 1 end
				return tap.enabled
			end
			world.turn(2)
			eq({ tagged, reads, #world.posts }, { true, 0, 1 })
			world.on = {}
			world.turn(3)
			eq(world.posted(2), { { World.COMMAND, false } }, "Command is given back by the next poll")
		end)
	end)
end)
