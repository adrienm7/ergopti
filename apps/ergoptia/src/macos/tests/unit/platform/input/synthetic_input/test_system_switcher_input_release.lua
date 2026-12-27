--- tests/unit/platform/input/synthetic_input/test_system_switcher_input_release.lua

--- ==============================================================================
--- MODULE: System Switcher Input Release Tests
--- DESCRIPTION:
--- A canceled switch gives back every key it pressed, in order, and its owner is
--- freed only once the keys, the helper, the tap, the timer and the lease are.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.switcher_input_world")
local eq = helpers.assert_eq
local COMMAND, TAB = World.COMMAND, World.TAB

--- Runs `body` over a switch canceled after `last` observed edges.
local function canceled_after(last, body)
	World.run(function(world)
		world.prepare()
		world.edges(last)
		eq(world.owner.cancel(world.cap), true)
		body(world)
	end)
end

helpers.describe("switcher input: giving the keys back (system-switcher-release)", function()
	helpers.it("releases Tab under Command, then Command, and nothing it did not press", function()
		local expected = {
			[0] = {}, { { COMMAND, false } }, { { TAB, false }, { COMMAND, false } }, { { COMMAND, false } }, {},
		}
		for last = 0, 4 do
			canceled_after(last, function(world)
				world.turn(12)
				eq(world.posted(last + 1), expected[last], "canceled after edge " .. last)
				eq(#world.received, last, "a release of its own is not reported")
				eq(world.owner.retire(world.cap), true)
				eq(world.session, {})
			end)
		end
	end)

	helpers.it("forgets an edge accepted but not yet posted", function()
		World.run(function(world)
			world.prepare()
			world.owner.post(world.cap, 1)
			eq(world.owner.retire(world.cap), false, "an accepted edge is still due")
			world.owner.cancel(world.cap)
			world.turn(4)
			eq(world.posts, {})
			eq(world.owner.retire(world.cap), true)
		end)
	end)

	helpers.it("waits while the user's own keys are down", function()
		local changes = {
			function(frame) frame.hid_clear = false end,
			function(frame) frame.session_held[56] = true end,
			function(frame) frame.session_flags = 0x120000 end,
		}
		for index, change in ipairs(changes) do
			canceled_after(1, function(world)
				world.frame_change = change
				world.turn(6)
				eq(world.posted(2), {}, "case " .. index)
				eq(world.owner.retire(world.cap), false)
				world.frame_change = nil
				world.turn(4)
				eq(world.posted(2), { { COMMAND, false } }, "case " .. index)
			end)
		end
	end)

	helpers.it("releases even a key the session no longer shows", function()
		for _, last in ipairs({ 1, 2 }) do
			canceled_after(last, function(world)
				world.frame_change = function(frame) frame.session_held, frame.session_flags = {}, 0 end
				world.turn(3)
				eq(world.posted(last + 1), { { last == 1 and COMMAND or TAB, false } })
			end)
		end
	end)
end)

helpers.describe("switcher input: a release delayed or refused (system-switcher-release)", function()
	helpers.it("waits for its tap to run again before it releases", function()
		canceled_after(1, function(world)
			world.tap.enabled = false
			world.turn(6)
			eq({ world.posted(2), world.requests }, { {}, 1 })
			world.tap.enabled = true
			world.turn(4)
			eq(world.posted(2), { { COMMAND, false } })
		end)
	end)

	helpers.it("samples again when a key arrives while the release is prepared", function()
		local moments = {
			create = function(world, event) world.foreign(); return event end,
			tag = function(world) world.foreign(); return 2000 end,
		}
		for name, during in pairs(moments) do
			canceled_after(1, function(world)
				world.on[name] = function(...) world.on[name] = nil; return during(world, ...) end
				world.turn(2)
				eq(world.posted(2), {}, name .. ": the sample is older than the key")
				world.turn(3)
				eq(world.posted(2), { { COMMAND, false } }, name)
			end)
		end
		canceled_after(1, function(world)
			local tagged = false
			world.on.tag = function() tagged = true; return 2000 end
			world.on.tap_enabled = function(tap)
				if tagged then world.on.tap_enabled = nil; world.foreign() end
				return tap.enabled
			end
			world.turn(2)
			eq(world.posted(2), {}, "a key during the last check")
		end)
	end)

	helpers.it("releases again when macOS refused the release", function()
		for _, seen in ipairs({ true, false }) do
			canceled_after(1, function(world)
				world.on.post = function(event)
					world.on.post = nil
					world.session[COMMAND] = true
					if seen then world.deliver(event) end
					return false
				end
				world.turn(8)
				eq(world.posted(2), { { COMMAND, false }, { COMMAND, false } })
				eq(world.owner.retire(world.cap), true)
			end)
		end
	end)
end)

helpers.describe("switcher input: the end of a release (system-switcher-release)", function()
	helpers.it("asks its source nothing more, and settles a release in a turn of its own", function()
		canceled_after(1, function(world)
			local asked = 0
			world.on.admission = function() asked = asked + 1; return true end
			eq({ world.owner.post(world.cap, 2), world.owner.released(world.cap) }, { false, false })
			world.turn(2)
			eq(world.posted(2), { { COMMAND, false } })
			eq({ asked, world.requests }, { 0, 2 })
			world.turn(1)
			eq(world.requests, 2, "the turn that settles the release samples nothing")
			world.turn(1)
			eq({ asked, world.requests }, { 0, 3 })
		end)
	end)

	helpers.it("releases Tab again when its own release is seen only after the cancellation", function()
		World.run(function(world)
			world.prepare()
			world.edges(2)
			local late
			world.on.post = function(event) late = event; return event end
			world.owner.post(world.cap, 3)
			world.turn(2)
			world.on = {}
			world.owner.cancel(world.cap)
			world.turn(1)
			world.deliver(late)
			world.turn(9)
			eq(world.posted(4), { { TAB, false }, { COMMAND, false } }, "a dropped edge proves nothing")
			eq(world.owner.retire(world.cap), true)
		end)
	end)

	helpers.it("needs a clear session after the last release", function()
		canceled_after(1, function(world)
			world.turn(3)
			eq(world.posted(2), { { COMMAND, false } })
			eq(world.owner.retire(world.cap), false, "the session is not read yet")
			world.frame_change = function(frame) frame.session_clear = false end
			world.turn(2)
			eq(world.owner.retire(world.cap), false)
			world.frame_change = nil
			world.turn(2)
			eq(world.owner.retire(world.cap), true)
		end)
	end)
end)

helpers.describe("switcher input: freeing the owner (system-switcher-release)", function()
	helpers.it("frees each part once, in order, and remembers the owner", function()
		World.run(function(world)
			eq(world.owner.retire(world.cap), false, "nothing was prepared")
			eq(world.owner.cancel(world.cap), false)
			world.prepare()
			local order = {}
			world.on.sampler_retire = function() order[#order + 1] = "helper"; return true end
			world.on.tap_stop = function(tap) order[#order + 1] = "tap"; tap.enabled = false; return tap end
			world.on.cancel_timer = function() order[#order + 1] = "timer"; return true end
			world.on.release = function() order[#order + 1] = "lease"; return true end
			eq(world.owner.retire({}), false, "another owner")
			eq(world.owner.cancel({}), false)
			eq(order, {})
			eq(world.owner.retire(world.cap), true, "an idle switch needs no cancellation")
			eq(order, { "helper", "tap", "timer", "lease" })
			helpers.assert_true(rawequal(world.canceled[1], world.timers[1]))
			helpers.assert_true(rawequal(world.released[1], world.lease))
			eq(world.owner.retire(world.cap), true)
			eq(world.owner.cancel(world.cap), true)
			eq({ world.owner.retire({}), world.owner.cancel({}) }, { false, false })
			eq(#order, 4, "nothing is freed twice")
		end)
	end)

	helpers.it("stays owned until the refusing part agrees, and repeats nothing done", function()
		local refusals = {
			{ "sampler_retire", function() return false end, 0, 0 },
			{ "sampler_retire", function() error("busy") end, 0, 0 },
			{ "tap_stop", function(tap) tap.enabled = false; return true end, 0, 0 },
			{ "tap_stop", function(tap) return tap end, 0, 0 },
			{ "tap_stop", function() error("busy") end, 0, 0 },
			{ "cancel_timer", function() return false end, 1, 0 },
			{ "cancel_timer", function() return "yes" end, 1, 0 },
			{ "release", function() return false end, 1, 1 },
			{ "release", function() return "yes" end, 1, 1 },
			{ "release", function() error("busy") end, 1, 1 },
		}
		for index, row in ipairs(refusals) do
			World.run(function(world)
				world.prepare()
				world.on[row[1]] = row[2]
				eq(world.owner.retire(world.cap), false, "refusal " .. index)
				eq({ #world.canceled, #world.released }, { row[3], row[4] }, "refusal " .. index)
				eq(world.owner.ready(), false)
				world.on = {}
				eq(world.owner.retire(world.cap), true, "refusal " .. index)
				eq({ #world.canceled, #world.released }, { row[1] == "cancel_timer" and 2 or 1, 1 + row[4] })
				eq(world.stops, row[1] == "tap_stop" and 2 or 1, "stops of the tap, refusal " .. index)
				eq(world.owner.ready(), true)
			end)
		end
	end)
end)

helpers.describe("switcher input: calls during and after the freeing (system-switcher-release)", function()
	helpers.it("does not trust a stopped tap whose state cannot be told", function()
		World.run(function(world)
			world.prepare()
			world.on.tap_enabled = function() return nil end
			eq(world.owner.retire(world.cap), false)
			world.on = {}
			eq(world.owner.retire(world.cap), true)
		end)
	end)

	helpers.it("refuses to be freed from inside its own calls", function()
		World.run(function(world)
			world.prepare()
			local during = {}
			world.on.tag = function() during[#during + 1] = world.owner.retire(world.cap); return 1001 end
			world.owner.post(world.cap, 1)
			world.turn(3)
			world.on = {}
			world.owner.cancel(world.cap)
			world.turn(5)
			world.on.sampler_retire = function()
				world.on.sampler_retire = nil
				during[#during + 1] = world.owner.retire(world.cap)
				return true
			end
			eq(world.owner.retire(world.cap), true)
			eq(during, { false, false })
			eq(#world.released, 1)
		end)
	end)

	helpers.it("is not freed from inside a poll, even with nothing pressed", function()
		World.run(function(world)
			world.prepare()
			local during
			world.on.current = function() world.on.current = nil; during = world.owner.retire(world.cap); return true end
			world.turn(1)
			eq(during, false)
			eq(world.owner.retire(world.cap), true)
		end)
	end)
end)

helpers.describe("switcher input: after the freeing (system-switcher-release)", function()
	helpers.it("leaves the next switch alone when the earlier one's timer or tap still calls", function()
		World.run(function(world)
			world.prepare()
			local old_timer, old_tap = world.timers[1], world.tap
			world.owner.retire(world.cap)
			local requests = world.requests
			old_timer.tick()
			eq(world.requests, requests, "a freed switch samples nothing")
			world.cap = {}
			eq(world.prepare(), true)
			old_timer.tick()
			eq(world.requests, requests)
			local read = false
			eq(old_tap.callback({ getProperty = function() read = true end }), false)
			eq(read, false, "a freed switch reads no key")
			world.edges(4)
			eq(#world.posts, 4)
		end)
	end)

	helpers.it("does not keep the owners it freed", function()
		World.run(function(world)
			world.prepare()
			world.owner.retire(world.cap)
			local weak = setmetatable({ world.cap }, { __mode = "v" })
			world.cap, world.acquired = {}, nil
			world.timers = {}
			world.canceled = {}
			world.tap = nil
			collectgarbage(); collectgarbage()
			helpers.assert_nil(weak[1], "every switch would otherwise stay in memory")
		end)
	end)

	helpers.it("lets its lease go even while macOS still holds the old timer", function()
		World.run(function(world)
			world.prepare()
			world.owner.retire(world.cap)
			local weak = setmetatable({ world.lease }, { __mode = "v" })
			world.lease, world.released = nil, {}
			collectgarbage(); collectgarbage()
			helpers.assert_nil(weak[1])
			eq(#world.timers, 1)
		end)
	end)
end)
