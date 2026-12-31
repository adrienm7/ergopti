--- tests/unit/core/lifecycle/engine/test_launcher_environment_names.lua

--- ==============================================================================
--- MODULE: Launcher Environment Names
--- DESCRIPTION:
--- Pins the names the Swift launcher exports, which of them never reach a child
--- process, and the copy a child gets when it asks for nothing more.
---
--- WHY:
--- The boot trail lists these names as present or missing. A misspelled one reads
--- as a launcher too old to export it, and sends the reader after the wrong app.
--- ==============================================================================

local helpers = require("tests.helpers")
local Environment = require("core.lifecycle.engine.launcher_environment")

local MANAGED = { "ERGOPTI_KEYBOARD_GEOMETRY_V1", "ERGOPTI_LAUNCHER_PID", "ERGOPTI_LAUNCHER_BUNDLE_ID",
	"ERGOPTI_LOG_PORT", "ERGOPTI_LOG_TOKEN" }
local INFORMATIONAL = { "ERGOPTI_LAUNCHER_VERSION", "ERGOPTI_CONFIG_DIR", "ERGOPTI_PATHS_FILE",
	"ERGOPTI_LAUNCHER_EXECUTABLE", "ERGOPTI_REMAP_GUARDIAN_STATUS", "ERGOPTI_LAUNCHER_DEVICE",
	"ERGOPTI_LAUNCHER_INODE", "ERGOPTI_FATAL_REPORT_FILE", "ERGOPTI_LAUNCHER_LOG_FILE" }

helpers.describe("launcher environment: its names", function()
	helpers.it("are reported one by one, the managed ones first", function()
		local consent = require("core.text._generated.identifiers").macos_host.update_consent_token_env
		local expected = table.move(MANAGED, 1, #MANAGED, 1, {})
		expected[#expected + 1] = consent
		helpers.assert_eq(Environment.managed_keys(), expected)
		table.move(INFORMATIONAL, 1, #INFORMATIONAL, #expected + 1, expected)
		local present, missing = Environment.presence(function() return "set" end)
		helpers.assert_eq({ present, missing }, { expected, {} })
	end)

	helpers.it("leave the managed ones out of a child's copy, which needs no override", function()
		local native = { PATH = "/usr/bin", ERGOPTI_CONFIG_DIR = "/c" }
		for _, name in ipairs(MANAGED) do native[name] = "secret" end
		helpers.assert_eq({ Environment.child_copy(native) }, { { PATH = "/usr/bin", ERGOPTI_CONFIG_DIR = "/c" } })
	end)
end)

return true
