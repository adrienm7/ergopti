--- tests/unit/keyboard/engine/lifecycle_resources/test_shutdown.lua

--- ==============================================================================
--- MODULE: Remap Bridge Shutdown
--- DESCRIPTION:
--- A shutdown fences the lease, then releases the local resources, and answers
--- its caller once with the first thing that went wrong.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

local LABEL = "shutdown"

--- Shuts down over a revocation that answers one outcome.
--- @param engine table
--- @param revocation function fn(done) -> accepted.
--- @return any returned
--- @return table record
local function shutdown_over(engine, revocation)
	engine.revoke = function(_, done) return revocation(done) end
	local record, callback = fixture.faulty_caller()
	return engine.shutdown("quit", callback), record
end





-- ==============================
-- ==============================
-- ======= 1/ Both Phases =======
-- ==============================
-- ==============================

helpers.describe("the shutdown of the remap bridge", function()
	helpers.it("releases the local resources only after the fence", function()
		fixture.with_running(nil, function(engine, world)
			local record, callback = fixture.faulty_caller()
			helpers.assert_eq(engine.shutdown("quit", callback), true)
			helpers.assert_eq(world.last("lease.stop")[1], "quit")
			helpers.assert_eq({ #record, world.count("wake.stop") }, { 0, 0 }, "the rules may still fire")
			world.last("lease.stop")[2](true, "fenced")
			fixture.assert_told(world, LABEL, record, { { true, "fenced" } })
			helpers.assert_eq(world.count("wake.stop"), 1)
		end)
	end)

	helpers.it("keeps the local resources when the fence is not proven", function()
		fixture.with_running(nil, function(engine, world)
			local record, callback = fixture.faulty_caller()
			engine.shutdown("quit", callback)
			world.last("lease.stop")[2](false, "fence-lost")
			fixture.assert_told(world, LABEL, record, { { false, "fence-lost" } })
			helpers.assert_eq(world.count("wake.stop"), 0)
		end)
	end)

	helpers.it("says so when a local resource will not go", function()
		fixture.with_running(nil, function(engine, world)
			world.answer("wake.stop", false)
			world.on["lease.stop"] = function(_, done) done(true, "fenced"); return true end
			local record, callback = fixture.faulty_caller()
			helpers.assert_eq(engine.shutdown("quit", callback), false)
			fixture.assert_told(world, LABEL, record, { { false, "local-teardown-failed" } })
		end)
	end)

	helpers.it("names Hammerspoon's own stop", function()
		fixture.with_running(nil, function(engine, world)
			helpers.assert_eq(engine.stop(), true)
			helpers.assert_eq(world.last("lease.stop")[1], "hammerspoon_stop")
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ One Answer =======
-- =============================
-- =============================

-- { name, revocation, returned, told }.
local ANSWERS = {
	{ "fenced without a word", function(done) done(true); return true end, true, { { true, "stopped" } } },
	{ "not fenced without a word", function(done) done(false); return false end, false,
		{ { false, "revocation-failed" } } },
	{ "an ambiguous fence", function(done) done(1, "odd"); return true end, false, { { false, "odd" } } },
	{ "fenced twice", function(done) done(true, "fenced"); done(false, "late"); return true end, true,
		{ { true, "fenced" } } },
	{ "fenced, then rejected", function(done) done(true, "fenced"); return false end, true, { { true, "fenced" } } },
	{ "accepted for later", function() return true end, true, {} },
	{ "rejected", function() return false end, false, { { false, "revocation-rejected" } } },
	{ "ambiguously accepted", function() return 1 end, false, { { false, "revocation-rejected" } } },
}

helpers.describe("the shutdown answers its caller", function()
	helpers.it("once, whatever the revocation does", function()
		for _, answer in ipairs(ANSWERS) do
			local name, revocation, returned, told = table.unpack(answer, 1, 4)
			fixture.with_running(nil, function(engine, world)
				local result, record = shutdown_over(engine, revocation)
				helpers.assert_eq(result, returned, name)
				fixture.assert_told(world, LABEL, record, told, name)
			end)
		end
	end)
end)
