--- tests/unit/metrics/engine/journal/ingest/test_ledger_ingest_timer.lua

--- ==============================================================================
--- MODULE: Ingest Timer Verification Tests
--- DESCRIPTION:
--- Which native answers let the ingest timer count as started or stopped, and
--- the reason the log gives for each one that does not.
---
--- FEATURES & RATIONALE:
--- 1. A timer believed started and never firing stops every count silently.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")

local CANNOT = "error Cannot start ingest timer; exact cleanup remains owned: "

--- Starts over a native timer shaped by `shape`.
local function started(shape, body)
	World.with(function(world) shape(world.native, world) end, function(manager, world)
		body(manager, world)
	end)
end

--- Replaces the running() member by a failing access.
local function unreadable(native)
	setmetatable(native, { __index = function(_, key)
		if key == "running" then error("userdata collected", 0) end
	end })
	native.running = nil
	function native:start() return self end
end

helpers.describe("an ingest timer that cannot be proved running", function()
	for _, case in ipairs({
		{ "cannot be read", unreadable, "userdata collected" },
		{ "has no running state", function(native)
			function native:start() self.running = nil; return self end
		end, "running() unavailable" },
		{ "answers something else", function(native)
			function native:start() self.running = function() return "yes" end; return self end
		end, "yes" },
		{ "fails to answer", function(native)
			function native:start() self.running = function() error("probe crashed", 0) end; return self end
		end, "probe crashed" },
		{ "is not running", function(native)
			function native:start() self.running = function() return false end; return self end
		end, "running() returned false" },
		{ "stays stopped", function(native) function native:start() return self end end, "running state was false" },
		{ "refuses to start", function(native)
			function native:start() self.running = true; return false end
		end, "start returned false" },
		{ "raises on start", function(native)
			function native:start() self.running = true; error("no run loop", 0) end
		end, "no run loop" },
	}) do
		helpers.it("is not accepted when it " .. case[1], function()
			started(case[2], function(_, world)
				helpers.assert_eq(world.initialised, false)
				World.says(world, CANNOT .. case[3])
				World.says(world, "ingest timer acquisition failed")
			end)
		end)
	end

	helpers.it("is accepted when running() and a boolean start agree", function()
		started(function(native)
			function native:start() self.running = function() return true end; return true end
			function native:stop() self.running = function() return false end; return self end
		end, function(manager, world)
			helpers.assert_eq({ world.initialised, manager.stop() }, { true, true })
		end)
	end)
end)

helpers.describe("an ingest timer stop that raises", function()
	helpers.it("stays owed even when the timer reads as stopped", function()
		started(function() end, function(manager, world)
			function world.native:stop()
				self.running = false
				error("stop crashed", 0)
			end
			helpers.assert_eq(manager.stop(), false)
			World.says(world, "error Ingest timer cleanup remains pending: stop crashed")
		end)
	end)
end)
