--- tests/unit/keyboard/engine/runtime_owner/test_owner_stop.lua

--- ==============================================================================
--- MODULE: Owned Runtime Owner Stop And Restart
--- DESCRIPTION:
--- How keyboard/adapters/runtime/owner.lua settles a stop whose capture answers at
--- once, later, twice or in the middle of the call, and how it restarts.
---
--- ROOT CAUSE ENCODED: a settlement counted for the wrong stop would report the
--- runtime stopped while its capture still holds the keyboards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.runtime_owner_fixture")
local Scope = require("tests.support.keyboard.engine.runtime_scope")

local LOG = "remap.runtime_owner"
local OPTIONS = { close_other_instances = true }

--- Brings a fresh owner to a requested capture.
--- @param tweak function|nil Receives the world before the binding.
--- @return table owner
--- @return table world
--- @return table record The waiting caller's answers.
local function capturing(tweak)
	local world = Fixture.new_world()
	if tweak then tweak(world) end
	local owner = require("keyboard.adapters.runtime.owner")
	owner.init(world.ports)
	owner.start(OPTIONS)
	return owner, world, Fixture.start_peers(owner)
end

--- A capture port that settles inside its own stop call.
--- @param answer boolean What the port answers after its callback.
--- @return function tweak
local function settling_inside(answer)
	return function(world)
		world.ports.capture.stop = function(done)
			world.calls.capture_stop = world.calls.capture_stop + 1
			done(true)
			return answer
		end
	end
end





-- ==============================
-- ==============================
-- ======= 1/ Settlement ========
-- ==============================
-- ==============================

helpers.describe("owned runtime owner: the settlement of a stop", function()
	for _, answer in ipairs({ true, false }) do
		Scope.it("settles once when the port reports inside the call and answers " .. tostring(answer), function(logs)
			local owner, world, record = capturing(settling_inside(answer))
			logs.clear()
			local seen = {}
			helpers.assert_eq({ owner.stop(function(ok) seen[#seen + 1] = ok end) }, { true })
			helpers.assert_eq(seen, { true })
			helpers.assert_eq(record.calls, { { false, "stopped" } })
			helpers.assert_eq(Fixture.visits(world, "stopped"), 1)
			logs.one("start", LOG, "Stopping")
			logs.one("success", LOG, "stopped")
		end)
	end

	Scope.it("does not take an answer that is not true for a settlement", function()
		local owner = capturing(function(w) w.ports.capture.stop = function() return "yes" end end)
		helpers.assert_eq({ owner.stop() }, { false, "capture_pending" })
	end)

	Scope.it("retries the capture without a new announcement, and keeps the first observer", function(logs)
		local owner, world, record = capturing(function(w) w.capture_settles_sync = false end)
		logs.clear()
		local stopped = 0
		local observer = function() stopped = stopped + 1 end
		owner.stop(observer)
		helpers.assert_eq({ owner.stop() }, { false, "capture_pending" })
		helpers.assert_eq({ owner.stop(observer) }, { false, "capture_pending" })
		helpers.assert_eq({ owner.stop(function() end) }, { false, "observer_conflict" })
		helpers.assert_eq({ world.calls.capture_stop, world.calls.cancelled, #record.calls }, { 3, 1, 1 })
		logs.one("start", LOG, "Stopping")
		helpers.assert_eq(Fixture.visits(world, "stopping"), 1)
		world.capture_stop_callback()
		helpers.assert_eq(stopped, 1)
	end)

	Scope.it("stops the settled capture no second time", function()
		local owner, world = capturing()
		helpers.assert_eq({ owner.stop() }, { true })
		owner.start(OPTIONS)
		helpers.assert_eq({ owner.stop() }, { true })
		helpers.assert_eq(world.calls.capture_stop, 1)
	end)

	Scope.it("asks nothing more of a lost capture that already settled", function()
		local owner, world = capturing(function(w) w.capture_settles_sync = false end)
		world.lost_callback("bridge exited")
		world.capture_stop_callback()
		helpers.assert_eq({ owner.stop() }, { true })
		helpers.assert_eq(world.calls.capture_stop, 1)
	end)

	Scope.it("ignores a second settlement report once the owner started again", function()
		local owner, world = capturing(function(w) w.capture_settles_sync = false end)
		owner.stop()
		world.capture_stop_callback()
		owner.start(OPTIONS)
		world.capture_stop_callback()
		helpers.assert_eq(owner.status().state, "admitted")
		helpers.assert_eq(Fixture.visits(world, "stopped"), 1)
	end)

	Scope.it("answers a stop during which its own observer started again", function()
		local owner = capturing(settling_inside(true))
		helpers.assert_eq({ owner.stop(function() owner.start(OPTIONS) end) }, { false, "not_stopping" })
		helpers.assert_eq(owner.status().state, "admitted")
	end)
end)

helpers.describe("owned runtime owner: the stop observer", function()
	Scope.it("does not stop the owner's own settlement by raising", function(logs)
		local owner = capturing()
		helpers.assert_eq({ owner.stop(function() error("the observer broke") end) }, { true })
		helpers.assert_eq(owner.status().state, "stopped")
		logs.one("error", LOG, "stop observer failed", "the observer broke")
	end)

	Scope.it("is forgotten with the stop it observed", function(logs)
		local owner = capturing()
		local first, second = 0, 0
		owner.stop(function() first = first + 1 end)
		owner.start(OPTIONS)
		helpers.assert_eq({ owner.stop(function() second = second + 1 end) }, { true })
		helpers.assert_eq({ first, second }, { 1, 1 })
		helpers.assert_eq(logs.count("error"), 0)
	end)

	Scope.it("must be a function", function()
		local owner = capturing()
		Scope.raises("Invalid owned runtime stop observer", function() owner.stop("text") end)
		helpers.assert_eq(owner.status().state, "peers_starting")
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Restart ========
-- ===========================
-- ===========================

helpers.describe("owned runtime owner: a restart", function()
	Scope.it("says it was asked for, and admits again", function(logs)
		local owner = capturing()
		local settled
		helpers.assert_eq(owner.restart(OPTIONS, function(...) settled = { ... } end), true)
		helpers.assert_eq(settled, { true })
		helpers.assert_eq(owner.status().state, "admitted")
		logs.one("info", LOG, "Restarting")
		helpers.assert_eq(logs.count("warn"), 0)
	end)

	Scope.it("is refused while the previous stop is pending, and says so", function(logs)
		local owner = capturing(function(w) w.capture_settles_sync = false end)
		helpers.assert_eq(owner.restart(OPTIONS, function() error("never started") end), false)
		helpers.assert_eq(owner.status().state, "stopping")
		logs.one("warn", LOG, "restart refused")
	end)
end)
