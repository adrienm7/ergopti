--- tests/unit/core/events/test_wake_watcher_outcomes.lua

--- ==============================================================================
--- MODULE: Wake Watcher Outcomes
--- DESCRIPTION:
--- Pins what each native answer makes of a wake watcher: which refusals leave
--- nothing to stop, which log line names the failed step, and which watcher stays
--- owned when a native call re-enters the adapter.
---
--- FEATURES & RATIONALE:
--- 1. A refused watcher reported as started would leave the update checks waiting
---    for a wake that is never delivered.
--- 2. Each failure is told apart in the log by the step it names, the only trace
---    a field report holds of it.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.events.wake_watcher"
local LOGGER = "core.logger.engine.logger"
local WAKE, LOCK = 0, 10

--- Runs a case over a fresh adapter whose native watcher the case scripts.
--- @param native table { new?, start?, stop? } hooks; each replaces the healthy answer.
--- @param callback function Receives (adapter, natives, log).
local function with_adapter(native, callback)
	helpers.with_stub_scope({ MODULE, LOGGER }, function()
		local natives, log = {}, {}
		local logger = helpers.make_logger_stub()
		logger.error = function(module, message, ...)
			log[#log + 1] = module .. ": " .. string.format(message, ...)
		end
		package.loaded[LOGGER] = logger
		local adapter = helpers.load_with_stubs(MODULE, { caffeinate = { watcher = {
			systemDidWake = WAKE,
			screensDidLock = LOCK,
			new = function(deliver)
				if native.new then return native.new(deliver) end
				local object = { deliver = deliver, starts = 0, stops = 0 }
				function object:start()
					self.starts = self.starts + 1
					if native.start then return native.start(self) end
					return self
				end
				function object:stop()
					self.stops = self.stops + 1
					if native.stop then return native.stop(self) end
					return self
				end
				natives[#natives + 1] = object
				return object
			end,
		} } })
		callback(adapter, natives, log)
	end)
end

local function assert_one_line(log, ...)
	helpers.assert_eq(#log, 1, table.concat(log, "\n"))
	helpers.assert_contains(log[1], MODULE .. ": ")
	for _, expected in ipairs({ ... }) do helpers.assert_contains(log[1], expected) end
end

helpers.describe("wake watcher: construction", function()
	helpers.it("blames the caller for a missing callback", function()
		with_adapter({}, function(adapter)
			local ok, err = pcall(function()
				local watcher = adapter.new("not a function")
				return watcher
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "test_wake_watcher_outcomes.lua:", "the caller's line, not the adapter's")
			helpers.assert_contains(err, "a wake watcher needs a callback")
		end)
	end)

	helpers.it("refuses an unknown event by its name, and owns nothing after", function()
		with_adapter({}, function(adapter, natives, log)
			local watcher = adapter.new(function() end, { "systemDidWake", "noSuchEvent" })
			helpers.assert_eq(watcher.start(), false)
			helpers.assert_eq(#natives, 0)
			assert_one_line(log, "could not be created", "unknown power event noSuchEvent")
			helpers.assert_eq(watcher.stop(), true)
			helpers.assert_eq(#log, 1, "nothing was left to stop")
		end)
	end)

	for name, new in pairs({
		raising = function() error("no caffeinate session") end,
		empty = function() return nil end,
	}) do
		helpers.it("owns nothing after a " .. name .. " constructor", function()
			local native = { new = new }
			with_adapter(native, function(adapter, natives, log)
				local watcher = adapter.new(function() end)
				helpers.assert_eq(watcher.start(), false)
				assert_one_line(log, "could not be created")
				native.new = nil
				helpers.assert_eq(watcher.start(), true, "a later start is a fresh attempt")
				helpers.assert_eq(natives[1].starts, 1)
			end)
		end)
	end
end)

helpers.describe("wake watcher: activation", function()
	helpers.it("delivers the wanted events alone, and logs nothing when they succeed", function()
		with_adapter({}, function(adapter, natives, log)
			local calls = 0
			local watcher = adapter.new(function() calls = calls + 1 end, { "screensDidLock" })
			helpers.assert_eq(watcher.start(), true)
			natives[1].deliver(WAKE)
			helpers.assert_eq(calls, 0)
			natives[1].deliver(LOCK)
			helpers.assert_eq(calls, 1)
			helpers.assert_eq(#log, 0, table.concat(log, "\n"))
			helpers.assert_eq(watcher.start(), true, "a second start reports the running watcher")
			helpers.assert_eq(#natives, 1)
		end)
	end)

	for name, answer in pairs({ none = "nil", refusal = false, other = {} }) do
		helpers.it("rolls back a start that answers with " .. name .. " instead of the watcher", function()
			local native = { start = function() if answer == "nil" then return nil end return answer end }
			with_adapter(native, function(adapter, natives, log)
				local watcher = adapter.new(function() end)
				helpers.assert_eq(watcher.start(), false)
				helpers.assert_eq(natives[1].stops, 1)
				assert_one_line(log, "could not start")
			end)
		end)
	end

	helpers.it("neither delivers nor claims to run before the native start returns", function()
		local calls, nested, watcher = 0, nil, nil
		local native = { start = function(object)
			nested = watcher.start()
			object.deliver(WAKE)
			return object
		end }
		with_adapter(native, function(adapter, natives)
			watcher = adapter.new(function() calls = calls + 1 end)
			helpers.assert_eq(watcher.start(), true)
			helpers.assert_eq(nested, false, "an activation still in progress has not started")
			helpers.assert_eq(calls, 0)
			helpers.assert_eq(#natives, 1)
			natives[1].deliver(WAKE)
			helpers.assert_eq(calls, 1)
		end)
	end)
end)

helpers.describe("wake watcher: stop", function()
	helpers.it("has nothing to stop before the first start", function()
		with_adapter({}, function(adapter, _, log)
			helpers.assert_eq(adapter.new(function() end).stop(), true)
			helpers.assert_eq(#log, 0)
		end)
	end)

	helpers.it("names the refused stop in the log", function()
		with_adapter({ stop = function() return nil end }, function(adapter, _, log)
			local watcher = adapter.new(function() end)
			watcher.start()
			helpers.assert_eq(watcher.stop(), false)
			assert_one_line(log, "could not stop: nil")
		end)
	end)

	helpers.it("keeps the watcher a re-entrant restart created while the old one stopped", function()
		local watcher
		local native = {}
		with_adapter(native, function(adapter, natives)
			watcher = adapter.new(function() end)
			watcher.start()
			native.stop = function(object)
				native.stop = nil
				helpers.assert_eq(watcher.stop(), true)
				helpers.assert_eq(watcher.start(), true)
				return object
			end
			helpers.assert_eq(watcher.stop(), true)
			helpers.assert_eq(#natives, 2)
			helpers.assert_eq(natives[2].stops, 0)
			helpers.assert_eq(watcher.stop(), true)
			helpers.assert_eq(natives[2].stops, 1, "the replacement is still owned, so it can be stopped")
		end)
	end)
end)

helpers.describe("wake watcher: callback failures and revocation", function()
	helpers.it("logs a raising callback and keeps delivering", function()
		with_adapter({}, function(adapter, natives, log)
			local calls = 0
			local watcher = adapter.new(function() calls = calls + 1; error("schedule lost") end)
			watcher.start()
			natives[1].deliver(WAKE)
			assert_one_line(log, "schedule lost")
			natives[1].deliver(WAKE)
			helpers.assert_eq(calls, 2)
			helpers.assert_eq(#log, 2)
		end)
	end)

	helpers.it("delivers nothing once stopped, even when the native stop was refused", function()
		with_adapter({ stop = function() return false end }, function(adapter, natives)
			local calls = 0
			local watcher = adapter.new(function() calls = calls + 1 end)
			watcher.start()
			helpers.assert_eq(watcher.stop(), false)
			natives[1].deliver(WAKE)
			helpers.assert_eq(calls, 0)
			helpers.assert_eq(watcher.start(), false, "a revoked watcher does not claim to run")
		end)
	end)
end)

return true
