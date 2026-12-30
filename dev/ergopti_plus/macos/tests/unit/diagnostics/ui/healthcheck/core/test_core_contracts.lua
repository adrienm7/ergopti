--- tests/unit/diagnostics/ui/healthcheck/core/test_core_contracts.lua

--- ==============================================================================
--- MODULE: Healthcheck Core Contracts (macOS)
--- DESCRIPTION:
--- Event-tap contract, shared documents and the local state steps with their
--- adapter check.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.support.diagnostics.healthcheck_core_contract")
local Fixture = require("tests.support.diagnostics.healthcheck_core_fixture")

local ADAPTERS = Contract.ADAPTERS
local adapter_double = Contract.adapter_double
local with_core = Fixture.with_core
local logged = Fixture.logged





-- ==========================================
-- ==========================================
-- ======= 1/ Event Tap and Documents =======
-- ==========================================
-- ==========================================

helpers.describe("healthcheck core: event tap contract", function()
	helpers.it("reports the reviewed runtime exactly", function()
		with_core(function(core)
			helpers.assert_eq(core.DRIVER, "macos")
			helpers.assert_eq(core.event_tap_telemetry("1.1.1"), {
				available = false,
				runtime_hammerspoon_version = "1.1.1",
				reviewed_hammerspoon_version = "1.1.1",
				native_contract_reviewed = true,
				summary = "unavailable — reviewed Hammerspoon 1.1.1 consumes tap-disable signals and attempts native re-enable before Lua callbacks",
			})
		end)
	end)

	helpers.it("names an unreviewed or unreadable runtime", function()
		with_core(function(core)
			for _, case in ipairs({ { "1.2.0", "1.2.0" }, { "", "unknown" }, { 111, "unknown" }, { nil, "unknown" } }) do
				local status = core.event_tap_telemetry(case[1])
				helpers.assert_eq(status.runtime_hammerspoon_version, case[2])
				helpers.assert_eq(status.native_contract_reviewed, false)
				helpers.assert_eq(status.available, false)
				helpers.assert_eq(status.summary, "unavailable — unreviewed runtime Hammerspoon " .. case[2]
					.. "; native contract reviewed only for 1.1.1")
			end
		end)
	end)

	helpers.it("loads the shared documents once, from the shared tree", function()
		with_core(function(core, w)
			local first = core.config()
			helpers.assert_true(core.config() == first)
			helpers.assert_eq(w.configs, 1)
			helpers.assert_eq(w.load_config_port("x"), "/shared/x")
		end)
	end)

	helpers.it("is what the healthcheck entry point returns", function()
		with_core(function(core)
			helpers.assert_true(require("diagnostics.ui.healthcheck") == core)
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Local State =======
-- ==============================
-- ==============================

helpers.describe("healthcheck core: local state steps", function()
	--- Runs every step and returns the sections.
	local function run_steps(core, snapshot)
		local steps, sections = core.local_state_steps(snapshot)
		for _, step in ipairs(steps) do step() end
		return sections, #steps
	end

	helpers.it("fills each section from its collector, permissions in sorted order", function()
		with_core(function(core, w)
			local sections, count = run_steps(core, nil)
			helpers.assert_eq(count, 4 + 2 + #ADAPTERS)
			helpers.assert_eq(sections.versions, { ergopti_version = "9.9" })
			helpers.assert_eq(sections.input, { layout = "ergopti" })
			helpers.assert_eq(sections.peripherals, { items = { { bus = "usb", name = "keyboard" } } })
			helpers.assert_eq(sections.network, { wifi_signal = 64 })
			helpers.assert_eq(sections.permissions, { items = { { id = "alpha" }, { id = "zeta" } } })
			helpers.assert_eq(w.events, { "collect:versions", "collect:input", "collect:peripherals",
				"collect:network", "permission:alpha", "permission:zeta" })
			local ids = {}
			for index, spec in ipairs(ADAPTERS) do ids[index] = spec[1] end
			helpers.assert_eq(sections.developer.modules_ok, ids)
			helpers.assert_eq(sections.developer.modules_failed, {})
			helpers.assert_eq(logged(w, "warn"), {})
		end)
	end)

	helpers.it("asks for peripheral details only for a detailed snapshot", function()
		with_core(function(core, w)
			for _, case in ipairs({ { { detailed = true }, true }, { { detailed = 1 }, false },
				{ {}, false }, { "text", false } }) do
				run_steps(core, case[1])
				helpers.assert_eq(w.collected.peripherals[1], case[2])
			end
		end)
	end)

	helpers.it("keeps the bluetooth devices already listed, and only those", function()
		with_core(function(core)
			local sections = run_steps(core, { sections = { peripherals = { items = {
				{ bus = "bluetooth", name = "mouse" }, { bus = "usb", name = "stale" },
			} } } })
			helpers.assert_eq(sections.peripherals.items,
				{ { bus = "usb", name = "keyboard" }, { bus = "bluetooth", name = "mouse" } })
		end)
	end)

	helpers.it("has no permission step for a driver the schema does not list", function()
		with_core(function(core, w)
			w.schema.permissions = {}
			local _, count = run_steps(core, {})
			helpers.assert_eq(count, 4 + #ADAPTERS)
		end)
	end)
end)

helpers.describe("healthcheck core: adapter check", function()
	helpers.it("fails each adapter for each missing contract method", function()
		with_core(function(core, w)
			local checked = 0
			for position, spec in ipairs(ADAPTERS) do
				for method in spec[2]:gmatch("%S+") do
					checked = checked + 1
					local saved = package.loaded[spec[1]]
					package.loaded[spec[1]] = adapter_double(spec[2], method)
					w.logs = {}
					local steps, sections = core.local_state_steps()
					steps[6 + position]()
					package.loaded[spec[1]] = saved
					helpers.assert_eq(sections.developer.modules_failed, { spec[1] .. " (contract incomplete)" })
					helpers.assert_eq(sections.developer.modules_ok, {})
					helpers.assert_eq(logged(w, "warn"),
						{ "Adapter '" .. spec[1] .. "' missing contract method '" .. method .. "'." })
				end
			end
			helpers.assert_true(checked >= #ADAPTERS, "every adapter names at least one method")
		end)
	end)

	helpers.it("names an adapter that cannot be loaded", function()
		with_core(function(core, w)
			local id = ADAPTERS[1][1]
			local previous = package.preload[id]
			package.loaded[id] = nil
			package.preload[id] = function() error("broken adapter", 0) end
			local steps, sections = core.local_state_steps()
			steps[7]()
			package.preload[id] = previous
			helpers.assert_eq(sections.developer.modules_failed, { id .. " (load failed)" })
			helpers.assert_eq(sections.developer.modules_ok, {})
			helpers.assert_contains(logged(w, "warn")[1], "Adapter '" .. id .. "' could not be loaded: ")
			helpers.assert_contains(logged(w, "warn")[1], "broken adapter")
		end)
	end)
end)
