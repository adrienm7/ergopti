--- tests/unit/diagnostics/adapters/field_check_ports/test_field_check_ports_launcher.lua

--- ==============================================================================
--- MODULE: Field Check Ports Launcher Roles (macOS)
--- DESCRIPTION:
--- How diagnostics/adapters/field_check_ports.lua reads the launcher's closed
--- answers, the application bundle and the owned runtime readiness.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_check_ports_fixture")
local Identifiers = require("core.text._generated.identifiers")

local with_ports = Fixture.with_ports
local lease = Fixture.lease

local BUNDLE = "/Applications/" .. Identifiers.app.bundle
local LAUNCHER = BUNDLE .. "/Contents/MacOS/" .. Identifiers.app.name





-- =================================
-- =================================
-- ======= 1/ Launcher Roles =======
-- =================================
-- =================================

--- Runs one launcher role port and scripts its child.
--- @param name string Port name.
--- @param launcher string|nil
--- @param code integer|nil
--- @param output string|nil
--- @return any answer, table world, integer answers
local function role(name, launcher, code, output)
	local value, calls, seen = "never", 0, nil
	with_ports({ ["keyboard.adapters.karabiner.lease_helper"] = lease(launcher) }, function(module, world)
		module.new()[name](function(state) value = state; calls = calls + 1 end)
		if world.spawns[1] then world.spawns[1].done(code, output, "") end
		seen = world
	end)
	return value, seen, calls
end

helpers.describe("field check ports: launcher roles", function()
	for _, case in ipairs({
		{ port = "login_startup_status", flag = "--login-startup", states = { "enabled", "disabled", "approval", "unavailable" },
			refused = "granted" },
		{ port = "input_monitoring_access", flag = "--input-monitoring", states = { "granted", "denied", "unknown" },
			refused = "enabled" },
	}) do
		helpers.it("reads only a closed state from " .. case.flag, function()
			for _, state in ipairs(case.states) do
				local answer, world = role(case.port, "/launcher", 0, state .. " \n")
				helpers.assert_eq(answer, state)
				helpers.assert_eq(world.spawns[1].executable, "/launcher")
				helpers.assert_eq(world.spawns[1].args, { case.flag, "status" })
				helpers.assert_eq(world.spawns[1].environment, { IDENTITY = "launcher" })
				helpers.assert_eq(world.timers[1].seconds, 5)
			end
			helpers.assert_nil((role(case.port, "/launcher", 0, case.refused .. "\n")))
			helpers.assert_nil((role(case.port, "/launcher", 0, "noise " .. case.states[1])))
			helpers.assert_nil((role(case.port, "/launcher", 1, case.states[1] .. "\n")))
			local answer, world, calls = role(case.port, nil, 0, "")
			helpers.assert_nil(answer)
			helpers.assert_eq(calls, 1)
			helpers.assert_eq(#world.spawns, 0)
		end)
	end

	helpers.it("names the running application bundle from its launcher path", function()
		for launcher, expected in pairs({ [LAUNCHER] = BUNDLE, ["/usr/bin/other"] = "/usr/bin/other" }) do
			with_ports({ ["keyboard.adapters.karabiner.lease_helper"] = lease(launcher) }, function(module)
				helpers.assert_eq(module.new().app_path(), expected)
				helpers.assert_eq(select("#", module.new().app_path()), 1)
			end)
		end
		with_ports({ ["keyboard.adapters.karabiner.lease_helper"] = lease(nil) }, function(module)
			helpers.assert_nil(module.new().app_path())
		end)
	end)
end)

--- Runs owned_readiness.
--- @param spec table { launcher, code, output, errors, identity, available }.
--- @return table readiness, table seen
local function readiness(spec)
	local readiness_out, seen = nil, {}
	with_ports({
		["keyboard.adapters.karabiner.lease_helper"] = lease(spec.launcher),
		["layouts.adapters.installed_physical_source"] = { new = function()
			return { available = function() return spec.available end } end },
		["keyboard.adapters.karabiner.coexistence"] = { new = function()
			return { describe = function(cb) cb({ helper_present = true, active_processes = 2 }) end } end },
		["diagnostics.adapters.runtime_owner_ports"] = { unpinned_count = function() return 1 end,
			virtual_hid_extension_version = function() return "1.8.0" end,
			artifact_receipt_state = function() return "absent" end },
		["diagnostics.engine.field_check.probes"] = { parse_signing_identity = function(text)
			seen.signing_text = text
			return spec.identity
		end },
		["keyboard.adapters.runtime.launcher_identity_diagnostic"] = {
			diagnose = function(runner, bundle, account, unused, cb)
				seen.diagnose = { runner, bundle, account, unused }
				cb({ result = true })
			end,
			account = function() return "account" end,
			verdict = function(result) seen.verdict_of = result; return "verdict" end,
		},
	}, function(module, world)
		module.new().owned_readiness(function(value) readiness_out = value end)
		if world.spawns[1] then world.spawns[1].done(spec.code, spec.output, spec.errors) end
		seen.world, seen.exec = world, module.exec
	end)
	return readiness_out, seen
end

helpers.describe("field check ports: owned runtime readiness", function()
	helpers.it("collects the facts, reads the signature and probes the bundle", function()
		local result, seen = readiness({ launcher = LAUNCHER, available = true, code = 0, output = "out",
			errors = "err", identity = "team:ABC" })
		helpers.assert_eq(result, { unpinned = 1, virtual_hid_version = "1.8.0", artifact = "absent", source = true,
			helper_present = true, active = 2, launcher_identity = "team:ABC", launcher_probe = "verdict" })
		helpers.assert_eq(seen.world.spawns[1].executable, "/usr/bin/codesign")
		helpers.assert_eq(seen.world.spawns[1].args, { "-dv", "--verbose=2", BUNDLE })
		helpers.assert_eq(seen.world.timers[1].seconds, 5)
		helpers.assert_eq(seen.signing_text, "out\nerr")
		helpers.assert_true(rawequal(seen.diagnose[1], seen.exec))
		helpers.assert_eq({ seen.diagnose[2], seen.diagnose[3] }, { BUNDLE, "account" })
		helpers.assert_eq(seen.verdict_of, { result = true })
	end)

	helpers.it("answers at once without a bundled launcher", function()
		for _, launcher in ipairs({ false, "/usr/local/bin/" .. Identifiers.app.name }) do
			local result, seen = readiness({ launcher = launcher or nil, available = "yes" })
			helpers.assert_eq(result.launcher_identity, "no_launcher")
			helpers.assert_eq(result.source, false, "only a literal true is an available source")
			helpers.assert_eq(#seen.world.spawns, 0)
		end
	end)

	helpers.it("names why the signature could not be read", function()
		local base = { launcher = LAUNCHER, identity = "unknown" }
		base.code = 1
		helpers.assert_eq((readiness(base)).launcher_identity, "exit_1")
		base.code = nil
		helpers.assert_eq((readiness(base)).launcher_identity, "timeout")
		base.code, base.identity = 1, "unsigned"
		helpers.assert_eq((readiness(base)).launcher_identity, "unsigned")
	end)
end)
