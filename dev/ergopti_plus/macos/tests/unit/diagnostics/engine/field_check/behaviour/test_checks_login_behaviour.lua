--- tests/unit/diagnostics/engine/field_check/behaviour/test_checks_login_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Definitions, Login Items Behaviour
--- DESCRIPTION:
--- The guardian registration verdicts, the bounded tool calls, the agent listing and
--- the background item parsers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_checks_fixture")

local with_checks = Fixture.with_checks
local run = Fixture.run
local make_ports = Fixture.make_ports





-- ===============================
-- ===============================
-- ======= 1/ Login Items ========
-- ===============================
-- ===============================

local APP_PATH = "/Applications/Driver.app"

local function login_ports(overrides)
	local ports, world = make_ports({
		app_path = function() return APP_PATH end,
		login_startup_status = function(callback) callback("enabled") end,
		guardian_registration_note = function() return nil end,
	})
	for name, value in pairs(overrides or {}) do ports[name] = value end
	return ports, world
end

helpers.describe("field checks: login item details", function()
	helpers.it("fails only a refused reset or a legacy registration that is not ready", function()
		for _, case in ipairs({
			{ "developer_adhoc_reset_refused", "ready", "fail:developer_adhoc_reset_refused:ready" },
			{ "developer_adhoc_legacy_only", nil, "fail:developer_adhoc_legacy_only:unknown" },
			{ "developer_adhoc_legacy_only", "ready", "info:developer_adhoc_legacy_only:ready" },
			{ "developer_adhoc_reset_deferred", "off", "info:developer_adhoc_reset_deferred:off" },
		}) do
			local _, by_id = run("login_items", login_ports({
				guardian_registration_note = function() return case[1], case[2] end,
			}))
			helpers.assert_eq(by_id.guardian_registration, case[3])
		end
	end)

	helpers.it("records an empty Mac in order", function()
		local list = run("login_items", (login_ports()))
		helpers.assert_eq(list, {
			"this_copy_known=info:yes", "guardian_registration=info:no_reset:unknown",
			"main_app_login_item=info:enabled", "btm_state=skip:no_tool",
			"agents_this_copy=info:0", "agents_other_copy=info:0",
		})
	end)

	helpers.it("bounds each tool and reads a padded user id only from a successful call", function()
		local function scan(id_answer)
			local ports, world = login_ports()
			world.existing["/usr/bin/sfltool"] = true
			world.outputs["/usr/bin/id -u"] = id_answer
			local _, by_id = run("login_items", ports)
			return by_id.btm_state, world.commands
		end
		local state, commands = scan({ 0, "  501 \n" })
		helpers.assert_eq(state, "info:readable")
		helpers.assert_eq(commands, { "/usr/bin/id -u @5", "/usr/bin/sfltool dumpbtm @20" })
		helpers.assert_eq(scan({ 0, "uid 501" }), "info:readable_all_users")
		helpers.assert_eq(scan({ 1, "501" }), "info:readable_all_users")
	end)
end)

helpers.describe("field checks: launch agents", function()
	helpers.it("scans the user's agents first, and the system's alone without a home", function()
		local function scan(home)
			local ports, world = login_ports({ home = function() return home end })
			world.existing["/Users/jane/Library/LaunchAgents"] = true
			world.existing["/Library/LaunchAgents"] = true
			world.outputs["/usr/bin/grep"] = { 2, "/x.plist\n" }
			local _, by_id = run("login_items", ports)
			helpers.assert_eq(by_id.agents_other_copy, "info:0")
			helpers.assert_nil(by_id.agent_item_1, "a failed search lists nothing")
			return world.commands
		end
		helpers.assert_eq(scan("/Users/jane"), {
			"/usr/bin/grep -rlisaE -- ergopti|hammerspoon /Users/jane/Library/LaunchAgents @5",
			"/usr/bin/grep -rlisaE -- ergopti|hammerspoon /Library/LaunchAgents @5",
		})
		helpers.assert_eq(scan(nil), { "/usr/bin/grep -rlisaE -- ergopti|hammerspoon /Library/LaunchAgents @5" })
	end)

	helpers.it("reads each agent with plutil, trimmed, and ignores the output of a failure", function()
		local function agent(label, arguments, program)
			local ports, world = login_ports()
			world.existing["/Library/LaunchAgents"] = true
			world.outputs["/usr/bin/grep"] = { 0, "/L/a.plist\n" }
			world.outputs["/usr/bin/plutil -extract Label raw -o - -- /L/a.plist"] = label
			world.outputs["/usr/bin/plutil -extract ProgramArguments.0 raw -o - -- /L/a.plist"] = arguments
			world.outputs["/usr/bin/plutil -extract Program raw -o - -- /L/a.plist"] = program
			local _, by_id = run("login_items", ports)
			return by_id.agent_item_1, world.commands
		end
		local value, commands = agent({ 0, " a.b \n" }, { 0, APP_PATH .. "\n" }, { 0, "/other" })
		helpers.assert_eq(value, "info:a.b:this:unk")
		helpers.assert_eq(commands, {
			"/usr/bin/grep -rlisaE -- ergopti|hammerspoon /Library/LaunchAgents @5",
			"/usr/bin/plutil -extract Label raw -o - -- /L/a.plist @5",
			"/usr/bin/plutil -extract ProgramArguments.0 raw -o - -- /L/a.plist @5",
		})
		value, commands = agent({ 0, "\n" }, { 1, "/other" }, { 0, APP_PATH .. "\n" })
		helpers.assert_eq(value, "info:unnamed:this:unk")
		helpers.assert_eq(commands[4], "/usr/bin/plutil -extract Program raw -o - -- /L/a.plist @5")
		helpers.assert_eq(agent({ 1, "a.b" }, { 1, "" }, { 1, "/other" }), "info:unnamed:unk:unk")
	end)

	helpers.it("lists three agents and cuts an identifier at 36 characters", function()
		local ports, world = login_ports()
		world.existing["/Library/LaunchAgents"] = true
		world.outputs["/usr/bin/grep"] = { 0, "/1\n/2\n/3\n/4\n" }
		world.outputs["/usr/bin/plutil"] = { 0, "abcdefghij.abcdefghij.abcdefghij.abcdefghij" }
		local _, by_id = run("login_items", ports)
		helpers.assert_eq(by_id.agent_item_3, "info:abcdefghij.abcdefghij.abcdefghij.abc:unk:unk")
		helpers.assert_nil(by_id.agent_item_4)
	end)
end)

helpers.describe("field checks: background item parsing", function()
	helpers.it("finds our name in any one field of a background item", function()
		with_checks(function(Checks)
			for _, field in ipairs({ "Name: ERGOPTI", "Identifier: x.ergopti", "URL: file:///Hammerspoon.app/",
				"Executable Path: /a/hammerspoon" }) do
				helpers.assert_eq(#Checks.parse_btm(" #1:\n  " .. field .. "\n"), 1, field)
			end
			helpers.assert_eq(Checks.parse_btm(" #1:\n  URL: file:///Ergopti.app/\n")[1].identifier, "unnamed")
			helpers.assert_eq(Checks.parse_btm(" #1:\n  Identifier: 12.org.hammerspoon\n")[1].identifier,
				"org.hammerspoon")
		end)
	end)

	helpers.it("closes an entry at the next section and reads a numeric user id", function()
		with_checks(function(Checks)
			local dump = "Records for UID 501\n #1:\n  Name: Ergopti\nRecords for UID 502\n  Name: Other\n"
			local entries = Checks.parse_btm(dump, 501)
			helpers.assert_eq(#entries, 1)
			helpers.assert_eq(entries[1].identifier, "unnamed")
		end)
	end)

	helpers.it("decodes a file address and refuses what is not an absolute path", function()
		with_checks(function(Checks)
			helpers.assert_eq(Checks.decode_location("file://localhost/A%20b/%c3%A9"), "/A b/é")
			helpers.assert_nil(Checks.decode_location("file://"))
			helpers.assert_nil(Checks.decode_location(12))
			helpers.assert_eq(Checks.classify_copy("/Applications/A.app", "/Applications/A.app//"), "this")
			helpers.assert_eq(Checks.classify_copy("/Applications/A.app", 5), "unknown")
		end)
	end)
end)
