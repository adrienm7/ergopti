--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_copy_retry.lua

--- ==============================================================================
--- MODULE: The Safety Copy's Owed Refresh Is Tried Again
--- DESCRIPTION:
--- With the metrics off, only one timer follows the refresh a purge still owes:
--- lost or doubled, the copy keeps the erased text or is written over by two
--- tries. What cannot be told or tried leaves its reason in the user's log.
--- ==============================================================================

local helpers = require("tests.helpers")

local SLOTS = { "metrics.engine.journal.purge_copy", "core.logger.engine.logger", "core.events.timer_scheduler" }
local PATHS = { data_sql_path = "/metrics/by_device/mine/data.sql", sqlite_path = "/cache/mine.sqlite" }

--- Runs a case over recorded timers, errors and safety copy calls.
--- @param body function fn(copy, world); world = { armed, canceled, errors, tries,
---   caches, owed = number of tries still needed, refuse_timer }
local function with_copy(body)
	helpers.with_fresh_modules(SLOTS, function()
		local world = { armed = {}, canceled = {}, errors = {}, tries = 0, caches = {}, owed = 0 }
		local logger = helpers.make_logger_stub()
		logger.error = function(source, message) world.errors[#world.errors + 1] = source .. ": " .. message end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			after = function(delay, fire)
				local handle = { delay = delay, fire = fire }
				world.armed[#world.armed + 1] = handle
				return handle, not world.refuse_timer
			end,
			cancel = function(handle) world.canceled[#world.canceled + 1] = handle return true end,
		}
		local copy = require("metrics.engine.journal.purge_copy")
		copy.attach(function() return {
			purged = function(device) world.told = device return world.recorded end,
			owes_refresh = function() return world.owed > 0 end,
			retry_refresh = function() world.tries, world.owed = world.tries + 1, world.owed - 1 end,
			set_closed_cache = function(path) world.caches[#world.caches + 1] = path end,
		} end)
		body(copy, world)
	end)
end

local function paths() return PATHS end

local function same(a, b) helpers.assert_true(rawequal(a, b), "another timer") end

helpers.describe("the refresh a purge owes the safety copy", function()
	helpers.it("is tried at once, then after a pause, until it is made", function()
		with_copy(function(copy, world)
			world.owed = 2
			copy.follow(paths)
			helpers.assert_eq({ world.tries, #world.armed, world.caches }, { 1, 1, { PATHS.sqlite_path } })
			helpers.assert_true(world.armed[1].delay > 0, "the next try waits")
			world.armed[1].fire()
			helpers.assert_eq({ world.tries, #world.armed }, { 2, 1 }, "nothing is owed any more")
		end)
	end)

	helpers.it("starts no timer and asks no path when nothing is owed", function()
		with_copy(function(copy, world)
			copy.follow(function() error("the paths were asked") end)
			helpers.assert_eq({ world.tries, #world.armed, world.errors }, { 0, 0, {} })
		end)
	end)

	helpers.it("waits for the next start, silently, when this Mac has no history file", function()
		with_copy(function(copy, world)
			world.owed = 1
			copy.follow(function() return nil end)
			helpers.assert_eq({ world.tries, #world.armed, world.errors }, { 0, 0, {} })
		end)
	end)

	helpers.it("keeps one timer when it is followed twice", function()
		with_copy(function(copy, world)
			world.owed = 5
			copy.follow(paths)
			copy.follow(paths)
			helpers.assert_eq({ #world.armed, #world.canceled }, { 2, 1 })
			same(world.canceled[1], world.armed[1])
		end)
	end)

	helpers.it("is no longer followed once the engine takes over", function()
		with_copy(function(copy, world)
			world.owed = 5
			copy.follow(paths)
			copy.stop()
			copy.stop()
			helpers.assert_eq(#world.canceled, 1, "its only timer is canceled once")
			same(world.canceled[1], world.armed[1])
		end)
	end)

	helpers.it("gives back a timer that did not start, and holds none", function()
		with_copy(function(copy, world)
			world.owed, world.refuse_timer = 5, true
			copy.follow(paths)
			helpers.assert_eq(#world.canceled, 1)
			same(world.canceled[1], world.armed[1])
			copy.stop()
			helpers.assert_eq(#world.canceled, 1, "nothing was left to cancel")
		end)
	end)

	helpers.it("says in the log that a try failed, and arms nothing", function()
		with_copy(function(copy, world)
			world.owed = 1
			copy.follow(function() error("unreadable device") end)
			helpers.assert_eq({ #world.errors, #world.armed }, { 1, 0 })
			helpers.assert_true(world.errors[1]:find("^keystats%.purge_copy: .*next start retries") ~= nil, world.errors[1])
			helpers.assert_true(world.errors[1]:find("unreadable device", 1, true) == nil, "the message may quote a path")
		end)
	end)
end)

helpers.describe("telling the safety copy of a purge", function()
	helpers.it("names this device and is recorded only when the copy says so", function()
		with_copy(function(copy, world)
			world.recorded = true
			helpers.assert_eq({ copy.tell(PATHS), world.told, world.errors }, { true, "mine", {} })
			for _, answer in ipairs({ false, "yes" }) do
				world.recorded, world.errors = answer, {}
				helpers.assert_eq({ copy.tell(PATHS), #world.errors }, { false, 1 })
				helpers.assert_true(world.errors[1]:find("could not be recorded", 1, true) ~= nil, world.errors[1])
			end
		end)
	end)
end)
