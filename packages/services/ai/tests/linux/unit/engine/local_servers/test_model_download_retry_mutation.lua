--- tests/unit/ai/engine/local_servers/test_model_download_retry_mutation.lua

--- ==============================================================================
--- MODULE: Ollama Model Download Retry Tests
--- DESCRIPTION:
--- What a retry refuses before asking for consent again, and the single
--- retirement notice of a pull whose transport reenters the cancellation.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ollama_pull_mutation_world")

--- A pull that failed and whose progress window still offers its retry.
--- @param world table
--- @return table asked Count of the consent questions, under `count`.
local function failed_pull(world)
	local asked = { count = 0 }
	helpers.assert_true(world.start(function() asked.count = asked.count + 1; return true end))
	world.answer({ ok = false })
	asked.count = 0
	return asked
end

helpers.describe("Ollama model download: refused retries", function()
	helpers.it("sends nothing for a pull that never got a progress window", function()
		World.run(function(world)
			world.window.session = nil
			helpers.assert_eq(world.start(), false)
			helpers.assert_eq(world.Download.retry(), false)
			helpers.assert_eq(#world.pulls, 0, "a pull without a window is never dispatched")
		end)
	end)

	helpers.it("asks no consent for a window that is no longer the failed one", function()
		World.run(function(world)
			local asked = failed_pull(world)
			world.window.session = 12
			helpers.assert_eq(world.Download.retry(), false)
			helpers.assert_eq(asked.count, 0)
			helpers.assert_eq(#world.pulls, 1)
		end)
	end)

	helpers.it("asks no consent for a canceled pull its window still refuses to let go", function()
		World.run(function(world)
			local asked = failed_pull(world)
			world.window.retire_refused = true
			helpers.assert_eq(world.Download.shutdown(), false, "the window keeps the canceled pull")
			asked.count = 0
			helpers.assert_eq(world.Download.retry(), false)
			helpers.assert_eq(asked.count, 0)
			helpers.assert_eq(#world.pulls, 1)
		end)
	end)
end)

helpers.describe("Ollama model download: a retry its transport takes back", function()
	--- What the user may do with the pull such a retry left.
	local NEXT = {
		["is still offered its retry"] = function(world)
			helpers.assert_eq(world.Download.retry(), true)
			helpers.assert_eq(#world.pulls, 2)
		end,
		["ends with the shutdown"] = function(world)
			helpers.assert_eq(world.Download.shutdown(), true)
			helpers.assert_eq(world.Download.retry(), false, "nothing is left to retry")
		end,
	}
	for name, act in pairs(NEXT) do
		helpers.it(name, function()
			World.run(function(world)
				local confirmations = nil
				world.on_post = function(pull)
					function pull.op:is_settled()
						if confirmations == nil then return self.closed end
						confirmations = confirmations - 1
						return confirmations >= 0
					end
				end
				failed_pull(world)
				-- Closed when the retry asks, no longer when it dispatches.
				confirmations = 1
				helpers.assert_eq(world.Download.retry(), false)
				helpers.assert_eq(confirmations, -1, "the dispatch asked again")
				helpers.assert_eq(#world.pulls, 1, "nothing is sent beside a transport still open")
				confirmations = nil
				act(world)
			end)
		end)
	end
end)

helpers.describe("Ollama model download: one retirement notice", function()
	helpers.it("notifies once when the settlement check cancels the same pull again", function()
		World.run(function(world)
			local notices, reenter = 0, false
			world.on_post = function(pull)
				function pull.op:is_settled()
					if reenter and self.closed then
						reenter = false
						world.Download.cancel()
					end
					return self.closed
				end
			end
			helpers.assert_true(world.start(nil, nil, function() notices = notices + 1 end))
			reenter = true
			helpers.assert_true(world.Download.cancel())
			helpers.assert_eq(reenter, false, "the settlement check did reenter")
			helpers.assert_eq(notices, 1)
		end)
	end)
end)
