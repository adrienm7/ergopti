--- tests/unit/core/lifecycle/engine/test_launcher_environment_refusals.lua

--- ==============================================================================
--- MODULE: Launcher Environment Refusals
--- DESCRIPTION:
--- Pins which entry each refusal of a child environment names, and which readback
--- of the native task proves that no launcher credential was inherited.
---
--- FEATURES & RATIONALE:
--- 1. The logger token is a credential: a helper that inherits it can write to the
---    driver's log, so a surviving key must fail the spawn.
--- 2. The caller logs the detail as the only reason a helper did not start.
--- ==============================================================================

local helpers = require("tests.helpers")
local LauncherEnvironment = require("core.lifecycle.engine.launcher_environment")

local TOKEN = "ERGOPTI_LOG_TOKEN"

local function assert_refused(results, first, detail)
	helpers.assert_eq(results.n, 2)
	helpers.assert_eq(results[1], first)
	helpers.assert_eq(results[2], detail)
end

helpers.describe("launcher environment: child copy", function()
	for _, case in ipairs({
		{ "a missing environment", { nil }, "native task environment is not a table" },
		{ "a text environment", { "PATH=/bin" }, "native task environment is not a table" },
		{ "a numeric key", { { [1] = "PATH=/bin" } }, "native task environment contains a non-string entry" },
		{ "a numeric value", { { PORT = 80 } }, "native task environment contains a non-string entry" },
		{ "text overrides", { {}, "PATH" }, "explicit child environment must be a plain table" },
		{ "overrides with a metatable", { {}, setmetatable({}, {}) }, "explicit child environment must be a plain table" },
		{ "a numeric override name", { {}, { "PATH" } }, "explicit child environment contains an invalid entry" },
		{ "an empty override name", { {}, { [""] = "x" } }, "explicit child environment contains an invalid entry" },
		{ "an override name with =", { {}, { ["A=B"] = "x" } }, "explicit child environment contains an invalid entry" },
		{ "an override name with a NUL", { {}, { ["A\0"] = "x" } }, "explicit child environment contains an invalid entry" },
		{ "a numeric override value", { {}, { A = 1 } }, "explicit child environment contains an invalid entry" },
		{ "an override value with a NUL", { {}, { A = "x\0" } }, "explicit child environment contains an invalid entry" },
		{ "a launcher key as an override", { {}, { [TOKEN] = "x" } },
			"explicit child environment contains launcher-only authority: " .. TOKEN },
	}) do
		helpers.it("refuses " .. case[1], function()
			assert_refused(table.pack(LauncherEnvironment.child_copy(case[2][1], case[2][2])), nil, case[3])
		end)
	end

	helpers.it("removes every launcher key, keeps the rest and lets overrides win", function()
		local native = { PATH = "/bin", LANG = "", KEPT = "a=b" }
		for _, name in ipairs(LauncherEnvironment.managed_keys()) do native[name] = "secret" end
		local copy, detail = LauncherEnvironment.child_copy(native, { LANG = "fr", ADDED = "" })
		helpers.assert_eq(copy, { PATH = "/bin", LANG = "fr", KEPT = "a=b", ADDED = "" })
		helpers.assert_nil(detail)
		helpers.assert_eq(native.LANG, "", "the native table is not written")
		helpers.assert_eq(native[TOKEN], "secret")
	end)
end)

helpers.describe("launcher environment: native readback", function()
	for _, case in ipairs({
		{ "a missing expectation", nil, {}, "native task environment readback is not a table" },
		{ "a missing readback", {}, nil, "native task environment readback is not a table" },
		{ "a launcher key that survived", { [TOKEN] = "x" }, { [TOKEN] = "x" },
			"launcher-only environment key survived native sanitization: " .. TOKEN },
		{ "a changed value", { PATH = "/bin" }, { PATH = "/sbin" },
			"native task environment readback changed required key: PATH" },
		{ "a lost key", { PATH = "/bin" }, {}, "native task environment readback changed required key: PATH" },
		{ "an added key", { PATH = "/bin" }, { PATH = "/bin", EXTRA = "" },
			"native task environment readback added unexpected key: EXTRA" },
	}) do
		helpers.it("refuses " .. case[1], function()
			assert_refused(table.pack(LauncherEnvironment.verify_child_copy(case[2], case[3])), false, case[4])
		end)
	end

	helpers.it("accepts the exact copy", function()
		local valid, detail = LauncherEnvironment.verify_child_copy({ PATH = "/bin", A = "" }, { A = "", PATH = "/bin" })
		helpers.assert_eq(valid, true)
		helpers.assert_nil(detail)
	end)
end)

helpers.describe("launcher environment: presence", function()
	helpers.it("counts an empty, non-text or unreadable value as missing", function()
		local answers = { ERGOPTI_LAUNCHER_PID = "42", ERGOPTI_LOG_PORT = "", ERGOPTI_CONFIG_DIR = 9 }
		local present, missing = LauncherEnvironment.presence(function(name)
			if name == TOKEN then error("unreadable") end
			return answers[name]
		end)
		helpers.assert_eq(present, { "ERGOPTI_LAUNCHER_PID" })
		local listed = {}
		for _, name in ipairs(missing) do listed[name] = true end
		for _, name in ipairs({ TOKEN, "ERGOPTI_LOG_PORT", "ERGOPTI_CONFIG_DIR", "ERGOPTI_LAUNCHER_LOG_FILE" }) do
			helpers.assert_eq(listed[name], true, name)
		end
		helpers.assert_nil(listed.ERGOPTI_LAUNCHER_PID)
	end)
end)

return true
