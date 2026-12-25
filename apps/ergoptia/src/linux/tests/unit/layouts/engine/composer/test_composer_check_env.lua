--- tests/unit/layouts/engine/composer/test_composer_check_env.lua

--- ==============================================================================
--- MODULE: Layout Composer Check Wiring (Linux)
--- DESCRIPTION:
--- The shared check runs the same steps on every OS; what is Linux's own is what
--- it is given: which composition it looks for, the registry it saves through,
--- when a missing Python skips it, and what counts as a layout ready to type.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logged = require("tests.support.layouts.engine.logged_module")

local SETTINGS = { id = "composed", folder = "composer", declaration_file = "composition.json" }

--- A registry that knows its settings and its Python failure code.
local function registry(settings, problem)
	return { FAILURE_PYTHON = "python_missing", composer_settings = function() return settings, problem end,
		snapshot = function(deps) return { installed = {}, seen = deps } end }
end

helpers.describe("layout composer check wiring (Linux)", function()
	helpers.it("looks for the user's own composition, through the registry it was given", function()
		local Check, logged = Logged.load("layouts.engine.composer.check")
		local Registry, deps = registry(SETTINGS), {}
		local env, problem = nil, nil
		Logged.with({ ["core.logger.engine.shim"] = { warn = function(tag, message, value) logged.warn[1] = { tag, message, value } end } }, function()
			env, problem = Check.env({ registry = Registry, deps = deps, config_dir = "/cfg/", exists = "exists" })
		end)
		helpers.assert_nil(problem)
		helpers.assert_eq({ env.composer_id, env.declaration_path }, { "composed", "/cfg/composer/composition.json" })
		helpers.assert_true(env.registry == Registry and env.deps == deps)
		helpers.assert_eq(env.exists, "exists")
		helpers.assert_eq(env.prerequisite_code, "python_missing", "without Python the check is skipped, not failed")
		helpers.assert_true(env.prerequisite_name ~= "")
		env.log("warn", "message %s", "value")
		helpers.assert_eq(logged.warn[1], { "layouts.engine.composer.check", "message %s", "value" })
	end)

	helpers.it("uses the settings it is handed before the registry's, and says why there are none", function()
		local Check = Logged.load("layouts.engine.composer.check")
		local env = Check.env({ registry = registry(nil, "unreadable"), settings = SETTINGS, config_dir = "/cfg/" })
		helpers.assert_eq(env.composer_id, "composed")
		helpers.assert_eq({ Check.env({ registry = registry(nil, "unreadable"), config_dir = "/cfg/" }) }, { nil, "unreadable" })
	end)

	helpers.it("wires the daemon's registry, folder and disk by default", function()
		local Check = Logged.load("layouts.engine.composer.check")
		local FileSystem = require("core.fs.adapters.file_system")
		Logged.with({ ["layouts.engine.registry.registry"] = registry(SETTINGS),
			["settings.engine.paths"] = { config = function(name) return "/home/cfg" .. name end } }, function()
			local env = Check.env()
			helpers.assert_eq(env.declaration_path, "/home/cfg/composer/composition.json")
			helpers.assert_true(env.exists == FileSystem.exists)
			helpers.assert_true(env.registry == package.loaded["layouts.engine.registry.registry"])
		end)
	end)

	helpers.it("reads its fixture through the reader it was given, and the copy through the registry", function()
		local Check = Logged.load("layouts.engine.composer.check")
		local Registry, paths, deps = registry(SETTINGS), {}, {}
		Registry.read_local_copy = function(id, given) return id .. (given == deps and " copy" or "") end
		local env = Check.env({ registry = Registry, config_dir = "/cfg/", deps = deps,
			read = function(path) paths[#paths + 1] = path; return "text" end })
		env.read_fixture()
		helpers.assert_true(#paths > 0, "the fixture is read with it")
		helpers.assert_eq(env.read_copy(), "composed copy")
		env = Check.env({ registry = Registry, config_dir = "/cfg/", read_fixture = function() return "given" end })
		helpers.assert_eq(env.read_fixture(), "given")
	end)

	helpers.it("calls a layout ready only when the installer verified it", function()
		local Check = Logged.load("layouts.engine.composer.check")
		local env = Check.env({ registry = registry(SETTINGS), config_dir = "/cfg/" })
		for _, case in ipairs({ { { verified = true }, "pass", "verified" }, { { verified = false }, "fail", "unverified" },
			{ { verified = "yes" }, "fail", "unverified" }, { {}, "fail", "unverified" }, { nil, "info", "not_reprobed" } }) do
			helpers.assert_eq({ env.host_ready(case[1]) }, { case[2], case[3] })
		end
	end)
end)
