--- tests/unit/updater/engine/installer/test_install_owned_child.lua

--- ==============================================================================
--- MODULE: Owned Install Children
--- DESCRIPTION:
--- The receipt owner and the updated wrapper's smoke run beside the event loop:
--- what they execute, that a deadline or a cancel kills them, and that only an
--- exit status of zero lets the update stand.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.install_world")
local Owned = require("tests.support.updater.owned_child_world")

local UNRECORDED = "could not record the new installation's file ownership"
local RESTORED = "updated wrapper smoke failed; previous installation restored"

--- The one answer, with what is live afterwards.
local function ended(h, ok, detail, label)
	helpers.assert_eq(h.answers, { { ok, detail } }, label)
	helpers.assert_eq(h.operation:is_settled(), true, label)
	helpers.assert_eq(h.world.dirs[World.ROOT], ok and "new" or "old", label)
end

helpers.describe("owned install children", function()
	helpers.it("(install-owned-owner) hands the running receipt owner to bash with literal arguments", function()
		local h = Owned.start()
		local owner = Owned.child(h)
		helpers.assert_eq(owner.executable, "/bin/sh")
		helpers.assert_eq(owner.arguments[1], "-c")
		helpers.assert_true(owner.arguments[2]:match('^exec /[^ ]*bash "%$0" "%$@"$') ~= nil, owner.arguments[2])
		local candidate = World.WORK .. "/candidate"
		helpers.assert_eq({ unpack(owner.arguments, 3) }, { World.ROOT .. "/linux/install/ownership.sh",
			candidate .. "/linux", candidate .. "/_shared", candidate })
		helpers.assert_eq(owner.admitted(), true)
		helpers.assert_eq({ #h.answers, h.operation:is_settled() }, { 0, false }, "waiting for the owner")
	end)

	helpers.it("(install-owned-smoke) runs the updated wrapper's help and keeps the update on zero", function()
		local h = Owned.exit(Owned.start(), 0)
		local smoke = Owned.child(h)
		helpers.assert_eq({ smoke.executable, smoke.arguments }, { World.WRAPPER, { "--help" } })
		Owned.exit(h, 0)
		ended(h, true)
		helpers.assert_eq(h.finished, { "consume" })
		h.timers[2].tick()
		for index, timer in ipairs(h.timers) do
			helpers.assert_eq({ timer.delay, timer.interval, timer.stops, timer.closes }, { 50, 50, 1, 1 }, index)
		end
	end)

	helpers.it("(install-owned-exit) fails on any other exit status", function()
		local owner = Owned.exit(Owned.start(), 1)
		ended(owner, false, UNRECORDED)
		helpers.assert_eq(#owner.children, 1)
		local smoke = Owned.exit(Owned.exit(Owned.start(), 0), 2)
		ended(smoke, false, RESTORED)
	end)

	helpers.it("(install-owned-tick) waits while the child runs and is admitted", function()
		local h = Owned.start()
		h.timers[1].tick()
		h.timers[1].tick()
		helpers.assert_eq({ #h.answers, Owned.child(h).terminated, h.timers[1].stops }, { 0, {}, 0 })
	end)

	helpers.it("(install-owned-expiry) kills the child once the admission is gone", function()
		local expired = false
		local h = Owned.exit(Owned.start({ current = function() return not expired end }), 0)
		local smoke = Owned.child(h)
		expired = true
		helpers.assert_eq(smoke.admitted(), false, "refused before the timer even looked")
		h.timers[2].tick()
		helpers.assert_eq(smoke.terminated, { true })
		helpers.assert_eq(smoke.admitted(), false)
		helpers.assert_eq(#h.answers, 0, "the group is not gone yet")
		expired = false
		smoke.exit(0)
		h.timers[2].tick()
		ended(h, false, RESTORED, "a killed smoke is no success")
	end)

	helpers.it("(install-owned-expiry) ends at once when the kill left nothing", function()
		local expired = false
		local h = Owned.start({ dies_at_once = true, current = function() return not expired end })
		expired = true
		h.timers[1].tick()
		ended(h, false, UNRECORDED)
		helpers.assert_eq({ h.timers[1].stops, h.timers[1].closes }, { 1, 1 })
	end)

	helpers.it("(install-owned-cancel) kills the running child and reports the failure", function()
		local h = Owned.start()
		local owner = Owned.child(h)
		h.operation:request_cancel()
		helpers.assert_eq(owner.terminated, { true })
		helpers.assert_eq(owner.admitted(), false, "a canceled child is never admitted again")
		owner.exit(0)
		h.timers[1].tick()
		ended(h, false, UNRECORDED)
		helpers.assert_eq(h.finished, { "retire" })
	end)
end)

helpers.describe("owned install child that cannot run", function()
	helpers.it("(install-owned-late) reads no listing once the admission is gone", function()
		local h = Owned.start({ current = function(world) return world.asked < 2 end })
		ended(h, false, "local install admission expired")
		helpers.assert_eq({ h.fed, h.finished }, { {}, { "retire" } })
	end)

	helpers.it("(install-owned-unsupported) spawns nothing without a timer or a process runner", function()
		for _, options in ipairs({ { no_timers = true }, { unsupported = true } }) do
			local h = Owned.start(options)
			ended(h, false, UNRECORDED)
			helpers.assert_eq(#h.children, 0)
		end
	end)

	helpers.it("(install-owned-no-timer) fails without an admission timer to watch the child", function()
		for _, new_timer in ipairs({ function() error("no handle") end, function() return nil end }) do
			local h = Owned.start({ new_timer = new_timer })
			ended(h, false, UNRECORDED)
		end
	end)

	helpers.it("(install-owned-arm) kills a child it cannot watch", function()
		local h = Owned.start({ dies_at_once = true, timer_start = function() error("loop closed") end })
		ended(h, false, UNRECORDED)
		helpers.assert_eq(Owned.child(h).terminated, { true })
		local slow = Owned.start({ timer_start = function() error("loop closed") end })
		helpers.assert_eq({ #slow.answers, Owned.child(slow).terminated }, { 0, { true } })
	end)

	helpers.it("(install-owned-arm) never counts a child it could not watch as a success", function()
		local h = Owned.start({ dies_at_once = true, timer_start = function() error("loop closed") end,
			start = function(child) child.exit(0); return true end })
		ended(h, false, UNRECORDED)
		helpers.assert_eq(#h.children, 1)
	end)

	helpers.it("(install-owned-spawn) ends a spawn that left no process", function()
		local h = Owned.start({ start = function(child) child.settled = true; return false end })
		ended(h, false, UNRECORDED)
		helpers.assert_eq({ h.timers[1].interval, h.timers[1].closes }, { nil, 1 }, "never armed, still closed")
	end)

	helpers.it("(install-owned-spawn) keeps watching an ambiguous spawn", function()
		local h = Owned.start({ start = function() return false end })
		helpers.assert_eq({ #h.answers, h.timers[1].interval }, { 0, 50 })
		Owned.exit(h, 0)
		helpers.assert_eq(Owned.child(h).executable, World.WRAPPER)
	end)
end)
