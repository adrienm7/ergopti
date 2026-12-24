--- tests/unit/ai/engine/prediction/settings/test_ollama_recovery_identity.lua

--- ==============================================================================
--- MODULE: Who May Restart The Ollama Daemon
--- DESCRIPTION:
--- When the managed daemon exits, the engine restarts it only while the AI is on,
--- unpaused and running on Ollama. These cases drive the real recovery owner
--- through every identity it reads: a refusal must start nothing, an unreadable
--- identity must be reported rather than guessed, and authority must stay live
--- for as long as the native start is running.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runtime = require("tests.support.ai.engine.prediction.engine_runtime_fixture")

helpers.describe("Ollama recovery: when a restart is allowed", function()
	helpers.it("starts one daemon at once, then schedules the warmup and stops owning it", function()
		Runtime.with_engine({}, function(world)
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
			helpers.assert_eq(#world.starts, 1)
			helpers.assert_eq(world.count("schedule warmup"), 0, "the daemon is not published yet")
			helpers.assert_eq(world.starts[1].is_authorized(), true)
			world.starts[1].on_settled(true, "published")
			helpers.assert_eq(world.args["schedule warmup"][1], "ollama daemon exit")
			helpers.assert_eq(world.logged("warn", "Ollama daemon recovery committed; readiness warmup scheduled."), 1)
			helpers.assert_eq(world.starts[1].is_authorized(), false, "a finished recovery grants nothing more")
			world.engine.is_visible()
			helpers.assert_eq(#world.starts, 1)
			helpers.assert_eq(#world.timers, 0, "a success arms no retry")
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("does not start a second daemon while the first one is starting", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			world.show_answer("bonjour")
			helpers.assert_eq(world.engine.is_visible(), true, "a running start keeps the engine usable")
			world.engine.get_predictions()
			helpers.assert_eq(#world.starts, 1)
			helpers.assert_eq(#world.timers, 0, "a start in progress is not a failed one")
		end)
	end)

	helpers.it("hears only the first settlement of a start", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			world.starts[1].on_settled(true, "published")
			world.starts[1].on_settled(true, "published")
			world.starts[1].on_settled(false, "late failure")
			helpers.assert_eq(world.count("schedule warmup"), 1)
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("ignores the settlement of a start a newer exit replaced", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			world.engine.on_ollama_daemon_exit()
			helpers.assert_eq(#world.starts, 2)
			helpers.assert_eq(world.starts[1].is_authorized(), false)
			helpers.assert_eq(world.starts[2].is_authorized(), true)
			world.starts[1].on_settled(true, "published")
			helpers.assert_eq(world.count("schedule warmup"), 0)
			world.engine.is_visible()
			helpers.assert_eq(#world.starts, 2, "the replaced start must not free the running one's slot")
			world.starts[2].on_settled(true, "published")
			helpers.assert_eq(world.count("schedule warmup"), 1)
		end)
	end)
end)

helpers.describe("Ollama recovery: when a restart is refused", function()
	for _, case in ipairs({
		{ name = "another backend runs", reason = "backend is mlx",
			set = function(world) world.backend = "mlx" end },
		{ name = "the core's runtime gate is closed", reason = "runtime LLM gate disabled",
			set = function(world) world.core.get_runtime_llm_enabled = function() return false end end },
	}) do
		helpers.it("restarts nothing when " .. case.name, function()
			Runtime.with_engine({}, function(world)
				case.set(world)
				helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
				helpers.assert_eq(#world.starts, 0)
				helpers.assert_eq(world.logged("debug",
					"Ollama daemon recovery superseded: " .. case.reason .. "."), 1)
				world.backend = "ollama"
				world.core.get_runtime_llm_enabled = function() return true end
				world.engine.is_visible()
				helpers.assert_eq(#world.starts, 0, "a retired recovery does not come back by itself")
			end)
		end)

		helpers.it("withdraws authority during a start once " .. case.name, function()
			Runtime.with_engine({}, function(world)
				world.engine.on_ollama_daemon_exit()
				case.set(world)
				helpers.assert_eq(world.starts[1].is_authorized(), false)
				world.starts[1].on_settled(true, "published")
				helpers.assert_eq(world.count("schedule warmup"), 0)
				helpers.assert_eq(#world.timers, 0)
				helpers.assert_eq(world.logged("debug",
					"Ollama daemon recovery superseded: " .. case.reason .. "."), 1)
			end)
		end)
	end

	helpers.it("restarts nothing while the AI is off", function()
		Runtime.with_engine({ defaults = { llm_enabled = false } }, function(world)
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
			helpers.assert_eq(#world.starts, 0)
			helpers.assert_eq(world.logged("debug",
				"Ollama daemon recovery superseded: prediction runtime disabled."), 1)
		end)
	end)
end)

helpers.describe("Ollama recovery: a start that another one replaced", function()
	helpers.it("ignores a start that settles after the AI was turned off and on again", function()
		Runtime.with_engine({}, function(world)
			for _, committed in ipairs({ true, false }) do
				world.engine.on_ollama_daemon_exit()
				world.engine.set_llm_enabled(false)
				world.engine.set_llm_enabled(true)
				world.clear()
				world.starts[#world.starts].on_settled(committed, "late")
				helpers.assert_eq(world.count("schedule warmup"), 0)
				helpers.assert_eq(#world.timers, 0)
			end
		end)
	end)

	helpers.it("never gives a retired start the authority of the next one", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			world.engine.set_llm_enabled(false)
			world.engine.set_llm_enabled(true)
			world.engine.on_ollama_daemon_exit()
			helpers.assert_eq(world.starts[1].is_authorized(), false)
			helpers.assert_eq(world.starts[2].is_authorized(), true)
		end)
	end)

	helpers.it("arms no retry for a refused start that a newer exit replaced meanwhile", function()
		Runtime.with_engine({}, function(world)
			world.on_start = function()
				world.on_start = nil
				world.engine.on_ollama_daemon_exit()
				return false
			end
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(world.starts[2].is_authorized(), true)
		end)
	end)

	helpers.it("works with a core that has no runtime gate of its own", function()
		Runtime.with_engine({}, function(world)
			world.core.get_runtime_llm_enabled = nil
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
			helpers.assert_eq(#world.starts, 1)
		end)
	end)
end)

helpers.describe("Ollama recovery: an identity that cannot be read", function()
	for _, case in ipairs({
		{ name = "a runtime gate that raises", text = "runtime LLM gate unreadable: ",
			field = "get_runtime_llm_enabled", read = function() error("gate exploded") end },
		{ name = "a runtime gate that is not a boolean", text = "runtime LLM gate unreadable: yes",
			field = "get_runtime_llm_enabled", read = function() return "yes" end },
		{ name = "a backend lookup that raises", text = "backend identity unreadable: ",
			field = "get_backend", read = function() error("backend exploded") end },
		{ name = "a backend that is not text", text = "backend identity unreadable: 7",
			field = "get_backend", read = function() return 7 end },
	}) do
		helpers.it("reports " .. case.name .. " and keeps the recovery for the next turn", function()
			Runtime.with_engine({}, function(world)
				local readable = world.core[case.field]
				world.core[case.field] = case.read
				helpers.assert_eq(world.engine.on_ollama_daemon_exit(), false)
				helpers.assert_eq(#world.starts, 0)
				helpers.assert_eq(world.logged("error",
					"Ollama daemon recovery identity check failed: " .. case.text), 1)
				world.core[case.field] = readable
				world.engine.is_visible()
				helpers.assert_eq(#world.starts, 1)
			end)
		end)
	end
end)

helpers.describe("Ollama recovery: an identity lost during a start", function()
	helpers.it("grants a running start nothing while the identity is unreadable", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			world.core.get_backend = function() error("backend exploded") end
			helpers.assert_eq(world.starts[1].is_authorized(), false)
		end)
	end)

	helpers.it("retries a published daemon whose identity could not be read at settlement", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			local readable = world.core.get_backend
			world.core.get_backend = function() error("backend exploded") end
			world.starts[1].on_settled(true, "published")
			helpers.assert_eq(world.logged("error",
				"Ollama daemon recovery settlement identity is unreadable: backend identity unreadable: "), 1)
			helpers.assert_eq(world.count("schedule warmup"), 0)
			helpers.assert_eq(#world.timers, 1)
			world.core.get_backend = readable
			world.timers[1].callback()
			helpers.assert_eq(#world.starts, 2, "the published run freed its slot for the retry")
		end)
	end)

	helpers.it("counts a failed start whose identity could not be read as a failure", function()
		Runtime.with_engine({}, function(world)
			local readable = world.core.get_backend
			local bound = require("core.timing.engine.timings").count("llm", "ollama_daemon_restart_attempts")
			world.engine.on_ollama_daemon_exit()
			for attempt = 1, bound do
				helpers.assert_eq(#world.starts, attempt)
				world.core.get_backend = function() error("backend exploded") end
				world.starts[attempt].on_settled(false, "spawn refused")
				world.core.get_backend = readable
				world.timers[attempt].callback()
			end
			helpers.assert_eq(#world.starts, bound, "unreadable failures are bounded too")
			helpers.assert_eq(world.logged("error",
				"it is not relaunched again: backend identity unreadable: "), 1)
			helpers.assert_eq(#world.notices, 1)
		end)
	end)
end)

helpers.describe("Ollama recovery: a runtime guard that is closed", function()
	for _, case in ipairs({
		{ name = "false", guard = function() return false end },
		{ name = "a truthy value that is not true", guard = function() return 1 end },
		{ name = "an error", guard = function() error("epoch unreadable") end },
	}) do
		helpers.it("parks the recovery behind " .. case.name, function()
			Runtime.with_engine({}, function(world)
				world.engine.set_runtime_guard(case.guard)
				helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
				helpers.assert_eq(#world.starts, 0)
				helpers.assert_nil(world.engine.get_current_index())
				world.engine.set_runtime_guard(nil)
				world.engine.is_visible()
				helpers.assert_eq(#world.starts, 1, "the open guard resumes it")
			end)
		end)
	end

	helpers.it("parks a recovery whose guard closes just before the start", function()
		Runtime.with_engine({}, function(world)
			local reads = 0
			world.engine.set_runtime_guard(function() reads = reads + 1; return reads == 1 end)
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true, "a parked recovery is owned")
			helpers.assert_eq(#world.starts, 0)
		end)
	end)

	helpers.it("never starts a second daemon over one published during a pause", function()
		Runtime.with_engine({}, function(world)
			world.show_answer("bonjour")
			world.engine.on_ollama_daemon_exit()
			world.available = false
			world.starts[1].on_settled(true, "published")
			world.available = true
			helpers.assert_eq(world.engine.is_visible(), true)
			helpers.assert_eq(#world.starts, 1)
			helpers.assert_eq(world.logged("warn", "(the previous restart has not reported its end)"), 1)
		end)
	end)
end)

helpers.describe("Ollama recovery: a guard that closes and reopens", function()
	helpers.it("withdraws authority from a running start, and restarts once reopened", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			world.available = false
			helpers.assert_eq(world.starts[1].is_authorized(), false)
			world.starts[1].on_settled(false, "quiesced")
			helpers.assert_eq(world.logged("debug", "Ollama daemon recovery parked after startup settlement."), 1)
			helpers.assert_eq(#world.timers, 0, "a parked recovery arms no timer")
			world.available = true
			world.engine.is_visible()
			helpers.assert_eq(#world.starts, 2)
		end)
	end)

	helpers.it("does not count parked starts as failed ones", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			for attempt = 1, 12 do
				world.available = false
				world.starts[attempt].on_settled(false, "quiesced")
				world.available = true
				world.engine.is_visible()
				helpers.assert_eq(#world.starts, attempt + 1)
			end
			helpers.assert_eq(#world.notices, 0)
		end)
	end)

	helpers.it("reports the engine unavailable while the recovery cannot settle", function()
		Runtime.with_engine({}, function(world)
			world.show_answer("bonjour")
			helpers.assert_eq(world.engine.is_visible(), true)
			package.loaded["ai.engine.api.ollama"] = nil
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), false)
			helpers.assert_eq(world.logged("error", "Ollama daemon recovery owner is unavailable."), 1)
			helpers.assert_eq(world.engine.is_visible(), false)
			package.loaded["ai.engine.api.ollama"] = {}
			helpers.assert_eq(world.engine.is_visible(), false, "a module without a starter owns nothing")
			package.loaded["ai.engine.api.ollama"] = world.ollama
			helpers.assert_eq(world.engine.is_visible(), true)
			helpers.assert_eq(#world.starts, 1)
		end)
	end)
end)
