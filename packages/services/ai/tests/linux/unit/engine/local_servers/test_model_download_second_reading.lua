--- tests/unit/ai/engine/local_servers/test_model_download_second_reading.lua

--- ==============================================================================
--- MODULE: Ollama Model Download Second Reading Tests
--- DESCRIPTION:
--- What a pull still does once its transport or its window answers out of
--- order: a digest retry owed to a pull that already failed, and a shutdown
--- after two overlapping retries of one window.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ollama_pull_mutation_world")

helpers.describe("Ollama model download: a digest retry owed to a failed pull", function()
	helpers.it("sends no second pull for a transport that answered but reported no start", function()
		World.run(function(world)
			local retirements = 0
			world.on_post = function(pull)
				pull.chunk('{"error":"digest mismatch"}\n')
				pull.done({ ok = true })
				pull.op.started = false
			end
			helpers.assert_eq(world.start(nil, nil, function() retirements = retirements + 1 end), false)
			helpers.assert_eq(#world.window.completions, 1)
			helpers.assert_eq(world.window.completions[1][2], false, "the window shows the failure")
			world.on_post = nil
			world.pulls[1].op:settle()
			helpers.assert_eq(#world.pulls, 1, "a failed pull is not sent again behind its window")
			helpers.assert_eq(world.Download.is_active(), false)
			helpers.assert_eq(retirements, 1, "the owner hears once that the pull is gone")
		end)
	end)
end)

helpers.describe("Ollama model download: shutdown after overlapping retries", function()
	helpers.it("cancels the window and releases the pull when a retry overtook another", function()
		World.run(function(world)
			helpers.assert_true(world.start())
			world.answer({ ok = false })
			helpers.assert_eq(#world.window.completions, 1)
			-- The second look a retry takes at the window lets another retry run
			-- and succeed; its transport is not retired yet.
			local bridge = package.loaded["updater.ui.download_window.bridge"]
			local read, reads = bridge.session_id, 0
			bridge.session_id = function()
				reads = reads + 1
				if reads == 2 then
					helpers.assert_true(world.Download.retry(), "the overtaking retry is sent")
					world.pulls[2].chunk('{"status":"success"}\n')
					world.pulls[2].done({ ok = true })
				end
				return read()
			end
			helpers.assert_eq(world.Download.retry(), false, "the overtaken retry sends nothing")
			helpers.assert_eq(#world.pulls, 2)
			helpers.assert_eq(world.window.completions[2][2], true)
			helpers.assert_true(world.Download.shutdown(), "nothing is left to wait for")
			helpers.assert_eq(world.pulls[2].op.cancels, 1)
			helpers.assert_eq(world.window.retired_session, world.window.session, "the window is let go")
		end)
	end)
end)
