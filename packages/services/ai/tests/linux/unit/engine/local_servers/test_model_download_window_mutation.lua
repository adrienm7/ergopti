--- tests/unit/ai/engine/local_servers/test_model_download_window_mutation.lua

--- ==============================================================================
--- MODULE: Ollama Model Download Window Tests
--- DESCRIPTION:
--- Covers a progress window that fails to open, a shutdown requested while the
--- transport is being created, and the first window session of a process.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ollama_pull_mutation_world")

helpers.describe("Ollama model download: window and shutdown edges", function()
	helpers.it("keeps the slot of a window that raised, without focusing a window that never opened", function()
		World.run(function(world)
			local focused = 0
			package.loaded["updater.ui.download_window.bridge"].focus = function()
				focused = focused + 1
				return true
			end
			world.window.during_show = function() error("web view unavailable") end
			helpers.assert_eq(world.start(), false)
			world.window.during_show = nil
			helpers.assert_eq(world.start(), false, "the unknown window state reserves the slot")
			helpers.assert_eq(focused, 0)
			helpers.assert_eq(#world.pulls, 0)
		end)
	end)

	helpers.it("leaves the window alone on a shutdown requested while the transport is created", function()
		World.run(function(world)
			local seen
			world.on_post = function()
				seen = { answer = world.Download.shutdown(), completions = #world.window.completions,
					retired = world.window.retire_calls or 0 }
			end
			world.start()
			helpers.assert_eq(seen, { answer = false, completions = 0, retired = 0 },
				"a transport still being created cannot be retired")
			helpers.assert_eq(world.window.retire_calls, 1, "it is retired once the transport exists")
		end)
	end)

	helpers.it("does not retire the window again after the transport failed to confirm it settled", function()
		World.run(function(world)
			local reads = 0
			-- The module keeps the observer it was handed at dispatch.
			world.on_post = function(pull)
				function pull.op:is_settled()
					reads = reads + 1
					if reads == 2 then error("transport state unreadable") end
					return self.closed
				end
			end
			helpers.assert_true(world.start())
			helpers.assert_eq(world.Download.shutdown(), false, "an unconfirmed transport keeps the slot")
			helpers.assert_eq(world.window.retire_calls, 1)
			helpers.assert_eq(world.Download.shutdown(), true)
			helpers.assert_eq(world.window.retire_calls, 1, "the retired window is not retired twice")
		end)
	end)

	helpers.it("reports a cancel as unfinished while the transport cannot confirm it settled", function()
		World.run(function(world)
			local reads = 0
			world.on_post = function(pull)
				function pull.op:is_settled()
					reads = reads + 1
					if reads == 2 then error("transport state unreadable") end
					return self.closed
				end
			end
			helpers.assert_true(world.start())
			helpers.assert_eq(world.Download.cancel(), false)
			helpers.assert_true(world.Download.is_active())
		end)
	end)

	helpers.it("shuts down the pull shown in the first window session", function()
		World.run(function(world)
			world.window.session = 1
			helpers.assert_true(world.start())
			helpers.assert_eq(world.Download.shutdown(), true)
			helpers.assert_eq(world.window.completions[1][1], 1)
			helpers.assert_eq(world.window.retired_session, 1)
			helpers.assert_eq(world.Download.is_active(), false)
		end)
	end)
end)

helpers.describe("Ollama model download: a window that refuses to open", function()
	helpers.it("leaves nothing to cancel behind a window that refused to open", function()
		World.run(function(world)
			local retirements = 0
			local window = package.loaded["updater.ui.download_window.bridge"]
			local show = window.show
			window.show = function() return nil end
			helpers.assert_eq(world.start(nil, nil, function() retirements = retirements + 1 end), false)
			window.show = show
			helpers.assert_true(world.Download.cancel())
			helpers.assert_eq(retirements, 0, "a pull that never began is not reported as ended")
			helpers.assert_eq(#world.pulls, 0)
		end)
	end)
end)

--- Cancels a failed pull whose transport starts another one while it is retired.
local function cancel_over_new_pull(world, after_start)
	world.on_post = function(pull)
		world.on_post = nil
		function pull.op:cancel()
			assert(world.start(nil, nil, nil, "other:1b"), "the next pull starts")
			after_start()
			return true
		end
	end
	helpers.assert_true(world.start())
	world.answer({ ok = false })
	world.Download.cancel()
	helpers.assert_eq(#world.pulls, 2)
end

helpers.describe("Ollama model download: a pull started while an old one is canceled", function()
	helpers.it("keeps the new running pull", function()
		World.run(function(world)
			cancel_over_new_pull(world, function() end)
			helpers.assert_true(world.Download.is_active())
		end)
	end)

	helpers.it("keeps the retry of a new pull that already failed", function()
		World.run(function(world)
			cancel_over_new_pull(world, function() world.answer({ ok = false }) end)
			helpers.assert_true(world.Download.retry())
		end)
	end)
end)
