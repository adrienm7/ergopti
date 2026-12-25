--- tests/unit/core/lifecycle/engine/reload/test_guard_ownership.lua

--- ==============================================================================
--- MODULE: Reload Guard Ownership
--- DESCRIPTION:
--- Pins which sentinel the shutdown handler may read as its own reload: the two
--- ends of its lifetime, the keys it lives under, and every way storage or the
--- clock can answer something else.
---
--- FEATURES & RATIONALE:
--- 1. A quit read as a reload leaves the Karabiner bridge remapping after
---    Hammerspoon is gone; a reload read as a quit kills it for nothing.
--- 2. The keys outlive the Lua state: the next boot, possibly of another version,
---    reads them.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.reload.guard"
local STORAGE, TIMER = "core.fs.adapters.storage", "core.events.timer_scheduler"
local LOGGER = "core.logger.engine.logger"
local SENTINEL, STARTED = "reload_in_progress", "reload_started_epoch_ms"
local SECOND_NS = 1000000000

--- Runs a case over a guard whose store, clocks and log the case owns.
--- @param callback function Receives (guard, world).
local function with_guard(callback)
	helpers.with_fresh_modules({ MODULE, STORAGE, TIMER, LOGGER }, function()
		local world = { store = {}, tick = 5 * SECOND_NS, wall = 1000, log = {} }
		local logger = helpers.make_logger_stub()
		logger.debug = function(module, message) world.log[#world.log + 1] = module .. ": " .. message end
		package.loaded[LOGGER] = logger
		package.loaded[STORAGE] = {
			get = function(key, default)
				if world.store[key] == nil then return default end
				return world.store[key]
			end,
			set = function(key, value)
				if world.refuse_set then return false end
				world.store[key] = value
				return true
			end,
			delete = function(key)
				if world.refuse_delete then return false end
				world.store[key] = nil
				return true
			end,
		}
		package.loaded[TIMER] = { now_ns = function() return world.tick end }
		local guard = require(MODULE)
		local original = os.time
		os.time = function() return world.wall end
		local ok, err = xpcall(callback, debug.traceback, guard, world)
		os.time = original
		if not ok then error(err, 0) end
	end)
end

helpers.describe("reload guard: the sentinel's lifetime", function()
	for _, case in ipairs({
		{ "at once", 0, true },
		{ "a nanosecond before 60 s", 60 * SECOND_NS - 1, true },
		{ "at 60 s", 60 * SECOND_NS, true },
		{ "just after 60 s", 60 * SECOND_NS + 1, false },
		{ "before it was marked", -1, false },
		{ "half a second before it was marked", -SECOND_NS // 2, false },
	}) do
		helpers.it("reads " .. tostring(case[3]) .. " " .. case[1], function()
			with_guard(function(guard, world)
				guard.mark_reload()
				helpers.assert_eq(world.store, { [SENTINEL] = 1000 })
				world.tick = world.tick + case[2]
				helpers.assert_eq(guard.is_reloading(), case[3])
			end)
		end)
	end
end)

helpers.describe("reload guard: foreign and unreadable state", function()
	helpers.it("owns nothing once another writer replaced or restored the sentinel", function()
		with_guard(function(guard, world)
			world.store[SENTINEL] = 1000
			helpers.assert_eq(guard.is_reloading(), false, "a sentinel of an earlier session")
			guard.mark_reload()
			world.store[SENTINEL] = 1001
			helpers.assert_eq(guard.is_reloading(), false, "a value this session did not write")
			guard.mark_reload()
			guard.clear()
			helpers.assert_nil(world.store[SENTINEL])
			world.store[SENTINEL] = 1000
			helpers.assert_eq(guard.is_reloading(), false, "a cleared mark does not come back with its value")
		end)
	end)

	helpers.it("forgets the previous mark when the new one cannot be stored", function()
		with_guard(function(guard, world)
			guard.mark_reload()
			world.refuse_set = true
			guard.mark_reload()
			helpers.assert_eq(world.store[SENTINEL], 1000)
			helpers.assert_eq(guard.is_reloading(), false)
		end)
	end)

	helpers.it("is no reload without a readable clock, at the mark or at the question", function()
		with_guard(function(guard, world)
			local tick = world.tick
			guard.mark_reload()
			world.tick = nil
			helpers.assert_eq(guard.is_reloading(), false)
			guard.mark_reload()
			world.tick = tick
			helpers.assert_eq(guard.is_reloading(), false)
		end)
	end)

	helpers.it("records its mark and its clearing, and stays silent when told to", function()
		with_guard(function(guard, world)
			guard.mark_reload()
			helpers.assert_eq(world.log, { "reload_guard: Reload sentinel set." })
			guard.clear()
			helpers.assert_eq(world.log[2], "reload_guard: Reload sentinel cleared.")
			guard.mark_reload()
			guard.clear_silent()
			helpers.assert_eq(#world.log, 3)
			helpers.assert_eq(guard.is_reloading(), false)
		end)
	end)
end)

helpers.describe("reload guard: the reload's start", function()
	helpers.it("hands the next boot the smallest positive time, once, under its own key", function()
		with_guard(function(guard, world)
			guard.mark_started(1)
			helpers.assert_eq(world.store, { [STARTED] = 1 })
			helpers.assert_eq(guard.take_started(), 1)
			helpers.assert_eq(world.store, {})
			world.store[STARTED] = "yesterday"
			helpers.assert_nil(guard.take_started())
			helpers.assert_eq(world.store, {}, "an unreadable start is removed too")
		end)
	end)

	helpers.it("blames the caller for a start that is no positive time", function()
		with_guard(function(guard, world)
			for _, value in ipairs({ 0, -1, "1" }) do
				local ok, err = pcall(function()
					guard.mark_started(value)
					return true
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "test_guard_ownership.lua:")
				helpers.assert_contains(err, "epoch_ms must be positive")
			end
			helpers.assert_eq(world.store, {})
		end)
	end)
end)

return true
