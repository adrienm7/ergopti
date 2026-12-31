--- tests/support/core/lifecycle/termination_world.lua

--- ==============================================================================
--- MODULE: Termination World Fixture
--- DESCRIPTION:
--- Runs the real termination coordinator over injected capabilities that record,
--- in one ordered trace, every breadcrumb stage and every call it makes.
---
--- FEATURES & RATIONALE:
--- 1. The order is the contract: a teardown before the lease fence, or a log line
---    after the drain, is a defect no count of calls shows.
--- 2. Every asynchronous capability only keeps its callback: the test decides when
---    the lease, the input, the teardown and the logger settle.
--- 3. `world.on[name]` replaces one capability's answer; the trace is still kept.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.MODULE = "core.lifecycle.engine.shutdown.termination_coordinator"
local LOGGER = "core.logger.engine.logger"
local EMERGENCY = "core.lifecycle.engine.shutdown.emergency_exit"

--- Formats a call and its arguments for the trace.
local function call_text(name, ...)
	local parts = {}
	for index = 1, select("#", ...) do
		local value = select(index, ...)
		if type(value) ~= "function" then parts[#parts + 1] = tostring(value) end
	end
	return name .. "(" .. table.concat(parts, ", ") .. ")"
end

--- Builds a logger that keeps "level text" lines in world.log.
local function recording_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "error", "warn", "info", "success" }) do
		logger[level] = function(module, message, ...)
			if world.on.log then world.on.log(level) end
			local owner = module == M.MODULE and "" or "[" .. module .. "] "
			world.log[#world.log + 1] = level .. " " .. owner .. string.format(message, ...)
		end
	end
	return logger
end

--- Builds one recorded capability: `keep` names where its callback is kept.
local function capability(world, name, default, keep)
	return function(...)
		world.note(call_text(name, ...))
		for index = 1, keep and select("#", ...) or 0 do
			local value = select(index, ...)
			if type(value) == "function" then world[keep] = value end
		end
		if world.on[name] then return world.on[name](...) end
		return default
	end
end

--- Schedules nothing: keeps the callback in a timer the test runs itself.
local function schedule(world, delay, run)
	world.note(call_text("schedule", delay))
	if world.on.schedule then return world.on.schedule(delay, run) end
	local timer = { delay = delay, run = run, stops = 0 }
	function timer:stop()
		self.stops = self.stops + 1
		if world.on.stop then return world.on.stop(self) end
		return self
	end
	world.timers[#world.timers + 1] = timer
	return timer
end

--- Builds the healthy dependency table of the coordinator.
local function dependencies(world, options)
	return {
		request_lease = capability(world, "request_lease", true, "lease"),
		drain_input = capability(world, "drain_input", true, "input"),
		teardown = capability(world, "teardown", true, "ready"),
		begin_drain = capability(world, "begin_drain", true, "drained"),
		finalize_teardown = capability(world, "finalize_teardown", true),
		reload = capability(world, "reload", nil),
		exit = capability(world, "exit", nil),
		fatal_exit = capability(world, "fatal_exit", nil),
		mark_reload = capability(world, "mark_reload", true),
		clear_reload = capability(world, "clear_reload", true),
		fatal_exit_code = 70,
		user_exit_deadline_seconds = 12,
		reload_deadline_seconds = 30,
		record_stage = function(kind, stage)
			world.note(kind .. ":" .. stage)
			if world.on.record_stage then world.on.record_stage(kind, stage) end
		end,
		schedule = function(...) return schedule(world, ...) end,
		capture_publication_admission = options.admission,
		capture_pause = options.capture_pause,
		report_update_quit = options.report,
	}
end

--- Runs a case over a fresh coordinator.
--- @param options table|nil { init = false to leave it uninitialized,
---   capture_pause = function, admission = capture_publication_admission function, report = report_update_quit }.
--- @param callback function Receives (coordinator, world). world.trace holds the
---   ordered stages and calls, world.log the "level text" lines, world.lease,
---   world.input, world.ready and world.drained the retained callbacks, and
---   world.timers the scheduled { delay, run, stops } records.
function M.run(options, callback)
	options = options or {}
	helpers.with_fresh_modules({ M.MODULE, LOGGER, EMERGENCY }, function()
		local world = { trace = {}, log = {}, timers = {}, on = {} }
		function world.note(entry) world.trace[#world.trace + 1] = entry end
		package.loaded[LOGGER] = recording_logger(world)
		world.deps = dependencies(world, options)
		local coordinator = require(M.MODULE)
		if options.init ~= false then
			helpers.assert_eq(coordinator.init(world.deps), true)
			helpers.assert_eq(world.log, { "success Controlled termination coordinator initialized." })
			world.log = {}
		end

		--- Returns the trace since the last call, and empties it.
		function world.take()
			local taken = world.trace
			world.trace = {}
			return taken
		end

		--- Settles stages in order up to and including `last`.
		function world.settle(last)
			for _, name in ipairs({ "lease", "input", "drained" }) do
				world[name](true)
				if name == last then break end
			end
			return world.take()
		end
		callback(coordinator, world)
	end)
end

--- Asserts the whole log by fragments, each with its level.
function M.assert_log(world, ...)
	local expected = { ... }
	helpers.assert_eq(#world.log, #expected, table.concat(world.log, "\n"))
	for index, fragment in ipairs(expected) do helpers.assert_contains(world.log[index], fragment) end
end

--- A publication admission token recording its aborts.
--- @return table token { current, abort, live = true, releases = true, aborts = 0 }
function M.token()
	local token = { live = true, releases = true, aborts = 0 }
	token.current = function() return token.live end
	token.abort = function()
		token.aborts = token.aborts + 1
		if token.on_abort then return token.on_abort() end
		return token.releases
	end
	return token
end

return M
