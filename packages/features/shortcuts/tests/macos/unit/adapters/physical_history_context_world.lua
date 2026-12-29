--- tests/unit/shortcuts/adapters/physical_history_context_world.lua

--- ==============================================================================
--- MODULE: Accepted context world (test support)
--- DESCRIPTION:
--- Models the borrowed capture scope, clock scope, history owner and native
--- calendar behind the accepted context adapter. The native functions are
--- coroutine wrappers: the adapter only accepts C functions, and these answer
--- what each case sets.
--- ==============================================================================

local Adapter = require("shortcuts.adapters.physical_history_context")

local M = {}

--- A C function that runs a Lua one.
function M.native(implementation)
	local call = coroutine.wrap(function(...)
		local arguments = table.pack(...)
		while true do
			arguments = table.pack(coroutine.yield(implementation(table.unpack(arguments, 1, arguments.n))))
		end
	end)
	return call
end

--- The actual scopes, history and natives, all answering from one state table.
local function world()
	local w = { now = 500, wall = 1000.25, admitted = {}, app = "Original", revision = 7, stops = {}, calls = {},
		capture_token = {}, clock_token = {}, owner = {}, hooks = {} }
	w.info = { version = 1, domain = "mach_absolute_time", numer = 125, denom = 3 }
	w.observed = { version = 1, domain = "mach_absolute_time", numer = 125, denom = 3 }
	w.convert = function(ticks) return tonumber(ticks) end
	local function call(name)
		w.calls[name] = (w.calls[name] or 0) + 1
		if w.hooks[name] then w.hooks[name](w.calls[name]) end
	end
	w.capture = {
		identity = function() call("capture_identity") return w.capture_token end,
		current = function() call("capture_current") return w.capture_live ~= false end,
		admitted = function() call("admitted") return w.admitted end,
		clock = function() call("capture_clock") return w.observed, w.convert end,
	}
	w.clock = {
		identity = function() call("clock_identity") return w.clock_token end,
		current = function() call("clock_current") return w.clock_live ~= false end,
		read = function(owner, token)
			call("read")
			w.read_identity = rawequal(owner, w.owner) and rawequal(token, w.clock_token)
			return w.now, w.read_reason
		end,
	}
	w.history = {
		resolve_interval = function(capture_token, clock_token, first, last)
			w.resolved = { rawequal(capture_token, w.capture_token), rawequal(clock_token, w.clock_token), first, last }
			return { allowed = true, app = { name = w.app } }
		end,
		retained_count = function() return w.revision end,
		stop = function(token) w.stops[#w.stops + 1] = rawequal(token, w.capture_token) and "capture" or "other" end,
	}
	w.absolute = M.native(function() return w.now end)
	w.seconds = M.native(function() call("wall") return w.wall end)
	w.date = os.date
	w.scopes = { capture = w.capture, clock = w.clock }
	return w
end

--- Runs a body over a fresh world with its natives installed, then restores them.
function M.run(body)
	local w = world()
	local previous_hs, previous_os = rawget(_G, "hs"), rawget(_G, "os")
	w.timer = { absoluteTime = w.absolute, secondsSinceEpoch = w.seconds }
	w.root = { timer = w.timer }
	w.calendar = { date = w.date }
	for name, value in pairs(previous_os) do
		if w.calendar[name] == nil then w.calendar[name] = value end
	end
	rawset(_G, "hs", w.root)
	rawset(_G, "os", w.calendar)
	function w.create() return Adapter.new(w.owner, w.history, w.scopes, w.info) end
	function w.project()
		local projection, reason = w.create()
		assert(projection, reason)
		return projection
	end
	local ok, reason = pcall(body, w)
	rawset(_G, "hs", previous_hs)
	rawset(_G, "os", previous_os)
	if not ok then error(reason, 0) end
end

return M
