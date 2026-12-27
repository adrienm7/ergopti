--- tests/unit/keyboard/engine/lifecycle_resources/test_stop_lease.lua

--- ==============================================================================
--- MODULE: Explicit Lease Stop
--- DESCRIPTION:
--- The menu's Stop answers its caller once, whatever the lease controller does,
--- and it is the user's newest intent: nothing that was waiting to deploy or to
--- recover may bring the rules back behind it.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

local LABEL = "stop lease"

-- What the controller does with the request, and what must come of it:
-- { name, controller, returned, told, error line naming the failure }.
local ANSWERS = {
	{ "settled at once", function(done) done(true, "stopped"); return true end, true, { { true, "stopped" } } },
	{ "failed at once", function(done) done(false, "fence-lost"); return true end, false,
		{ { false, "fence-lost" } }, "stop failed: fence-lost" },
	{ "an ambiguous settlement", function(done) done(1, "odd"); return true end, false,
		{ { false, "odd" } }, "stop failed: odd" },
	{ "accepted for later", function() return true end, true, {} },
	{ "raised", function() error("transport-lost", 0) end, false, { { false, "stop-raised" } }, "transport-lost" },
	{ "settled, then raised", function(done) done(true, "stopped"); error("transport-lost", 0) end, false,
		{ { true, "stopped" } }, "transport-lost" },
	{ "rejected", function() return false end, false, { { false, "stop-rejected" } }, "request was rejected" },
	{ "ambiguously accepted", function() return 1 end, false, { { false, "stop-rejected" } }, "request was rejected" },
	{ "settled, then rejected", function(done) done(true, "stopped"); return false end, false,
		{ { true, "stopped" } }, "request was rejected" },
}





-- =============================
-- =============================
-- ======= 1/ The Answer =======
-- =============================
-- =============================

helpers.describe("the explicit lease stop answers its caller", function()
	helpers.it("before the bridge is initialized", function()
		fixture.with_bridge(nil, function(engine, world)
			local record, callback = fixture.faulty_caller()
			helpers.assert_eq(engine.stop_lease(callback), false)
			fixture.assert_told(world, LABEL, record, { { false, "not-initialized" } })
			helpers.assert_eq(world.logged("error", "'stop_lease' called before"), 1)
			helpers.assert_eq(world.count("lease.stop"), 0)
		end)
	end)

	helpers.it("once, whatever the controller does", function()
		for _, answer in ipairs(ANSWERS) do
			local name, controller, returned, told, failure = table.unpack(answer, 1, 5)
			fixture.with_running(nil, function(engine, world)
				world.on["lease.stop"] = function(_, done) return controller(done) end
				local record, callback = fixture.faulty_caller()
				helpers.assert_eq(engine.stop_lease(callback), returned, name)
				helpers.assert_eq(world.last("lease.stop")[1], "menu_stop")
				fixture.assert_told(world, LABEL, record, told, name)
				if failure then
					helpers.assert_true(world.logged("error", failure) > 0, name .. " must be explained")
				else
					helpers.assert_eq(fixture.refusals(world), 0, name)
				end
				helpers.assert_eq(world.logged("warn", "Duplicate"), 0, name)
			end)
		end
	end)

	helpers.it("later, and only the first time", function()
		fixture.with_running(nil, function(engine, world)
			local record, callback = fixture.faulty_caller()
			helpers.assert_eq(engine.stop_lease(callback), true)
			local settle = world.last("lease.stop")[2]
			settle(true, "stopped")
			settle(false, "late")
			fixture.assert_told(world, LABEL, record, { { true, "stopped" } })
			helpers.assert_eq(world.logged("warn", "Duplicate explicit"), 1)
			helpers.assert_eq(engine.stop_lease(), true, "a caller may ask without a callback")
			world.last("lease.stop")[2](true, "stopped")
			helpers.assert_eq(fixture.refusals(world), 0)
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ The Newest Intent =======
-- ====================================
-- ====================================

helpers.describe("the explicit lease stop is the user's newest intent", function()
	helpers.it("lets a retained layout change go on once it settles", function()
		fixture.with_running(nil, function(engine, world)
			fixture.retain_layout(world)
			engine.stop_lease()
			helpers.assert_eq(#world.layout_timers, 1, "the stop is still running")
			world.last("lease.stop")[2](true, "stopped")
			helpers.assert_eq(#world.layout_timers, 2)
		end)
	end)

	helpers.it("keeps a fence that ends after it from bringing the rules back", function()
		for _, stopped in ipairs({ false, true }) do
			fixture.with_running(nil, function(engine, world)
				world.phase = "active"
				world.answer("generator.merge_and_deploy_config", false, "disk-full")
				helpers.assert_eq(engine.regenerate(), false)
				helpers.assert_eq(world.last("lease.stop_exact")[2], "deploy_publication_ambiguous")
				if stopped then engine.stop_lease() end
				local armed = #world.timers
				world.phase = "idle"
				world.last("lease.stop_exact")[3](true, "stopped")
				helpers.assert_eq(#world.timers - armed, stopped and 0 or 1)
			end)
		end
	end)
end)
