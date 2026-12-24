--- tests/unit/ai/engine/core/test_core_backend_configuration.lua

--- ==============================================================================
--- MODULE: LLM core, backend identity and configuration transactions
--- DESCRIPTION:
--- Selecting a backend publishes one identity and says why Ollama was not
--- started. A whole configuration is applied only with the AI off, only when it
--- is complete, and it stops at the first owner that refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine_core_ports_fixture")
local entry, state, with_core = Fixture.entry, Fixture.state, Fixture.with_core

--- A complete candidate that differs from the defaults in every field.
local function candidate()
	return {
		backend = "mlx", llm_model_mlx = "mlx-model", llm_model_ollama = "ollama-model",
		active_profile_id = "mine", user_override_backend = true,
		user_profiles = { { id = "mine", label = "Mine", system_single = "X" } },
	}
end

helpers.describe("selecting a backend", function()
	helpers.it("retires earlier snapshots only when the backend really changes", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.set_backend("mlx"))
			local before = core.streaming_snapshot()
			helpers.assert_eq(before.backend, "mlx")
			helpers.assert_true(core.set_backend("mlx"))
			helpers.assert_eq(core.streaming_snapshot().generation, before.generation)
			helpers.assert_true(core.set_backend("api"))
			helpers.assert_eq(core.streaming_snapshot().generation, before.generation + 1)
			helpers.assert_eq(core.get_backend(), "api")
			helpers.assert_eq(world.logged("debug", "Backend: mlx."), 2)
			helpers.assert_eq(world.logged("debug", "Backend: api."), 1)
		end)
	end)

	helpers.it("ignores an identifier that is not a name, with a warning", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.set_backend("mlx"))
			for _, value in ipairs({ "", 5, {} }) do helpers.assert_eq(core.set_backend(value), false) end
			helpers.assert_eq(core.get_backend(), "mlx")
			helpers.assert_eq(world.logged("warn", "ignoring invalid backend"), 3)
			helpers.assert_eq(world.logged("warn", "ignoring invalid backend 5."), 1)
		end)
	end)

	helpers.it("starts an installed Ollama once the AI is on, and never for another backend", function()
		with_core({}, function(core, world)
			world.install_ollama()
			helpers.assert_true(core.set_runtime_llm_enabled(true))
			helpers.assert_true(core.set_backend("mlx"))
			helpers.assert_eq(world.starts, 0)
			helpers.assert_true(core.set_backend("ollama"))
			helpers.assert_eq(world.starts, 1)
			helpers.assert_eq(world.logged("info", "daemon not started"), 0)
			helpers.assert_eq(world.logged("debug", "daemon not started"), 0)
		end)
	end)

	helpers.it("says why Ollama was not started, louder with the AI on", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.set_backend("ollama"))
			helpers.assert_eq(world.logged("debug", "set_backend: Ollama daemon not started: the AI is off."), 1)
			helpers.assert_eq(world.logged("info", "daemon not started"), 0)
			helpers.assert_true(core.set_runtime_llm_enabled(true))
			helpers.assert_true(core.set_backend("ollama"))
			helpers.assert_eq(world.logged("info",
				"set_backend: Ollama daemon not started: Ollama is not installed."), 1)
			helpers.assert_eq(world.logged("debug", "daemon not started"), 1)
			helpers.assert_eq(world.starts, 0)
		end)
	end)
end)

helpers.describe("a backend selection whose owner refuses", function()
	for _, case in ipairs({
		{ name = "is refused", start = function() return false end, detail = "did not commit (result: false)." },
		{ name = "raises", start = function() error("spawn exploded") end, detail = "spawn exploded" },
		{ name = "answers no commitment", start = function() return "soon" end, detail = "(result: soon)." },
	}) do
		helpers.it("reports a daemon start that " .. case.name, function()
			with_core({}, function(core, world)
				world.install_ollama()
				helpers.assert_true(core.set_runtime_llm_enabled(true))
				world.ollama.ensure_running = case.start
				helpers.assert_eq(core.set_backend("ollama"), false)
				helpers.assert_eq(world.logged("error", case.detail), 1)
			end)
		end)
	end

	helpers.it("resets Ollama's readiness on each selection and reports a reset that raises", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.set_backend("mlx"))
			helpers.assert_eq(world.resets, 1)
			helpers.assert_true(core.set_backend("ollama"))
			helpers.assert_eq(world.resets, 2)
			world.ollama.reset_ready = function() error("reset exploded") end
			helpers.assert_eq(core.set_backend("mlx"), false)
			helpers.assert_eq(world.logged("error",
				"Ollama readiness reset raised during backend transition: "), 1)
			helpers.assert_eq(world.logged("error", "reset exploded"), 1)
		end)
	end)

	-- There and back again: the identity matches once more, but the outer
	-- selection was replaced twice and may not start a second daemon for it.
	for _, boundary in ipairs({ "reset_ready", "ensure_running" }) do
		helpers.it("refuses a selection replaced and restored during " .. boundary, function()
			with_core({}, function(core, world)
				world.install_ollama()
				helpers.assert_true(core.set_runtime_llm_enabled(true))
				local original, starts = world.ollama[boundary], 0
				world.ollama[boundary] = function()
					world.ollama[boundary] = original
					helpers.assert_true(core.set_backend("mlx"))
					helpers.assert_true(core.set_backend("ollama"))
					starts = world.starts
					return true
				end
				helpers.assert_eq(core.set_backend("ollama"), false)
				helpers.assert_eq(core.get_backend(), "ollama")
				helpers.assert_eq(starts, 1)
				helpers.assert_eq(world.starts, 1, "the replaced selection starts nothing")
				helpers.assert_eq(world.logged("debug", "stale 'ollama' result refused."), 1)
			end)
		end)
	end

	helpers.it("keeps the backend and its timer when the pending warmup cannot be stopped", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.set_backend("ollama"))
			helpers.assert_true(core.set_runtime_llm_enabled(true))
			helpers.assert_true(core.set_active_profile("advanced"))
			world.cancel_refusals = 1
			helpers.assert_eq(core.set_backend("mlx"), false)
			helpers.assert_eq(core.get_backend(), "ollama")
			helpers.assert_eq(world.logged("error",
				"cancellation for explicit backend replacement remains unsettled"), 1)
			helpers.assert_eq(world.logged("error",
				"set_backend: prior deferred profile warmup remains owned after replacement."), 1)
			helpers.assert_true(core.set_backend("ollama"), "the same backend retries the debt")
			helpers.assert_eq(#world.cancels, 2)
			helpers.assert_true(core.set_backend("ollama"))
			helpers.assert_eq(#world.cancels, 2)
		end)
	end)
end)

helpers.describe("a detection that ends after a configuration was applied", function()
	helpers.it("does not replace the configured backend, even without a manual choice", function()
		with_core({}, function(core, world)
			local probes = {}
			world.hs.timer.secondsSinceEpoch = function() return 1000 end
			world.hs.http.asyncGet = function(url, _, callback) probes[url] = callback end
			core.auto_detect_backend()
			local value = candidate()
			value.user_override_backend = false
			helpers.assert_true(core.apply_configuration(value))
			probes["http://ollama.fixture/api/version"](200, '{"version":"fixture"}')
			probes["http://mlx.fixture/v1/models"](404, "")
			helpers.assert_eq(core.get_backend(), "mlx")
			helpers.assert_eq(core.configuration_snapshot().user_override_backend, false)

			core.auto_detect_backend()
			probes["http://ollama.fixture/api/version"](200, '{"version":"fixture"}')
			probes["http://mlx.fixture/v1/models"](404, "")
			helpers.assert_eq(core.get_backend(), "ollama", "a later detection may choose again")
		end)
	end)

	helpers.it("stays ignored while a newer detection is running", function()
		with_core({}, function(core, world)
			local callbacks = {}
			world.hs.timer.secondsSinceEpoch = function() return 1000 end
			world.hs.http.asyncGet = function(_, _, callback) callbacks[#callbacks + 1] = callback end
			local value = candidate()
			value.user_override_backend = false
			core.auto_detect_backend()
			helpers.assert_true(core.apply_configuration(value))
			core.auto_detect_backend()
			helpers.assert_eq(#callbacks, 4)
			callbacks[1](200, '{"version":"fixture"}')
			callbacks[2](404, "")
			helpers.assert_eq(core.get_backend(), "mlx", "the older probes answer for the older configuration")
			callbacks[3](200, '{"version":"fixture"}')
			callbacks[4](404, "")
			helpers.assert_eq(core.get_backend(), "ollama")
		end)
	end)
end)

helpers.describe("the configuration of the core", function()
	helpers.it("applies every field, without starting a daemon, and reads them back", function()
		with_core({}, function(core, world)
			world.install_ollama()
			for _, backend in ipairs({ "mlx", "api", "ollama" }) do
				local value = candidate()
				value.backend = backend
				helpers.assert_eq(core.apply_configuration(value), true)
				helpers.assert_eq(core.configuration_snapshot(), value)
			end
			helpers.assert_eq(world.starts, 0)
			helpers.assert_eq(world.logged("info", "daemon not started"), 0)
			helpers.assert_eq(world.logged("debug", "daemon not started"), 0)
		end)
	end)

	helpers.it("hands out and keeps profiles of its own", function()
		with_core({}, function(core)
			local value = candidate()
			helpers.assert_true(core.apply_configuration(value))
			value.user_profiles[1].label = "Changed by the caller"
			core.configuration_snapshot().user_profiles[1].label = "Changed by a reader"
			helpers.assert_eq(core.configuration_snapshot().user_profiles[1].label, "Mine")
		end)
	end)

	helpers.it("records a selection as manual", function()
		with_core({}, function(core)
			helpers.assert_eq(core.configuration_snapshot().user_override_backend, false)
			helpers.assert_true(core.set_backend("mlx"))
			helpers.assert_eq(core.configuration_snapshot().user_override_backend, true)
		end)
	end)
end)

helpers.describe("a configuration refused before it is applied", function()
	helpers.it("refuses an incomplete or malformed candidate and changes nothing", function()
		with_core({}, function(core, world)
			local before = core.configuration_snapshot()
			local profile = { id = "mine", system_single = "X" }
			local cases = {
				{ "backend", 5 }, { "backend", "inconnu" }, { "llm_model_mlx", false },
				{ "llm_model_ollama", 5 }, { "active_profile_id", 5 },
				{ "user_override_backend", "yes" }, { "user_profiles", "mine" },
				{ "user_profiles", { mine = profile } }, { "user_profiles", { [0] = profile } },
				{ "user_profiles", { [1] = profile, [1.5] = profile } },
				{ "user_profiles", { [1] = profile, [9] = profile } },
				{ "user_profiles", { profile, "text" } }, { "user_profiles", { { id = 5 } } },
				{ "user_profiles", { { id = "" } } }, { "user_profiles", { profile, { label = "no id" } } },
			}
			for _, case in ipairs(cases) do
				local value = candidate()
				value[case[1]] = case[2]
				helpers.assert_eq(core.apply_configuration(value), false, case[1] .. " = " .. tostring(case[2]))
				helpers.assert_eq(core.configuration_snapshot(), before)
			end
			helpers.assert_eq(core.apply_configuration("text"), false)
			helpers.assert_eq(core.apply_configuration(nil), false)
			helpers.assert_eq(world.resets, 0, "a refused candidate reaches no backend")
		end)
	end)

	helpers.it("refuses while the AI is on", function()
		with_core({}, function(core)
			helpers.assert_true(core.set_runtime_llm_enabled(true))
			local before = core.configuration_snapshot()
			helpers.assert_eq(core.apply_configuration(candidate()), false)
			helpers.assert_eq(core.configuration_snapshot(), before)
		end)
	end)
end)

helpers.describe("a configuration that stops halfway", function()
	helpers.it("stops at the first step that refuses", function()
		for _, case in ipairs({
			{ resets = 0, applied = "backend" },
			{ resets = 1, applied = "llm_model_ollama" },
		}) do
			with_core({}, function(core, world)
				world.ollama.reset_ready = function()
					world.resets = world.resets + 1
					if world.resets > case.resets then error("reset exploded") end
				end
				helpers.assert_eq(core.apply_configuration(candidate()), false)
				local after = core.configuration_snapshot()
				helpers.assert_eq(after[case.applied], candidate()[case.applied])
				helpers.assert_eq(after.user_profiles, {}, "no later field is applied")
				helpers.assert_true(after.active_profile_id ~= "mine")
				helpers.assert_eq(after.llm_model_mlx == "mlx-model", case.resets == 1)
			end)
		end
	end)

	helpers.it("stops when the AI is turned on during either readiness reset", function()
		for reset = 1, 2 do
			with_core({}, function(core, world)
				world.ollama.reset_ready = function()
					world.resets = world.resets + 1
					if world.resets == reset then core.set_runtime_llm_enabled(true) end
				end
				helpers.assert_eq(core.apply_configuration(candidate()), false)
				local after = core.configuration_snapshot()
				helpers.assert_eq(after.user_profiles, {})
				helpers.assert_eq(after.llm_model_mlx == "mlx-model", reset == 2)
			end)
		end
	end)

	-- A profile switch armed and refused during a readiness reset leaves a timer
	-- that could not be stopped: the next identity must not be published over it.
	helpers.it("stops at a warmup timer that a readiness reset left behind", function()
		for reset = 1, 2 do
			with_core({}, function(core, world)
				world.ollama.reset_ready = function()
					world.resets = world.resets + 1
					if world.resets ~= reset then return end
					core.set_runtime_llm_enabled(true)
					core.set_active_profile("advanced")
					world.cancel_refusals = 2
					core.set_runtime_llm_enabled(false)
				end
				helpers.assert_eq(core.apply_configuration(candidate()), false)
				helpers.assert_eq(#world.cancels, 2, "one refusal at the gate, one at the next step")
				local after = core.configuration_snapshot()
				helpers.assert_eq(after.user_profiles, {})
				helpers.assert_eq(after.active_profile_id, "advanced")
				helpers.assert_eq(after.llm_model_mlx == "mlx-model", reset == 2)
			end)
		end
	end)
end)

helpers.describe("whether the core is idle", function()
	helpers.it("waits for a save and for a Keychain cleanup", function()
		with_core({}, function(core, world)
			helpers.assert_eq(core.configuration_idle(), true)
			helpers.assert_eq(core.streaming_snapshot().blocked, false)
			world.set_remote({ entry("a", "secret") }, "a")
			world.persist()
			helpers.assert_eq(core.configuration_idle(), false, "a save is running")
			helpers.assert_eq(core.streaming_snapshot().blocked, true)
			world.encrypts[1].succeed()
			helpers.assert_eq(core.configuration_idle(), true)
		end)
		with_core({ store = { [Fixture.STATE_KEY] = state({}, "", { "old" }) } }, function(core, world)
			helpers.assert_eq(core.configuration_idle(), false, "a cleanup is running")
			world.deletes[1].succeed()
			helpers.assert_eq(core.configuration_idle(), true)
		end)
	end)

	helpers.it("waits for the network bootstrap", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.start_background_network_bootstrap())
			helpers.assert_eq(core.configuration_idle(), false)
			helpers.assert_true(world.timers[2].fire())
			helpers.assert_eq(core.configuration_idle(), true)
		end)
	end)
end)

helpers.describe("the runtime gate of the AI", function()
	helpers.it("opens only on an explicit true and records each write", function()
		with_core({}, function(core, world)
			helpers.assert_eq(core.get_runtime_llm_enabled(), false)
			helpers.assert_eq(core.set_runtime_llm_enabled("yes"), true)
			helpers.assert_eq(core.get_runtime_llm_enabled(), false)
			helpers.assert_eq(world.logged("debug", "Runtime LLM gate: disabled."), 1)
			local closed = core.streaming_snapshot()
			helpers.assert_eq(closed.enabled, false)
			helpers.assert_eq(core.set_runtime_llm_enabled(true), true)
			helpers.assert_eq(core.get_runtime_llm_enabled(), true)
			helpers.assert_eq(world.logged("debug", "Runtime LLM gate: enabled."), 1)
			local open = core.streaming_snapshot()
			helpers.assert_eq(open.enabled, true)
			helpers.assert_eq(open.generation, closed.generation + 1)
			helpers.assert_true(core.set_runtime_llm_enabled(true))
			helpers.assert_eq(core.streaming_snapshot().generation, open.generation, "a repeated write retires nothing")
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("keeps a pending warmup on a repeated write and retries a refused stop", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.set_runtime_llm_enabled(true))
			helpers.assert_true(core.set_active_profile("advanced"))
			helpers.assert_true(core.set_runtime_llm_enabled(true))
			helpers.assert_eq(#world.cancels, 0)
			world.cancel_refusals = 1
			helpers.assert_eq(core.set_runtime_llm_enabled(false), false)
			helpers.assert_eq(core.get_runtime_llm_enabled(), false, "the gate closes all the same")
			helpers.assert_eq(world.logged("error",
				"cancellation for runtime LLM gate replacement remains unsettled"), 1)
			helpers.assert_eq(world.logged("error",
				"set_runtime_llm_enabled: deferred profile warmup cleanup remains owned."), 1)
			helpers.assert_eq(core.set_runtime_llm_enabled(false), true)
			helpers.assert_eq(#world.cancels, 2)
		end)
	end)
end)
