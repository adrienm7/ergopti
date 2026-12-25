--- tests/unit/ai/engine/prediction/settings/test_ollama_recovery_retry.lua

--- ==============================================================================
--- MODULE: How Often The Ollama Daemon Is Restarted
--- DESCRIPTION:
--- A restart that fails is tried again after a fixed delay, one timer at a time,
--- a bounded number of times, and the user is told once when it stops. These
--- cases drive the real recovery owner, breaker and scheduler with a clock the
--- test moves, including a scheduler that refuses or delivers too early.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runtime = require("tests.support.ai.engine.prediction.engine_runtime_fixture")

--- Reads the shared recovery timings.
local function timings() return require("core.timing.engine.timings") end

helpers.describe("Ollama recovery: a start that fails", function()
	helpers.it("is retried once after the shared delay, with the reason logged", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			world.starts[1].on_settled(false, "spawn refused")
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(world.timers[1].delay, timings().sec("llm", "warmup_retry_base_ms"))
			helpers.assert_eq(world.logged("warn",
				"Ollama daemon restart failed (spawn refused); retrying in 5 seconds."), 1)
			world.engine.is_visible()
			helpers.assert_eq(#world.starts, 1, "nothing starts before the delay")
			helpers.assert_eq(#world.timers, 1)
			world.timers[1].callback()
			helpers.assert_eq(#world.starts, 2)
			world.starts[2].on_settled(true, "published")
			helpers.assert_eq(world.count("schedule warmup"), 1)
		end)
	end)

	for _, case in ipairs({
		{ name = "refuses", start = function() return false end, text = "failed (false)" },
		{ name = "answers something other than true", start = function() return "queued" end, text = "failed (queued)" },
		{ name = "raises", start = function() error("spawn exploded") end, text = "spawn exploded" },
	}) do
		helpers.it("is retried when the native start " .. case.name, function()
			Runtime.with_engine({}, function(world)
				world.on_start = case.start
				helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true, "an armed retry owns the recovery")
				helpers.assert_eq(#world.timers, 1)
				helpers.assert_eq(world.logged("warn", case.text), 1)
				world.on_start = nil
				world.timers[1].callback()
				helpers.assert_eq(#world.starts, 2)
			end)
		end)
	end
end)

helpers.describe("Ollama recovery: the bound on failed starts", function()
	helpers.it("is bounded when every native start is refused, and says so once", function()
		Runtime.with_engine({}, function(world)
			world.on_start = function() return false end
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
			local bound = timings().count("llm", "ollama_daemon_restart_attempts")
			for attempt = 1, bound - 1 do
				helpers.assert_eq(#world.timers, attempt)
				world.timers[attempt].callback()
			end
			helpers.assert_eq(#world.starts, bound)
			helpers.assert_eq(#world.timers, bound - 1, "the last failure arms nothing")
			helpers.assert_eq(world.notices, { {
				"llm.server_ollama_restart_stopped_title", "llm.server_ollama_restart_stopped_body", "error",
			} })
			helpers.assert_eq(world.logged("error",
				"The Ollama daemon exited early 5 times in a row; it is not relaunched again: false."), 1)
			world.engine.is_visible()
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true, "a stopped recovery is settled")
			helpers.assert_eq(#world.starts, bound)
			helpers.assert_eq(#world.timers, bound - 1, "nor does a later exit arm anything")
			world.clear()
			world.core.get_backend = function() error("backend exploded") end
			world.engine.is_visible()
			helpers.assert_eq(world.logged("error", ""), 0, "a stopped recovery asks for nothing more")
			helpers.assert_eq(#world.notices, 1)
		end)
	end)

	helpers.it("stops the same way when the starts fail later", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			local bound = timings().count("llm", "ollama_daemon_restart_attempts")
			for attempt = 1, bound do
				world.starts[attempt].on_settled(false, "port busy")
				if attempt < bound then world.timers[attempt].callback() end
			end
			helpers.assert_eq(#world.timers, bound - 1)
			helpers.assert_eq(world.logged("error", "it is not relaunched again: port busy."), 1)
			world.engine.is_visible()
			helpers.assert_eq(#world.starts, bound)
		end)
	end)

	for _, early in ipairs({ false, true }) do
		helpers.it("counts one failure per exit when the start "
			.. (early and "settles inside a refused call" or "call is refused"), function()
			Runtime.with_engine({}, function(world)
				world.on_start = function(request)
					if early then request.on_settled(false, "port busy") end
					return false
				end
				local bound = timings().count("llm", "ollama_daemon_restart_attempts")
				for exit = 1, bound do
					helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
					helpers.assert_eq(#world.starts, exit)
					helpers.assert_eq(#world.notices, exit == bound and 1 or 0)
				end
				helpers.assert_eq(#world.timers, bound - 1)
			end)
		end)
	end
end)

helpers.describe("Ollama recovery: the stop notice and the stable run", function()
	for _, case in ipairs({
		{ name = "is refused", notify = function() return false end, text = "could not be shown: false." },
		{ name = "raises", notify = function() error("no notifier") end, text = "no notifier" },
	}) do
		helpers.it("logs a stop notice that " .. case.name, function()
			Runtime.with_engine({}, function(world)
				world.on_start = function() return false end
				world.on_notify = case.notify
				world.engine.on_ollama_daemon_exit()
				for attempt = 1, timings().count("llm", "ollama_daemon_restart_attempts") - 1 do
					world.timers[attempt].callback()
				end
				helpers.assert_eq(world.logged("error", "The Ollama restart stop could not be shown: "), 1)
				helpers.assert_eq(world.logged("error", case.text), 1)
			end)
		end)
	end

	helpers.it("forgets earlier failures once a daemon lived long enough", function()
		Runtime.with_engine({}, function(world)
			local bound = timings().count("llm", "ollama_daemon_restart_attempts")
			local stable_ms = timings().ms("llm", "ollama_daemon_stable_ms")
			for exit = 1, bound * 3 do
				world.engine.on_ollama_daemon_exit()
				helpers.assert_eq(#world.starts, exit)
				world.starts[exit].on_settled(true, "published")
				world.now_ms = world.now_ms + stable_ms
			end
			helpers.assert_eq(#world.notices, 0)
		end)
	end)

	helpers.it("counts a daemon that lived a little less as a failure", function()
		Runtime.with_engine({}, function(world)
			local bound = timings().count("llm", "ollama_daemon_restart_attempts")
			local stable_ms = timings().ms("llm", "ollama_daemon_stable_ms")
			for _ = 1, bound * 3 do
				world.engine.on_ollama_daemon_exit()
				world.starts[#world.starts].on_settled(true, "published")
				world.now_ms = world.now_ms + stable_ms - 1
			end
			helpers.assert_eq(#world.starts, bound)
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(world.logged("error", "it is not relaunched again: the daemon exited."), 1)
		end)
	end)
end)

helpers.describe("Ollama recovery: a start that settles inside its own call", function()
	helpers.it("answers for a start that settled before it was refused", function()
		Runtime.with_engine({}, function(world)
			world.on_start = function(request) request.on_settled(false, "port busy"); return false end
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
			helpers.assert_eq(#world.timers, 1, "one failure arms one retry")
			helpers.assert_eq(world.logged("warn", "failed (port busy)"), 1)
			world.scheduler.after = function() return nil, false end
			world.timers[1].callback()
			helpers.assert_eq(#world.starts, 2)
			helpers.assert_eq(world.engine.is_visible(), false)
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), false,
				"a settled start whose retry could not be armed owns nothing")
		end)
	end)

	for _, case in ipairs({
		{ name = "a published daemon", settle = function(_, request) request.on_settled(true, "published") end },
		{ name = "a parked start", settle = function(world, request)
			world.available = false
			request.on_settled(false, "quiesced")
		end },
		{ name = "a start whose backend was replaced", settle = function(world, request)
			world.backend = "mlx"
			request.on_settled(false, "superseded")
		end },
	}) do
		helpers.it("arms nothing for " .. case.name .. " whose start call then failed", function()
			Runtime.with_engine({}, function(world)
				world.on_start = function(request) case.settle(world, request); return false end
				helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
				helpers.assert_eq(#world.timers, 0)
				helpers.assert_eq(#world.starts, 1)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "whose identity is unreadable", settle = function(world, request)
			world.core.get_backend = function() error("backend exploded") end
			request.on_settled(false, "port busy")
		end },
		{ name = "whose warmup is refused", settle = function(world, request)
			world.answers["schedule warmup"] = false
			request.on_settled(true, "published")
		end },
	}) do
		helpers.it("owns the retry of a start " .. case.name .. " and whose call then failed", function()
			Runtime.with_engine({}, function(world)
				world.on_start = function(request) case.settle(world, request); return false end
				helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
				helpers.assert_eq(#world.timers, 1)
			end)
		end)
	end
end)

helpers.describe("Ollama recovery: a published daemon that cannot be warmed", function()
	helpers.it("settles, arming nothing, when the last allowed start fails while still in the call", function()
		Runtime.with_engine({}, function(world)
			world.on_start = function(request) request.on_settled(false, "port busy"); return false end
			world.engine.on_ollama_daemon_exit()
			local bound = timings().count("llm", "ollama_daemon_restart_attempts")
			for attempt = 1, bound - 1 do world.timers[attempt].callback() end
			helpers.assert_eq(#world.starts, bound)
			helpers.assert_eq(#world.timers, bound - 1)
			helpers.assert_eq(#world.notices, 1)
		end)
	end)

	for _, case in ipairs({
		{ name = "refused", answer = function() return false end, text = "did not commit: false." },
		{ name = "raised", answer = function() error("warmup exploded") end, text = "warmup exploded" },
	}) do
		helpers.it("arms a retry when the warmup after a restart was " .. case.name, function()
			Runtime.with_engine({}, function(world)
				world.engine.on_ollama_daemon_exit()
				world.answers["schedule warmup"] = case.answer
				world.starts[1].on_settled(true, "published")
				helpers.assert_eq(world.logged("error", "Ollama daemon recovery warmup did not commit: "), 1)
				helpers.assert_eq(world.logged("error", case.text), 1)
				helpers.assert_eq(world.logged("warn",
					"Ollama daemon restart failed (warmup scheduling refused)"), 1)
				helpers.assert_eq(#world.timers, 1)
				helpers.assert_eq(world.logged("warn", "recovery committed"), 0)
			end)
		end)
	end
end)

--- Fails the first start so that the engine arms its retry.
local function fail_first_start(world)
	world.engine.on_ollama_daemon_exit()
	world.starts[1].on_settled(false, "spawn refused")
end

helpers.describe("Ollama recovery: the retry timer", function()
	helpers.it("is cancelled when the AI is turned off", function()
		Runtime.with_engine({}, function(world)
			fail_first_start(world)
			helpers.assert_eq(world.engine.set_llm_enabled(false), true)
			helpers.assert_eq(world.timers[1].live, false)
			world.timers[1].callback()
			world.engine.set_llm_enabled(true)
			world.engine.is_visible()
			helpers.assert_eq(#world.starts, 1)
		end)
	end)

	helpers.it("is replaced by an immediate start when the daemon exits again", function()
		Runtime.with_engine({}, function(world)
			fail_first_start(world)
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
			helpers.assert_eq(world.timers[1].live, false)
			helpers.assert_eq(#world.starts, 2)
			world.starts[2].on_settled(false, "port busy")
			helpers.assert_eq(#world.timers, 2, "the next failure arms its own retry")
			world.timers[2].callback()
			helpers.assert_eq(#world.starts, 3)
		end)
	end)
end)

helpers.describe("Ollama recovery: a retry timer something else touched", function()
	helpers.it("does not hold back a new exit once something else stopped it", function()
		Runtime.with_engine({}, function(world)
			fail_first_start(world)
			helpers.assert_eq(world.real_scheduler.cancelAll(), true)
			world.scheduler.cancel = function() return false end
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
			helpers.assert_eq(#world.starts, 2)
		end)
	end)

	helpers.it("holds back a new exit while it cannot be stopped", function()
		Runtime.with_engine({}, function(world)
			fail_first_start(world)
			world.scheduler.cancel = function() error("timer wedged") end
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), false)
			helpers.assert_eq(world.logged("error", "Ollama recovery retry timer remains owned: "), 1)
			helpers.assert_eq(world.logged("error", "timer wedged"), 1)
			helpers.assert_eq(#world.starts, 1)
			world.scheduler.cancel = nil
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
			helpers.assert_eq(#world.starts, 2)
		end)
	end)

	helpers.it("leaves a retry installed while the old one was being stopped", function()
		Runtime.with_engine({}, function(world)
			fail_first_start(world)
			world.scheduler.cancel = function(handle)
				world.scheduler.cancel = nil
				world.real_scheduler.cancel(handle)
				world.engine.on_ollama_daemon_exit()
				world.starts[2].on_settled(false, "port busy")
				return false
			end
			helpers.assert_eq(world.engine.on_ollama_daemon_exit(), true)
			helpers.assert_eq(world.logged("error", "remains owned"), 0, "the successor is not the old timer's debt")
			helpers.assert_eq(world.timers[2].live, true)
			world.timers[2].callback()
			helpers.assert_eq(#world.starts, 3)
		end)
	end)

	helpers.it("is not doubled by a refused start that settles late", function()
		Runtime.with_engine({}, function(world)
			world.on_start = function() return false end
			world.engine.on_ollama_daemon_exit()
			helpers.assert_eq(#world.timers, 1)
			world.starts[1].on_settled(false, "late")
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(world.timers[1].live, true)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("does not stall the recovery when something else stopped it", function()
		Runtime.with_engine({}, function(world)
			fail_first_start(world)
			world.real_scheduler.cancelAll()
			world.engine.is_visible()
			helpers.assert_eq(#world.starts, 2)
			world.clear()
			world.starts[2].on_settled(false, "port busy")
			local retry = world.timers[2]
			helpers.assert_true(world.logged("error", "did not commit after port busy") == 1
				or world.logged("warn", "retrying") == 1 and retry.live,
				"the next retry is armed, or its absence is reported")
		end)
	end)
end)

helpers.describe("Ollama recovery: a retry timer replaced or repeated", function()
	helpers.it("ignores a repeated delivery once the next retry is armed", function()
		Runtime.with_engine({}, function(world)
			local handles, deliveries = {}, {}
			world.scheduler.after = function(_, callback)
				handles[#handles + 1], deliveries[#deliveries + 1] = { timer = {} }, callback
				return handles[#handles], true
			end
			fail_first_start(world)
			handles[1].timer = nil
			deliveries[1]()
			world.starts[2].on_settled(false, "port busy")
			helpers.assert_eq(#deliveries, 2)
			deliveries[1]()
			helpers.assert_eq(#world.starts, 2, "the old timer cannot shorten the new delay")
			handles[2].timer = nil
			deliveries[2]()
			helpers.assert_eq(#world.starts, 3)
		end)
	end)

	helpers.it("leaves in charge a retry installed while it was being armed", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			local successor, deliver
			world.scheduler.after = function()
				world.scheduler.after = function(_, callback)
					successor, deliver = { timer = {} }, callback
					return successor, true
				end
				world.engine.on_ollama_daemon_exit()
				world.starts[2].on_settled(false, "port busy")
				return { timer = {} }, true
			end
			world.starts[1].on_settled(false, "spawn refused")
			successor.timer = nil
			deliver()
			helpers.assert_eq(#world.starts, 3, "the successor still restarts the daemon")
		end)
	end)
end)

helpers.describe("Ollama recovery: a scheduler that refuses the retry", function()
	for _, case in ipairs({
		{ name = "raises", after = function() error("no run loop") end, text = "no run loop" },
		{ name = "returns no handle", after = function() return nil, true end, text = "spawn refused: nil." },
		{ name = "returns a handle without a timer", after = function() return {}, true end,
			text = "did not commit after spawn refused" },
	}) do
		helpers.it("is reported when the scheduler " .. case.name, function()
			Runtime.with_engine({}, function(world)
				world.engine.on_ollama_daemon_exit()
				world.scheduler.after = case.after
				world.starts[1].on_settled(false, "spawn refused")
				helpers.assert_eq(world.logged("error", "Ollama recovery retry timer did not commit after "), 1)
				helpers.assert_eq(world.logged("error", case.text), 1)
				helpers.assert_eq(world.logged("warn", "retrying"), 0)
				world.scheduler.after = nil
				world.engine.is_visible()
				helpers.assert_eq(#world.starts, 2, "the recovery is still owed, and the next turn runs it")
			end)
		end)
	end
end)

helpers.describe("Ollama recovery: a retry timer without authority", function()
	helpers.it("is rolled back when it was not acknowledged", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			local handle, deliver = { timer = {} }, nil
			world.scheduler.after = function(_, callback) deliver = callback; return handle, false end
			local cancelled
			world.scheduler.cancel = function(owned) cancelled = owned; owned.timer = nil; return true end
			world.starts[1].on_settled(false, "spawn refused")
			helpers.assert_eq(cancelled, handle)
			deliver()
			helpers.assert_eq(#world.starts, 1, "a refused timer has no authority")
			world.engine.is_visible()
			helpers.assert_eq(#world.starts, 2)
		end)
	end)

	helpers.it("starts nothing when it fires before it is acknowledged", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			local cancels = 0
			world.scheduler.after = function(_, callback) callback(); return { timer = {} }, true end
			world.scheduler.cancel = function(owned) cancels = cancels + 1; owned.timer = nil; return true end
			world.starts[1].on_settled(false, "spawn refused")
			helpers.assert_eq(#world.starts, 1)
			helpers.assert_eq(cancels, 1, "a consumed timer is no retry: it is given up")
			helpers.assert_eq(world.logged("error", "did not commit after spawn refused"), 1)
		end)
	end)

	helpers.it("starts nothing when it fires after the recovery it belonged to", function()
		Runtime.with_engine({}, function(world)
			world.engine.on_ollama_daemon_exit()
			local deliver
			world.scheduler.after = function(_, callback) deliver = callback; return { timer = {} }, true end
			world.scheduler.cancel = function(owned) owned.timer = nil; return true end
			world.starts[1].on_settled(false, "spawn refused")
			world.engine.on_ollama_daemon_exit()
			helpers.assert_eq(#world.starts, 2)
			world.starts[2].on_settled(true, "published")
			deliver()
			helpers.assert_eq(#world.starts, 2)
		end)
	end)
end)
