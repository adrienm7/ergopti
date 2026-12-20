--- tests/meta/lua_safety/test_helper_relaunch_bounds.lua

--- ==============================================================================
--- MODULE: Helper relaunch bounds (helper-exit-loop-breaker)
--- DESCRIPTION:
--- Every place the macOS driver starts a helper again by itself, after the
--- previous one exited or failed, is listed here with the bound that stops it.
--- The two that had none go through the shared relaunch breaker
--- (_shared/core/process/engine/relaunch_breaker.lua); the others keep their
--- own named bound, pinned here so it cannot be dropped silently.
---
--- ROOT CAUSE ENCODED:
--- Field report 2026-12-20: the permissions assistant started its drag icon
--- again on every 500 ms tick, so an icon that exited at once flashed a Dock
--- tile twice a second without end. An audit of every automatic relaunch the
--- same day found one more without a bound: the Ollama daemon recovery, which
--- retried every 5 s for the whole session. The behaviour of both is proven
--- by test_privacy_settings_drag_panel_exit_loop.lua and test_engine.lua; this
--- ledger keeps the whole class in view. Periodic reads (the guardian status
--- probe, the privacy status poll, the input-source read, screen vision) start
--- one short read per tick and never restart a helper that died; they are not
--- relaunches.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Reads one file of the driver tree.
--- @param rel string Path from the driver root.
--- @return string text
local function read(rel)
	local handle = assert(io.open(helpers.driver_root() .. rel, "rb"), "missing " .. rel)
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Reads the one production Lua unit that holds a symbol.
--- @param symbol string Unique text of the unit.
--- @return string body
local function unit(symbol)
	local body, err = helpers.read_driver_unit(symbol)
	assert(body, err)
	return body
end

-- Each automatic relaunch site, the text that names it, and the texts of its bound.
local SITES = {
	{
		site = "drag icon of the permissions assistant",
		symbol = 'local LOG = "onboarding.adapters.privacy_settings_drag_panel"',
		bound = { 'require("core.process.engine.relaunch_breaker")', "guard.admit()", "guard.exited(" },
	},
	{
		site = "Ollama daemon recovery",
		symbol = "recover_ollama_daemon = function()",
		bound = { 'require("core.process.engine.relaunch_breaker")', "breaker.admit()",
			'"ollama_daemon_restart_attempts"', "_ollama_restart_breaker.exited(false" },
	},
	{
		site = "Karabiner lease worker recovery",
		symbol = "local LEASE_RECOVERY_RETRY_DELAYS_SEC = {",
		bound = { "local LEASE_RECOVERY_RETRY_DELAYS_SEC = { 1.0, 10.0, 30.0 }",
			"LEASE_RECOVERY_RETRY_DELAYS_SEC[next_attempt]" },
	},
	{
		site = "Karabiner lease fallback revoker",
		symbol = "local FALLBACK_MAX_ATTEMPTS = 3",
		bound = { "local FALLBACK_MAX_ATTEMPTS = 3" },
	},
}

helpers.describe("helper relaunch bounds (helper-exit-loop-breaker)", function()
	for _, entry in ipairs(SITES) do
		helpers.it(entry.site .. " is bounded", function()
			local body = unit(entry.symbol)
			for _, text in ipairs(entry.bound) do
				helpers.assert_true(body:find(text, 1, true) ~= nil, entry.site .. " lost its bound: " .. text)
			end
		end)
	end

	helpers.it("the embedded engine is relaunched at most once after an early exit", function()
		local main = read("launcher/Sources/ErgoptiPlus/main.swift")
		helpers.assert_true(main:find("!hsBootstrapRecoveryUsed,", 1, true) ~= nil)
		helpers.assert_true(main:find("hsBootstrapRecoveryUsed = true", 1, true) ~= nil)
	end)

	helpers.it("launchd spaces the lease guardian's restarts", function()
		local plist = read("launcher/fr.ergopti.ergoptia.remap-guardian.plist")
		helpers.assert_true(plist:match("<key>ThrottleInterval</key>%s*<integer>%d+</integer>") ~= nil,
			"the guardian's KeepAlive needs its ThrottleInterval")
	end)
end)
