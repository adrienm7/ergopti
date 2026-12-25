--- tests/unit/ai/engine/api/ollama/test_ollama_inventory.lua

--- ==============================================================================
--- MODULE: Ollama Model Inventory
--- DESCRIPTION:
--- Pins how the local server's model list is asked, read, shared between menu
--- owners, forgotten and refused once the endpoint, the daemon or a newer read
--- replaced it.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

local STALE = "model_list_unavailable"

--- Refreshes the menu listing and records its outcome.
--- @param world table
--- @return table recorder
local function refresh(world)
	local done = World.recorder()
	world.api.refresh_local_models(done.fn)
	return done
end

--- The arguments of a recorder's calls as plain lists.
--- @param recorder table
--- @return table
local function outcomes(recorder)
	local list = {}
	for index, call in ipairs(recorder.calls) do list[index] = { call[1], call[2] } end
	return list
end





-- ===================================
-- ===================================
-- ======= 1/ Model heuristics =======
-- ===================================
-- ===================================

helpers.describe("Ollama endpoint and model names", function()
	helpers.it("prefers a user port over the shared one", function()
		World.run(nil, function(world)
			helpers.assert_eq({ world.api.get_port(), world.api.get_base_url() }, { World.PORT, World.ORIGIN })
			world.port_override = 12000
			helpers.assert_eq(world.api.get_port(), 12000)
		end)
	end)

	helpers.it("recognises each thinking family alone", function()
		World.run(nil, function(world)
			for name, expected in pairs({ ["QWEN3:8b"] = true, ["deepseek-v3"] = true, ["foo-R1"] = true, ["foo:r1"] = true,
				["some-Thinker"] = true, ["r1"] = false, ["llama3"] = false }) do
				helpers.assert_eq(world.api.is_thinking_model(name), expected, name)
			end
			helpers.assert_eq({ world.api.is_thinking_model(nil), world.api.is_thinking_model(3) }, { false, false })
		end)
	end)

	helpers.it("reports the availability of a model named by any part of a tag", function()
		local listing = { status = 200, body = '{"models":[{"name":3},{"name":"mistral:7b"},{"name":"llama3.1:8b"}]}' }
		local cases = {
			{ "llama3.1", listing, true, nil, "info: server and model are available" },
			{ "llama3-1", listing, false, false, "warn: model is missing" },
			{ "llama3.1", { status = 0 }, false, true, "warn: unreachable" },
			{ "llama3.1", { status = 200, body = "{" }, false, false, "error: Failed to parse" },
			{ "llama3.1", { status = 200, body = '{"models":3}' }, false, false, "error: Failed to parse" },
			{ "llama3.1", { status = 200, body = "3" }, false, false, "error: Failed to parse" },
		}
		World.run(nil, function(world)
			for index, case in ipairs(cases) do
				local available, missing = World.recorder(), World.recorder()
				world.api.check_availability(case[1], available.fn, missing.fn)
				local request = world.check.requests[#world.check.requests]
				helpers.assert_eq({ request.method, request.url, request.headers }, { "GET", World.ORIGIN .. "/api/tags", {} })
				world.check.answer(case[2])
				helpers.assert_eq({ #available.calls, #missing.calls }, case[3] and { 1, 0 } or { 0, 1 }, "case " .. index)
				if not case[3] then helpers.assert_eq(missing.calls[1][1], case[4], "case " .. index) end
				world.expect_logs({ "debug: Checking Ollama server availability", case[5] })
				world.api.check_availability(case[1], "none", "none")
				world.check.answer(case[2])
				world.expect_logs({ "debug: Checking", case[5] })
			end
			local asked = #world.check.requests
			world.api.check_availability(nil, nil, nil)
			helpers.assert_eq(#world.check.requests, asked)
		end)
	end)

	helpers.it("exposes the shared name rule and missing-model reason", function()
		World.run(nil, function(world)
			helpers.assert_eq({ world.api.normalize_model_name("Phi"), world.api.normalize_model_name("PHI:2b") },
				{ "phi:latest", "phi:2b" })
			helpers.assert_eq(world.api.MODEL_MISSING, "model_missing")
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Listing receipts =======
-- ===================================
-- ===================================

helpers.describe("Ollama model listing inventory", function()
	helpers.it("knows a model only from an acknowledged listing", function()
		World.run(nil, function(world)
			helpers.assert_eq(world.api.local_model_installed("llama3"), nil)
			local done = refresh(world)
			local request = world.listing.requests[1]
			helpers.assert_eq({ request.method, request.url, request.headers }, { "GET", World.ORIGIN .. "/api/tags", {} })
			helpers.assert_eq(world.api.local_model_installed("llama3"), nil)
			world.listing.answer(World.tags("Llama3", "phi:2b"))
			helpers.assert_eq(outcomes(done), { { true, nil } })
			world.expect_logs({ "debug: returned a readable model list" })
			helpers.assert_eq({ world.api.local_model_installed("llama3:LATEST"), world.api.local_model_installed("phi"),
				world.api.local_model_installed("phi:2b") }, { true, false, true })
			helpers.assert_eq({ world.api.local_model_installed(""), world.api.local_model_installed(nil) }, { nil, nil })
			world.api.forget_local_models()
			helpers.assert_eq(world.api.local_model_installed("phi:2b"), nil)
			world.api.refresh_local_models(nil)
			world.listing.answer(World.tags("phi:2b"))
			helpers.assert_eq(world.api.local_model_installed("phi:2b"), true)
			world.origin = "http://127.0.0.1:12000"
			helpers.assert_eq(world.api.local_model_installed("phi:2b"), nil, "another endpoint holds other models")
			world.origin = World.ORIGIN
			helpers.assert_eq(world.api.local_model_installed("phi:2b"), true)
			package.loaded[World.MODULE] = {}
			helpers.assert_eq(world.api.local_model_installed("phi:2b"), nil, "a replaced module publishes nothing")
			package.loaded[World.MODULE] = world.api
			world.on_origin = function() world.api.forget_local_models() end
			helpers.assert_eq(world.api.local_model_installed("phi:2b"), nil, "forgotten while it was checked")
		end)
	end)

	helpers.it("treats a raising endpoint or a module replaced under it as stale", function()
		World.run(nil, function(world)
			refresh(world)
			world.listing.answer(World.tags("phi:2b"))
			world.on_origin = function() error("storage") end
			helpers.assert_eq(world.api.local_model_installed("phi:2b"), nil)
			world.on_origin = function() package.loaded[World.MODULE] = {} end
			helpers.assert_eq(world.api.local_model_installed("phi:2b"), nil)
			package.loaded[World.MODULE] = world.api
			world.on_origin = nil
			helpers.assert_eq(world.api.local_model_installed("phi:2b"), true)
			world.on_origin = function()
				world.on_origin = nil
				world.api.stop_owned_server()
			end
			helpers.assert_eq(world.api.local_model_installed("phi:2b"), nil, "the daemon was retired during the read")
			helpers.assert_eq(world.api.local_model_installed("phi:2b"), nil, "and stays retired")
		end)
	end)

	helpers.it("says once that the list is unavailable, then counts the failed reads", function()
		World.run(nil, function(world)
			local down = { status = 0, error = "refused" }
			for read = 1, 3 do
				local done = refresh(world)
				world.listing.answer(down)
				helpers.assert_eq(outcomes(done), { { false, "http_0" } })
				world.expect_logs({ read == 1 and "error: model list is unavailable: HTTP 0 (refused)."
					or ("debug: still unavailable (read " .. read .. "): HTTP 0.") })
			end
			refresh(world)
			world.listing.answer(World.tags())
			world.expect_logs({ "info: available again after 3 failed read(s)", "debug: readable" })
			helpers.assert_eq(world.api.local_model_installed("phi"), false, "an empty list is an answer")
			local done = refresh(world)
			world.listing.answer({})
			helpers.assert_eq(outcomes(done), { { false, "http_unknown" } })
			world.expect_logs({ "error: model list is unavailable: HTTP nil (no body)" })
		end)
	end)
end)

helpers.describe("Ollama model listing errors", function()
	helpers.it("names the server's own error, bounded to 300 bytes", function()
		local long = string.rep("e", 299) .. "xZ"
		local cases = {
			{ { status = 500, body = ' {"error":"' .. long .. '"}' }, string.rep("e", 299) .. "x)" },
			{ { status = 500, body = long }, "(" .. string.rep("e", 299) .. "x)" },
			{ { status = 500, body = '{"error":""}' }, '({"error":""})' },
			{ { status = 500, body = '{"error":3}' }, '({"error":3})' },
			{ { status = 500, body = "{broken" }, "({broken)" },
			{ { status = 500, body = 'x{"error":"a"}' }, '(x{"error":"a"})' },
			{ { status = 500, body = 7, error = "" }, "(no body)" },
			{ { status = 500, body = "", error = "timeout" }, "(timeout)" },
		}
		for _, case in ipairs(cases) do
			World.run(nil, function(world)
				refresh(world)
				world.listing.answer(case[1])
				world.expect_logs({ "error: HTTP 500 " .. (case[2]:sub(1, 1) == "(" and case[2] or "(" .. case[2]) })
			end)
		end
	end)

	helpers.it("keeps the previous inventory when a listing is unreadable", function()
		World.run(nil, function(world)
			refresh(world)
			world.listing.answer(World.tags("phi"))
			world.logs = {}
			local done = refresh(world)
			world.listing.answer({ status = 200, body = '{"models":{}}' })
			helpers.assert_eq(outcomes(done), { { false, "unreadable_model_list" } })
			world.expect_logs({ "error: unreadable (13 byte(s))" })
			helpers.assert_eq(world.api.local_model_installed("phi"), nil, "a newer read superseded the old receipt")
			refresh(world)
			world.listing.answer({ status = 200 })
			world.expect_logs({ "error: unreadable (0 byte(s))" })
		end)
	end)

	helpers.it("refuses an answer that came after its inventory was replaced", function()
		local answers = { World.tags("phi"), { status = 500, body = "down" }, { status = 200, body = "{" } }
		for _, answer in ipairs(answers) do
			World.run(nil, function(world)
				local done = refresh(world)
				world.api.forget_local_models()
				world.listing.answer(answer)
				helpers.assert_eq(outcomes(done), { { false, STALE } })
				world.expect_logs({})
				helpers.assert_eq(world.api.local_model_installed("phi"), nil)
			end)
			-- The replacement happens inside a diagnostic of the read itself
			World.run(nil, function(world)
				local done = refresh(world)
				world.on_log = function() world.on_log = nil; world.api.forget_local_models() end
				world.listing.answer(answer)
				helpers.assert_eq(outcomes(done), { { false, STALE } })
				helpers.assert_eq(world.api.local_model_installed("phi"), nil)
				helpers.assert_eq(#world.logs, 1)
			end)
		end
		World.run(nil, function(world)
			local done = refresh(world)
			world.on_decode = function() world.api.forget_local_models() end
			world.listing.answer({ status = 500, body = "{}" })
			helpers.assert_eq(outcomes(done), { { false, STALE } })
			world.expect_logs({})
		end)
	end)
end)

helpers.describe("Ollama model listing refusals", function()
	helpers.it("answers a listing the HTTP owner refused, once", function()
		World.run(nil, function(world)
			world.listing.on_send = function() return true, false end
			local done = refresh(world)
			helpers.assert_eq(outcomes(done), { { false, STALE } })
			world.listing.on_send = function(request)
				request.callback(World.tags("phi"))
				return true, false
			end
			done = refresh(world)
			helpers.assert_eq(outcomes(done), { { true, nil } }, "an answer already delivered wins")
			world.listing.on_send = function() return true, nil end
			done = refresh(world)
			helpers.assert_eq(#done.calls, 0)
		end)
	end)

	helpers.it("sends nothing when the endpoint moves while the read is prepared", function()
		World.run(nil, function(world)
			local reads = 0
			world.on_origin = function()
				reads = reads + 1
				world.origin = "http://127.0.0.1:" .. (12000 + reads)
			end
			helpers.assert_eq(outcomes(refresh(world)), { { false, STALE } })
			helpers.assert_eq(#world.listing.requests, 0)
		end)
	end)

	helpers.it("reads no endpoint for a replaced module or a retired daemon", function()
		World.run(nil, function(world)
			refresh(world)
			world.listing.answer(World.tags("phi"))
			local reads = 0
			world.on_origin = function() reads = reads + 1 end
			package.loaded[World.MODULE] = {}
			helpers.assert_eq({ world.api.local_model_installed("phi"), reads }, { nil, 0 })
			package.loaded[World.MODULE] = world.api
			world.api.stop_owned_server()
			reads = 0
			helpers.assert_eq({ world.api.local_model_installed("phi"), reads }, { nil, 0 })
		end)
	end)

	helpers.it("announces the recovery of a single failed read", function()
		World.run(nil, function(world)
			refresh(world)
			world.listing.answer({ status = 0, error = "refused" })
			refresh(world)
			world.listing.answer(World.tags("phi"))
			world.expect_logs({ "error: unavailable: HTTP 0 (refused)", "info: available again after 1 failed read(s)",
				"debug: readable" })
			refresh(world)
			world.listing.answer(World.tags("phi"))
			world.expect_logs({ "debug: readable" })
		end)
	end)
end)

helpers.describe("Ollama model listing endpoint fences", function()
	-- The endpoint is read again at each fence: whichever read sees it move, the
	-- waiter gets one refusal and nothing is described afterwards.
	helpers.it("refuses once whichever fence sees the endpoint move", function()
		for _, answer in ipairs({ World.tags("phi"), { status = 200, body = "{" }, { status = 500, body = "{}" } }) do
			local fence, reached = 0, true
			while reached do
				fence, reached = fence + 1, false
				World.run(nil, function(world)
					local done = refresh(world)
					local reads, logged, decoded = 0, nil, nil
					local decodes = 0
					world.on_decode = function() decodes = decodes + 1 end
					world.on_origin = function()
						reads = reads + 1
						if reads ~= fence then return end
						reached = true
						world.origin = "http://127.0.0.1:12000"
						logged, decoded = #world.logs, decodes
					end
					world.listing.answer(answer)
					helpers.assert_eq(#done.calls, 1, "fence " .. fence)
					if not reached then return end
					helpers.assert_eq({ #world.logs, decodes }, { logged, decoded }, "work after fence " .. fence)
					if answer.status == 200 and answer.body ~= "{" then
						helpers.assert_eq(outcomes(done), { { false, STALE } }, "fence " .. fence)
					end
				end)
			end
			helpers.assert_true(fence > 2, "the answer crosses at least two fences")
		end
	end)
end)





-- =================================
-- =================================
-- ======= 3/ Shared waiters =======
-- =================================
-- =================================

helpers.describe("Ollama menu inventory waiters", function()
	helpers.it("shares one request between its waiters, in order", function()
		World.run(nil, function(world)
			local order = {}
			local first = refresh(world)
			world.api.verify_local_model("PHI", function(held, reason) order[#order + 1] = { held, reason } end)
			world.api.verify_local_model("llama", function(held, reason) order[#order + 1] = { held, reason } end)
			helpers.assert_eq(#world.listing.requests, 1)
			world.listing.answer(World.tags("phi"))
			helpers.assert_eq({ outcomes(first), order }, { { { true, nil } }, { { true, nil }, { false, nil } } })
			world.listing.requests[1].callback(World.tags("phi"))
			helpers.assert_eq({ #first.calls, #order }, { 1, 2 }, "a repeated native answer reaches nobody")
			world.api.verify_local_model("phi", function(held, reason) order[#order + 1] = { held, reason } end)
			helpers.assert_eq(#world.listing.requests, 2, "a finished group takes no new waiter")
			world.listing.answer({ status = 503 })
			helpers.assert_eq(order[3], { nil, "http_503" })
		end)
	end)

	helpers.it("tells the later waiters when an earlier one replaced the inventory", function()
		World.run(nil, function(world)
			local later = World.recorder()
			world.api.refresh_local_models(function() world.api.forget_local_models() end)
			world.api.refresh_local_models(later.fn)
			world.listing.answer(World.tags("phi"))
			helpers.assert_eq(outcomes(later), { { false, STALE } })
		end)
	end)

	helpers.it("ends a stale group before it asks again", function()
		World.run(nil, function(world)
			local first = refresh(world)
			world.api.forget_local_models()
			local second = refresh(world)
			helpers.assert_eq({ outcomes(first), #second.calls, #world.listing.requests }, { { { false, STALE } }, 0, 2 })
			world.listing.requests[1].callback(World.tags("old"))
			helpers.assert_eq({ #first.calls, #second.calls }, { 1, 0 })
			helpers.assert_eq(world.api.local_model_installed("old"), nil, "a replaced read records nothing")
			world.listing.answer(World.tags("phi"), 2)
			helpers.assert_eq(outcomes(second), { { true, nil } })
		end)
	end)

	helpers.it("joins the request a notified waiter started", function()
		World.run(nil, function(world)
			local inner = World.recorder()
			world.api.refresh_local_models(function() world.api.refresh_local_models(inner.fn) end)
			world.api.forget_local_models()
			local second = refresh(world)
			helpers.assert_eq(#world.listing.requests, 2, "the renewed owner is joined, not replaced")
			world.listing.answer(World.tags("phi"))
			helpers.assert_eq({ outcomes(inner), outcomes(second) }, { { { true, nil } }, { { true, nil } } })
		end)
	end)

	helpers.it("answers a listing that could not start", function()
		World.run(nil, function(world)
			world.listing.on_send = function() error("native") end
			helpers.assert_eq(outcomes(refresh(world)), { { false, STALE } })
			world.expect_logs({ "error: Menu inventory acquisition failed." })
			world.listing.on_send = nil
			local again = refresh(world)
			world.listing.answer(World.tags("phi"))
			helpers.assert_eq(outcomes(again), { { true, nil } })
		end)
	end)

	helpers.it("requires a model name and a receiver to verify", function()
		World.run(nil, function(world)
			for _, arguments in ipairs({ { "", print }, { nil, print }, { "phi", nil } }) do
				local ok, message = pcall(world.api.verify_local_model, arguments[1], arguments[2])
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(message):find("a model name and on_result are required", 1, true) ~= nil,
					tostring(message))
			end
			helpers.assert_eq(#world.listing.requests, 0)
		end)
	end)
end)

helpers.describe("Ollama menu inventory failed reads", function()
	helpers.it("gives every waiter the reason of a failed read", function()
		World.run(nil, function(world)
			local later = World.recorder()
			world.api.refresh_local_models(function() world.api.forget_local_models() end)
			world.api.refresh_local_models(later.fn)
			world.listing.answer({ status = 503 })
			helpers.assert_eq(outcomes(later), { { false, "http_503" } })
		end)
	end)
end)
