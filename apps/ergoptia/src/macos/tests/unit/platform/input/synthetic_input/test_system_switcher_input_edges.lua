--- tests/unit/platform/input/synthetic_input/test_system_switcher_input_edges.lua

--- ==============================================================================
--- MODULE: System Switcher Input Edge Tests
--- DESCRIPTION:
--- The four edges of a Command+Tab switch: what each posted event must be, what
--- the tap must see of it, and everything that ends the switch before an edge.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.switcher_input_world")
local eq = helpers.assert_eq
local COMMAND, TAB, PROPS = World.COMMAND, World.TAB, World.PROPS

--- Asserts that edge 1 is refused in a prepared world and that nothing was posted.
local function refused_before_posting(label, arrange)
	World.run(function(world)
		eq(world.prepare(), true)
		arrange(world)
		world.owner.post(world.cap, 1)
		world.turn(3)
		eq(world.posts, {}, label)
		eq(world.owner.observed(world.cap, 1), false, label)
		world.on, world.session, world.frame_change, world.admitted = {}, {}, nil, true
		world.turn(4)
		eq(world.posts, {}, label .. ": the switch is over, whatever comes back")
		eq(world.owner.post(world.cap, 2), false, label)
	end)
end

helpers.describe("switcher input: a whole switch (system-switcher-input)", function()
	helpers.it("presses and releases Command and Tab in order, each tagged and observed", function()
		World.run(function(world)
			world.prepare()
			local sides = {}
			world.on.tag = function(key, down) sides[#sides + 1] = { key, down }; return 1000 + world.tags end
			for ordinal = 1, 4 do
				eq(world.owner.observed(world.cap, ordinal), false)
				eq(world.owner.released(world.cap), false)
				eq(world.owner.post(world.cap, ordinal), true)
				eq(world.owner.post(world.cap, ordinal), false, "an edge is accepted once")
				eq(world.owner.post(world.cap, ordinal + 1), false, "the next one waits its turn")
				world.turn(1)
				eq(#world.posts, ordinal - 1, "a sample is asked first")
				world.turn(1)
				eq(#world.posts, ordinal)
				eq(world.owner.observed(world.cap, ordinal), false, "a posted edge is not yet observed")
				eq(world.owner.post(world.cap, ordinal + 1), false)
				eq(world.owner.retire(world.cap), false)
				eq(#world.received, ordinal - 1, "the tap's callback does no work")
				world.turn(1)
				eq(world.owner.observed(world.cap, ordinal), true)
			end
			local expected = { { COMMAND, true }, { TAB, true }, { TAB, false }, { COMMAND, false } }
			eq(world.posted(), expected)
			eq(sides, expected)
			eq({ world.posts[1][3], world.posts[4][3] }, { 1001, 1004 })
			eq(world.received, { 1, 2, 3, 4 })
			eq(world.owner.post(world.cap, 5), false, "there is no fifth edge")
			eq(world.owner.released(world.cap), false, "the session is read once more")
			eq(world.owner.retire(world.cap), false)
			world.turn(2)
			eq(world.owner.released(world.cap), true)
			eq(world.owner.retire(world.cap), true)
		end)
	end)

	helpers.it("answers only the owner of the switch, while its source lasts", function()
		World.run(function(world)
			eq(world.owner.observed(world.cap, 1), false)
			eq(world.owner.released(world.cap), false)
			eq(world.owner.post(world.cap, 1), false, "nothing is prepared")
			world.prepare()
			eq(world.owner.post({}, 1), false)
			world.edges(4)
			world.turn(2)
			eq(world.owner.observed({}, 4), false)
			eq(world.owner.released({}), false)
			for _, admitted in ipairs({ false, "yes" }) do
				world.admitted = admitted
				eq(world.owner.observed(world.cap, 4), false)
				eq(world.owner.released(world.cap), false)
			end
			world.admitted = true
			eq(world.owner.released(world.cap), true)
			world.owner.cancel(world.cap)
			eq(world.owner.observed(world.cap, 4), false)
			eq(world.owner.released(world.cap), false)
		end)
	end)

	helpers.it("is not released while the session still holds a key", function()
		World.run(function(world)
			world.prepare()
			world.edges(4)
			world.frame_change = function(frame) frame.session_clear = false end
			world.turn(4)
			eq(world.owner.released(world.cap), false)
			eq(world.owner.retire(world.cap), false)
			world.frame_change = nil
			world.turn(2)
			eq(world.owner.released(world.cap), true)
		end)
	end)
end)

helpers.describe("switcher input: the event it posts (system-switcher-input)", function()
	helpers.it("posts nothing when the factory gives no event", function()
		for index, create in ipairs({ function() return nil end, function() return false end, function() error("none") end }) do
			refused_before_posting("factory " .. index, function(world) world.on.create = create end)
		end
	end)

	helpers.it("posts only an event it can identify and read back", function()
		local function changed(change)
			return function(world) world.on.create = function(event) change(event); return event end end
		end
		local function reads(property, answer)
			return changed(function(event)
				local get = event.getProperty
				function event:getProperty(asked)
					if asked == property then return answer(get(self, asked)) end
					return get(self, asked)
				end
			end)
		end
		local calls = 0
		local rows = {
			changed(function(event) event.props[PROPS.eventSourceUnixProcessID] = 500 end),
			changed(function(event) event.kind = World.TYPES.keyDown end),
			changed(function(event) event.code = 54 end),
			changed(function(event) event.flags = {} end),
			changed(function(event) event.getFlags = function() error("unreadable") end end),
			reads(PROPS.eventSourceUserData, function() return 1 end),
			reads(PROPS.eventSourceStateID, function(state) calls = calls + 1; return calls == 1 and state or state + 1 end),
			function(world) world.on.tag = function() return nil end end,
			function(world) world.on.tag = function() return "1001" end end,
			function(world) world.on.tag = function() error("no tag") end end,
		}
		for _, name in ipairs({ "shift", "alt", "ctrl", "fn" }) do
			rows[#rows + 1] = changed(function(event) event.flags[name] = true end)
		end
		for index, arrange in ipairs(rows) do refused_before_posting("event " .. index, arrange) end
	end)

	helpers.it("accepts any whole source number macOS can give, and no other", function()
		for _, state in ipairs({ -2147483648, -1, 0, 4294967295 }) do
			World.run(function(world)
				world.state_id = state
				world.prepare()
				world.edges(4)
				eq(#world.posts, 4, "source " .. state)
			end)
		end
		for _, state in ipairs({ -2147483649, 4294967296, 0.5, 0 / 0, "7", false }) do
			refused_before_posting("source " .. tostring(state), function(world) world.state_id = state end)
		end
	end)
end)

helpers.describe("switcher input: what the tap sees (system-switcher-input)", function()
	--- Posts edge 1 and delivers it altered; the edge must not count.
	local function not_observed(label, deliver)
		World.run(function(world)
			world.prepare()
			world.on.post = function(event) deliver(world, event); return event end
			world.owner.post(world.cap, 1)
			world.turn(3)
			eq(#world.posts, 1, label)
			eq({ world.received, world.owner.observed(world.cap, 1) }, { {}, false }, label)
			world.on = {}
			eq(world.owner.post(world.cap, 2), false, label)
			world.turn(6)
			eq(world.posted(2), { { COMMAND, false } }, label .. ": Command is given back")
			eq(world.owner.retire(world.cap), true, label)
		end)
	end

	helpers.it("counts only the exact event it posted", function()
		local alterations = {
			tag = function(event) event.props[PROPS.eventSourceUserData] = 5 end,
			process = function(event) event.props[PROPS.eventSourceUnixProcessID] = 500 end,
			source = function(event) event.props[PROPS.eventSourceStateID] = 8 end,
			key = function(event) event.code = 54 end,
			type = function(event) event.kind = World.TYPES.keyDown end,
			command = function(event) event.flags = {} end,
			shift = function(event) event.flags.shift = true end,
			option = function(event) event.flags.alt = true end,
			control = function(event) event.flags.ctrl = true end,
			fn = function(event) event.flags.fn = true end,
			unreadable = function(event) event.getProperty = function() error("released") end end,
			unreadable_type = function(event) event.getType = function() error("released") end end,
		}
		for label, alter in pairs(alterations) do
			not_observed(label, function(world, event) alter(event); world.deliver(event) end)
		end
		not_observed("delivered twice", function(world, event) world.deliver(event); world.deliver(event) end)
		not_observed("followed by a foreign key", function(world, event) world.deliver(event); world.foreign() end)
	end)

	helpers.it("gives Command back when macOS refuses or raises on the post", function()
		for index, answer in ipairs({
			function() return false end, function() return nil end, function() return {} end, function() error("lost") end,
		}) do
			World.run(function(world)
				world.prepare()
				world.on.post = function(event) world.deliver(event); return answer() end
				world.owner.post(world.cap, 1)
				world.turn(3)
				eq({ world.received, world.owner.observed(world.cap, 1) }, { {}, false }, "answer " .. index)
				world.on = {}
				world.turn(6)
				eq(world.posted(2), { { COMMAND, false } }, "answer " .. index)
			end)
		end
	end)
end)

helpers.describe("switcher input: an edge seen late or refused (system-switcher-input)", function()
	helpers.it("waits for an edge the tap has not seen, without posting again", function()
		World.run(function(world)
			world.prepare()
			local late
			world.on.post = function(event) late = event; return event end
			world.owner.post(world.cap, 1)
			world.turn(8)
			eq({ #world.posts, world.requests }, { 1, 1 })
			world.deliver(late)
			world.turn(1)
			eq(world.received, { 1 })
			eq(world.owner.observed(world.cap, 1), true)
		end)
	end)

	helpers.it("ends the switch when its broker refuses an observed edge", function()
		for index, observed in ipairs({ function() return false end, function() return "yes" end, function() error("gone") end }) do
			World.run(function(world)
				world.prepare()
				world.on.observed = observed
				world.owner.post(world.cap, 1)
				world.turn(3)
				eq(world.received, { 1 })
				eq(world.owner.observed(world.cap, 1), false, "answer " .. index)
				world.turn(6)
				eq(world.posted(2), { { COMMAND, false } }, "answer " .. index)
				eq(world.received, { 1 }, "a release of its own is not reported")
			end)
		end
	end)
end)

helpers.describe("switcher input: what ends it before an edge (system-switcher-input)", function()
	helpers.it("posts nothing over keys held on the device or in the session", function()
		refused_before_posting("a device key", function(world)
			world.frame_change = function(frame) frame.hid_clear = false end
		end)
		refused_before_posting("a session key", function(world) world.session[56] = true end)
		refused_before_posting("a session flag", function(world)
			world.frame_change = function(frame) frame.session_flags = 0x20000 end
		end)
		refused_before_posting("a refused sample", function(world) world.on.take = function() return false end end)
	end)

	helpers.it("needs its own Command, and nothing else, in the session before Tab", function()
		local changes = {
			function(frame) frame.session_held = {} end,
			function(frame) frame.session_flags = 0 end,
			function(frame) frame.session_flags = 0x120000 end,
			function(frame) frame.session_held[TAB] = true end,
		}
		for index, change in ipairs(changes) do
			World.run(function(world)
				world.prepare()
				world.edges(1)
				world.owner.post(world.cap, 2)
				world.frame_change = change
				world.turn(2)
				world.frame_change = nil
				world.turn(6)
				eq(world.posted(2), { { COMMAND, false } }, "session " .. index)
			end)
		end
	end)
end)

helpers.describe("switcher input: samples out of date (system-switcher-input)", function()
	helpers.it("reads the session again when a key arrives after the sample", function()
		World.run(function(world)
			world.prepare()
			world.edges(1)
			world.owner.post(world.cap, 2)
			world.on.request = function() world.on.request = nil; world.foreign(); return true end
			world.turn(1)
			eq(world.owner.observed(world.cap, 1), false, "a foreign key ends the switch")
			world.on.take = function() world.on.take = nil; return true, { hid_clear = true, session_clear = true,
				session_held = { [COMMAND] = true }, session_flags = World.COMMAND_FLAG } end
			world.turn(1)
			eq(#world.posts, 1, "a sample older than the key is not used")
			world.turn(1)
			eq(world.posted(2), { { COMMAND, false } })
		end)
	end)

	helpers.it("asks again when the helper is busy", function()
		World.run(function(world)
			world.prepare()
			world.on.request = function() return false end
			world.owner.post(world.cap, 1)
			world.turn(3)
			eq({ world.requests, #world.posts }, { 3, 0 })
			world.on.request = nil
			world.turn(3)
			eq(world.owner.observed(world.cap, 1), true)
		end)
	end)
end)

helpers.describe("switcher input: a source lost before an edge (system-switcher-input)", function()
	helpers.it("posts nothing once its source, helper, tap or factory is gone", function()
		local losses = {
			function(world) world.admitted = false end,
			function(world) world.on.admission = function() error("gone") end end,
			function(world) world.helper_current = false end,
			function(world) world.on.admission = function() world.owner.cancel(world.cap); return true end end,
			function(world) world.on.current = function() world.owner.cancel(world.cap); return true end end,
			function(world) world.on.tap_enabled = function() return false end end,
			function(world) world.on.tap_enabled = function() return "yes" end end,
			function(world) world.on.tap_enabled = function() error("gone") end end,
			function(world) world.hs.eventtap.event.newKeyEvent = function() error("another factory") end end,
			function(world) world.hs.eventtap.event = nil end,
		}
		for index, lose in ipairs(losses) do
			World.run(function(world)
				world.prepare()
				eq(world.owner.post(world.cap, 1), true)
				local event_api, create = world.hs.eventtap.event, world.hs.eventtap.event.newKeyEvent
				lose(world)
				world.turn(4)
				eq(world.posts, {}, "loss " .. index)
				world.on, world.admitted, world.helper_current = {}, true, true
				world.hs.eventtap.event, event_api.newKeyEvent = event_api, create
				world.turn(4)
				eq(world.posts, {}, "loss " .. index .. " ends the switch for good")
				eq(world.owner.post(world.cap, 2), false)
				eq(world.owner.retire(world.cap), true)
			end)
		end
	end)

	helpers.it("stops at the last moment when a source is lost while the event is built", function()
		refused_before_posting("while it is tagged", function(world)
			world.on.tag = function() world.admitted = false; return 1001 end
		end)
		refused_before_posting("a foreign key while it is built", function(world)
			world.on.create = function(event) world.foreign(); return event end
		end)
		World.run(function(world)
			world.prepare()
			world.owner.post(world.cap, 1)
			world.turn(1)
			-- The tap answers three times before the last check: once per source, once per poll.
			local tagged = false
			world.on.tag = function() tagged = true; return 1001 end
			local after_tag = 0
			world.on.tap_enabled = function()
				if tagged then after_tag = after_tag + 1 end
				return after_tag < 2
			end
			world.turn(1)
			eq(after_tag, 2)
			eq(world.posts, {}, "a tap that went down would not see the edge")
		end)
	end)
end)

helpers.describe("switcher input: a source lost within a poll (system-switcher-input)", function()
	helpers.it("builds no event once its source is lost within the poll", function()
		World.run(function(world)
			world.prepare()
			world.owner.post(world.cap, 1)
			world.turn(1)
			local asked, built = 0, false
			world.on.admission = function() asked = asked + 1; return asked == 1 end
			world.on.create = function(event) built = true; return event end
			world.turn(1)
			eq({ asked, built, world.tags }, { 2, false, 0 })
			eq(world.owner.observed(world.cap, 1), false)
		end)
	end)

	helpers.it("ends an idle switch whose source is lost for one poll", function()
		World.run(function(world)
			world.prepare()
			world.admitted = false
			world.turn(1)
			world.admitted = true
			eq(world.owner.post(world.cap, 1), false)
		end)
	end)

	helpers.it("runs one poll at a time", function()
		World.run(function(world)
			world.prepare()
			world.owner.post(world.cap, 1)
			world.on.current = function() world.on.current = nil; world.turn(1); return true end
			world.turn(1)
			eq(world.requests, 1, "a poll inside a poll does nothing")
			world.turn(2)
			eq(world.owner.observed(world.cap, 1), true)
		end)
	end)
end)
