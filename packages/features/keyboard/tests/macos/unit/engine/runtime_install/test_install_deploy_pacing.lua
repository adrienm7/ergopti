--- tests/unit/keyboard/engine/runtime_install/test_install_deploy_pacing.lua

--- ==============================================================================
--- MODULE: Karabiner Deploy Pacing
--- DESCRIPTION:
--- When a recovery deploy waits for a pause in the typing, when it stops
--- waiting, and what the log says of it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Harness = require("tests.support.keyboard.runtime_ports_harness")

local MODULE = "keyboard.adapters.runtime.deploy_pacing"
local SYSTEM_INFO = "platform.system.info"

--- Asks for one decision.
--- @param idle function The idle-time probe.
--- @param waited number Seconds already waited.
--- @return number|nil recheck, table lines
local function decide(idle, waited)
	local recheck, logged
	Harness.with_module(MODULE, function(_, lines)
		-- The probe is captured at load: reload the module over the stub.
		package.loaded[SYSTEM_INFO] = { input_idle_seconds = idle }
		package.loaded[MODULE] = nil
		recheck, logged = require(MODULE).recheck_after(waited, 3), lines
	end, { SYSTEM_INFO })
	return recheck, logged
end

--- A probe that answers one value.
local function idle_for(seconds) return function() return seconds end end

helpers.describe("Karabiner deploy pacing", function()
	helpers.it("deploys at once in a pause or when the idle time is unknown", function()
		for index, probe in ipairs({ idle_for(0.75), idle_for(60), idle_for(nil), idle_for("0.1"),
			function() error("no host") end, function() error(0.1) end }) do
			local recheck, lines = decide(probe, 0)
			helpers.assert_nil(recheck, "case " .. index)
			helpers.assert_eq(lines, {}, "case " .. index)
		end
	end)

	helpers.it("waits while the user types and says so once", function()
		local recheck, lines = decide(idle_for(0.74), 0)
		helpers.assert_eq(recheck, 0.25)
		helpers.assert_eq(lines, { "info karabiner: Karabiner deploy decision: deferred-for-typing (input 740 ms ago; "
			.. "recovery attempt 3 waits up to 5.0 s for 750 ms of quiet)." })
		for _, waited in ipairs({ 0.25, 1, 4.75 }) do
			recheck, lines = decide(idle_for(0.1), waited)
			helpers.assert_eq(recheck, 0.25)
			helpers.assert_eq(lines, {}, "a recheck is not logged again")
		end
	end)

	helpers.it("deploys during input once the bound is reached", function()
		for _, waited in ipairs({ 5, 5.25 }) do
			local recheck, lines = decide(idle_for(0.1), waited)
			helpers.assert_nil(recheck)
			helpers.assert_eq(lines, { string.format("info karabiner: Karabiner deploy decision: deploying during input after"
				.. " the %.1f s typing deferral bound (recovery attempt 3).", waited) })
		end
	end)
end)
