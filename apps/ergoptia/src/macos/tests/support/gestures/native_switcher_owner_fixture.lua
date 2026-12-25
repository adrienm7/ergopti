--- tests/support/gestures/native_switcher_owner_fixture.lua

--- ==============================================================================
--- MODULE: Native Switcher Owner Fixture (macOS)
--- DESCRIPTION:
--- A native app switcher owner over controlled ports. Every call is logged and
--- any port can be hooked to change an answer or reenter the owner.
--- ==============================================================================

local helpers = require("tests.helpers")
local NativeOwner = require("core.ui.engine.native_app_switcher_owner")
local eq = helpers.assert_eq

local M = {}

local function add_ports(f, record, port)
	local ports = {
		ready = port("ready", function() return f.ready end),
		provider_current = port("provider", function() return f.provider end),
		prepare = port("prepare", function(cap, observed, admission)
			f.cap, f.observed, f.admission = cap, observed, admission
			return true
		end),
		post = port("post", function(cap, ordinal)
			f.posts[#f.posts + 1] = ordinal
			if f.observe then f.observed(cap, ordinal) end
			return true
		end),
		observed = port("observed", function() f.observations = f.observations + 1; return true end),
		released = port("released", function() return f.release end),
		cancel_input = port("cancel_input", function() f.cancelled = f.cancelled + 1; return true end),
		retire_input = port("retire_input", function() f.retired = f.retired + 1; return f.input_ack ~= false end),
		every = function(_, callback)
			f.timer_callback = callback
			local hooked, value = record("every")
			if hooked then return value, f.committed end
			return f.handle, f.committed
		end,
		cancel_timer = port("cancel_timer", function() f.timer_cancelled = f.timer_cancelled + 1; return f.timer_ack ~= false end),
		now = port("now", function() return f.time end),
		frontmost = port("frontmost", function() return f.front end),
	}
	f.ports = ports
	f.publication = {
		current = port("current", function() return f.source end),
		cached = port("cached", function() return f.source end),
	}
end

local function add_drivers(f)
	function f:start() return self.owner.request(self.publication, self.complete) end
	function f:on(name, hook) self.hooks = self.hooks or {}; self.hooks[name] = hook end
	function f:once(name, action)
		self:on(name, function()
			self.hooks[name] = nil
			return action()
		end)
	end
	function f:ticks(count) for _ = 1, count do self.owner.tick() end end
	function f:count(name)
		local total = 0
		for _, entry in ipairs(self.log) do if entry == name then total = total + 1 end end
		return total
	end
end

--- A switcher owner over controlled ports that log every call.
--- @param configure function|nil Adjusts the world before the owner is built.
--- @param policy table|nil Timing; a two second deadline by default.
--- @return table world
function M.new(configure, policy)
	local f = {
		time = 10, front = 100, source = true, ready = true, provider = true, committed = true,
		log = {}, posts = {}, observations = 0, retired = 0, timer_cancelled = 0, cancelled = 0, completed = {},
		handle = {}, release = true, observe = true,
	}
	local function record(name)
		f.log[#f.log + 1] = name
		if f.hooks and f.hooks[name] then
			local hooked, value = f.hooks[name]()
			if hooked then return true, value end
		end
		return false
	end
	local function port(name, default)
		return function(...)
			local hooked, value = record(name)
			if hooked then return value end
			return default(...)
		end
	end
	add_ports(f, record, port)
	if configure then configure(f) end
	f.owner = NativeOwner.new(f.ports, policy or { deadline_sec = 2, poll_sec = 0.5 })
	f.complete = function(cap, status) f.completed[#f.completed + 1] = { cap = cap, status = status } end
	add_drivers(f)
	return f
end

--- A world whose first request was admitted.
--- @return table world, table capability
function M.admitted(configure)
	local f = M.new(configure)
	local cap, ok = f:start()
	eq(ok, true)
	return f, cap
end

return M
