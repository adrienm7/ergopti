--- _shared/tests/lua/keyboard/rules/small_rules_contract.lua

--- ==============================================================================
--- MODULE: Setting Editors, Desktop Steps And Install Names Contract
--- DESCRIPTION:
--- Three small shared tables: the editor a setting's row offers
--- (setting_editors), the desktop one step lands on (desktop_navigation) and the
--- names of the remap engine install progress (runtime_install_names).
--- ==============================================================================

local M = {}

local refused = require("tests.lua.keyboard.rules.refusal")

-- Each table of names, with the values observers and translations are keyed by.
local NAMES = {
	{ "EVENT", "event", { STEP = "step", NOTE = "note", DONE = "done", FAILED = "failed",
		CANCELLED = "cancelled", RELEASED = "released" } },
	{ "ORIGIN", "origin", { ARTIFACT_FETCH = "artifact_fetch", INSTALL = "install", DRIVER_UPDATE = "driver_update",
		ADMISSION = "admission", APPROVAL = "approval" } },
	{ "NOTE", "note", { ADMIN_PASSWORD = "admin_password", OLD_RUNTIME_RETIRED = "old_runtime_retired",
		FILES_COPIED = "files_copied", SERVICES_STARTED = "services_started", OWNER_ADMISSION = "owner_admission" } },
	{ "APPROVAL_REASON", "approval reason", { TIMEOUT = "approval_timeout", STOPPED = "approval_watch_stopped" } },
	{ "IDENTITY_REFUSAL", "identity refusal",
		{ RUNTIME = "capture_identity_refused", APP = "capture_app_identity_refused" } },
	{ "IDENTITY_PROOF", "identity proof", { RUNTIME = "runtime" } },
}

local function register_names(helpers)
	local Names = require("keyboard.engine.runtime_install_names")
	helpers.it("holds each name once and refuses a typo or a new one", function()
		for _, entry in ipairs(NAMES) do
			local held = Names[entry[1]]
			for name, value in pairs(entry[3]) do helpers.assert_eq(held[name], value, entry[1] .. "." .. name) end
			local count = 0
			for _ in pairs(held) do count = count + 1 end
			local expected = 0
			for _ in pairs(entry[3]) do expected = expected + 1 end
			helpers.assert_eq(count, expected, entry[1] .. " holds nothing else")
			refused(helpers, function() local _ = held.TYPO end, "unknown remap install " .. entry[2] .. " TYPO", true)
			refused(helpers, function() held.ADDED = "x" end,
				"the remap install " .. entry[2] .. " names are fixed: ADDED", true)
		end
	end)
end

local function register_editors(helpers)
	local Editors = require("keyboard.engine.setting_editors")
	helpers.it("names a setting the same way whatever order its fields were written in", function()
		helpers.assert_eq(Editors.key({ slot = "tap", family = "tap_hold" }), "family=tap_hold\0slot=tap")
		helpers.assert_true(Editors.key({ ab = "c" }) ~= Editors.key({ a = "bc" }))
		for _, ref in ipairs({ "tap", {}, { slot = 1 }, { [1] = "a" } }) do helpers.assert_nil(Editors.key(ref)) end
	end)

	helpers.it("opens the latest editor offered for a setting, and nothing else", function()
		local opened = {}
		local ref = { family = "contract_editors", key = "one" }
		helpers.assert_eq(Editors.has(ref), false)
		Editors.offer(ref, function() opened[#opened + 1] = "first" end)
		Editors.offer(ref, function() opened[#opened + 1] = "second" end)
		helpers.assert_eq(Editors.has({ key = "one", family = "contract_editors" }), true)
		helpers.assert_eq(Editors.open(ref), true)
		helpers.assert_eq(opened, { "second" })
		helpers.assert_eq(Editors.open({ family = "contract_editors", key = "two" }), false)
		helpers.assert_eq(Editors.open(nil), false)
		helpers.assert_eq(Editors.has(nil), false)
	end)

	helpers.it("refuses an offer without its setting or its opener", function()
		local message = "A setting editor needs its reference and its opener."
		refused(helpers, function() Editors.offer({}, function() end) end, message, true)
		refused(helpers, function() Editors.offer({ family = "x" }, "picker") end, message, true)
	end)
end

local function register_desktops(helpers)
	local Nav = require("keyboard.engine.desktop_navigation")
	helpers.it("blames the caller for a desktop it cannot place", function()
		for _, case in ipairs({
			{ 0, 0, Nav.NEXT, true, "the desktop count must be a whole number >= 1, got 0" },
			{ 3, 3, Nav.NEXT, true, "index 3 is outside the 3 desktop(s)" },
			{ 0, 3, "up", true, "unknown direction 'up'" },
			{ 0, 3, Nav.NEXT, 1, "wrap must be a boolean, got number" },
		}) do
			refused(helpers, function() Nav.target(case[1], case[2], case[3], case[4]) end,
				"desktop_navigation: " .. case[5], true)
		end
	end)
end

--- Registers the checks.
--- @param helpers table The driver's describe/it/assertion functions.
function M.register(helpers)
	helpers.describe("small keyboard rules (shared-keyboard-small-rules)", function()
		register_names(helpers)
		register_editors(helpers)
		register_desktops(helpers)
	end)
end

return M
