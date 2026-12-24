--- tests/unit/ai/engine/mlx/inference/test_mlx_inference_callback_containment.lua

--- ==============================================================================
--- MODULE: MLX request path — callbacks that raise
--- DESCRIPTION:
--- Every end of a request calls the caller back from a timer, HTTP or curl
--- callback, where a raise would vanish. Pins that each one is contained and
--- logged under the callback's own name, and that it ran exactly once.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

local HELLO = World.event({ content = "hello" }) .. World.DONE

--- Callback that always raises.
local function raising() error("CALLER_RAISED") end

local RAISING = { on_success = raising, on_fail = raising, on_raw = nil }

--- Checks that one raise happened, under one name.
--- @param world table
--- @param name string
local function assert_contained(world, name)
	for _, callback in ipairs({ "on_success", "on_fail", "on_raw" }) do
		helpers.assert_eq(world.raised(callback), callback == name and 1 or 0, callback)
	end
	helpers.assert_eq(world.failures + #world.successes, 0)
end





-- ====================================
-- ====================================
-- ======= 1/ Request Engine ==========
-- ====================================
-- ====================================

--- Registers one containment case for each way a request can end.
--- @param cases table Name to { run, callback, uninitialised }.
local function contains(cases)
	for name, case in pairs(cases) do
		helpers.it("contains it after " .. name, function()
			World.inference(function(world)
				case.run(world)
				assert_contained(world, case.callback or "on_fail")
			end, { uninitialised = case.uninitialised })
		end)
	end
end

helpers.describe("MLX request engine with a raising caller", function()
	contains({
		["a request before initialisation"] = { uninitialised = true, run = function(world) world.post(RAISING) end },
		["a payload that does not encode"] = { run = function(world)
			world.encode_outcomes = { "fail" }
			world.post(RAISING)
		end },
		["a pending timer"] = { run = function(world)
			world.after_outcomes = { "debt" }
			world.post({ on_fail = false })
			world.cancel_outcomes = { "false" }
			world.post(RAISING)
		end },
		["a refused deadline"] = { run = function(world)
			world.after_outcomes = { "refuse" }
			world.post(RAISING)
		end },
		["an expired deadline"] = { run = function(world)
			world.post(RAISING)
			world.fire(world.timers[1])
		end },
		["an HTTP error"] = { run = function(world) world.post(RAISING).answer(500, "") end },
		["an unusable answer"] = { run = function(world) world.post(RAISING).answer(200, "{}") end },
		["an empty answer"] = { run = function(world)
			world.post(RAISING).answer(200, World.body({ text = "" }))
		end },
		["an answer with nothing to type"] = { run = function(world)
			world.post(RAISING).answer(200, World.body({ text = "http://x" }))
		end },
		["a prediction"] = { callback = "on_success", run = function(world)
			world.post(RAISING).answer(200, World.body({ text = "hello" }))
		end },
		["a raw answer"] = { callback = "on_raw", run = function(world)
			world.post({ on_raw = raising }).answer(200, World.body({ text = "hello" }))
		end },
	})
end)

helpers.describe("MLX stream with a raising caller", function()
	contains({
		["a stream before initialisation"] = { uninitialised = true, run = function(world) world.stream(RAISING) end },
		["a stream behind an owned one"] = { run = function(world)
			world.ctx.stream.task = {}
			world.ctx.cancel_streaming = function() return false end
			world.stream(RAISING)
		end },
		["a stream behind a retained payload"] = { run = function(world)
			world.refuse_removal = true
			world.stream().exit(15, "", "")
			world.stream(RAISING)
		end },
		["a stream payload that does not encode"] = { run = function(world)
			world.encode_outcomes = { "fail" }
			world.stream(RAISING)
		end },
		["a stream payload that is not allocated"] = { run = function(world)
			world.allocation = { nil, "FULL" }
			world.stream(RAISING)
		end },
		["a stream payload that is not written"] = { run = function(world)
			world.allocation = { "/fixture-absent-folder/payload", nil, { dev = 1, ino = 2 } }
			world.stream(RAISING)
		end },
		["a curl that is not created"] = { run = function(world)
			world.spawn_outcomes = { "throw" }
			world.stream(RAISING)
		end },
		["a curl that is stopped"] = { run = function(world)
			world.stream(RAISING)
			world.fire(world.timer(World.IDLE_DEADLINE))
			world.tasks[1].exit(15, "", "")
		end },
		["a transport failure"] = { run = function(world) world.stream(RAISING).exit(28, "", "") end },
		["a protocol failure"] = { run = function(world) world.stream(RAISING).exit(0, "data: {\n\n", "") end },
		["a stream without its marker"] = { run = function(world) world.stream(RAISING).exit(0, "", "") end },
		["an empty stream"] = { run = function(world) world.stream(RAISING).exit(0, World.DONE, "") end },
		["a stream with nothing to type"] = { run = function(world)
			world.stream(RAISING).exit(0, World.event({ content = "http://x" }) .. World.DONE, "")
		end },
		["a streamed prediction"] = { callback = "on_success", run = function(world)
			world.stream(RAISING).exit(0, HELLO, "")
		end },
	})
end)





-- ================================
-- ================================
-- ======= 2/ Dispatcher ==========
-- ================================
-- ================================

helpers.describe("MLX dispatcher with a raising caller", function()
	--- Starts one strategy whose callbacks all raise.
	local function dispatch(fetch, strategy, streaming)
		fetch[strategy]("full", "tail", "m", 0.4, 8, 1, { id = "p" }, raising, raising, nil, streaming, raising,
			function() return 0.1 end)
	end

	for _, strategy in ipairs({ "fetch_batch", "fetch_sequential" }) do
		helpers.it(strategy .. " contains it before initialisation", function()
			World.fetch(function(world, fetch)
				dispatch(fetch, strategy, false)
				assert_contained(world, "on_fail")
			end, { uninitialised = true })
		end)
	end

	helpers.it("contains it on a batch answer", function()
		World.fetch(function(world, fetch)
			dispatch(fetch, "fetch_batch", false)
			world.calls[1].succeed({ { to_type = "a" } })
			assert_contained(world, "on_success")
		end)
	end)

	helpers.it("goes on after each raise of a sequence", function()
		World.fetch(function(world, fetch)
			dispatch(fetch, "fetch_sequential", true)
			world.calls[1].fail()
			helpers.assert_eq({ world.raised("on_partial"), #world.calls }, { 1, 2 })
			world.calls[2].succeed({ { to_type = "a" } })
			helpers.assert_eq({ world.raised("on_success"), world.raised("on_fail") }, { 2, 0 },
				"the intermediate and the final delivery")
		end)
	end)

	helpers.it("contains the failure of an exhausted sequence", function()
		World.fetch(function(world, fetch)
			dispatch(fetch, "fetch_sequential", false)
			world.calls[1].fail()
			world.calls[2].fail()
			assert_contained(world, "on_fail")
		end)
	end)
end)
