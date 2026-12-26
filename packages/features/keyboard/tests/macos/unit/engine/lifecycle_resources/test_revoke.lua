--- tests/unit/keyboard/engine/lifecycle_resources/test_revoke.lua

--- ==============================================================================
--- MODULE: Remap Bridge Revocation
--- DESCRIPTION:
--- A quit or a reload fences the lease and stops the installer, and answers once
--- both are settled. It is refused while a settings file is not released, and
--- its answer is a success only when both halves proved theirs.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

local LABEL = "revoke"

--- Asks for a revocation and returns what came of it.
--- @param engine table
--- @param reason string|nil
--- @return any returned
--- @return table record
local function revoke(engine, reason)
	local record, callback = fixture.faulty_caller()
	return engine.revoke(reason, callback), record
end





-- ============================
-- ============================
-- ======= 1/ The Lease =======
-- ============================
-- ============================

-- { name, controller, returned, told, error line naming the failure }.
local LEASE_ANSWERS = {
	{ "fenced", function(done) done(true, "fenced"); return true end, true, { { true, "fenced" } } },
	{ "fenced without a word", function(done) done(true); return true end, true, { { true, "stopped" } } },
	{ "not fenced", function(done) done(false, "fence-lost"); return true end, false, { { false, "fence-lost" } },
		"lease revocation failed: fence-lost" },
	{ "not fenced without a word", function(done) done(false); return true end, false,
		{ { false, "revocation-failed" } }, "lease revocation failed: nil" },
	{ "an ambiguous settlement", function(done) done(1, "odd"); return true end, false, { { false, "odd" } },
		"lease revocation failed: odd" },
	{ "accepted for later", function() return true end, true, {} },
	{ "raised", function() error("transport-lost", 0) end, false, { { false, "revocation-raised" } },
		"revocation raised: transport-lost" },
	{ "rejected", function() return false end, false, { { false, "revocation-rejected" } }, "was not accepted" },
	{ "ambiguously accepted", function() return 1 end, false, { { false, "revocation-rejected" } }, "was not accepted" },
}

helpers.describe("the revocation of the lease", function()
	helpers.it("answers once, whatever the controller does", function()
		for _, answer in ipairs(LEASE_ANSWERS) do
			local name, controller, returned, told, failure = table.unpack(answer, 1, 5)
			fixture.with_running(nil, function(engine, world)
				world.on["lease.stop"] = function(_, done) return controller(done) end
				local result, record = revoke(engine, "hammerspoon_reload")
				helpers.assert_eq(result, returned, name)
				helpers.assert_eq(world.last("lease.stop")[1], "hammerspoon_reload")
				fixture.assert_told(world, LABEL, record, told, name)
				if failure then
					helpers.assert_eq(world.logged("error", failure), 1, name)
					helpers.assert_eq(world.logged("error", "onboarding"), 0, name)
				else
					helpers.assert_eq(fixture.refusals(world), 0, name)
				end
				helpers.assert_eq(world.logged("warn", "Duplicate"), 0, name)
			end)
		end
	end)

	helpers.it("answers a late fence once, and names an unexplained quit", function()
		fixture.with_running(nil, function(engine, world)
			local returned, record = revoke(engine)
			helpers.assert_eq(returned, true)
			helpers.assert_eq(world.last("lease.stop")[1], "hammerspoon_shutdown")
			local settle = world.last("lease.stop")[2]
			settle(true, "fenced")
			settle(false, "late")
			fixture.assert_told(world, LABEL, record, { { true, "fenced" } })
			helpers.assert_eq(world.logged("warn", "Duplicate lease half"), 1)
		end)
	end)

	helpers.it("can be asked twice", function()
		fixture.with_running(nil, function(engine, world)
			world.on["lease.stop"] = function(_, done) done(true, "fenced"); return true end
			for _ = 1, 2 do
				local returned, record = revoke(engine)
				helpers.assert_eq({ returned, record }, { true, { { true, "fenced" } } })
			end
			helpers.assert_eq(world.count("lease.stop"), 2)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ The Installer =======
-- ================================
-- ================================

helpers.describe("the revocation joins the installer", function()
	helpers.it("answers only when both halves settled, in either order, with both proofs", function()
		local cases = {
			{ { true, "stopped" }, { true, "fenced" }, { true, "fenced" } },
			{ { false, "download-stuck" }, { true, "fenced" }, { false, "download-stuck" } },
			{ { false }, { true, "fenced" }, { false, "onboarding-stop-incomplete" } },
			{ { true, "stopped" }, { false, "fence-lost" }, { false, "fence-lost" } },
			{ { 1, "odd" }, { true, "fenced" }, { false, "odd" } },
		}
		for index, case in ipairs(cases) do
			for _, installer_first in ipairs({ true, false }) do
				fixture.with_running(nil, function(engine, world)
					local label = "case " .. index .. (installer_first and ", installer first" or ", lease first")
					fixture.load_onboarding(world, function(done) world.installer_stopped = done; return true end)
					local returned, record = revoke(engine)
					helpers.assert_eq(returned, true, label)
					local settle_lease = world.last("lease.stop")[2]
					local halves = { function() world.installer_stopped(table.unpack(case[1], 1, 2)) end,
						function() settle_lease(table.unpack(case[2], 1, 2)) end }
					halves[installer_first and 1 or 2]()
					helpers.assert_eq(#record, 0, label .. ": one half proves nothing")
					halves[installer_first and 2 or 1]()
					fixture.assert_told(world, LABEL, record, { case[3] }, label)
					helpers.assert_eq(world.logged("error", "onboarding revocation failed"),
						case[1][1] ~= true and 1 or 0, label)
				end)
			end
		end
	end)

	helpers.it("believes the first answer of the lease while it waits for the installer", function()
		fixture.with_running(nil, function(engine, world)
			fixture.load_onboarding(world, function(done) world.installer_stopped = done; return true end)
			local _, record = revoke(engine)
			local settle = world.last("lease.stop")[2]
			settle(true, "fenced")
			settle(false, "late")
			world.installer_stopped(true, "stopped")
			fixture.assert_told(world, LABEL, record, { { true, "fenced" } })
		end)
	end)

	helpers.it("names itself when the installer cannot be stopped", function()
		fixture.with_running(nil, function(engine, world)
			package.loaded["keyboard.engine.runtime.onboarding"] = {}
			world.on["lease.stop"] = function(_, done) done(true, "fenced"); return true end
			local returned, record = revoke(engine)
			helpers.assert_eq(returned, false)
			fixture.assert_told(world, LABEL, record, { { false, "stop-unavailable" } })
			helpers.assert_eq(world.logged("error", "Karabiner lease revocation: loaded onboarding module"), 1)
			helpers.assert_eq(world.count("lease.stop"), 1, "the lease is fenced all the same")
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Unsettled Settings =======
-- =====================================
-- =====================================

helpers.describe("the revocation waits for the user's settings", function()
	helpers.it("is refused while a startup save is not released", function()
		fixture.with_bridge(function(world)
			world.settings_status = "absent"
			world.answer("config.save_user_config", false, "unverified", {})
			world.answer("receipt.settle_publication", false)
		end, function(engine, world)
			helpers.assert_eq(world.boot(), false)
			local returned, record = revoke(engine)
			helpers.assert_eq(returned, false)
			fixture.assert_told(world, LABEL, record, { { false, "bulk-settings-recovery-pending" } })
			helpers.assert_eq(world.logged("error", "Karabiner lease revocation refused while"), 1)
			helpers.assert_eq(world.count("lease.stop"), 0, "nothing is torn down behind an unsettled file")
			world.on["receipt.settle_publication"] = nil
			helpers.assert_eq(engine.revoke("quit"), true)
		end)
	end)

	helpers.it("and the teardown are refused while the switch's own save is not released", function()
		for _, released_for in ipairs({ "teardown_local", "revoke" }) do
			fixture.with_running(nil, function(engine, world)
				world.phase = "active"
				world.on["lease.stop"] = function(_, done) world.phase = "idle"; done(true, "stopped"); return true end
				world.answer("config.save_user_config", false, "unverified", { id = "receipt" })
				world.answer("receipt.settle_publication", false)
				world.answer("receipt.restore", false)
				engine.set_enabled(false)
				helpers.assert_eq(engine.has_pending_settings_save(), true)
				world.forget()
				local returned, record = revoke(engine)
				helpers.assert_eq(returned, false)
				fixture.assert_told(world, LABEL, record, { { false, "enabled-publication-recovery-pending" } })
				helpers.assert_eq(engine.teardown_local(), false)
				helpers.assert_eq(world.logged("error", "refused while enabled publication recovery is pending"), 1)
				helpers.assert_eq(world.count("wake.stop"), 0)
				world.on["receipt.settle_publication"], world.on["receipt.restore"] = nil, nil
				helpers.assert_eq(engine[released_for]("quit"), true, "the released file lets the bridge end")
				helpers.assert_eq(engine.has_pending_settings_save(), false)
			end)
		end
	end)

	helpers.it("goes on over a switch that has saved nothing yet", function()
		fixture.with_running(nil, function(engine, world)
			world.phase = "active"
			helpers.assert_eq(engine.set_enabled(false), true)
			world.forget()
			helpers.assert_eq(engine.teardown_local(), false, "the lease is still live")
			helpers.assert_eq(world.count("lease.stop"), 0, "a teardown fences nothing by itself")
			helpers.assert_eq(engine.revoke("quit"), true)
			helpers.assert_eq(world.count("lease.stop"), 1)
			helpers.assert_eq(world.last("lease.stop")[1], "quit")
		end)
	end)
end)
