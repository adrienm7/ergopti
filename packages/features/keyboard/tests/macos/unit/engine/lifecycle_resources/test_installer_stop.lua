--- tests/unit/keyboard/engine/lifecycle_resources/test_installer_stop.lua

--- ==============================================================================
--- MODULE: Installer Stop Contract
--- DESCRIPTION:
--- Before the bridge pauses or ends, the Karabiner installer, when it is loaded,
--- must prove that it stopped. A request counts only once it was accepted, an
--- answer counts once, and the refusal the user reads names what happened.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

--- Revokes over a lease that is fenced at once: what is told is the installer's.
--- @param engine table
--- @param world table
--- @return any returned
--- @return table record
local function revoke(engine, world)
	world.on["lease.stop"] = function(_, done) done(true, "fenced"); return true end
	local record, callback = fixture.recorder()
	return engine.revoke("quit", callback), record
end

-- { name, installer, told, error lines naming the refusal }.
local ANSWERS = {
	{ "stopped", function(done) done(true, "stopped"); return true end, { { true, "fenced" } } },
	{ "did not stop", function(done) done(false, "download-stuck"); return true end,
		{ { false, "download-stuck" } } },
	{ "stops later", function() return true end, {} },
	{ "refuses", function() return false end, { { false, "stop-rejected" } }, "settlement failed: false" },
	{ "answers something else", function() return 1 end, { { false, "stop-rejected" } }, "settlement failed: 1" },
	{ "raises", function() error("no-task", 0) end, { { false, "stop-raised" } }, "settlement failed: no-task" },
	{ "says stopped, then refuses", function(done) done(true, "stopped"); return false end,
		{ { false, "stop-rejected" } }, "settlement failed: false" },
	{ "names why, then refuses", function(done) done(false, "download-stuck"); return false end,
		{ { false, "download-stuck" } }, "settlement failed: false" },
}





-- =================================
-- =================================
-- ======= 1/ With An Answer =======
-- =================================
-- =================================

helpers.describe("the installer's stop", function()
	helpers.it("counts only when it was accepted, and its refusal is named", function()
		for _, answer in ipairs(ANSWERS) do
			local name, installer, told, failure = table.unpack(answer, 1, 4)
			fixture.with_running(nil, function(engine, world)
				fixture.load_onboarding(world, installer)
				local returned, record = revoke(engine, world)
				helpers.assert_eq(record, told, name)
				helpers.assert_eq(returned, told[1] == nil or told[1][1], name)
				helpers.assert_eq(world.logged("error", "Karabiner lease revocation: onboarding", failure or ""),
					failure and 1 or 0, name)
				helpers.assert_eq(world.logged("warn", ""), 0, name)
			end)
		end
	end)

	helpers.it("counts once: a refused request that completes later changes nothing", function()
		fixture.with_running(nil, function(engine, world)
			local complete
			fixture.load_onboarding(world, function(done) complete = done; return false end)
			world.phase = "active"
			local record, callback = fixture.recorder()
			helpers.assert_eq(engine.pause(callback), false)
			complete(true, "stopped")
			helpers.assert_eq(record, { { false, "onboarding-stop-incomplete" } })
			helpers.assert_eq(world.count("lease.pause"), 0)
			helpers.assert_eq(world.logged("warn", "duplicate onboarding stop"), 1)
		end)
	end)

	helpers.it("counts once: a second completion is reported", function()
		fixture.with_running(nil, function(engine, world)
			fixture.load_onboarding(world, function(done) world.installer_stopped = done; return true end)
			local _, record = revoke(engine, world)
			world.installer_stopped(false, "download-stuck")
			world.installer_stopped(true, "stopped")
			helpers.assert_eq(record, { { false, "download-stuck" } })
			helpers.assert_eq(world.logged("warn", "duplicate onboarding stop"), 1)
		end)
	end)

	helpers.it("is refused by a module without the stop contract", function()
		for _, module in ipairs({ true, {}, { stop = true } }) do
			fixture.with_running(nil, function(engine, world)
				package.loaded["keyboard.engine.runtime.onboarding"] = module
				local returned, record = revoke(engine, world)
				helpers.assert_eq({ returned, record }, { false, { { false, "stop-unavailable" } } })
				world.phase = "idle"
				helpers.assert_eq(engine.teardown_local(), false)
				helpers.assert_eq(world.logged("error", "has no stop contract"), 2)
			end)
		end
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Around The Stop =======
-- ==================================
-- ==================================

helpers.describe("the installer's stop and the first-run timer", function()
	helpers.it("both have to settle", function()
		for _, loaded in ipairs({ false, true }) do
			fixture.with_running(nil, function(engine, world)
				if loaded then fixture.load_onboarding(world) end
				world.answer("timer.cancel", false)
				local returned, record = revoke(engine, world)
				helpers.assert_eq({ returned, record },
					{ false, { { false, "first-run-wizard-stop-incomplete" } } })
				helpers.assert_eq(engine.teardown_local(), false, "nor does the teardown finish without it")
				world.on["timer.cancel"] = nil
				helpers.assert_eq(engine.teardown_local(), true)
			end)
		end
	end)

	helpers.it("needs only the installer's word at the teardown", function()
		for _, case in ipairs({ { function() return true end, true }, { function() return false end, false },
			{ function() return 1 end, false }, { function() error("no-task", 0) end, false } }) do
			fixture.with_running(nil, function(engine, world)
				fixture.load_onboarding(world, case[1])
				helpers.assert_eq(engine.teardown_local(), case[2])
				helpers.assert_eq(world.last("onboarding.stop").n, 0, "the teardown waits for no callback")
				helpers.assert_eq(world.logged("error", "Karabiner local teardown: onboarding"), case[2] and 0 or 1)
			end)
		end
	end)

	helpers.it("contains a pause that raises behind it", function()
		for _, loaded in ipairs({ false, true }) do
			fixture.with_running(nil, function(engine, world)
				if loaded then fixture.load_onboarding(world) end
				local pause = engine.pause
				engine.pause = function() error("pause-lost", 0) end
				helpers.assert_eq(pause(), false)
				helpers.assert_eq(world.logged("error", "onboarding stop callback failed", "pause-lost"), 1)
			end)
		end
	end)
end)
