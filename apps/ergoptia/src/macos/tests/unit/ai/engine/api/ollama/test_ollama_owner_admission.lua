--- tests/unit/ai/engine/api/ollama/test_ollama_owner_admission.lua

--- ==============================================================================
--- MODULE: Ollama Owner Admission
--- DESCRIPTION:
--- Pins that a migration is refused on a retained local owner before any foreign
--- settlement port is asked, and how a withdrawn warmup is kept apart from the
--- answers that arrive after it.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

--- Starts one streamed request through the named strategy.
local function streamed(world, strategy)
	world.api[strategy]("typed context", "context", "m", 0.1, 8, 1, { system = "x" }, nil, nil, nil, true, nil,
		function() return 0.1 end)
end

--- Publishes the owned daemon.
local function publish(world)
	world.api.ensure_running()
	world.daemons[1].ready()
end

--- Leaves a staged resume timer whose script owner is paused.
local function stage_paused(world)
	world.api.warmup("phi")
	world.warmup.settled = false
	world.api.pause_warmup()
	world.paused = true
	world.api.resume_warmup()
end

--- Each entry leaves one kind of owner behind.
local OWNERS = {
	["an owed daemon start"] = function(world) world.paused = true; world.api.ensure_running() end,
	["a published daemon"] = publish,
	["a published daemon moved to retained custody"] = function(world)
		publish(world)
		world.daemons[1].ready()
	end,
	["a sequential stream"] = function(world) streamed(world, "fetch_batch") end,
	["a candidate stream"] = function(world) streamed(world, "fetch_parallel") end,
	["a warmup in flight"] = function(world) world.api.warmup("phi") end,
	["an owed warmup"] = function(world) world.api.warmup("phi"); world.api.pause_warmup() end,
	["a staged resume"] = stage_paused,
	["an observer of a timer that already ended"] = function(world)
		stage_paused(world)
		world.paused = false
		world.timers[1].callback()
		world.timers[1].timer = nil
		world.api.stop_warmup()
		world.warmup.settled = true
	end,
	["a recovery whose HTTP cancellation is pending"] = function(world)
		world.api.warmup("phi")
		world.warmup.settled = false
		world.api.pause_warmup()
		world.warmup.on_send = function() return true, false end
		world.api.resume_warmup()
		world.warmup.on_cancel = function() return false, "pending" end
		world.api.stop_warmup()
	end,
}

helpers.describe("Ollama migration refused on a local owner", function()
	for label, acquire in pairs(OWNERS) do
		helpers.it("asks no foreign probe while holding " .. label, function()
			World.run(nil, function(world)
				acquire(world)
				local probes = 0
				for _, client in ipairs(world.clients) do
					client.isSettled = function() probes = probes + 1; return true end
				end
				helpers.assert_eq({ world.api.migration_idle(), probes }, { false, 0 })
			end)
		end)
	end

	helpers.it("asks no foreign probe while a stopped warmup POST is still on the stack", function()
		World.run(nil, function(world)
			local probes, during = 0, nil
			world.warmup.on_send = function()
				world.api.stop_warmup()
				world.listing.isSettled = function() probes = probes + 1; return true end
				world.infer.isSettled = world.listing.isSettled
				during = world.api.migration_idle()
				return true, false
			end
			world.api.warmup("phi")
			helpers.assert_eq({ during, probes }, { false, 0 })
		end)
	end)
end)

helpers.describe("Ollama warmup overtaken while it looks for a pending request", function()
	helpers.it("reports no acquisition when the request is replaced during the reuse read", function()
		World.run(nil, function(world)
			world.api.warmup("phi")
			local reads = 0
			world.on_origin = function()
				reads = reads + 1
				if reads == 2 then world.api.reset_ready() end
			end
			helpers.assert_eq({ world.api.warmup("phi") }, { false, false })
			helpers.assert_eq(#world.warmup.requests, 1)
		end)
	end)

	helpers.it("starts nothing once the pending owner was stopped while it was inspected", function()
		World.run(nil, function(world)
			world.api.warmup("phi")
			world.warmup.isActive = function()
				world.warmup.isActive = function() return false end
				world.api.stop_warmup()
				return false
			end
			world.logs = {}
			helpers.assert_eq({ world.api.warmup("phi") }, { false, false })
			for _, line in ipairs(world.logs) do
				helpers.assert_eq(line.text:find("Warming up model", 1, true), nil, line.text)
			end
		end)
	end)
end)

helpers.describe("Ollama withdrawn warmup answers", function()
	helpers.it("ignores a second delivery after its first answer could not be read", function()
		World.run(nil, function(world)
			local deliver
			world.warmup.on_send = function(request)
				deliver = request.callback
				deliver(nil)
			end
			helpers.assert_eq(world.api.warmup("phi"), false)
			deliver({ status = 200 })
			helpers.assert_eq(world.api.is_ready(), false)
		end)
	end)

	helpers.it("never applies the answer of a POST whose endpoint moved while it was sent", function()
		World.run(nil, function(world)
			world.warmup.on_send = function() world.origin = "http://127.0.0.1:19999" end
			world.warmup.on_cancel = function() return false, "busy" end
			helpers.assert_eq(world.api.warmup("phi"), false)
			world.origin = World.ORIGIN
			world.warmup.answer({ status = 200 })
			helpers.assert_eq(world.api.is_ready(), false)
		end)
	end)
end)

return true
