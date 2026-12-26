--- tests/unit/ai/engine/api/ollama/test_ollama_request_supersession.lua

--- ==============================================================================
--- MODULE: Ollama Superseded Requests
--- DESCRIPTION:
--- Pins what a listing, a prebuilt request and a group of candidates still do
--- once something newer replaced them inside one of their own ports.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

local STALE = "model_list_unavailable"
local ELSEWHERE = "http://127.0.0.1:19999"

--- Sends one chat request for a model the server lists.
--- @param world table
--- @return table fail Failure recorder.
local function chat(world)
	local fail = World.recorder()
	world.api.request_chat({ model = "phi" }, World.recorder().fn, fail.fn)
	world.vision.answer(World.tags("phi"))
	return fail
end

--- Whether any kept log line holds a fragment.
local function logged(world, fragment)
	for _, line in ipairs(world.logs) do
		if line.text:find(fragment, 1, true) then return true end
	end
	return false
end

helpers.describe("Ollama superseded listing", function()
	helpers.it("keeps the outage count when the list is replaced while it is parsed", function()
		World.run(nil, function(world)
			local down = { status = 500, body = "" }
			world.api.refresh_local_models()
			world.listing.answer(down)
			local policy = require("ai.engine.ollama.local_model_policy")
			local parse = policy.list_receipt
			policy.list_receipt = function(result)
				local reads = 0
				world.on_origin = function()
					reads = reads + 1
					if reads == 2 then world.api.forget_local_models() end
				end
				return parse(result)
			end
			local done = World.recorder()
			world.api.refresh_local_models(done.fn)
			world.listing.answer(World.tags("phi"))
			policy.list_receipt, world.on_origin = parse, nil
			helpers.assert_eq({ done.calls[1][1], done.calls[1][2] }, { false, STALE })
			world.logs = {}
			world.api.refresh_local_models()
			world.listing.answer(down)
			world.expect_logs({ "debug: model list is still unavailable (read 2)" })
		end)
	end)
end)

helpers.describe("Ollama superseded prebuilt answer", function()
	helpers.it("reports no answer received once the endpoint moved while it was cleaned", function()
		World.run(nil, function(world)
			local fail = chat(world)
			local parser = require("ai.engine.api.parser")
			local strip = parser.strip_thinking
			parser.strip_thinking = function(text)
				world.origin = ELSEWHERE
				return strip(text)
			end
			world.logs = {}
			world.vision.answer(World.chat("hello"))
			parser.strip_thinking = strip
			helpers.assert_eq(fail.calls[1][1], STALE)
			helpers.assert_eq({ logged(world, "answer of the local server received"), #world.budgets }, { false, 0 })
		end)
	end)

	helpers.it("names the request that was called without what it needs", function()
		World.run(nil, function(world)
			local cases = {
				{ "request_chat", {}, "api_ollama.Agent request: a body, on_text and on_fail are required" },
				{ "request_vision", {}, "api_ollama.Vision request: a body, on_text and on_fail are required" },
			}
			for _, case in ipairs(cases) do
				local ok, message = pcall(world.api[case[1]], case[2])
				helpers.assert_eq(ok, false)
				helpers.assert_true(message:find(case[3], 1, true) ~= nil, message)
				ok, message = pcall(world.api[case[1]], {}, print, print)
				helpers.assert_true(not ok and message:find("api_ollama." .. case[3]:match("%.(%a+ request)")
					.. ": the body names no model", 1, true) ~= nil, message)
			end
		end)
	end)
end)

helpers.describe("Ollama superseded streams and groups", function()
	helpers.it("blames the allocation when the allocator returns no path", function()
		World.run({ allocation = { "", "SCRIPTED_EMPTY", { dev = 1, ino = 2 } } }, function(world)
			world.api.fetch_batch("typed", "typed", "m", 0.1, 8, 1, { system = "x" }, nil, nil, nil, true, nil)
			helpers.assert_eq({ logged(world, "Failed to allocate a private Ollama streaming payload: SCRIPTED_EMPTY."),
				#world.tasks }, { true, 0 })
		end)
	end)

	helpers.it("lets only one group answer when another is sent during its cancellation", function()
		World.run(nil, function(world)
			local function send(ok)
				world.api.fetch_parallel("typed", "typed", "m", 0.1, 8, 1, { system = "x" }, ok.fn, nil, nil, false, nil,
					function() return 0.1 end)
			end
			local older, outer, nested = World.recorder(), World.recorder(), World.recorder()
			send(older)
			world.candidate1.on_cancel = function()
				world.candidate1.on_cancel = nil
				world.candidate1.active = false
				send(nested)
				return true
			end
			send(outer)
			helpers.assert_eq(#world.candidate1.requests, 3)
			world.candidate1.answer(World.chat("typed words"), 2)
			helpers.assert_eq(#nested.calls, 0, "the group sent during the cancellation was superseded")
			world.candidate1.answer(World.chat("typed words"), 3)
			helpers.assert_true(#outer.calls > 0)
		end)
	end)
end)

return true
