--- tests/unit/keyboard/engine/lifecycle_resources/test_login_items.lua

--- ==============================================================================
--- MODULE: Opening Login Items
--- DESCRIPTION:
--- The remap helper is approved in System Settings. The approval opener acts only
--- while an enabled bridge awaits that approval; the plain opener always acts.
--- Both answer their caller once, with what really happened.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

local LOGIN_ITEMS = "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
local PLAIN, APPROVAL = "open Login Items", "open guardian settings"





-- ===================================
-- ===================================
-- ======= 1/ The Plain Opener =======
-- ===================================
-- ===================================

-- { name, launcher, returned, told }.
local LAUNCHES = {
	{ "opened at once", function(done) done(true); return true end, true, { { true, "opened" } } },
	{ "refused at once", function(done) done(false); return false end, false, { { false, "open-request-rejected" } } },
	{ "failed at once", function(done) done(false); return true end, true, { { false, "open-request-rejected" } } },
	{ "answered oddly", function(done) done(1); return true end, true, { { false, "open-request-rejected" } } },
	{ "running", function() return true end, true, {} },
	{ "rejected", function() return false end, false, { { false, "open-request-rejected" } } },
	{ "ambiguously accepted", function() return 1 end, false, { { false, "open-request-rejected" } } },
	{ "raised", function() error("no-shell", 0) end, false, { { false, "open-request-raised" } }, "no-shell" },
}

helpers.describe("the opener of Login Items", function()
	helpers.it("answers once, whatever the launcher does", function()
		for _, launch in ipairs(LAUNCHES) do
			local name, launcher, returned, told, failure = table.unpack(launch, 1, 5)
			fixture.with_bridge(nil, function(engine, world)
				world.on["shell.open"] = function(_, done) return launcher(done) end
				local record, callback = fixture.faulty_caller()
				helpers.assert_eq(engine.open_login_items(callback), returned, name)
				helpers.assert_eq(world.last("shell.open")[1], LOGIN_ITEMS)
				fixture.assert_told(world, PLAIN, record, told, name)
				helpers.assert_eq(world.logged("error", "could not be opened", failure or ""), failure and 1 or 0, name)
			end)
		end
	end)

	helpers.it("tells a late failure apart from a refused launch, once", function()
		for _, case in ipairs({ { true, "opened" }, { false, "open-exited-non-zero" } }) do
			fixture.with_bridge(nil, function(engine, world)
				local record, callback = fixture.faulty_caller()
				helpers.assert_eq(engine.open_login_items(callback), true)
				world.last("shell.open")[2](case[1])
				world.last("shell.open")[2](not case[1])
				fixture.assert_told(world, PLAIN, record, { case })
			end)
		end
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ The Approval Opener =======
-- ======================================
-- ======================================

--- A bridge whose guardian awaits its approval.
--- @param world table
local function awaiting(world) world.guardian = "requires_approval" end

helpers.describe("the opener of the guardian's approval", function()
	helpers.it("does nothing unless an enabled bridge awaits the approval", function()
		local cases = {
			{ "not-initialized", awaiting, boot = false },
			{ "integration-disabled", function(world) awaiting(world); world.settings.enabled = false end },
			{ "approval-not-required", function(world) world.guardian = "ready" end },
			{ "approval-not-required", function(world) world.guardian = nil end },
			{ "approval-not-required", function(world) world.answer("lease.status", "idle", nil) end },
			{ "guardian-status-unavailable", function(world) world.raise("lease.status", "status-lost") end },
		}
		for _, case in ipairs(cases) do
			fixture.with_bridge(case[2], function(engine, world)
				if case.boot ~= false then helpers.assert_eq(world.boot(), true) end
				local record, callback = fixture.faulty_caller()
				helpers.assert_eq(engine.open_guardian_settings(callback), false, case[1])
				fixture.assert_told(world, APPROVAL, record, { { false, case[1] } })
				helpers.assert_eq(world.count("lease.open_guardian_settings"), 0, case[1])
				helpers.assert_eq(world.logged("error", "'open_guardian_settings' called before"),
					case.boot == false and 1 or 0)
			end)
		end
	end)

	helpers.it("answers once, whatever the controller does", function()
		local cases = {
			{ "opened", function(done) done(true, "opened"); return true end, true, { { true, "opened" } } },
			{ "twice", function(done) done(true, "opened"); done(false, "late"); return true end, true,
				{ { true, "opened" } } },
			{ "running", function() return true end, true, {} },
			{ "rejected", function() return false end, false, { { false, "settings-request-rejected" } } },
			{ "ambiguously accepted", function() return 1 end, false, { { false, "settings-request-rejected" } } },
			{ "refused, then rejected", function(done) done(false, "stale"); return false end, false,
				{ { false, "stale" } } },
		}
		for _, case in ipairs(cases) do
			local name, controller, returned, told = table.unpack(case, 1, 4)
			fixture.with_running(awaiting, function(engine, world)
				world.on["lease.open_guardian_settings"] = controller
				local record, callback = fixture.faulty_caller()
				helpers.assert_eq(engine.open_guardian_settings(callback), returned, name)
				fixture.assert_told(world, APPROVAL, record, told, name)
			end)
		end
	end)

	helpers.it("contains a controller that raises, and names why", function()
		fixture.with_running(awaiting, function(engine, world)
			world.raise("lease.open_guardian_settings", "no-launcher")
			local record, callback = fixture.recorder()
			helpers.assert_eq(engine.open_guardian_settings(callback), false)
			helpers.assert_eq({ #record, record[1][1] }, { 1, false })
			helpers.assert_eq(record[1][2]:find("settings-request-raised: no-launcher", 1, true), 1)
		end)
	end)
end)
