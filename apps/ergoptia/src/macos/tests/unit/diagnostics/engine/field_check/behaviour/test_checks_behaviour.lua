--- tests/unit/diagnostics/engine/field_check/behaviour/test_checks_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Definitions, Parsers and Registry Behaviour
--- DESCRIPTION:
--- The parsers of the check definitions at their bounds and the registry that maps
--- every check identity to its definition.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_checks_fixture")

local with_checks = Fixture.with_checks
local run = Fixture.run





-- ===========================================
-- ===========================================
-- ======= 1/ Parsers at Their Bounds ========
-- ===========================================
-- ===========================================

helpers.describe("field checks: parsers at their bounds", function()
	helpers.it("names only the lease kinds that failed, in name order", function()
		with_checks(function(Checks)
			helpers.assert_eq(Checks.format_lease_kinds(nil), "none")
			helpers.assert_eq(Checks.format_lease_kinds({ pong = 0 }), "none")
			helpers.assert_eq(Checks.format_lease_kinds({ ready = 2, mode = 1, pong = 0 }), "mode:1+ready:2")
		end)
	end)

	helpers.it("reads a dotted version and nothing less", function()
		with_checks(function(Checks)
			helpers.assert_eq(Checks.parse_version("Homebrew 4.6\n"), "4.6")
			helpers.assert_eq(Checks.parse_version("v1.2.3.4 beta"), "1.2.3.4")
			helpers.assert_nil(Checks.parse_version("build 16"))
			helpers.assert_nil(Checks.parse_version(nil))
		end)
	end)

	helpers.it("names each configured proxy kind only when it is enabled", function()
		with_checks(function(Checks)
			local parse = Checks.parse_proxy_kinds
			helpers.assert_eq(parse("ProxyAutoConfigEnable : 1"), "pac")
			helpers.assert_eq(parse("ProxyAutoDiscoveryEnable:1"), "discovery")
			helpers.assert_eq(parse("HTTPEnable : 1"), "fixed")
			helpers.assert_eq(parse("HTTPSEnable : 1"), "fixed")
			helpers.assert_eq(parse("ProxyAutoConfigEnable : 0\nProxyAutoDiscoveryEnable : 0\n"
				.. "HTTPEnable : 0\nHTTPSEnable : 0"), "none")
			helpers.assert_eq(parse("HTTPSEnable : 1\nHTTPEnable : 1\nProxyAutoDiscoveryEnable : 1\n"
				.. "ProxyAutoConfigEnable : 1"), "pac+discovery+fixed")
			helpers.assert_eq(parse(nil), "none")
		end)
	end)

	helpers.it("reads the native helper's step lines", function()
		with_checks(function(Checks)
			helpers.assert_eq(Checks.parse_network_helper("step tls pass trusted\n").tls,
				{ state = "pass", value = "trusted" })
		end)
	end)

	helpers.it("judges the driver only from a listing that succeeded", function()
		with_checks(function(Checks)
			local listing = "1 extension(s)\n*\t*\tG43BCU2T37\torg.pqrs.Karabiner-DriverKit-VirtualHIDDevice "
				.. "(8.5.0/8.5.0)\tdriver\t[activated enabled]\n"
			local report, state = Checks.read_driver(0, listing)
			helpers.assert_eq(state, "activated_enabled")
			helpers.assert_eq(report.version, "8.5.0")
			helpers.assert_eq(select(2, Checks.read_driver(1, listing)), "unreadable")
			helpers.assert_eq(Checks.driver_verdict(report, 0, "8.5.0"), "compatible")
			helpers.assert_eq(Checks.driver_verdict(report, 1, "8.5.0"), "unreadable")
			helpers.assert_eq(Checks.driver_verdict(report, nil, "8.5.0"), "unreadable")
			helpers.assert_eq(Checks.driver_verdict(report, 0, ""), "unpinned")
			helpers.assert_eq(Checks.driver_verdict(report, 0, 8), "unpinned")
		end)
	end)

	helpers.it("lets only a signed launcher install", function()
		with_checks(function(Checks)
			helpers.assert_eq(Checks.install_launcher(nil), "refused:unknown")
			helpers.assert_eq(Checks.install_launcher("certificate"), "possible:certificate")
			helpers.assert_eq(Checks.install_launcher("team:ABC"), "possible:team:ABC")
			helpers.assert_eq(Checks.install_launcher("noteam:ABC"), "refused:noteam:ABC")
			helpers.assert_eq(Checks.install_launcher("adhoc"), "refused:adhoc")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ The Registry ========
-- ================================
-- ================================

helpers.describe("field checks: registry", function()
	helpers.it("fails an unusable composer and hands a usable one to the shared steps", function()
		local list = run("composer", { composer_env = function() return nil end })
		helpers.assert_eq(list, { "composer_fixture=fail:unusable" })
		with_checks(function(Checks)
			local core = require("layouts.engine.composer.check_core")
			local original, given = core.run, nil
			core.run = function(...) given = { ... } end
			local env, report, finish = {}, {}, function() end
			local ok, err = pcall(Checks.composer, { composer_env = function() return env end }, report, finish)
			core.run = original
			assert(ok, err)
			helpers.assert_true(given[1] == env and given[2] == report and given[3] == finish)
		end)
	end)

	helpers.it("maps every check identity to its own definition", function()
		with_checks(function(Checks)
			local prefix = "diagnostics.engine.field_check."
			local expected = {}
			local function from(module, names)
				for id, name in pairs(names) do expected[id] = require(prefix .. module)[name] end
			end
			for _, id in ipairs({ "network", "lease", "owned_runtime", "key_accounting", "toolchain", "login_items",
				"composer" }) do
				expected[id] = Checks[id]
			end
			from("owned_activation", { owned_install = "install", owned_start = "start", owned_pause = "pause" })
			local probes = {}
			for _, id in ipairs({ "permissions", "event_taps", "input_sources", "storage", "launcher_roles",
				"network_hosts", "ollama_blob_host", "app_health", "ai_local", "menu_build", "typing_selftest",
				"capslock_chord", "gesture_frames", "hotstring_roundtrip", "prediction_tooltip" }) do
				probes[id] = id
			end
			from("probes", probes)
			from("session", { boot_cost = "boot_cost", idle_cost = "idle_cost", fifo_safety = "fifo_safety",
				slow_lines = "slow_lines" })
			for _, id in ipairs({ "layout_rows", "local_servers", "log_signals", "pac_fallback", "apple_shortcuts",
				"tap_hold_thresholds", "tap_copy", "raw_telemetry", "physical_shortcuts", "engine_icon" }) do
				from(id, { [id] = id })
			end
			for id, definition in pairs(expected) do
				helpers.assert_eq(type(definition), "function", id)
				helpers.assert_true(Checks.checks[id] == definition, id)
			end
			for id in pairs(Checks.checks) do helpers.assert_not_nil(expected[id], id) end
			helpers.assert_eq(Checks.FIELD_RUN_SUBSTITUTES, { key_accounting = "typing_selftest" })
		end)
	end)
end)
