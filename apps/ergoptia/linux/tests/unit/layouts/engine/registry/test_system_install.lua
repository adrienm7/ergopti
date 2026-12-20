--- tests/unit/layouts/engine/registry/test_system_install.lua

--- ==============================================================================
--- MODULE: Layout Install For All Users (Linux)
--- DESCRIPTION:
--- « Install for all users » runs the system XKB installer through pkexec
--- (layouts/engine/registry/system_install.lua, registry.lua install_system).
--- These tests replay it with injected children that record their argument
--- vectors and answer scripted results: the declared layouts, the exact
--- argument vectors of the detection, the privileged run and the activation,
--- and each failure code (pkexec absent, authentication dismissed or refused,
--- script failure, an undeclared layout, a sandboxed installation).
--- ==============================================================================

local helpers = require("tests.helpers")

local MANAGED_PYTHON = "/data/ergopti/runtime/python/cpython-3.11.16/python/bin/python3"
local SCRIPT = "/pkg/linux/xkb_system/xkb_installation/install.sh"
local DETECT = "/pkg/linux/xkb_system/xkb_installation/detect_installation_method.sh"
local CLEAN = { exit_code = 0, stdout = "Session graphique : wayland\nMETHOD=clean\n", stderr = "" }
local OK_RUN = { exit_code = 0, stdout = "", stderr = "" }

--- Asserts a value is exactly false.
--- @param value any
--- @param message string|nil
local function assert_false(value, message) helpers.assert_eq(value, false, message) end

--- The registry with injected children.
--- @param options table|nil { runs, kind, pkexec, script, deferred }
--- @return table module, table deps, table state
local function registry(options)
	options = options or {}
	local Registry = helpers.load_module("layouts.engine.registry.registry")
	Registry._reset()
	local state = { runs = {}, pending = {} }
	local runs = options.runs or {}
	local deps = {
		settings = assert(Registry.settings()),
		install_kind = options.kind or "package",
		system_installer = options.script ~= false and SCRIPT or nil,
		-- The snapshot reads an empty installed record and no shipped catalogue.
		local_dir = "/cfg/layouts/",
		read = function() return nil end,
		exists = function() return false end,
		decode_json = require("core.text.engine.json").decode,
		has_program = function(name)
			state.probed = name
			return options.pkexec ~= false
		end,
		python = function(callback) callback(true, MANAGED_PYTHON) end,
		run = function(program, args, run_options, callback)
			state.runs[#state.runs + 1] = { program = program, args = args, options = run_options }
			if options.deferred then
				state.pending[#state.pending + 1] = callback
				return true
			end
			callback(assert(table.remove(runs, 1), "unexpected process run"))
			return true
		end,
	}
	return Registry, deps, state
end

--- Runs install_system and returns its single terminal result.
--- @param Registry table
--- @param id string
--- @param deps table
--- @return table { calls, ok, detail, extra }
local function install(Registry, id, deps)
	local result = { calls = 0 }
	result.dispatched = Registry.install_system(id, function(ok, detail, extra)
		result.calls = result.calls + 1
		result.ok, result.detail, result.extra = ok, detail, extra
	end, deps)
	helpers.assert_eq(result.calls, 1, "on_done must be called exactly once")
	return result
end

--- The expected argument vector of one install.sh phase.
--- @param variant string
--- @param ansi boolean
--- @param phase string
--- @return table
local function script_args(variant, ansi, phase)
	local args = { SCRIPT, "--yes", "--offline", "--installation-method", "clean", "--version",
		require("layouts.engine.registry.system_install").VERSION, "--variant", variant }
	if ansi then args[#args + 1] = "--ansi" end
	for _, value in ipairs({ "--python", MANAGED_PYTHON, phase }) do args[#args + 1] = value end
	return args
end

helpers.describe("layout manager (Linux): install for all users", function()
	helpers.it("declares the Ergopti layouts install.sh knows and greys the rest with a reason", function()
		local Registry, deps = registry()
		local Bridge = require("layouts.engine.manager_bridge")
		local capability = Registry.capabilities(deps).install_system
		helpers.assert_eq(capability, {
			scope = "listed",
			ids = { "ergopti", "ergopti_ansi", "ergopti_plus", "ergopti_plus_ansi" },
			reason = "layout_manager.reason_system_install_linux",
		})
		helpers.assert_true(Bridge.capability_covers(capability, "ergopti_plus"))
		assert_false(Bridge.capability_covers(capability, "ergol"),
			"a layout without system files is greyed")
		helpers.assert_eq(Registry.capabilities(deps).add_source.scope, "none")
		-- Unusable collaborators still declare the action: its run says what is wrong.
		helpers.assert_eq(Registry.capabilities(nil).install_system.scope, "listed")
	end)

	helpers.it("greys the action in a Flatpak or an AppImage, which cannot run pkexec's script", function()
		for _, kind in ipairs({ "flatpak", "appimage" }) do
			local Registry, deps, state = registry({ kind = kind })
			helpers.assert_eq(Registry.capabilities(deps).install_system,
				{ scope = "none", reason = "layout_manager.reason_system_install_linux_sandbox" }, kind)
			local result = install(Registry, "ergopti", deps)
			assert_false(result.ok, kind)
			helpers.assert_eq(result.detail, "unsupported_platform", kind)
			helpers.assert_eq(#state.runs, 0, kind .. ": nothing runs")
		end
	end)

	helpers.it("detects the method as the user, installs as root through pkexec, activates as the user", function()
		local Registry, deps, state = registry({ runs = { CLEAN, OK_RUN, OK_RUN } })
		local result = install(Registry, "ergopti_plus_ansi", deps)
		helpers.assert_true(result.dispatched)
		helpers.assert_true(result.ok, tostring(result.detail) .. " " .. tostring(result.extra))
		helpers.assert_eq(result.detail.method, "clean")
		helpers.assert_eq(state.probed, "pkexec")
		helpers.assert_eq(#state.runs, 3)
		helpers.assert_eq(state.runs[1].program, "/bin/bash")
		helpers.assert_eq(state.runs[1].args, { DETECT })
		helpers.assert_eq(state.runs[2].program, "pkexec")
		local privileged = { "/bin/bash" }
		for _, value in ipairs(script_args("ergopti_plus", true, "--skip-activation")) do privileged[#privileged + 1] = value end
		helpers.assert_eq(state.runs[2].args, privileged, "a fixed script and a variant from the fixed map")
		helpers.assert_true(state.runs[2].options.timeout_ms >= 300000, "the password prompt waits for the user")
		helpers.assert_eq(state.runs[3].program, "/bin/bash")
		helpers.assert_eq(state.runs[3].args, script_args("ergopti_plus", true, "--activate-only"))
		helpers.assert_eq(Registry.snapshot(deps).busy, nil, "the slot is released")
	end)

	helpers.it("passes the legacy method the session detection printed, even from its exit 1", function()
		local legacy = { exit_code = 1, stdout = "METHOD=legacy\n", stderr = "", error = "bash exited with code 1" }
		local Registry, deps, state = registry({ runs = { legacy, OK_RUN, OK_RUN } })
		local result = install(Registry, "ergopti", deps)
		helpers.assert_true(result.ok, tostring(result.extra))
		helpers.assert_eq(state.runs[2].args[6], "legacy")
		helpers.assert_eq(state.runs[3].args[5], "legacy")
	end)

	helpers.it("fails fast with pkexec_missing when pkexec is not installed", function()
		local Registry, deps, state = registry({ pkexec = false })
		local result = install(Registry, "ergopti", deps)
		assert_false(result.ok)
		helpers.assert_eq(result.detail, "pkexec_missing")
		helpers.assert_eq(#state.runs, 0)
		-- Removed between the probe and the spawn: the same code.
		local Again, deps_again = registry({ runs = { CLEAN, { exit_code = -1, stdout = "", stderr = "",
			error = "cannot start pkexec", not_found = true } } })
		helpers.assert_eq(install(Again, "ergopti", deps_again).detail, "pkexec_missing")
	end)

	helpers.it("reports auth_cancelled when the authentication is dismissed (126) or refused (127)", function()
		for _, code in ipairs({ 126, 127 }) do
			local Registry, deps, state = registry({ runs = { CLEAN,
				{ exit_code = code, stdout = "", stderr = "Error executing command as another user", error = "exited" } } })
			local result = install(Registry, "ergopti", deps)
			assert_false(result.ok, tostring(code))
			helpers.assert_eq(result.detail, "auth_cancelled", tostring(code))
			helpers.assert_eq(#state.runs, 2, "nothing is activated after a refusal")
			helpers.assert_eq(Registry.snapshot(deps).busy, nil, "the slot is released")
		end
	end)

	helpers.it("reports system_install_failed with the script's words when it fails", function()
		local Registry, deps, state = registry({ runs = { CLEAN,
			{ exit_code = 4, stdout = "", stderr = "La disposition installée est inutilisable", error = "pkexec exited with code 4" } } })
		local result = install(Registry, "ergopti", deps)
		assert_false(result.ok)
		helpers.assert_eq(result.detail, "system_install_failed")
		helpers.assert_true(tostring(result.extra):find("inutilisable", 1, true) ~= nil, tostring(result.extra))
		helpers.assert_eq(#state.runs, 2)
		-- Files installed but the session refused the layout: still a failure, named so.
		local Again, deps_again = registry({ runs = { CLEAN, OK_RUN,
			{ exit_code = 4, stdout = "", stderr = "gsettings refused", error = "bash exited with code 4" } } })
		local activation = install(Again, "ergopti", deps_again)
		helpers.assert_eq(activation.detail, "system_install_failed")
		helpers.assert_true(tostring(activation.extra):find("not activated", 1, true) ~= nil)
		-- No method detected: nothing runs as root.
		local Undetected, deps_undetected, undetected_state = registry({ runs = { OK_RUN } })
		helpers.assert_eq(install(Undetected, "ergopti", deps_undetected).detail, "system_install_failed")
		helpers.assert_eq(#undetected_state.runs, 1)
	end)

	helpers.it("refuses a layout outside the declaration and a driver without the script", function()
		local Registry, deps, state = registry()
		for _, id in ipairs({ "ergol", "bepo", "../ergopti", "ergopti_plus_plus" }) do
			local result = install(Registry, id, deps)
			assert_false(result.dispatched, id)
			helpers.assert_eq(result.detail, "unsupported_platform", id)
		end
		helpers.assert_eq(#state.runs, 0)
		local Bare, bare_deps, bare_state = registry({ script = false })
		helpers.assert_eq(install(Bare, "ergopti", bare_deps).detail, "helpers_missing")
		helpers.assert_eq(#bare_state.runs, 0)
	end)

	helpers.it("holds the layout operation slot while the password prompt waits", function()
		local Registry, deps, state = registry({ deferred = true })
		local first
		helpers.assert_true(Registry.install_system("ergopti", function(...) first = { ... } end, deps))
		helpers.assert_eq(Registry.snapshot(deps).busy, { id = "ergopti", action = "install_system" })
		local second = install(Registry, "ergopti_plus", deps)
		helpers.assert_eq(second.detail, "busy")
		table.remove(state.pending, 1)(CLEAN)
		table.remove(state.pending, 1)({ exit_code = 126, stdout = "", stderr = "", error = "exited" })
		helpers.assert_eq(first, { false, "auth_cancelled", first[3] })
		helpers.assert_eq(Registry.snapshot(deps).busy, nil)
	end)

	helpers.it("installs the newest shipped version, whose files exist for every declared layout", function()
		local SystemInstall = require("layouts.engine.registry.system_install")
		local root = helpers.driver_root() .. "/../../../" .. require("core.text.engine.repo_paths").ids["ergopti.linux"]
		local newest = nil
		local listing = assert(io.popen("ls -1 '" .. root .. "'"))
		for name in listing:lines() do
			local major, minor, patch = name:match("^v(%d+)_(%d+)_(%d+)$")
			if major then
				local key = tonumber(major) * 1000000 + tonumber(minor) * 1000 + tonumber(patch)
				if newest == nil or key > newest.key then newest = { key = key, name = name } end
			end
		end
		listing:close()
		helpers.assert_eq(SystemInstall.VERSION, newest and newest.name, "the newest layout folder is installed")
		local suffix = SystemInstall.VERSION:sub(2)
		for id, spec in pairs(SystemInstall.LAYOUTS) do
			local name = "Ergopti_v" .. suffix .. (spec.variant == "ergopti_plus" and "_plus" or "")
				.. (spec.ansi and "_ansi" or "") .. ".xkb"
			local handle = io.open(root .. "/" .. SystemInstall.VERSION .. "/" .. name, "rb")
			helpers.assert_true(handle ~= nil, id .. ": " .. name)
			if handle then handle:close() end
		end
		local checkout = SystemInstall.script_path(helpers.driver_root(), function(path)
			local handle = io.open(path, "rb")
			if handle then handle:close() end
			return handle ~= nil
		end)
		helpers.assert_true(type(checkout) == "string" and checkout:sub(-#"/xkb_installation/install.sh")
			== "/xkb_installation/install.sh", tostring(checkout))
	end)
end)
