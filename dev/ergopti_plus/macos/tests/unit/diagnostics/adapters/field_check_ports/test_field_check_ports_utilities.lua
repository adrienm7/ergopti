--- tests/unit/diagnostics/adapters/field_check_ports/test_field_check_ports_utilities.lua

--- ==============================================================================
--- MODULE: Field Check Ports Utilities (macOS)
--- DESCRIPTION:
--- The counters, timers, assembled ports and smallest-model choice that
--- diagnostics/adapters/field_check_ports.lua hands to the field checks.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_check_ports_fixture")
local swapped = require("tests.support.diagnostics.swapped_fields")

local with_ports = Fixture.with_ports





-- ======================================
-- ======================================
-- ======= 1/ Counters And Timers =======
-- ======================================
-- ======================================

helpers.describe("field check ports: keystats, health and timers", function()
	helpers.it("reads the keystats and health counters through their getters", function()
		with_ports({
			["metrics.engine.capture.physical_accounting_mode"] = { credit_source = function() return "physical" end },
			["metrics.adapters.kc_bridge"] = { get_stats = function() return { drained_total = 12 } end },
			["core.logger.engine.key_event_health"] = { counts = function() return { lost = 1 } end },
			["core.logger.engine.keystroke_integrity"] = { drop_count = function() return 3 end },
			["keyboard.engine.runtime.generator"] = { last_deploy = function() return { at = 5 } end },
			["diagnostics.engine.field_run.field_run"] = { after_run = function(work) return "queued:" .. work end },
			["layouts.engine.composer.check"] = { env = function() return { env = true }, "extra" end },
		}, function(module)
			local ports = module.new()
			local saved = package.loaded["metrics.engine.capture.physical_capture"]
			package.loaded["metrics.engine.capture.physical_capture"] = nil
			local unloaded = ports.keystats_facts()
			package.loaded["metrics.engine.capture.physical_capture"] = {}
			local loaded = ports.keystats_facts()
			package.loaded["metrics.engine.capture.physical_capture"] = saved
			helpers.assert_eq(unloaded, { credit_source = "physical", capture_loaded = false, ledger_drained = 12 })
			helpers.assert_eq(loaded.capture_loaded, true)
			helpers.assert_eq(ports.health_counts(), { lost = 1 })
			helpers.assert_eq(ports.swallowed_keys(), 3)
			helpers.assert_eq(ports.deploy_facts(), { at = 5 })
			helpers.assert_eq(ports.after_run("work"), "queued:work")
			helpers.assert_eq(ports.composer_env(), { env = true })
			helpers.assert_eq(select("#", ports.composer_env()), 1)
		end)
	end)

	helpers.it("arms the wait timer and raises when it is refused", function()
		with_ports({}, function(module, world)
			local fired = 0
			module.new().after(4, function() fired = fired + 1 end)
			helpers.assert_eq(world.timers[1].seconds, 4)
			world.timers[1].fire()
			helpers.assert_eq(fired, 1)
		end)
		with_ports({ ["core.events.timer_scheduler"] = { after = function() return nil, false end } }, function(module)
			local ok, err = pcall(module.new().after, 4, function() end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "field check: the wait timer could not be armed")
		end)
	end)

	helpers.it("measures the lateness of the timer in milliseconds with the phases since its start", function()
		local clock, since = 100, nil
		with_ports({ ["metrics.engine.perf.phase_stats"] = {
			now = function() return 5555 end,
			recent_since = function(ns) since = ns; return "scan=3.0 ms" end,
		} }, function(module, world)
			swapped(hs.timer, { secondsSinceEpoch = function() return clock end }, function()
				local late, phases
				module.new().timer_probe(2, function(ms, names) late, phases = ms, names end)
				helpers.assert_eq(world.timers[1].seconds, 2)
				clock = 102.25
				world.timers[1].fire()
				helpers.assert_eq(late, 250)
				helpers.assert_eq(phases, "scan=3.0 ms")
				helpers.assert_eq(since, 5555)
			end)
		end)
	end)
end)

helpers.describe("field check ports: assembled utility ports", function()
	helpers.it("exposes home, existence, exec and the shared counter", function()
		local exists = function() return true end
		with_ports({ ["core.fs.adapters.file_system"] = { exists = exists } }, function(module)
			local ports = module.new()
			helpers.assert_true(rawequal(ports.path_exists, exists))
			helpers.assert_true(rawequal(ports.exec, module.exec))
			helpers.assert_true(rawequal(ports.count_keys, module.count_keys))
			swapped(os, { getenv = function(name) return "value of " .. name end }, function()
				helpers.assert_eq(ports.home(), "value of HOME")
			end)
		end)
	end)

	helpers.it("merges the probe ports and refuses a duplicate", function()
		with_ports({ ["diagnostics.adapters.field_probe_ports"] = {
			new = function() return { only_probe = "yes" } end } }, function(module)
			helpers.assert_eq(module.new().only_probe, "yes")
		end)
		with_ports({ ["diagnostics.adapters.field_probe_ports"] = {
			new = function() return { home = "clash" } end } }, function(module)
			local ok, err = pcall(module.new)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "field check ports: duplicate port home")
		end)
	end)

	helpers.it("asks the relay policy of the network environment", function()
		with_ports({ ["ai.engine.api.network_env"] = { proxy_auth_relay = function() return "policy" end } },
			function(module) helpers.assert_eq(module.new().relay_policy(), "policy") end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Smallest Model =======
-- =================================
-- =================================

helpers.describe("field check ports: smallest model", function()
	local function run(path, text, call)
		local seen = {}
		local result
		with_ports({
			["core.fs.engine.paths"] = { shared_llm_path = function(name) seen.name = name; return path end },
			["core.fs.adapters.file_system"] = { read = function(p) seen.read = p; return text end },
			["core.text.engine.json"] = { decode = function(raw) return { raw = raw } end },
			["diagnostics.engine.field_run.field_run"] = { smallest_model = function(catalog, backend, installed)
				return { catalog = catalog, backend = backend, installed = installed }
			end },
		}, function(module) result = call(module) end)
		return result, seen
	end

	helpers.it("picks from the shared catalogue for the backend", function()
		local installed = function() end
		local result, seen = run("/models.json", "[1]", function(m) return m.smallest_model("mlx", installed) end)
		helpers.assert_eq(seen.name, "models.json")
		helpers.assert_eq(seen.read, "/models.json")
		helpers.assert_eq(result.catalog, { raw = "[1]" })
		helpers.assert_eq(result.backend, "mlx")
		helpers.assert_true(rawequal(result.installed, installed))
		result = run("/models.json", "[1]", function(m) return m.new().smallest_ollama_model() end)
		helpers.assert_eq(result.backend, "ollama")
		helpers.assert_nil(result.installed)
	end)

	helpers.it("answers nothing without a catalogue path or text", function()
		local result, seen = run(nil, "[1]", function(m) return m.smallest_model("mlx") end)
		helpers.assert_nil(result)
		helpers.assert_nil(seen.read)
		helpers.assert_nil((run("/models.json", nil, function(m) return m.smallest_model("mlx") end)))
	end)
end)
