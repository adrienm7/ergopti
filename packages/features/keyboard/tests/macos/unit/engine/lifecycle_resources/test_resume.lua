--- tests/unit/keyboard/engine/lifecycle_resources/test_resume.lua

--- ==============================================================================
--- MODULE: Remap Bridge Resume
--- DESCRIPTION:
--- A resume rebuilds the rules while the lease is still paused, and answers once
--- they are live. When no lease was live, no rule can fire, so the script resumes
--- even if none can be provisioned, unless a newer intent overtook the resume.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

local LABEL = "resume"

--- Resumes over a regeneration that answers one outcome.
--- @param engine table
--- @param world table
--- @param phase string Lease phase at the request.
--- @param regeneration function Stands in for M.regenerate: fn(done) -> accepted.
--- @return any returned
--- @return table record
local function resume_over(engine, world, phase, regeneration)
	world.phase = phase
	engine.regenerate = regeneration
	local record, callback = fixture.faulty_caller()
	return engine.resume(callback), record
end





-- ===========================
-- ===========================
-- ======= 1/ A Resume =======
-- ===========================
-- ===========================

helpers.describe("a resume of the remap bridge", function()
	helpers.it("rebuilds the rules while the script is paused, then activates them", function()
		fixture.with_running(nil, function(engine, world)
			world.script_paused, world.phase = true, "paused"
			local record, callback = fixture.faulty_caller()
			helpers.assert_eq(engine.resume(callback), true)
			fixture.assert_told(world, LABEL, record, { { true, "resumed" } })
			helpers.assert_eq(world.count("generator.merge_and_deploy_config"), 1)
			helpers.assert_eq({ world.count("lease.resume"), world.count("lease.resume_prepared") }, { 1, 0 })
			helpers.assert_eq(fixture.refusals(world), 0)
		end)
	end)

	helpers.it("has no input consumer to release before the first activation", function()
		fixture.with_running(nil, function(engine, world)
			fixture.activate(engine, world)
			helpers.assert_eq(world.count("watchers.stop_gesture_watcher"), 0)
			helpers.assert_eq(world.count("registrar.unbind"), 0)
		end)
	end)

	helpers.it("is refused before initialization and while the integration is off", function()
		for _, initialized in ipairs({ false, true }) do
			fixture.with_bridge(function(world) world.settings.enabled = false end, function(engine, world)
				if initialized then world.boot() end
				local record, callback = fixture.faulty_caller()
				helpers.assert_eq(engine.resume(callback), false)
				fixture.assert_told(world, LABEL, record, { { false, "integration-disabled" } })
			end)
		end
	end)

	helpers.it("is refused while the integration is being turned off", function()
		fixture.with_running(nil, function(engine, world)
			world.phase = "active"
			helpers.assert_eq(engine.set_enabled(false), true)
			local record, callback = fixture.faulty_caller()
			helpers.assert_eq(engine.resume(callback), false)
			fixture.assert_told(world, LABEL, record, { { false, "disable-in-progress" } })
			helpers.assert_eq(world.logged("start", "Resuming"), 0)
		end)
	end)

	helpers.it("takes over from an automatic recovery", function()
		fixture.with_running(nil, function(engine, world)
			local recovery = fixture.lose_lease(world)
			resume_over(engine, world, "failed", function() return true end)
			helpers.assert_eq(recovery.running, false)
			helpers.assert_eq(world.logged("debug", "auto-recovery (script-resume-requested)"), 1)
		end)
	end)

	helpers.it("lets a retained layout change go on once it settles", function()
		fixture.with_running(nil, function(engine, world)
			fixture.retain_layout(world)
			local settle
			resume_over(engine, world, "paused", function(done) settle = done; return true end)
			helpers.assert_eq(#world.layout_timers, 1)
			settle(true, "resumed")
			helpers.assert_eq(#world.layout_timers, 2)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ A Failed Resume =======
-- ==================================
-- ==================================

-- { name, regeneration, returned, told from a live lease }.
local ANSWERS = {
	{ "resumed", function(done) done(true, "resumed"); return true end, true, { { true, "resumed" } } },
	{ "still running", function() return true end, true, {} },
	{ "failed", function(done) done(false, "deploy-failed"); return false end, false, { { false, "deploy-failed" } } },
	{ "an ambiguous answer", function(done) done(1, "odd"); return true end, true, { { false, "odd" } } },
	{ "answered twice", function(done) done(true, "resumed"); done(false, "late"); return true end, true,
		{ { true, "resumed" } } },
	{ "rejected", function() return false end, false, { { false, "regeneration-request-rejected" } } },
	{ "ambiguously accepted", function() return 1 end, false, { { false, "regeneration-request-rejected" } } },
}

helpers.describe("a resume that cannot provision a lease", function()
	helpers.it("answers once: refused over a live lease, resumed without any when none was", function()
		for _, answer in ipairs(ANSWERS) do
			local name, regeneration, returned, told = table.unpack(answer, 1, 4)
			for phase, live in pairs({ paused = true, active = true, failed = false, idle = false, prepared = false }) do
				fixture.with_running(nil, function(engine, world)
					local case = name .. " from " .. phase
					local result, record = resume_over(engine, world, phase, regeneration)
					helpers.assert_eq(result, returned, case)
					local refused = told[1] ~= nil and told[1][1] == false
					local expected = refused and not live and { { true, "no-live-lease" } } or told
					fixture.assert_told(world, LABEL, record, expected, case)
					helpers.assert_eq(world.logged("error", "resume transaction failed", refused and told[1][2] or ""),
						refused and live and 1 or 0, case)
					helpers.assert_eq(world.logged("warn", "without a live lease", refused and told[1][2] or ""),
						refused and not live and 1 or 0, case)
				end)
			end
		end
	end)

	helpers.it("contains a regeneration that raises", function()
		fixture.with_running(nil, function(engine, world)
			local returned, record = resume_over(engine, world, "paused", function() error("no-memory", 0) end)
			helpers.assert_eq(returned, false)
			helpers.assert_eq(#record, 1)
			helpers.assert_eq(record[1][1], false)
			helpers.assert_true(record[1][2]:find("no-memory", 1, true) ~= nil)
		end)
	end)

	helpers.it("reads an unreadable lease as live, whatever the error says", function()
		fixture.with_running(nil, function(engine, world)
			world.raise("lease.status", "idle")
			local _, record = resume_over(engine, world, "idle", function(done) done(false, "deploy-failed"); return true end)
			fixture.assert_told(world, LABEL, record, { { false, "deploy-failed" } })
		end)
	end)

	helpers.it("stays refused when a newer intent overtook it", function()
		for _, reason in ipairs({ "script-pause-requested", "explicit-lease-stop-requested", "shutdown-in-progress",
			"disable-in-progress", "enabled-transition-in-progress" }) do
			fixture.with_running(nil, function(engine, world)
				local _, record = resume_over(engine, world, "idle", function(done) done(false, reason); return true end)
				fixture.assert_told(world, LABEL, record, { { false, reason } })
			end)
		end
	end)

	helpers.it("is no failure when the lease's own stop answered it", function()
		for _, reason in ipairs({ "stopped-before-ready", "lease-stopping" }) do
			fixture.with_running(nil, function(engine, world)
				local _, record = resume_over(engine, world, "paused", function(done) done(false, reason); return true end)
				fixture.assert_told(world, LABEL, record, { { false, reason } })
				helpers.assert_eq(fixture.refusals(world), 0)
			end)
		end
	end)
end)





-- ==================================================
-- ==================================================
-- ======= 3/ A Guardian That Is Not Approved =======
-- ==================================================
-- ==================================================

helpers.describe("a resume while the guardian awaits its approval", function()
	helpers.it("gives the script back at once when no rule was live, and waits otherwise", function()
		for phase, told in pairs({ idle = { { true, "no-live-lease" } }, paused = {} }) do
			fixture.with_running(nil, function(engine, world)
				world.env[fixture.GUARDIAN_ENV] = "requires_approval"
				world.on["lease.probe_guardian_status"] = function(on_done) on_done("requires_approval"); return {} end
				world.phase = phase
				local record, callback = fixture.faulty_caller()
				helpers.assert_eq(engine.resume(callback), true)
				helpers.assert_eq(record, told, phase)
				helpers.assert_eq(world.count("generator.build_karabiner_json"), 0)
				world.on["lease.probe_guardian_status"] = function(on_done) on_done("ready"); return {} end
				world.timers[#world.timers].callback()
				helpers.assert_eq(world.count("generator.build_karabiner_json"), 1, "the approval still deploys")
				helpers.assert_eq(#record, 1, "and the resume answers once")
			end)
		end
	end)
end)
