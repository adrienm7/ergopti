--- tests/unit/ai/engine/api/ollama/test_ollama_resume_custody.lua

--- ==============================================================================
--- MODULE: Ollama Resume Custody
--- DESCRIPTION:
--- Pins which staged timer and which recovery own a resume when a late, refused
--- or re-entrant port answers, and what a resume reports to its caller.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")
package.loaded["tests.support.ai.ollama.ollama_resume_fixture"] = nil
local Fixture = require("tests.support.ai.ollama.ollama_resume_fixture")

local pause_warm = Fixture.pause_warm
local stage = Fixture.stage
local posts = Fixture.posts

--- Owes one daemon start, asked while the script is paused, then resumed.
local function owe_daemon(world)
	world.paused = true
	world.api.ensure_running()
	world.paused = false
end

--- Arms, from the first log line of a failing resume, a staging that stays uncommitted.
local function retain_staging_on_first_log(world)
	world.on_log = function()
		world.on_log = nil
		world.on_after = function(handle) return handle, false end
		world.api.is_ready()
		world.on_after = nil
	end
end

helpers.describe("Ollama staged timer custody", function()
	helpers.it("keeps the newer staging when an ended timer reports late", function()
		World.run(nil, function(world)
			stage(world)
			local first = world.timers[1]
			first.callback()
			first.timer = nil
			world.paused = true
			helpers.assert_eq(world.api.resume_warmup(), true)
			for _, observer in ipairs(first.observers) do observer() end
			world.paused = false
			world.fire(2)
			helpers.assert_eq(posts(world), 2, "the second staging still resumes")
		end)
	end)

	helpers.it("reports failure when the staging it finds will not stop", function()
		World.run(nil, function(world)
			owe_daemon(world)
			world.command = nil
			retain_staging_on_first_log(world)
			world.on_timer_cancel = function() return false end
			helpers.assert_eq({ world.api.resume_warmup(), #world.timers }, { false, 1 })
		end)
	end)

	helpers.it("reports success when stopping the old staging dropped the owed start", function()
		World.run(nil, function(world)
			owe_daemon(world)
			world.command = nil
			retain_staging_on_first_log(world)
			world.on_timer_cancel = function(handle)
				world.on_timer_cancel = nil
				world.api.stop_owned_server()
				world.settle_handle(handle)
				return true
			end
			helpers.assert_eq({ world.api.resume_warmup(), #world.timers, #world.daemons }, { true, 1, 0 })
		end)
	end)
end)

helpers.describe("Ollama resume report", function()
	helpers.it("leaves a resume to the HTTP settlement it already waits for", function()
		World.run(nil, function(world)
			pause_warm(world)
			world.paused = false
			world.warmup.on_send = function() return true, false end
			helpers.assert_eq(world.api.resume_warmup(), true)
			world.paused = true
			world.api.ensure_running()
			world.paused = false
			world.command = nil
			helpers.assert_eq({ world.api.resume_warmup(), #world.timers }, { true, 0 })
		end)
	end)

	helpers.it("reports failure when neither a timer nor a direct start is possible", function()
		World.run(nil, function(world)
			owe_daemon(world)
			world.command = nil
			world.on_after = function() return nil, false end
			helpers.assert_eq({ world.api.resume_warmup(), #world.daemons }, { false, 0 })
		end)
	end)

	helpers.it("reports failure while the refused daemon is still not joined", function()
		World.run(nil, function(world)
			owe_daemon(world)
			world.on_prepare = function(daemon)
				daemon.on_start = function() return false end
				daemon.on_terminate = function() return true, "pending" end
				return daemon
			end
			world.on_after = function() return nil, false end
			helpers.assert_eq({ world.api.resume_warmup(), #world.daemons }, { false, 1 })
		end)
	end)

	helpers.it("reports failure when the recovery of a refused warmup raises", function()
		World.run(nil, function(world)
			pause_warm(world)
			world.paused = false
			world.warmup.onSettled = false
			world.warmup.on_send = function() return true, false end
			world.on_after = function() return nil, false end
			world.on_log = function(_, text)
				if text:find("resume staging failed", 1, true) then error("SCRIPTED_LOG") end
			end
			helpers.assert_eq(world.api.resume_warmup(), false)
		end)
	end)
end)

helpers.describe("Ollama resume recovery ownership", function()
	helpers.it("keeps the recovery registered while an older registration was failing", function()
		World.run(nil, function(world)
			pause_warm(world)
			world.paused = false
			world.warmup.on_send = function() return true, false end
			local register = world.warmup.onSettled
			world.warmup.onSettled = function()
				world.warmup.onSettled = register
				world.api.pause_warmup()
				world.api.is_ready()
				return false
			end
			helpers.assert_eq(world.api.resume_warmup(), true)
			helpers.assert_eq({ #world.warmup.observers, #world.timers }, { 1, 0 },
				"the newer recovery alone carries the resume")
		end)
	end)
end)

return true
