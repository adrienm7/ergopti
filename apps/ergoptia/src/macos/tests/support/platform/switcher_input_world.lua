--- tests/support/platform/switcher_input_world.lua

--- ==============================================================================
--- MODULE: Switcher Input World
--- DESCRIPTION:
--- The switcher input owner over a scripted keyboard: Quartz events that reach the
--- owner's tap when posted, a session that remembers what is held, a timer the test
--- turns, and a helper sampler answering one frame per request.
---
--- FEATURES & RATIONALE:
--- 1. Hooks: every native or injected call runs `world.on[<name>]` when a test sets
---    it, so a test can fail it, answer something else or call the owner back.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local INPUT, SAMPLER = "keyboard.adapters.system_switcher_input", "keyboard.adapters.system_switcher_sampler"
local SCHEDULER = "core.events.timer_scheduler"

M.COMMAND, M.TAB = 55, 48
M.COMMAND_FLAG = 0x100000
M.PID, M.POLL = 99, 0.02
M.TYPES = { flagsChanged = 12, keyDown = 10, keyUp = 11 }
M.PROPS = { eventSourceUserData = 42, eventSourceUnixProcessID = 41, eventSourceStateID = 45 }

--- Runs a test's hook when it set one, else the usual answer.
local function call(world, name, usual, ...)
	local hook = world.on[name]
	if hook then return hook(...) end
	return usual(...)
end

--- A Quartz key event as the factory builds it.
local function new_event(world, key, down)
	local event = {
		props = { [M.PROPS.eventSourceUnixProcessID] = M.PID, [M.PROPS.eventSourceStateID] = world.state_id },
		code = key, flags = {},
		kind = key == M.COMMAND and M.TYPES.flagsChanged or (down and M.TYPES.keyDown or M.TYPES.keyUp),
	}
	if key == M.COMMAND then event.flags.cmd = down else event.flags.cmd = world.session[M.COMMAND] end
	function event:getProperty(property) return self.props[property] end
	function event:setProperty(property, value) self.props[property] = value; return self end
	function event:getKeyCode() return self.code end
	function event:getType() return self.kind end
	function event:getFlags() return self.flags end
	function event:post()
		world.posts[#world.posts + 1] = { key, down, self.props[M.PROPS.eventSourceUserData] }
		world.session[key] = down or nil
		return call(world, "post", function() world.deliver(self); return self end, self)
	end
	return event
end

--- The helper's reading of the session, as the real sampler returns it.
local function frame_of(world)
	local held = {}
	for key in pairs(world.session) do held[key] = true end
	local frame = { hid_clear = true, session_clear = next(held) == nil, session_held = held,
		session_flags = held[M.COMMAND] and M.COMMAND_FLAG or 0 }
	if world.frame_change then world.frame_change(frame) end
	return frame
end

--- The sampler double: one answer per request, none before it.
local function sampler_double(world)
	local asked = false
	return { new = function(config)
		world.config = config
		if world.no_sampler then return nil end
		return {
			current = function() return call(world, "current", function() return world.helper_current end) end,
			request = function(cap)
				world.requests = world.requests + 1
				helpers.assert_true(rawequal(cap, world.cap))
				return call(world, "request", function() asked = true; return true end)
			end,
			take = function(cap)
				helpers.assert_true(rawequal(cap, world.cap))
				return call(world, "take", function()
					if not asked then return nil end
					asked = false
					return true, frame_of(world)
				end)
			end,
			retire = function(cap)
				helpers.assert_true(rawequal(cap, world.cap))
				return call(world, "sampler_retire", function() asked = false; return true end)
			end,
		}
	end }
end

--- The native table, with one tap whose state the test can read and change.
local function native(world)
	local event_api = { types = M.TYPES, properties = M.PROPS, newKeyEvent = function(key, down)
		local event = new_event(world, key, down)
		return call(world, "create", function() return event end, event, key, down)
	end }
	return {
		processInfo = { processID = M.PID },
		accessibilityState = function(prompt)
			helpers.assert_eq(prompt, false, "the check opens no system prompt")
			return call(world, "access", function() return true end)
		end,
		eventtap = { event = event_api, new = function(types, callback)
			world.tap_types = types
			local tap = { enabled = false, callback = callback }
			function tap:start() self.enabled = true; return call(world, "tap_start", function() return self end, self) end
			function tap:stop()
				world.stops = world.stops + 1
				return call(world, "tap_stop", function() self.enabled = false; return self end, self)
			end
			function tap:isEnabled() return call(world, "tap_enabled", function() return self.enabled end, self) end
			world.tap = tap
			return call(world, "tap_new", function() return tap end)
		end },
	}
end

local function scheduler(world)
	return {
		every = function(delay, tick)
			local timer = { delay = delay, tick = tick }
			world.timers[#world.timers + 1] = timer
			return call(world, "every", function() return timer, true end, timer)
		end,
		cancel = function(timer)
			world.canceled[#world.canceled + 1] = timer
			return call(world, "cancel_timer", function() return true end)
		end,
	}
end

--- The provenance owner every synthetic event is tagged by.
local function provenance(world)
	return {
		acquire = function(cap, admission)
			world.acquired = { cap, admission }
			world.lease = {}
			return call(world, "acquire", function() return world.lease end)
		end,
		tag = function(lease, key, down)
			helpers.assert_true(rawequal(lease, world.lease), "the tag is asked of the acquired lease")
			world.tags = world.tags + 1
			return call(world, "tag", function() return 1000 + world.tags end, key, down)
		end,
		release = function(lease)
			world.released[#world.released + 1] = lease
			return call(world, "release", function() return true end)
		end,
	}
end

--- The calls a test makes on the owner of the world.
local function add_actions(world)
	function world.deliver(event)
		helpers.assert_eq(world.tap.callback(event), false, "the tap never holds an event back")
	end
	--- Delivers a key event of another process.
	function world.foreign()
		local event = new_event(world, 56, true)
		event.props[M.PROPS.eventSourceUnixProcessID] = 500
		world.deliver(event)
	end
	function world.observer(cap, ordinal)
		helpers.assert_true(rawequal(cap, world.cap))
		world.received[#world.received + 1] = ordinal
		return call(world, "observed", function() return true end)
	end
	function world.admission() return call(world, "admission", function() return world.admitted end) end
	function world.prepare() return world.owner.prepare(world.cap, world.observer, world.admission) end
	--- Turns the last timer: a sample is asked, read (and an edge posted), then settled.
	function world.turn(count)
		for _ = 1, count or 1 do world.timers[#world.timers].tick() end
	end
	--- Sends the edges up to `last`, each one observed.
	function world.edges(last)
		for ordinal = 1, last do
			helpers.assert_eq(world.owner.post(world.cap, ordinal), true, "edge " .. ordinal)
			world.turn(3)
			helpers.assert_eq(world.owner.observed(world.cap, ordinal), true, "edge " .. ordinal .. " is observed")
		end
	end
	--- The posted keys as { key, down } pairs from the given position on.
	function world.posted(from)
		local rows = {}
		for index = from or 1, #world.posts do rows[#rows + 1] = { world.posts[index][1], world.posts[index][2] } end
		return rows
	end
end

--- Runs `body(world)`; world.build(overrides) constructs the owner, already done
--- with the usual parts unless `unbuilt` is true.
--- @param body function
--- @param unbuilt boolean|nil
function M.run(body, unbuilt)
	local world = {
		on = {}, posts = {}, session = {}, timers = {}, canceled = {}, received = {}, released = {},
		requests = 0, tags = 0, stops = 0, state_id = 7, helper_current = true, admitted = true, cap = {},
	}
	add_actions(world)
	helpers.with_fresh_modules({ INPUT, SAMPLER, SCHEDULER }, function()
		package.loaded[SAMPLER] = sampler_double(world)
		package.loaded[SCHEDULER] = scheduler(world)
		local previous_hs = rawget(_G, "hs")
		world.hs = native(world)
		_G.hs = world.hs
		local Input = require(INPUT)
		world.provenance = provenance(world)
		function world.build(owner_of_tags, policy)
			return Input.new({ path = "/helper" }, owner_of_tags or world.provenance, policy or { poll_sec = M.POLL })
		end
		if not unbuilt then world.owner = assert(world.build()) end
		local outcome = table.pack(xpcall(body, debug.traceback, world))
		_G.hs = previous_hs
		if not outcome[1] then error(outcome[2], 0) end
	end)
end

return M
