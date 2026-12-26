--- tests/unit/apps/test_launcher_redaction_mutation.lua

--- ==============================================================================
--- MODULE: AppLauncher Adapter Redaction Guards
--- DESCRIPTION:
--- The diagnostics of apps/adapters/launcher.lua for the inputs that stress its
--- redaction: many arguments of one length, a launch without a target, and a
--- program whose name is an ordinary word.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "apps.adapters.launcher", "core.logger.engine.logger", "core.process.adapters.shell_runner",
	"platform.focus.running_application" }
local SCOPE = "apps.adapters.launcher"

--- Runs a scenario against a fresh launcher whose native calls fail as asked.
--- @param failure string The error both native launches raise.
--- @param scenario function fn(launcher, lines)
local function with_failing_launcher(failure, scenario)
	helpers.with_fresh_modules(MODULES, function()
		local original_hs = rawget(_G, "hs")
		local lines = {}
		local logger = {}
		for _, level in ipairs({ "info", "warn", "error", "debug" }) do
			logger[level] = function(scope, text, ...)
				lines[#lines + 1] = { level, scope, string.format(text, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function() error(failure, 0) end }
		package.loaded["platform.focus.running_application"] = { by_name = function() return nil end }
		_G.hs = { application = { launchOrFocus = function() error(failure, 0) end } }
		local ok, err = xpcall(function() scenario(require("apps.adapters.launcher"), lines) end, debug.traceback)
		_G.hs = original_hs
		if not ok then error(err, 0) end
	end)
end

helpers.describe("launcher redaction", function()
	helpers.it("logs one redacted failure for many arguments of the same length", function()
		local args = {}
		for index = 10, 49 do args[#args + 1] = "secret-" .. index end
		with_failing_launcher("refused secret-10 and secret-49", function(launcher, lines)
			launcher.launchWithArgs("Safari", args)
			helpers.assert_eq(lines, { { "error", SCOPE,
				"Launch of 'Safari' with arguments failed: refused <argument> and <argument>." } })
		end)
	end)

	helpers.it("keeps every word of a native error when no target was given", function()
		with_failing_launcher("the window list was mutated during the launch", function(launcher, lines)
			helpers.assert_eq(launcher.launch(nil), false)
			helpers.assert_eq(lines, { { "error", SCOPE,
				"Launch of 'unknown' failed: the window list was mutated during the launch." } })
		end)
	end)

	helpers.it("names a program by its file name, whatever that word is", function()
		with_failing_launcher("unused", function(launcher)
			helpers.assert_eq(launcher.program_name("/usr/local/bin/mutated"), "mutated")
		end)
	end)
end)
