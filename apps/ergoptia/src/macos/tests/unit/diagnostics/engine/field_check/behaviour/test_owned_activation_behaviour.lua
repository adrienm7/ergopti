--- tests/unit/diagnostics/engine/field_check/behaviour/test_owned_activation_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check, Owned Runtime Activation Behaviour
--- DESCRIPTION:
--- The waits at their exact bounds (poll period, attempts), the values of the
--- failure steps and the two absent-port skips, each check driven directly.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Activation = require("diagnostics.engine.field_check.owned_activation")

local function step(id, state, value) return { id = id, state = state, value = value } end

--- Runs one check; returns the steps by id, in order, and the delays asked.
local function run(check, port, extra)
	local delays = {}
	local ports = {
		owned_activation = port,
		after = function(seconds, callback) delays[#delays + 1] = seconds; callback() end,
		after_run = function() return true end,
	}
	for key, value in pairs(extra or {}) do ports[key] = value end
	local report, finished = Report.new_report("owned"), 0
	check(ports, report, function() finished = finished + 1 end)
	helpers.assert_eq(finished, 1)
	local by_id, list = {}, report.result().steps
	for _, recorded in ipairs(list) do by_id[recorded.id] = recorded end
	return by_id, list, delays
end

local function base(changes)
	local port = {
		selected = function() return true end,
		paused = function() return false end,
		owner_state = function() return "ready" end,
		owner_reason = function() return nil end,
		fetch = function(callback) callback(true) end,
		other_active = function(callback) callback(0) end,
		marker = function() return true end,
		pause = function() end,
		resume = function() end,
		install_reasons = function() return {} end,
		driver_active = function(callback) callback(true) end,
		open_driver_pane = function() end,
	}
	for key, value in pairs(changes or {}) do port[key] = value end
	return port
end

helpers.describe("owned activation: the bounds", function()
	helpers.it("keeps the declared periods and waits", function()
		helpers.assert_eq(Activation.POLL_SEC, 0.5)
		helpers.assert_eq(Activation.WAIT_SEC, 45)
		helpers.assert_eq(Activation.INSTALL_WAIT_SEC, 840)
		helpers.assert_eq(Activation.DRIVER_POLL_SEC, 5)
		helpers.assert_eq(Activation.OWNER_SETTLE_SEC, 60)
		helpers.assert_eq(Activation.OWNER_POLL_SEC, 1)
	end)

	helpers.it("gives the runtime 45 s of half-second looks, then names its state", function()
		local by_id, _, delays = run(Activation.start, base({ owner_state = function() return "starting" end }))
		helpers.assert_eq(#delays, 90)
		helpers.assert_eq(delays[1], 0.5)
		helpers.assert_eq(by_id.runtime_ready, step("runtime_ready", "fail", "starting:nil"))
	end)

	helpers.it("stops looking as soon as the owner settles", function()
		for _, state in ipairs({ "ready", "unavailable", "failed" }) do
			local _, _, delays = run(Activation.start, base({ owner_state = function() return state end }))
			helpers.assert_eq(#delays, 0, state)
		end
	end)

	helpers.it("waits 840 s for the driver approval, opening its pane once", function()
		local panes = 0
		local by_id, _, delays = run(Activation.install, base({
			driver_active = function(callback) callback(false) end,
			open_driver_pane = function() panes = panes + 1 end,
		}))
		helpers.assert_eq(#delays, 168)
		helpers.assert_eq(delays[1], 5)
		helpers.assert_eq(panes, 1)
		helpers.assert_eq(by_id.driver_active, step("driver_active", "fail", "not_approved"))
		by_id = run(Activation.install, base({ driver_active = function(callback) callback(nil) end }))
		helpers.assert_eq(by_id.driver_active, step("driver_active", "fail", "unreadable"))
	end)

	helpers.it("gives a transient owner 60 one-second looks", function()
		for _, state in ipairs({ "uninitialized", "idle", "starting", "stopping" }) do
			local by_id, _, delays = run(Activation.install, base({ owner_state = function() return state end }))
			helpers.assert_eq(#delays, 60, state)
			helpers.assert_eq(delays[1], 1)
			helpers.assert_eq(by_id.install_needed, step("install_needed", "fail", "owner_unsettled:" .. state))
			helpers.assert_eq(by_id.driver_active, step("driver_active", "skip", "owner_unsettled"))
		end
	end)
end)

helpers.describe("owned activation: skips and values", function()
	helpers.it("skips every step of each check without a port", function()
		for check, ids in pairs({
			[Activation.start] = { "artifact", "runtime_ready", "user_karabiner_closed" },
			[Activation.pause] = { "paused", "runtime_stopped", "user_karabiner_restored", "resume_queued" },
			[Activation.install] = { "install_needed", "installed", "driver_active" },
		}) do
			local _, list = run(check, nil)
			local expected = {}
			for _, id in ipairs(ids) do expected[#expected + 1] = step(id, "skip", "shared_runtime") end
			helpers.assert_eq(list, expected)
		end
	end)

	helpers.it("names a failed artifact and goes on to the runtime", function()
		local by_id = run(Activation.start, base({ fetch = function(callback) callback(false, "digest") end }))
		helpers.assert_eq(by_id.artifact, step("artifact", "fail", "digest"))
		helpers.assert_eq(by_id.runtime_ready.state, "pass")
	end)

	helpers.it("judges a recorded close by the Karabiners still running", function()
		for _, case in ipairs({ { 0, "pass", "0" }, { 2, "fail", "2" }, { nil, "fail", "unknown" } }) do
			local by_id = run(Activation.start, base({ other_active = function(callback) callback(case[1]) end }))
			helpers.assert_eq(by_id.user_karabiner_closed, step("user_karabiner_closed", case[2], case[3]))
		end
	end)

	helpers.it("skips an unrecorded close with no count or none running", function()
		for _, count in ipairs({ 0, "none" }) do
			local by_id = run(Activation.start, base({ marker = function() return false end,
				other_active = function(callback) callback(count) end }))
			helpers.assert_eq(by_id.user_karabiner_closed, step("user_karabiner_closed", "skip", "no_user_karabiner"))
		end
	end)

	helpers.it("fails a pause that never took and a runtime that stays up", function()
		local by_id = run(Activation.pause, base({ marker = function() return false end }))
		helpers.assert_eq(by_id.paused, step("paused", "fail", "not_paused"))
		helpers.assert_eq(by_id.runtime_stopped, step("runtime_stopped", "fail", "ready"))
		helpers.assert_eq(by_id.resume_queued, step("resume_queued", "pass", "after_run"))
	end)

	helpers.it("takes every inactive state as stopped", function()
		for _, state in ipairs({ "stopped", "unavailable", "failed" }) do
			local by_id = run(Activation.pause, base({ paused = function() return true end,
				marker = function() return false end, owner_state = function() return state end }))
			helpers.assert_eq(by_id.runtime_stopped, step("runtime_stopped", "pass", state))
		end
		for _, state in ipairs({ "admitted", "peers_starting", "stopping" }) do
			local by_id = run(Activation.pause, base({ paused = function() return true end,
				marker = function() return false end, owner_state = function() return state end }))
			helpers.assert_eq(by_id.runtime_stopped, step("runtime_stopped", "fail", state))
		end
	end)

	helpers.it("needs a running Karabiner and a cleared record for the restore", function()
		for _, case in ipairs({ { 1, false, "pass", "1" }, { 0, false, "fail", "0" }, { 1, true, "fail", "1" },
			{ nil, false, "fail", "unknown" } }) do
			local looks = 0
			local by_id = run(Activation.pause, base({
				paused = function() return true end,
				owner_state = function() return "stopped" end,
				marker = function()
					looks = looks + 1
					if looks == 1 then return true end
					return case[2]
				end,
				other_active = function(callback) callback(case[1]) end,
			}))
			helpers.assert_eq(by_id.user_karabiner_restored, step("user_karabiner_restored", case[3], case[4]))
		end
	end)
end)
