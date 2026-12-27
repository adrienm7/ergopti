--- tests/unit/keyboard/engine/lifecycle_resources/test_pause.lua

--- ==============================================================================
--- MODULE: Remap Bridge Pause
--- DESCRIPTION:
--- « pause = tout éteint »: a pause is acknowledged only once no Ergopti rule can
--- fire. Rules that cannot fire already make it succeed at once, a fence in
--- flight is joined, a live lease is asked to pause; every other outcome is told.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

local LABEL = "pause"

--- Runs one pause over a lease phase and returns its result and record.
--- @param engine table
--- @param world table
--- @param phase string
--- @return any returned
--- @return table record
local function pause_from(engine, world, phase)
	world.phase = phase
	local record, callback = fixture.faulty_caller()
	return engine.pause(callback), record
end





-- ===================================
-- ===================================
-- ======= 1/ Nothing To Pause =======
-- ===================================
-- ===================================

helpers.describe("a pause with nothing to pause", function()
	helpers.it("is refused before initialization and while the integration is off", function()
		for _, initialized in ipairs({ false, true }) do
			fixture.with_bridge(function(world) world.settings.enabled = false end, function(engine, world)
				if initialized then world.boot() end
				local returned, record = pause_from(engine, world, "active")
				helpers.assert_eq(returned, false)
				fixture.assert_told(world, LABEL, record, { { false, "integration-disabled" } })
				helpers.assert_eq(world.count("lease.pause") + world.count("lease.stop"), 0)
			end)
		end
	end)

	helpers.it("succeeds at once when no generation can emit a rule", function()
		for _, phase in ipairs({ "failed", "idle", "prepared" }) do
			fixture.with_running(nil, function(engine, world)
				fixture.retain_layout(world)
				local returned, record = pause_from(engine, world, phase)
				helpers.assert_eq(returned, true, phase)
				fixture.assert_told(world, LABEL, record, { { true, "already-fail-closed" } }, phase)
				helpers.assert_eq(world.count("lease.pause") + world.count("lease.stop"), 0, phase)
				helpers.assert_eq(#world.layout_timers, 2, "the retained layout change goes on")
			end)
		end
	end)

	helpers.it("asks the controller when the phase cannot be read, whatever the error says", function()
		for _, detail in ipairs({ "idle", "prepared", "stopping", "fencing" }) do
			fixture.with_running(nil, function(engine, world)
				world.raise("lease.status", detail)
				local returned, record = pause_from(engine, world, "active")
				helpers.assert_eq(returned, true)
				helpers.assert_eq(record, {}, "an unreadable phase proves nothing: " .. detail)
				helpers.assert_eq({ world.count("lease.pause"), world.count("lease.stop") }, { 1, 0 }, detail)
			end)
		end
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ A Live Lease =======
-- ===============================
-- ===============================

-- { name, controller, returned, told, error line naming the failure }.
local PAUSE_ANSWERS = {
	{ "acknowledged", function(done) done(true, "paused"); return true end, true, { { true, "paused" } } },
	{ "refused by the variable", function(done) done(false, "cli-failed"); return true end, true,
		{ { false, "cli-failed" } }, "variable update failed: cli-failed" },
	{ "accepted for later", function() return true end, true, {} },
	{ "raised", function() error("transport-lost", 0) end, false, { { false, "request-raised" } }, "raised: transport-lost" },
	{ "rejected", function() return false end, false, { { false, "request-rejected" } }, "could not be requested" },
	{ "ambiguously accepted", function() return 1 end, false, { { false, "request-rejected" } }, "could not be requested" },
	{ "answered, then rejected", function(done) done(true, "paused"); return false end, false,
		{ { true, "paused" } }, "could not be requested" },
	{ "answered, then raised", function(done) done(true, "paused"); error("transport-lost", 0) end, false,
		{ { true, "paused" } }, "raised: transport-lost" },
}

helpers.describe("a pause of a live lease", function()
	helpers.it("answers once, whatever the controller does", function()
		for _, answer in ipairs(PAUSE_ANSWERS) do
			local name, controller, returned, told, failure = table.unpack(answer, 1, 5)
			fixture.with_running(nil, function(engine, world)
				fixture.retain_layout(world)
				world.on["lease.pause"] = controller
				local result, record = pause_from(engine, world, "active")
				helpers.assert_eq(result, returned, name)
				fixture.assert_told(world, LABEL, record, told, name)
				if failure then
					helpers.assert_eq(world.logged("error", failure), 1, name)
					helpers.assert_eq(world.logged("error", "request raised"), failure:find("^raised") and 1 or 0, name)
				else
					helpers.assert_eq(fixture.refusals(world), 0, name)
				end
				helpers.assert_eq(#world.layout_timers, #told + 1, name .. ": a settled pause lets the layout go on")
			end)
		end
	end)

	helpers.it("stays refused when the controller answers something else than true", function()
		fixture.with_running(nil, function(engine, world)
			world.on["lease.pause"] = function(done) done(1, "odd"); return true end
			local _, record = pause_from(engine, world, "active")
			fixture.assert_told(world, LABEL, record, { { false, "odd" } })
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ A Fence In Flight =======
-- ====================================
-- ====================================

local JOIN_ANSWERS = {
	{ "fenced at once", function(done) done(true, "stopped"); return true end, true,
		{ { true, "already-fail-closed" } } },
	{ "not proven", function(done) done(false, "fence-lost"); return true end, true,
		{ { false, "fence-lost" } }, "could not prove the in-flight fence: fence-lost" },
	{ "accepted for later", function() return true end, true, {} },
	{ "raised", function() error("transport-lost", 0) end, false, { { false, "fence-join-raised" } },
		"join raised: transport-lost" },
	{ "fenced, then raised", function(done) done(true, "stopped"); error("transport-lost", 0) end, false,
		{ { true, "already-fail-closed" } }, "join raised: transport-lost" },
	{ "rejected", function() return false end, false, { { false, "fence-join-rejected" } }, "join was rejected" },
	{ "ambiguously accepted", function() return 1 end, false, { { false, "fence-join-rejected" } }, "join was rejected" },
	{ "fenced, then rejected", function(done) done(true, "stopped"); return false end, false,
		{ { true, "already-fail-closed" } }, "join was rejected" },
}

helpers.describe("a pause while a fence is in flight", function()
	helpers.it("joins the fence and answers once with its outcome", function()
		for index, answer in ipairs(JOIN_ANSWERS) do
			local name, controller, returned, told, failure = table.unpack(answer, 1, 5)
			fixture.with_running(nil, function(engine, world)
				fixture.retain_layout(world)
				world.on["lease.stop"] = function(_, done) return controller(done) end
				local result, record = pause_from(engine, world, index % 2 == 0 and "stopping" or "fencing")
				helpers.assert_eq(result, returned, name)
				helpers.assert_eq(world.last("lease.stop")[1], "script_pause_joined_fence")
				helpers.assert_eq(world.count("lease.pause"), 0, name)
				fixture.assert_told(world, LABEL, record, told, name)
				if failure then
					helpers.assert_true(world.logged("error", failure) > 0, name .. " must be explained")
				else
					helpers.assert_eq(fixture.refusals(world), 0, name)
				end
				helpers.assert_eq(world.logged("warn", "Duplicate"), 0, name)
				helpers.assert_eq(#world.layout_timers, #told + 1, name)
			end)
		end
	end)

	helpers.it("answers a late fence once, and cancels the recovery the loss armed meanwhile", function()
		for _, fenced in ipairs({ true, 1 }) do
			fixture.with_running(nil, function(engine, world)
				local _, record = pause_from(engine, world, "stopping")
				local recovery = fixture.lose_lease(world)
				local settle = world.last("lease.stop")[2]
				settle(fenced, "stopped")
				settle(false, "late")
				fixture.assert_told(world, LABEL, record,
					{ { fenced == true, fenced == true and "already-fail-closed" or "stopped" } })
				helpers.assert_eq(world.logged("warn", "Duplicate joined-fence"), 1)
				helpers.assert_eq(recovery.running, fenced ~= true, "only a proven pause cancels the recovery")
				helpers.assert_eq(world.logged("debug", "auto-recovery (script-pause-committed-after-fence)"),
					fenced == true and 1 or 0)
			end)
		end
	end)
end)





-- ===============================================
-- ===============================================
-- ======= 4/ The Installer Behind A Pause =======
-- ===============================================
-- ===============================================

helpers.describe("a pause while the installer runs", function()
	helpers.it("waits for the installer to stop, then pauses", function()
		for _, stopped in ipairs({ true, false }) do
			for _, moment in ipairs({ "at once", "later" }) do
				fixture.with_running(nil, function(engine, world)
					fixture.load_onboarding(world, function(done)
						world.installer_stopped = done
						if moment == "at once" then done(stopped, "installer") end
						return true
					end)
					local returned, record = pause_from(engine, world, "active")
					if moment == "later" then
						helpers.assert_eq({ returned, #record, world.count("lease.pause") }, { true, 0, 0 },
							"accepted, not paused yet")
						world.installer_stopped(stopped, "installer")
					else
						helpers.assert_eq(returned, stopped)
					end
					helpers.assert_eq(world.count("lease.pause"), stopped and 1 or 0)
					fixture.assert_told(world, LABEL, record,
						stopped and {} or { { false, "onboarding-stop-incomplete" } })
				end)
			end
		end
	end)

	helpers.it("names itself when the installer cannot be stopped", function()
		fixture.with_running(nil, function(engine, world)
			package.loaded["keyboard.engine.runtime.onboarding"] = {}
			local returned, record = pause_from(engine, world, "active")
			helpers.assert_eq(returned, false)
			fixture.assert_told(world, LABEL, record, { { false, "onboarding-stop-incomplete" } })
			helpers.assert_eq(world.logged("error", "Karabiner pause: loaded onboarding module"), 1)
		end)
	end)
end)
