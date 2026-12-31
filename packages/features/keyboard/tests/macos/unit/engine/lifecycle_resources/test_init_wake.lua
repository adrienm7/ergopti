--- tests/unit/keyboard/engine/lifecycle_resources/test_init_wake.lua

--- ==============================================================================
--- MODULE: Remap Bridge Wake Watcher
--- DESCRIPTION:
--- A Mac that wakes may have lost its lease and changed its layout while it
--- slept. A wake renews the lease, recovers one that is gone and resolves the
--- layout again; a Mac without the watcher starts all the same and says so.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

local WAKE = fixture.WAKE

--- What one wake did.
--- @param world table
--- @return table effects { refreshes, layout_timers }
local function effects(world)
	return { world.count("lease.refresh_liveness"), #world.layout_timers }
end





-- ===============================
-- ===============================
-- ======= 1/ A Wake Event =======
-- ===============================
-- ===============================

helpers.describe("a wake from sleep", function()
	helpers.it("renews the lease and resolves the layout again, on a wake or an unlock only", function()
		for event, expected in pairs({ [WAKE.did_wake] = 1, [WAKE.did_unlock] = 1, [WAKE.will_sleep] = 0 }) do
			fixture.with_running(nil, function(_, world)
				world.wake(event)
				helpers.assert_eq(effects(world), { expected, expected }, "event " .. event)
				helpers.assert_eq(world.logged("warn", "Wake") + world.logged("error", ""), 0)
			end)
		end
	end)

	helpers.it("lets go of the home row at a lock or a sleep only, while the integration is on", function()
		for event, expected in pairs({ [WAKE.did_lock] = 6, [WAKE.will_sleep] = 6, [WAKE.did_wake] = 0, [WAKE.did_unlock] = 0 }) do
			for _, enabled in ipairs({ true, false }) do
				fixture.with_running(function(world)
					world.settings.enabled, world.settings.home_row = enabled, { enabled = true }
				end, function(_, world)
					local before = world.count("ke_variables.set")
					world.wake(event)
					helpers.assert_eq(world.count("ke_variables.set") - before, enabled and expected or 0, "event " .. event)
				end)
			end
		end
	end)

	helpers.it("holds a regeneration back until the layout settles", function()
		fixture.with_running(nil, function(engine, world)
			world.wake(WAKE.did_wake)
			local record, callback = fixture.recorder()
			helpers.assert_eq(engine.regenerate(callback), true)
			helpers.assert_eq(world.count("generator.build_karabiner_json"), 0)
			world.layout_timers[1].callback()
			helpers.assert_eq(world.count("generator.build_karabiner_json"), 1)
			helpers.assert_eq(record, { { true, "resumed" } })
		end)
	end)

	helpers.it("names itself when the layout work cannot be scheduled", function()
		fixture.with_running(nil, function(_, world)
			world.raise("layout_timer.after", "no-timer")
			world.wake(WAKE.did_wake)
			helpers.assert_true(world.logged("error", "Could not schedule Wake layout refresh") > 0)
		end)
	end)

	helpers.it("asks for no lease while the integration is off", function()
		fixture.with_running(function(world) world.settings.enabled = false end, function(_, world)
			world.wake(WAKE.did_wake)
			helpers.assert_eq(effects(world), { 0, 1 })
		end)
	end)
end)

helpers.describe("the lease and the lifecycle at a wake", function()
	helpers.it("recovers a lease that is gone, and only that one", function()
		local cases = {
			{ "renewed", { true }, false, 0 },
			{ "renewed with a detail", { true, "no-live-generation" }, false, 0 },
			{ "gone", { false, "no-live-generation" }, true, 0 },
			{ "busy", { false, "transport-busy" }, false, 1 },
			{ "no answer", { nil }, false, 1 },
			{ "raised", nil, false, 1 },
		}
		for _, case in ipairs(cases) do
			fixture.with_running(nil, function(_, world)
				if case[2] then
					world.answer("lease.refresh_liveness", case[2][1], case[2][2])
				else
					world.raise("lease.refresh_liveness", "transport-raised")
				end
				world.wake(WAKE.did_wake)
				helpers.assert_eq(world.logged("warn", "could not renew"), case[4], case[1])
				helpers.assert_eq(world.logged("error", "Wake exact-lease liveness refresh failed", "transport-raised"),
					case[2] and 0 or 1, case[1])
				helpers.assert_eq(#world.layout_timers, 1, "the layout is resolved whatever the lease answers")
				-- The recovery waits for the layout, then deploys a new generation.
				local armed = #world.timers
				world.layout_timers[1].callback()
				helpers.assert_eq(#world.timers - armed, case[3] and 1 or 0, case[1])
			end)
		end
	end)

	helpers.it("stops at once when the bridge is revoked during the renewal", function()
		fixture.with_running(nil, function(engine, world)
			world.on["lease.refresh_liveness"] = function() engine.revoke("quit"); return true end
			world.wake(WAKE.did_wake)
			helpers.assert_eq(effects(world), { 1, 0 })
			world.wake(WAKE.did_wake)
			helpers.assert_eq(effects(world), { 1, 0 }, "a revoked bridge answers no wake")
		end)
	end)

	helpers.it("lets no error reach Hammerspoon", function()
		fixture.with_running(nil, function(_, world)
			local watcher_class = package.loaded["hs.caffeinate.watcher"]
			watcher_class.systemDidWake = nil
			setmetatable(watcher_class, { __index = function() error("constant unavailable", 0) end })
			world.wake(WAKE.did_wake)
			helpers.assert_eq(world.logged("error", "Wake callback failed", "constant unavailable"), 1)
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ The Watcher =======
-- ==============================
-- ==============================

--- Runs one behavior over a native userdata watcher, as Hammerspoon's are.
--- @param world table
local function native_watcher(world)
	local handle = debug.upvalueid(native_watcher, 1)
	debug.setmetatable(handle, { __index = { start = world.port("wake.start", handle),
		stop = world.port("wake.stop", handle) } })
	world.on["wake.new"] = function(callback) world.wake = callback; return handle end
end

helpers.describe("the wake watcher", function()
	helpers.it("accepts a native watcher and a start that answers true", function()
		for _, prepare in ipairs({ native_watcher, function(world) world.answer("wake.start", true) end }) do
			local ok, failure = pcall(fixture.with_running, prepare, function(engine, world)
				helpers.assert_eq(world.logged("error", ""), 0)
				world.wake(WAKE.did_wake)
				helpers.assert_eq(effects(world), { 1, 1 })
				helpers.assert_eq(engine.teardown_local(), true)
				helpers.assert_eq(world.count("wake.stop"), 1, "the same watcher is released")
			end)
			debug.setmetatable(debug.upvalueid(native_watcher, 1), nil)
			helpers.assert_true(ok, tostring(failure))
		end
	end)

	helpers.it("ignores a wake delivered before the watcher is committed", function()
		for _, moment in ipairs({ "wake.new", "wake.start" }) do
			fixture.with_running(function(world)
				local class = package.loaded["hs.caffeinate.watcher"]
				local native_new = class.new
				class.new = function(callback)
					local watcher = native_new(callback)
					if moment == "wake.new" then callback(WAKE.did_wake) end
					return watcher
				end
				if moment == "wake.start" then
					world.on["wake.start"] = function() world.wake(WAKE.did_wake); return world.wake_watcher end
				end
			end, function(_, world) helpers.assert_eq(effects(world), { 0, 0 }, moment) end)
		end
	end)

	helpers.it("is optional: the bridge starts without it and says the layout may go stale", function()
		local classes = {
			{ "missing", function() error("module not found", 0) end },
			{ "not a table", function() return 5 end },
			{ "without a constructor", function() return {} end },
		}
		for _, case in ipairs(classes) do
			local preload = package.preload["hs.caffeinate.watcher"]
			fixture.with_running(function()
				package.loaded["hs.caffeinate.watcher"] = nil
				package.preload["hs.caffeinate.watcher"] = case[2]
			end, function(_, world)
				package.preload["hs.caffeinate.watcher"] = preload
				helpers.assert_eq(world.logged("warn", "hs.caffeinate.watcher unavailable"), 1, case[1])
				helpers.assert_eq(world.logged("error", ""), 0, case[1])
			end)
		end
	end)

	helpers.it("explains a watcher that cannot be built", function()
		local answers = { function() error("no watcher", 0) end, function() return 5 end, function() return {} end }
		for index, answer in ipairs(answers) do
			fixture.with_running(function(world) world.on["wake.new"] = answer end, function(_, world)
				helpers.assert_eq(world.logged("error", "Wake watcher construction failed"), 1, "answer " .. index)
				helpers.assert_eq(world.logged("error", ""), 1, "answer " .. index)
			end)
		end
	end)

	helpers.it("releases a watcher that did not start, and keeps one that will not stop", function()
		local starts = { function() error("no start", 0) end, function() return nil end, function() return false end }
		for _, start in ipairs(starts) do
			for _, stops in ipairs({ true, false }) do
				fixture.with_running(function(world)
					world.on["wake.start"] = start
					world.on["wake.stop"] = function() return stops end
				end, function(_, world)
					helpers.assert_eq(world.logged("error", "Wake watcher start failed"), 1)
					helpers.assert_eq(world.count("wake.stop"), 1, "the refused watcher is stopped at once")
					helpers.assert_eq(world.logged("error", "Failed wake watcher rollback stop failed"), stops and 0 or 1)
					world.wake(WAKE.did_wake)
					helpers.assert_eq(effects(world), { 0, 0 }, "a refused watcher acts on nothing")
				end)
			end
		end
	end)
end)
