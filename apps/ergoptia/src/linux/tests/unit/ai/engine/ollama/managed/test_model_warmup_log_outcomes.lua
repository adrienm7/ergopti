--- tests/unit/ai/engine/ollama/managed/test_model_warmup_log_outcomes.lua

--- ==============================================================================
--- MODULE: Ollama Model Warmup, What Each Step Says
--- DESCRIPTION:
--- Every step and refusal of the warmup chain writes its own line under the
--- module's tag, two targets never share one identity, and a chain stopped while
--- its request is refused raises nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = require("tests.fakes")
local Timings = require("core.timing.engine.timings")
local LocalModelPolicy = require("ai.engine.ollama.local_model_policy")

local MODULE, LOGGER = "ai.engine.local_servers.warmup", "core.logger.engine.shim"
local INITIAL_SEC = Timings.ms("llm", "warmup_initial_delay_ms") / 1000
local BASE_MS = Timings.ms("llm", "warmup_retry_base_ms")
local TAG = " ai.engine.local_servers.warmup "

--- Runs body(Warmup, world) over scripted ports; world.init() binds them.
local function run(body)
	local saved = { package.loaded[MODULE], package.loaded[LOGGER] }
	local world = { lines = {}, requests = {}, scheduler = Fakes.timer_scheduler(),
		target = { origin = "http://127.0.0.1:11434", model = "qwen:2b" } }
	package.loaded[LOGGER] = require("tests.support.ai.recording_logger").new(world.lines)
	package.loaded[MODULE] = nil
	local ok, err = pcall(function()
		local Warmup = require(MODULE)
		world.ports = {
			scheduler = world.scheduler,
			target = function() return world.target end,
			busy = function() return false end,
			repair = function() return world.repair_accepts == true end,
			request = function(_, on_done)
				if world.request then return world.request(on_done) end
				world.on_done = on_done
				world.operation = { started = true, closed = false,
					is_settled = function(self) return self.closed end,
					cancel = function(self) self.closed = true end }
				return world.operation
			end,
		}
		function world.init() return Warmup.init(world.ports) end
		function world.fire() world.scheduler.test.advance(INITIAL_SEC) end
		function world.answer(loaded, failure)
			world.operation.closed = true
			world.on_done(loaded, failure)
		end
		function world.said(level, message)
			for _, line in ipairs(world.lines) do
				if line == level .. TAG .. message then return true end
			end
			return false
		end
		body(Warmup, world)
		Warmup.shutdown()
	end)
	package.loaded[MODULE], package.loaded[LOGGER] = saved[1], saved[2]
	assert(ok, err)
end

local function started(world, Warmup)
	world.init()
	Warmup.schedule("enable")
	world.fire()
end

local function expect(world, level, message)
	helpers.assert_true(world.said(level, message), message .. " in " .. table.concat(world.lines, " | "))
end

helpers.describe("Ollama warmup lines: binding and scheduling", function()
	helpers.it("says how it was bound, and refuses a second or incomplete owner", function()
		run(function(Warmup, world)
			Warmup.schedule("early")
			expect(world, "debug", "Warmup not initialized — 'early' schedules nothing.")
			helpers.assert_eq(Warmup.init({}), false)
			expect(world, "error", "Warmup initialization refused: incomplete ports.")
			world.init()
			expect(world, "start", "Initializing…")
			expect(world, "success", "Initialized.")
			world.init()
			expect(world, "error", "Warmup already initialized — a second owner was refused.")
			Warmup.schedule("enable")
			expect(world, "debug", "Warmup scheduled (enable).")
			Warmup.shutdown()
			expect(world, "info", "Shut down.")
		end)
	end)

	helpers.it("says a timer that cannot be armed or cancelled", function()
		run(function(Warmup, world)
			world.ports.scheduler = { after = function() return nil end, cancel = function() return true end }
			world.init()
			helpers.assert_eq(Warmup.schedule("enable"), false)
			expect(world, "error", "The warmup timer could not be armed — the model loads on the first prediction.")
		end)
		run(function(Warmup, world)
			local allow = false
			world.ports.scheduler = { after = function() return {} end, cancel = function() return allow end }
			world.init()
			Warmup.schedule("enable")
			world.target = { origin = "http://127.0.0.1:11434", model = "other:1b" }
			helpers.assert_eq(Warmup.schedule("model"), false)
			expect(world, "error", "The warmup timer could not be cancelled — its ownership is retained.")
			expect(world, "warn", "Warmup for 'model' deferred: the previous chain still owns its timer.")
			allow = true
		end)
	end)

	helpers.it("says a target it cannot read, and one that no longer may load", function()
		run(function(Warmup, world)
			world.ports.target = function() error("gone", 0) end
			world.init()
			helpers.assert_eq(Warmup.schedule("enable"), false)
			expect(world, "error", "The warmup target could not be read: gone.")
		end)
		run(function(Warmup, world)
			world.init()
			Warmup.schedule("enable")
			world.target = nil
			world.fire()
			expect(world, "debug", "Warmup ended: no Ollama model may be loaded now.")
		end)
	end)
end)

helpers.describe("Ollama warmup lines: answers", function()
	helpers.it("says the model loaded or is not there", function()
		run(function(Warmup, world)
			started(world, Warmup)
			world.answer(true)
			expect(world, "info", "Ollama model loaded — ready for predictions.")
		end)
		run(function(Warmup, world)
			started(world, Warmup)
			world.answer(false, { reason = LocalModelPolicy.MODEL_MISSING, model = "qwen:2b",
				base_url = world.target.origin })
			expect(world, "info", "Warmup ended: Ollama does not have the selected model.")
		end)
	end)

	helpers.it("says whether the repair pull of an unloadable model started", function()
		for accepts, line in pairs({
			[true] = { "info", "Warmup ended: Ollama could not load the model, which is pulled once more." },
			[false] = { "error", "The repair pull of a model Ollama could not load was refused: false." },
		}) do
			run(function(Warmup, world)
				world.repair_accepts = accepts
				started(world, Warmup)
				world.answer(false, LocalModelPolicy.load_failure("qwen:2b", world.target.origin))
				expect(world, line[1], line[2])
			end)
		end
	end)

	helpers.it("names a failed attempt and when the next one runs", function()
		for failure, name in pairs({ ["connection refused"] = "connection refused", [true] = "unclassified failure" }) do
			run(function(Warmup, world)
				started(world, Warmup)
				world.answer(false, failure)
				expect(world, "info", string.format("Warmup attempt failed (%s) — next attempt in %d ms.",
					name, BASE_MS * 2))
			end)
		end
	end)

	helpers.it("says a request that raised or never started", function()
		for _, request in ipairs({ function() error("boom") end, function() return nil end }) do
			run(function(Warmup, world)
				world.request = request
				started(world, Warmup)
				expect(world, "warn", "The warmup request was refused before it was sent: request raised.")
			end)
		end
	end)

	helpers.it("raises nothing when it is stopped while a request without a handle starts", function()
		run(function(Warmup, world)
			world.request = function() Warmup.stop(); return nil end
			started(world, Warmup)
			helpers.assert_eq(Warmup.pending(), false)
		end)
	end)

	helpers.it("does not take another origin's loaded model for its own", function()
		run(function(Warmup, world)
			world.target = { origin = "http://127.0.0.1:1", model = "1m" }
			started(world, Warmup)
			world.answer(true)
			helpers.assert_eq(Warmup.status(), "ready")
			world.target = { origin = "http://127.0.0.1:11", model = "m" }
			helpers.assert_eq(Warmup.status(), "unreachable")
		end)
	end)
end)
