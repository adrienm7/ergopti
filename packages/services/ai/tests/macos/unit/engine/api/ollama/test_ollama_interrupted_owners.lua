--- tests/unit/ai/engine/api/ollama/test_ollama_interrupted_owners.lua

--- ==============================================================================
--- MODULE: Ollama Interrupted Owners
--- DESCRIPTION:
--- Pins what a stop, a pause or a daemon exit leaves behind when it arrives
--- inside another owner's call: the resume still owed, the start still fenced
--- and the warmup never sent.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")
package.loaded["tests.support.ai.ollama.ollama_resume_fixture"] = nil
local Fixture = require("tests.support.ai.ollama.ollama_resume_fixture")

helpers.describe("Ollama interrupted warmup ownership", function()
	helpers.it("keeps the resume owed when a warmup that raised reports its acquisition late", function()
		World.run(nil, function(world)
			Fixture.pause_warm(world)
			world.paused = false
			local warmup, report = world.api.warmup, nil
			world.api.warmup = function(_, on_acquired)
				report = on_acquired
				error("SCRIPTED_WARMUP")
			end
			helpers.assert_eq(world.api.resume_warmup(), true)
			world.api.warmup = warmup
			report(true)
			world.warmup.settle()
			helpers.assert_eq(#world.timers, 1, "the recovery still stages the owed warmup")
			world.fire()
			helpers.assert_eq(Fixture.posts(world), 2)
		end)
	end)

	helpers.it("owes no warmup once a pause follows an explicit stop made during another pause", function()
		World.run(nil, function(world)
			world.api.warmup("phi")
			world.warmup.answer(Fixture.OK)
			world.warmup.isActive = function()
				world.api.stop_warmup()
				return true
			end
			world.api.pause_warmup()
			world.api.pause_warmup()
			helpers.assert_eq({ world.api.resume_warmup(), Fixture.posts(world), world.api.migration_idle() },
				{ true, 1, true })
		end)
	end)

	helpers.it("reads the endpoint once for a warmup revoked by that read", function()
		World.run(nil, function(world)
			world.api.warmup("phi")
			local reads = 0
			world.on_origin = function()
				reads = reads + 1
				if reads == 1 then world.api.reset_ready() end
			end
			helpers.assert_eq({ world.api.warmup("phi") }, { false, false })
			helpers.assert_eq({ reads, #world.warmup.requests }, { 1, 1 })
		end)
	end)

	helpers.it("prepares no warmup revoked while the pending request was checked", function()
		World.run(nil, function(world)
			world.api.warmup("phi")
			world.logs = {}
			world.warmup.isActive = function()
				world.warmup.isActive = function() return false end
				world.api.reset_ready()
				return false
			end
			helpers.assert_eq({ world.api.warmup("phi") }, { false, false })
			helpers.assert_eq(#world.warmup.requests, 1)
			world.expect_logs({ "debug: Ollama readiness flag reset" })
		end)
	end)
end)

helpers.describe("Ollama interrupted daemon ownership", function()
	helpers.it("reports a refused termination even when the daemon exits right after it", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			local daemon = world.daemons[1]
			daemon.on_terminate = function() return false end
			world.on_log = function(_, text)
				if not text:find("termination did not settle", 1, true) then return end
				world.on_log = nil
				daemon.exit()
			end
			helpers.assert_eq(world.api.pause_warmup(), false)
			helpers.assert_eq(world.api.pause_warmup(), true, "the next pause finds it joined")
		end)
	end)

	helpers.it("stages the owed start again when the daemon a pause interrupted reports its debt", function()
		World.run(nil, function(world)
			world.paused = true
			world.api.ensure_running()
			world.paused = false
			world.on_prepare = function(daemon)
				daemon.on_start = function()
					daemon.ready()
					world.api.pause_warmup()
					world.paused = true
					return true
				end
				return daemon
			end
			world.on_after = function() return nil, false end
			helpers.assert_eq(world.api.resume_warmup(), false)
			world.on_after, world.paused = nil, false
			local refused = #world.timers
			world.daemons[1].callbacks.on_debt(world.daemons[1], "protocol")
			helpers.assert_eq(#world.timers - refused, 1)
			world.fire()
			helpers.assert_eq({ #world.daemons, world.api.startup_idle() }, { 1, true })
		end)
	end)
end)

return true
