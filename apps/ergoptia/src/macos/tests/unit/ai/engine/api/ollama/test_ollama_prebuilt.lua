--- tests/unit/ai/engine/api/ollama/test_ollama_prebuilt.lua

--- ==============================================================================
--- MODULE: Ollama Prebuilt Requests
--- DESCRIPTION:
--- Pins the vision and agent requests of the local server: the presence check
--- before private bytes leave, the reason given for every refusal, and the fence
--- at each boundary where a newer request or another endpoint can take over.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

local STALE = "model_list_unavailable"
local OTHER_ORIGIN = "http://127.0.0.1:12000"

--- Sends one agent request and returns its recorders.
--- @param world table
--- @param options table|nil { model, check, method }.
--- @return table calls { text, fail }.
local function chat(world, options)
	options = options or {}
	local calls = { text = World.recorder(), fail = World.recorder() }
	world.api[options.method or "request_chat"]({ model = options.model or "phi", messages = {} },
		calls.text.fn, calls.fail.fn, options.check)
	return calls
end

--- Records the inventory so the next request posts at once.
--- @param world table
local function list(world)
	world.api.refresh_local_models(nil)
	world.listing.answer(World.tags("phi"))
	world.logs = {}
end

--- Requires one refusal and no answer.
--- @param calls table
--- @param reason string
--- @param label string|nil
local function assert_refused(calls, reason, label)
	helpers.assert_eq({ #calls.text.calls, #calls.fail.calls }, { 0, 1 }, label)
	helpers.assert_eq(calls.fail.calls[1][1], reason, label)
end

-- Each boundary hands control to a foreign owner once; what it revokes there
-- must refuse the request before any later private byte or answer.
local BOUNDARIES = { "on_encode", "on_now", "on_log" }

local REVOCATIONS = {
	endpoint = function(world) world.origin = OTHER_ORIGIN end,
	inventory = function(world) world.api.forget_local_models() end,
	successor = function(world) world.api.request_chat({ model = "x" }, print, print) end,
	daemon = function(world) world.api.stop_owned_server() end,
}

--- Moves the endpoint at its nth read from now (0: at once) and counts what
--- the request still does afterwards.
--- @param world table
--- @param fence number
--- @return table seen { reached, work }: work counts later logs, clocks, decodes.
local function move_endpoint(world, fence)
	local seen = { reached = false, work = 0 }
	local reads = 0
	local function move()
		seen.reached = true
		world.origin = OTHER_ORIGIN
	end
	local function work() if seen.reached then seen.work = seen.work + 1 end end
	world.on_log, world.on_now, world.on_decode = work, work, work
	world.on_origin = function()
		reads = reads + 1
		if reads == fence then move() end
	end
	if fence == 0 then move() end
	return seen
end

helpers.describe("Ollama prebuilt requests", function()
	helpers.it("lists the models first, then posts the exact body to the same endpoint", function()
		for method, label in pairs({ request_chat = "Agent", request_vision = "Vision" }) do
			World.run(nil, function(world)
				local calls = chat(world, { method = method, model = "PHI" })
				local listing = world.vision.requests[1]
				helpers.assert_eq({ listing.method, listing.url }, { "GET", World.ORIGIN .. "/api/tags" })
				world.expect_logs({ "info: " .. label .. " request: checking that the local server holds model PHI" })
				world.vision.answer(World.tags("phi"))
				local sent = world.vision.requests[2]
				helpers.assert_eq({ sent.method, sent.url, sent.headers },
					{ "POST", World.ORIGIN .. "/api/chat", { ["Content-Type"] = "application/json" } })
				helpers.assert_eq(World.decode(sent.body), { model = "PHI", messages = {} })
				world.expect_logs({ "debug: readable", "info: " .. label .. " request to the local server (model PHI, "
					.. #sent.body .. " byte(s))." })
				world.clock = 102.5006
				world.vision.answer(World.chat("<think>x</think>the answer"))
				helpers.assert_eq({ calls.text.calls[1][1], #calls.text.calls, #calls.fail.calls }, { "the answer", 1, 0 })
				world.expect_logs({ "info: " .. label .. " answer of the local server received in 2500ms (10 char(s))." })
				local budget = world.budgets[1]
				helpers.assert_eq({ budget[2], budget[3], budget[4], #world.budgets }, { "llm.api_ollama", "llm.local", 2500, 1 })
				helpers.assert_eq(budget[1] == package.loaded["core.logger.engine.logger"], true)
				helpers.assert_eq(budget[5](), require("core.timing.engine.timings").ms("budgets", "llm_local_request_ms"))
			end)
		end
	end)

	helpers.it("posts at once when the last listing holds the model", function()
		World.run(nil, function(world)
			list(world)
			chat(world)
			helpers.assert_eq({ #world.vision.requests, world.vision.requests[1].method }, { 1, "POST" })
		end)
	end)

	helpers.it("names a model the server does not hold", function()
		World.run(nil, function(world)
			local calls = chat(world, { model = "Absent" })
			world.logs = {}
			world.vision.answer(World.tags("phi"))
			assert_refused(calls, world.api.MODEL_MISSING)
			helpers.assert_eq(calls.fail.calls[1][2], { model = "Absent" })
			helpers.assert_eq(#world.vision.requests, 1)
			world.expect_logs({ "debug: readable", "warn: Agent request not sent: the local server does not hold model Absent" })
			local down = chat(world, { model = "Absent" })
			world.vision.answer({ status = 502 })
			assert_refused(down, "http_502")
		end)
	end)

	helpers.it("explains each failed answer", function()
		local cases = {
			{ { status = 500, body = "boom" }, "http_500", "error: Agent request to the local server failed in 2500ms: HTTP 500 (boom)." },
			{ {}, "http_unknown", "error: HTTP nil (no body)" },
			{ World.chat(""), "empty_answer", "warn: Agent answer of the local server holds no text (2500ms)." },
			{ World.chat("<think>x</think>"), "empty_answer", "warn: holds no text" },
			{ World.chat(3), "empty_answer", "warn: holds no text" },
			{ { status = 200, body = "3" }, "empty_answer", "warn: holds no text" },
			{ { status = 200, body = '{"message":"x"}' }, "empty_answer", "warn: holds no text" },
		}
		World.run(nil, function(world)
			list(world)
			for index, case in ipairs(cases) do
				world.clock = 100
				local calls = chat(world)
				world.logs = {}
				world.clock = 102.5006
				world.vision.answer(case[1])
				assert_refused(calls, case[2], "case " .. index)
				world.expect_logs({ case[3] })
				helpers.assert_eq({ world.api.local_model_installed("phi"), #world.budgets }, { true, 0 })
			end
		end)
	end)
end)

helpers.describe("Ollama prebuilt request admission", function()
	helpers.it("forgets the inventory when the server no longer finds the model", function()
		World.run(nil, function(world)
			list(world)
			local calls = chat(world)
			world.vision.answer({ status = 404, body = '{"error":"model \'phi-real\' not found"}' })
			assert_refused(calls, world.api.MODEL_MISSING)
			helpers.assert_eq(calls.fail.calls[1][2], { model = "phi-real" })
			helpers.assert_eq(world.api.local_model_installed("phi"), nil)
		end)
	end)

	helpers.it("refuses an incomplete request", function()
		World.run(nil, function(world)
			local noop = function() end
			local cases = {
				{ { nil, noop, noop }, "Agent request: a body, on_text and on_fail are required" },
				{ { { model = "phi" }, nil, noop }, "a body, on_text and on_fail are required" },
				{ { { model = "phi" }, noop, nil }, "a body, on_text and on_fail are required" },
				{ { { model = "phi" }, noop, noop, "yes" }, "continuation check must be a function or nil" },
				{ { { model = "" }, noop, noop }, "the body names no model" },
			}
			for _, case in ipairs(cases) do
				local ok, message = pcall(world.api.request_chat, table.unpack(case[1], 1, 4))
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(message):find(case[2], 1, true) ~= nil, tostring(message))
			end
			world.encode_error = "not text"
			local calls = chat(world)
			assert_refused(calls, "encode_failed")
			world.expect_logs({ "error: Agent request body encode failed: not text" })
			helpers.assert_eq(#world.vision.requests, 0)
		end)
	end)

	helpers.it("asks the producer last, and cancels on anything but true", function()
		World.run(nil, function(world)
			list(world)
			for _, answer in ipairs({ false, "yes" }) do
				world.logs = {}
				assert_refused(chat(world, { check = function() return answer end }), "cancelled")
				world.expect_logs({ "info: request to the local server" })
			end
			assert_refused(chat(world, { check = function() error("gone") end }), "cancelled")
			world.expect_logs({ "info: request to the local server", "error: Agent request continuation check raised: " })
			helpers.assert_eq(#world.vision.requests, 0)
			chat(world, { check = function() return true end })
			helpers.assert_eq(#world.vision.requests, 1)
			assert_refused(chat(world, { check = function() world.api.forget_local_models(); return true end }), STALE)
			helpers.assert_eq(#world.vision.requests, 1)
		end)
	end)

	helpers.it("posts nothing once revoked before the dispatch", function()
		for _, boundary in ipairs(BOUNDARIES) do
			for name, revoke in pairs(REVOCATIONS) do
				World.run(nil, function(world)
					list(world)
					world[boundary] = function() world[boundary] = nil; revoke(world) end
					local calls = chat(world)
					for _, request in ipairs(world.vision.requests) do
						helpers.assert_eq(request.method, "GET", boundary .. "/" .. name)
					end
					if boundary == "on_encode" and name == "inventory" then
						helpers.assert_eq(#calls.fail.calls, 0, "only a new listing is needed")
						return
					end
					assert_refused(calls, STALE, boundary .. "/" .. name)
					if boundary == "on_now" then
						for _, line in ipairs(world.logs) do
							helpers.assert_eq(line.text:find("byte(s))", 1, true), nil, "nothing announces a refused request")
						end
					end
				end)
			end
		end
	end)
end)

helpers.describe("Ollama prebuilt request revocation", function()
	helpers.it("refuses an unlisted request revoked during its listing", function()
		for name, revoke in pairs(REVOCATIONS) do
			for _, answer in ipairs({ World.tags("phi"), World.tags("other"), { status = 500 } }) do
				World.run(nil, function(world)
					local calls = chat(world)
					revoke(world)
					world.vision.answer(answer, 1)
					assert_refused(calls, STALE, name)
				end)
				World.run(nil, function(world)
					local calls = chat(world)
					world.on_log = function(level)
						if level == "debug" then return end
						world.on_log = nil
						revoke(world)
					end
					world.vision.answer(answer, 1)
					assert_refused(calls, STALE, name)
				end)
			end
		end
	end)

	helpers.it("discards every answer of a revoked request", function()
		local answers = { World.chat("late"), World.chat(""), { status = 500, body = "{}" },
			{ status = 404, body = '{"error":"model \'phi\' not found"}' } }
		for name, revoke in pairs(REVOCATIONS) do
			if name ~= "inventory" then
				for index, answer in ipairs(answers) do
					for _, boundary in ipairs({ "none", "on_now", "on_decode", "on_log" }) do
						World.run(nil, function(world)
							list(world)
							local calls = chat(world)
							world.logs = {}
							if boundary == "none" then
								revoke(world)
							else
								world[boundary] = function() world[boundary] = nil; revoke(world) end
							end
							local before = #world.logs
							world.vision.answer(answer, 1)
							assert_refused(calls, STALE, name .. "/" .. boundary .. "/" .. index)
							if boundary ~= "on_log" and name == "endpoint" then
								helpers.assert_eq(#world.logs, before, "a revoked answer is not described")
							end
							if name == "endpoint" then
								world.origin = World.ORIGIN
								helpers.assert_eq(world.api.local_model_installed("phi"), true, "a revoked 404 forgets nothing")
							end
						end)
					end
				end
			end
		end
	end)

	helpers.it("refuses a post whose recorded listing was renewed meanwhile", function()
		World.run(nil, function(world)
			local calls = chat(world)
			world.on_now = function() world.on_now = nil; list(world) end
			world.vision.answer(World.tags("phi"))
			assert_refused(calls, STALE)
			helpers.assert_eq(#world.vision.requests, 1)
		end)
	end)

	helpers.it("logs a receiver that raises and an answer that cannot be read", function()
		World.run(nil, function(world)
			list(world)
			chat(world)
			world.on_decode = function() error("codec broke") end
			world.logs = {}
			world.vision.answer(World.chat("x"))
			world.expect_logs({ "error: Exception: " })
		end)
	end)
end)

helpers.describe("Ollama prebuilt request fences", function()
	helpers.it("posts once when its listing is answered twice", function()
		World.run(nil, function(world)
			local calls = chat(world)
			local listing = world.vision.requests[1]
			listing.callback(World.tags("phi"))
			listing.callback(World.tags("phi"))
			helpers.assert_eq({ #world.vision.requests, #calls.fail.calls }, { 2, 0 })
		end)
	end)

	helpers.it("names no missing model from a listing replaced while it was recorded", function()
		World.run(nil, function(world)
			local calls = chat(world, { model = "absent" })
			world.logs = {}
			world.on_log = function() world.on_log = nil; world.api.refresh_local_models(nil) end
			world.vision.answer(World.tags("phi"))
			assert_refused(calls, STALE)
			world.expect_logs({ "debug: readable" })
		end)
	end)

	helpers.it("does nothing more at whichever fence sees the endpoint move", function()
		local phases = {
			{ listed = true, answer = World.chat("late") }, { listed = true, answer = World.chat("") },
			{ listed = true, answer = { status = 500, body = "{}" } },
			{ listed = false, answer = World.tags("phi") }, { listed = false, answer = World.tags("other") },
		}
		for index, phase in ipairs(phases) do
			local fence, reached = -1, true
			while reached do
				fence = fence + 1
				World.run(nil, function(world)
					if phase.listed then list(world) end
					local calls = chat(world)
					local sent = #world.vision.requests
					local seen = move_endpoint(world, fence)
					world.vision.answer(phase.answer)
					reached = seen.reached
					if not reached then return end
					local label = "phase " .. index .. ", fence " .. fence
					assert_refused(calls, STALE, label)
					helpers.assert_eq({ seen.work, #world.vision.requests }, { 0, sent }, label)
				end)
			end
			helpers.assert_true(fence > 3, "the answer crosses several fences")
		end
	end)

	helpers.it("refuses a listing whose request was replaced by one that never left", function()
		for _, answer in ipairs({ { status = 500, body = "down" }, World.tags("other") }) do
			World.run(nil, function(world)
				local calls = chat(world)
				world.encode_error = "not text"
				assert_refused(chat(world), "encode_failed")
				world.encode_error = nil
				world.vision.answer(answer)
				assert_refused(calls, STALE)
				for _, line in ipairs(world.logs) do
					helpers.assert_eq(line.text:find("not sent", 1, true), nil, line.text)
				end
			end)
		end
	end)

	helpers.it("reads no answer once revoked by the clock", function()
		World.run(nil, function(world)
			list(world)
			local calls = chat(world)
			local decodes = 0
			world.on_decode = function() decodes = decodes + 1 end
			world.on_now = function() world.origin = OTHER_ORIGIN end
			world.vision.answer(World.chat("late"))
			assert_refused(calls, STALE)
			helpers.assert_eq(decodes, 0)
		end)
	end)
end)
