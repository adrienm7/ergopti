--- tests/unit/keyboard/engine/runtime_owner/test_owner_driver_report.lua

--- ==============================================================================
--- MODULE: Owned Runtime Driver Report
--- DESCRIPTION:
--- What keyboard/adapters/runtime/vhid.lua reads in the system extension listing,
--- and the reason and sentence of each refusal.
---
--- ROOT CAUSE ENCODED: the driver is shared with the user's own Karabiner. A
--- listing misread as « absent » would offer to install over it, and a refusal
--- without its versions would ask the user to confirm something unnamed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Vhid = require("keyboard.adapters.runtime.vhid")
local listing = require("tests.support.keyboard.runtime_owner_fixture").listing
local Scope = require("tests.support.keyboard.engine.runtime_scope")

local DRIVER = "org.pqrs.Karabiner-DriverKit-VirtualHIDDevice"

--- One listing line of the driver.
--- @param team string Team column.
--- @param version string Text of the version parentheses, or "" for none.
--- @param state string Text at the end of the line.
--- @return string line
local function line(team, version, state)
	return "*\t*\t" .. team .. "\t" .. DRIVER .. " " .. version .. "\tname\t" .. state
end

--- A present driver as the parser reports it.
--- @param version string Driver version.
--- @param activation string Activation state.
--- @param team string|nil Team identifier.
--- @return table report
local function present(version, activation, team)
	return { state = "present", team = team or "G43BCU2T37", version = version, activation = activation }
end

local LISTINGS = {
	{ "an active driver", listing("8.5.0", "activated enabled"), present("8.5.0", "activated_enabled") },
	{ "a waiting driver", listing("8.5.0", "activated waiting for user"), present("8.5.0", "activated_waiting_for_user") },
	{ "a driver of another team", listing("8.5.0", "activated enabled", "ABCDE12345"),
		present("8.5.0", "activated_enabled", "ABCDE12345") },
	{ "a driver without a team", line("*", "(1.8.0/1.8.0)", "[activated enabled]"),
		{ state = "present", version = "1.8.0", activation = "activated_enabled" } },
	{ "lines ended by a carriage return", "header\r\n" .. line("G43BCU2T37", "(1.8.0/1.8.0)", "[activated enabled]") .. "\r\n",
		present("1.8.0", "activated_enabled") },
	{ "the active copy after a terminated one", listing("6.0.0", "terminated waiting to uninstall on reboot")
		.. listing("8.5.0", "activated enabled"), present("8.5.0", "activated_enabled") },
	{ "the first of several active copies", listing("8.5.0", "activated enabled") .. listing("6.0.0", "activated enabled"),
		present("8.5.0", "activated_enabled") },
	{ "the first copy when none is active", listing("6.0.0", "terminated") .. listing("8.5.0", "activated waiting for user"),
		present("6.0.0", "terminated") },
	{ "a line that begins with the driver", DRIVER .. " (1.8.0/1.8.0)\tname\t[activated enabled]",
		{ state = "present", version = "1.8.0", activation = "activated_enabled" } },
	{ "a listing without the driver", "0 extension(s)\n", { state = "absent" } },
	{ "a listing that begins with its header's word", "extension(s): none\n", { state = "absent" } },
	{ "another product's name close to the driver's", "1 extension(s)\n" .. DRIVER:gsub("%.", "-") .. "\n", { state = "absent" } },
	{ "a text that is no listing", "command not found", { state = "unreadable" } },
	{ "an empty output", "", { state = "unreadable" } },
	{ "no output", nil, { state = "unreadable" } },
	{ "an output that is not a text", 5, { state = "unreadable" } },
	{ "a driver without a version", line("G43BCU2T37", "", "[activated enabled]"), { state = "unreadable" } },
	{ "a driver without a state", line("G43BCU2T37", "(1.8.0/1.8.0)", ""), { state = "unreadable" } },
}

local UPDATE = " is installed but the owned runtime needs 8.5.0; macOS keeps one version active system-wide, so "
	.. "replacing it (a driver-only update) needs the user's explicit confirmation and also affects any other "
	.. "Karabiner on this Mac."
local REFUSALS = {
	{ { state = "unreadable" }, "virtual_hid_unreadable", "The system extension listing could not be interpreted, so the "
		.. "installed VirtualHIDDevice driver is unknown." },
	{ { state = "absent" }, "virtual_hid_absent",
		"No VirtualHIDDevice driver is installed; the owned runtime installer provides version 8.5.0." },
	{ present("8.5.0", "activated_enabled", "ABCDE12345"), "virtual_hid_incompatible",
		"The installed VirtualHIDDevice extension is signed by team ABCDE12345, not by G43BCU2T37." },
	{ { state = "present", version = "8.5.0", activation = "activated_enabled" }, "virtual_hid_incompatible",
		"The installed VirtualHIDDevice extension is signed by team nil, not by G43BCU2T37." },
	{ present("6.0.0", "activated_enabled"), "virtual_hid_incompatible", "VirtualHIDDevice 6.0.0" .. UPDATE },
	{ present("9.0.0", "activated_enabled"), "virtual_hid_incompatible", "VirtualHIDDevice 9.0.0" .. UPDATE },
	{ present("8.5.0", "activated_waiting_for_user"), "virtual_hid_not_active", "VirtualHIDDevice 8.5.0 is installed but "
		.. "macOS reports it as activated_waiting_for_user; it must be approved in System Settings." },
}

helpers.describe("owned runtime driver: the listing", function()
	for _, case in ipairs(LISTINGS) do
		helpers.it("reads " .. case[1], function() helpers.assert_eq(Vhid.parse(case[2]), case[3]) end)
	end
end)

helpers.describe("owned runtime driver: the verdict", function()
	helpers.it("accepts the pinned version of the pinned team once it is active", function()
		helpers.assert_eq(Vhid.assess(present("8.5.0", "activated_enabled"), "8.5.0"), { ok = true })
	end)

	for _, case in ipairs(REFUSALS) do
		helpers.it("refuses: " .. case[3]:sub(1, 70), function()
			helpers.assert_eq(Vhid.assess(case[1], "8.5.0"), { ok = false, reason = case[2], explanation = case[3] })
		end)
	end

	helpers.it("refuses to judge without a report or a pinned version", function()
		local report = present("8.5.0", "activated_enabled")
		for _, version in ipairs({ "", 8 }) do
			Scope.raises("the pinned VirtualHIDDevice version is required", function() Vhid.assess(report, version) end)
		end
		Scope.raises("the pinned VirtualHIDDevice version is required", function() Vhid.assess(report) end)
		Scope.raises("a VirtualHIDDevice report is required", function() Vhid.assess(nil, "8.5.0") end)
		Scope.raises("unknown VirtualHIDDevice report state: gone", function() Vhid.assess({ state = "gone" }, "8.5.0") end)
	end)
end)
