--- tests/unit/diagnostics/engine/field_check/behaviour/test_checks_lease_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Definitions, Lease Behaviour
--- DESCRIPTION:
--- Each lease fact on its own, with the exact commands and time limits of the lease
--- check.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_checks_fixture")

local run = Fixture.run
local make_ports = Fixture.make_ports

local CLI = "/Library/Application Support/org.pqrs/Karabiner-Elements/bin/karabiner_cli"





-- =========================
-- =========================
-- ======= 1/ Lease ========
-- =========================
-- =========================

--- Lease ports over one remap answer.
local function lease_ports(remap, overrides)
	local ports, world = make_ports({
		remap_facts = function() return remap end,
		health_counts = function() return {} end,
		swallowed_keys = function() return 0 end,
		deploy_facts = function() return nil end,
	})
	for name, value in pairs(overrides or {}) do ports[name] = value end
	return ports, world
end

local READY = { enabled = true, phase = "ready", guardian = "ready" }

helpers.describe("field checks: lease steps", function()
	helpers.it("records the whole healthy lease in order and runs two commands", function()
		local ports, world = lease_ports(READY)
		world.existing[CLI] = true
		world.outputs[CLI .. " --version"] = { 0, "16.0.0" }
		local list = run("lease", ports)
		helpers.assert_eq(list, {
			"cli_present=pass:yes", "integration_enabled=info:yes", "lease_phase=pass:ready",
			"guardian_state=pass:ready", "config_present=info:no", "lease_failures=pass:0", "key_losses=pass:0",
			"swallowed_keys=pass:0", "lease_failure_kinds=info:none", "deploy_write_ms=info:none",
			"deploy_kb=info:none", "deploy_fork_ms=info:none", "deploy_write_verdict=info:none",
			"cli_version=pass:16.0.0", "memory_free_percent=info:unparsed",
		})
		helpers.assert_eq(world.commands, { CLI .. " --version @5", "/usr/bin/memory_pressure  @5" })
	end)

	helpers.it("records a disabled integration without waiting for a guardian", function()
		local list = run("lease", lease_ports({ enabled = false, phase = "failed", guardian = "unknown" }))
		helpers.assert_eq(list[1], "cli_present=pass:no")
		helpers.assert_eq(list[2], "integration_enabled=info:no")
		helpers.assert_eq(list[3], "lease_phase=skip:failed")
		helpers.assert_eq(list[4], "guardian_state=skip:unknown")
		helpers.assert_eq(list[14], "cli_version=skip:no_cli")
	end)

	helpers.it("fails each unusable phase and no other", function()
		for phase, state in pairs({ failed = "fail", fencing = "fail", recovering = "fail", uninitialized = "fail",
			idle = "pass", ready = "pass" }) do
			local _, by_id = run("lease", lease_ports({ enabled = true, phase = phase, guardian = "ready" }))
			helpers.assert_eq(by_id.lease_phase, state .. ":" .. phase, phase)
			helpers.assert_nil(by_id.guardian_wait, "an answer already there is not waited for")
		end
	end)

	helpers.it("polls every half second and needs the after port only to wait", function()
		local reads, delays = 0, {}
		local ports = lease_ports(READY, {
			remap_facts = function()
				reads = reads + 1
				return { enabled = true, phase = "idle", guardian = reads == 1 and "unknown" or "ready" }
			end,
			after = function(seconds, callback) delays[#delays + 1] = seconds; callback() end,
		})
		local _, by_id = run("lease", ports)
		helpers.assert_eq(delays, { 0.5 })
		helpers.assert_eq(by_id.guardian_wait, "info:0.5s")
		local ok, err = pcall(run, "lease", lease_ports({ enabled = true, phase = "idle", guardian = "unknown" }))
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "field check lease: the after port is required to wait for the guardian")
	end)

	helpers.it("counts every lease kind and each kind of loss on its own", function()
		for _, field in ipairs({ "ups_without_down", "downs_without_up", "stuck" }) do
			local _, by_id = run("lease", lease_ports(READY, { health_counts = function() return { [field] = 1 } end }))
			helpers.assert_eq(by_id.key_losses, "fail:1", field)
			helpers.assert_eq(by_id.lease_failures, "pass:0")
		end
		local _, by_id = run("lease", lease_ports(READY, {
			health_counts = function() return { lease = { pong = 2, ready = 3 } } end,
		}))
		helpers.assert_eq(by_id.lease_failures, "fail:5")
		helpers.assert_eq(by_id.key_losses, "pass:0")
	end)
end)

helpers.describe("field checks: lease figures and refusals", function()
	helpers.it("rounds the last write to the nearest unit and shrinks from the hold bound", function()
		local function deploy(facts)
			local _, by_id = run("lease", lease_ports(READY, { deploy_facts = function() return facts end }))
			return by_id
		end
		local up = deploy({ write_ms = 41.5, bytes = 1536, fork_ms = 7.5 })
		helpers.assert_eq(up.deploy_write_ms, "info:42")
		helpers.assert_eq(up.deploy_kb, "info:2")
		helpers.assert_eq(up.deploy_fork_ms, "info:8")
		local down = deploy({ write_ms = 41.4, bytes = 1535, fork_ms = 7.4 })
		helpers.assert_eq(down.deploy_write_ms, "info:41")
		helpers.assert_eq(down.deploy_kb, "info:1")
		helpers.assert_eq(down.deploy_fork_ms, "info:7")
		helpers.assert_eq(deploy({ write_ms = 249.9, bytes = 1 }).deploy_write_verdict, "pass:keep")
		helpers.assert_eq(deploy({ write_ms = 250, bytes = 1 }).deploy_write_verdict, "fail:shrink")
	end)

	helpers.it("skips the configuration without a home folder", function()
		local _, by_id = run("lease", lease_ports(READY, { home = function() return nil end }))
		helpers.assert_eq(by_id.config_present, "skip:no_home")
	end)

	helpers.it("names why the free memory or the tool version could not be read", function()
		local function answers(memory, version)
			local ports, world = lease_ports(READY)
			world.existing[CLI] = true
			world.outputs["/usr/bin/memory_pressure"] = memory
			world.outputs[CLI .. " --version"] = version
			local _, by_id = run("lease", ports)
			return by_id
		end
		local broken = answers({ 3, "System-wide memory free percentage: 37%" }, { 2, "16.0.0" })
		helpers.assert_eq(broken.memory_free_percent, "info:exit_3")
		helpers.assert_eq(broken.cli_version, "fail:exit_2")
		helpers.assert_eq(answers({ 0, "" }, { 0, "no version" }).cli_version, "fail:exit_0")
	end)

	helpers.it("skips the tool version of an unadmitted runtime even when a tool exists", function()
		local ports, world = lease_ports({ enabled = true, phase = "idle", guardian = "unknown", owned_admitted = false })
		world.existing[CLI] = true
		local _, by_id = run("lease", ports)
		helpers.assert_eq(by_id.cli_present, "skip:owned_runtime_not_admitted")
		helpers.assert_eq(by_id.cli_version, "skip:owned_runtime_not_admitted")
		helpers.assert_eq(by_id.memory_free_percent, "info:unparsed")
		helpers.assert_eq(world.commands, { "/usr/bin/memory_pressure  @5" })
	end)
end)
