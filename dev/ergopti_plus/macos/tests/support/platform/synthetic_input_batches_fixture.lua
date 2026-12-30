--- tests/support/platform/synthetic_input_batches_fixture.lua

--- ==============================================================================
--- MODULE: Synthetic Input Batches Fixture
--- DESCRIPTION:
--- Opens one isolated synthetic-input world over the native Quartz and timer
--- fixture, records how each transaction ends, and lets a test shape the native
--- key events, event taps and delayed timers before the adapter captures them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Native = require("tests.support.core.synthetic_input_fixture")

local M = {}

-- Every module that keeps the native handles of one world.
local OWNED_MODULES = {
	"platform.input.synthetic_input",
	"platform.input.synthetic_input_loopback_owner",
	"platform.input.unicode_carrier",
	"diagnostics.adapters.event_provenance",
	"core.fs.adapters.storage",
	"core.events.timer_scheduler",
	"core.events.clock",
	"core.logger.engine.logger",
	"core.logger.engine.keystroke_integrity",
	"core.timing.engine.deferred_work",
}

-- More run-loop turns than any bounded retry of the adapter needs.
local SETTLE_TURNS = 400

-- Every answer of a native delayed-timer constructor that cannot be used, with
-- the detail a refusal must name.
M.UNUSABLE_TIMERS = {
	{ name = "nothing", make = function() return nil end, cause = "nil" },
	{ name = "a timer without start", make = function() return { stop = function() end } end, cause = "table:" },
	{ name = "a timer without stop", make = function() return { start = function() end } end, cause = "table:" },
	{ name = "an error", make = function() error("no timer left", 0) end, cause = "no timer left" },
}


--- Wraps a native constructor so that a test may shape what it returns.
--- @param owner table Table holding the constructor.
--- @param name string Constructor field.
--- @param shape function function(value, index, ...) returning a replacement or nil.
function M.shape_constructor(owner, name, shape)
	local native = owner[name]
	local count = 0
	owner[name] = function(...)
		count = count + 1
		local value = native(...)
		local replaced = shape(value, count, ...)
		if replaced ~= nil then return replaced end
		return value
	end
end


--- Builds an error value whose description raises, as a native object can.
--- @param depth integer How many descriptions raise before one is a string.
--- @return table poison
function M.poison(depth)
	return setmetatable({}, { __tostring = function()
		error(depth > 1 and M.poison(depth - 1) or "undescribable failure", 0)
	end })
end


--- Adds the log queries of a world.
--- @param world table World under construction.
local function add_log_queries(world)
	--- Lines written at one level, optionally only those holding a fragment.
	function world.logged(level, fragment)
		local lines = {}
		for _, line in ipairs(world.fixture.logs) do
			if line:sub(1, #level + 1) == level .. ":"
				and (fragment == nil or line:find(fragment, 1, true)) then
				lines[#lines + 1] = line
			end
		end
		return lines
	end

	--- Asserts that exactly one line of a level names a cause.
	function world.assert_one_line(level, fragment, promise)
		helpers.assert_eq(#world.logged(level, fragment), 1,
			promise .. " — logs: " .. table.concat(world.fixture.logs, " | "))
	end
end


--- Adds the transaction helpers of a world.
--- @param world table World under construction.
local function add_transactions(world)
	local input = world.input

	--- Opens a transaction that records every terminal callback it receives.
	function world.open(effect, publication, owner)
		local record = { completions = {}, dispatches = {} }
		record.tx = input.begin(owner or "unit.batches", effect or "action", publication)
		input.on_complete(record.tx, function(_, status)
			record.completions[#record.completions + 1] = status
		end)
		input.on_dispatched(record.tx, function(_, batch, status)
			record.dispatches[#record.dispatches + 1] = status
			record.dispatched_batch = batch
		end)
		return record
	end

	--- Queues one sealed deferred key stroke and returns its record.
	function world.queue(key, effect, publication)
		local record = world.open(effect, publication)
		record.batch = input.begin_batch(record.tx)
		input.keyStroke(record.batch, {}, key or "x")
		record.scheduled = input.dispatch(record.batch)
		input.seal(record.tx)
		return record
	end

	--- Reads the provenance an event carries.
	function world.provenance_of(event)
		return input.lookup_tag(event:getProperty(Native.USER_DATA))
	end

	--- Fires run-loop turns until none is left.
	function world.settle()
		for _ = 1, SETTLE_TURNS do
			if #world.fixture.timers == 0 then return end
			world.fixture.fire_next_timer()
		end
		error("the run loop did not settle", 0)
	end

	--- Asserts that nothing the adapter counts is still owned.
	function world.assert_idle(promise)
		local stats = input.stats()
		for _, field in ipairs({ "active_transactions", "pending", "pending_periodic_cleanup",
			"pending_lifecycle_callbacks" }) do
			helpers.assert_eq(stats[field], 0, promise .. " (" .. field .. ")")
		end
	end
end


--- Runs a callback in a fresh world and restores every module and global after.
--- @param callback function function(world).
--- @param options table|nil Options of the native fixture.
--- @param prepare function|nil function(fixture) run before the adapter loads.
function M.run(callback, options, prepare)
	helpers.with_stub_scope(OWNED_MODULES, function()
		local fixture = Native.make(options)
		if prepare then prepare(fixture) end
		local world = { fixture = fixture }
		world.input = fixture.load()
		add_log_queries(world)
		add_transactions(world)
		callback(world)
	end)
end


--- Asserts that a call is refused with an exact reason.
--- @param reason string Reason the caller must read.
--- @param case string Which misuse is made.
--- @param call function Refused call.
--- @param ... any Arguments of the call.
function M.assert_refused(reason, case, call, ...)
	local accepted, failure = pcall(call, ...)
	helpers.assert_eq(accepted, false, case .. " must be refused")
	helpers.assert_true(tostring(failure):find(reason, 1, true) ~= nil,
		case .. " must be told why, got: " .. tostring(failure))
end


M.USER_DATA = Native.USER_DATA

return M
