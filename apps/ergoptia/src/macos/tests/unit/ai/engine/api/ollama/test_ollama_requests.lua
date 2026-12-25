--- tests/unit/ai/engine/api/ollama/test_ollama_requests.lua

--- ==============================================================================
--- MODULE: Ollama Buffered Requests
--- DESCRIPTION:
--- Pins what a buffered prediction request sends to /api/chat, how each answer
--- is read, and what a failed or superseded answer publishes.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

local LINE_STOPS = { "<|eot_id|>", "<|im_end|>", "[/INST]", "PREFIX:", "TAIL:", "\n\n", "===", "\n", "\r", "</",
	"Suite finale", "SUITE", "NEXT_WORDS:" }
local BATCH_STOPS = { "<|eot_id|>", "<|im_end|>", "[/INST]", "PREFIX:", "TAIL:" }

--- Sends one fetch_batch and returns its callbacks.
--- @param world table
--- @param request table Overrides of the default request.
--- @return table ok Success recorder.
--- @return table fail Failure recorder.
local function batch(world, request)
	local ok, fail = World.recorder(), World.recorder()
	world.api.fetch_batch(request.full or "typed context", request.tail or "context", request.model or "llama3:1b",
		request.temperature, request.tokens or 8, request.count or 1,
		request.profile or { system = "Continue." }, request.no_success and "none" or ok.fn,
		request.no_fail and "none" or fail.fn,
		request.id, request.streaming, request.partial)
	return ok, fail
end

--- Runs one scenario without a loadable metrics engine.
--- @param body function Receives the world.
local function without_metrics(body)
	World.run({ configure = function(loaded)
		loaded["metrics.engine"] = nil
		package.preload["metrics.engine"] = function() error("no metrics engine") end
	end }, function(world)
		package.preload["metrics.engine"] = nil
		body(world)
	end)
end





-- ===============================
-- ===============================
-- ======= 1/ What is sent =======
-- ===============================
-- ===============================

helpers.describe("Ollama buffered request body", function()
	helpers.it("posts one line-mode chat body to the canonical endpoint", function()
		World.run(nil, function(world)
			batch(world, { temperature = 0.4 })
			local sent = world.infer.requests[1]
			helpers.assert_eq(#world.infer.requests, 1)
			helpers.assert_eq(sent.method, "POST")
			helpers.assert_eq(sent.url, World.ORIGIN .. "/api/chat")
			helpers.assert_eq(sent.headers, { ["Content-Type"] = "application/json" })
			helpers.assert_eq(World.decode(sent.body), {
				model = "llama3:1b", stream = false, think = false, keep_alive = "30m",
				messages = { { role = "system", content = "Continue." }, { role = "user", content = "typed context" } },
				options = { temperature = 0.4, num_predict = 8, thinking_budget = 0, stop = LINE_STOPS },
			})
			world.expect_logs({ "debug: [llama3:1b] #1 PROMPT (13 chars) mode_line=true -> typed context" })
			batch(world, {})
			helpers.assert_eq(World.decode(world.infer.requests[2].body).options.temperature, 0.1,
				"a missing temperature takes the shared default")
			world.expect_logs({ "debug: #2 PROMPT" })
		end)
	end)

	helpers.it("keeps the lowest effort of a family that ignores think false", function()
		World.run(nil, function(world)
			batch(world, { model = "gpt-oss:20b" })
			helpers.assert_eq(World.decode(world.infer.requests[1].body).think, "low")
		end)
	end)

	helpers.it("budgets and stops a batch for all its variants, and fills {n}", function()
		World.run(nil, function(world)
			batch(world, { count = 3, tokens = "8", profile = { system = "Give {n} answers, {n}.", batch = true } })
			local body = World.decode(world.infer.requests[1].body)
			helpers.assert_eq(body.options.num_predict, 3 * (8 + 5))
			helpers.assert_eq(body.options.stop, BATCH_STOPS)
			helpers.assert_eq(body.messages[1].content, "Give 3 answers, 3.")
			helpers.assert_eq(world.prompt_counts, { 3 })
			world.expect_logs({ "debug: mode_line=false" })
		end)
	end)

	helpers.it("reads each prompt shape into the matching user turn and stops", function()
		local cases = {
			{ system = "Use PREFIX then TAIL", user = 'PREFIX: "typed context"\nTAIL: "context"', stops = LINE_STOPS },
			{ system = "Only PREFIX", user = "typed context", stops = LINE_STOPS },
			{ system = "Only TAIL", user = "typed context", stops = LINE_STOPS },
			{ system = "Write TAIL_CORRECTED", user = "typed context", stops = BATCH_STOPS },
			{ system = "Write NEXT_WORDS", user = "typed context", stops = BATCH_STOPS },
			{ system = "Read {context}, {context}.", sent = "Read , .", user = "typed context", stops = LINE_STOPS },
			{ system = "{context} read", sent = " read", user = "typed context", stops = LINE_STOPS },
			{ system = "TAIL_CORRECTED first", user = "typed context", stops = BATCH_STOPS },
			{ system = "NEXT_WORDS first", user = "typed context", stops = BATCH_STOPS },
			{ system = "", none = true, user = "typed context", stops = LINE_STOPS },
			{ none = true, user = "typed context", stops = LINE_STOPS },
		}
		World.run(nil, function(world)
			for index, case in ipairs(cases) do
				batch(world, { profile = { system = case.system } })
				local body = World.decode(world.infer.requests[index].body)
				local messages = case.none and {} or { { role = "system", content = case.sent or case.system } }
				messages[#messages + 1] = { role = "user", content = case.user }
				helpers.assert_eq(body.messages, messages, "prompt " .. index)
				helpers.assert_eq(body.options.stop, case.stops, "stops " .. index)
			end
		end)
	end)

	helpers.it("sends empty turns for an absent context", function()
		World.run(nil, function(world)
			local new = World.recorder()
			world.api.request_raw("m", "PREFIX TAIL", nil, nil, 0.2, 9, new.fn, nil)
			world.api.request_raw("m", "plain", nil, nil, 0.2, 9, new.fn, nil)
			helpers.assert_eq(World.decode(world.infer.requests[1].body).messages[2].content, 'PREFIX: ""\nTAIL: ""')
			helpers.assert_eq(World.decode(world.infer.requests[2].body).messages[2].content, "")
		end)
	end)
end)

helpers.describe("Ollama buffered request log and stops", function()
	helpers.it("truncates the logged prompt to 250 bytes", function()
		World.run(nil, function(world)
			batch(world, { full = string.rep("a", 249) .. "bZ" })
			local text = world.logs[1].text
			helpers.assert_true(text:sub(-251) == " " .. string.rep("a", 249) .. "b", text)
		end)
	end)

	helpers.it("sends no stop sequence when the shared list cannot be read", function()
		for _, read in ipairs({ function() return nil end, function() error("no data") end, 3 }) do
			World.run({ configure = function()
				require("ai.engine.api.common").get_stop_sequences = read
			end }, function(world)
				batch(world, {})
				batch(world, { profile = { system = "x", batch = true } })
				for _, request in ipairs(world.infer.requests) do
					helpers.assert_eq(World.decode(request.body).options.stop, {})
				end
			end)
		end
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Answer handling =======
-- ==================================
-- ==================================

helpers.describe("Ollama buffered answers", function()
	helpers.it("publishes one parsed prediction, its duration and its metrics", function()
		World.run(nil, function(world)
			local ok, fail = batch(world, {})
			world.expect_logs({ "debug: PROMPT" })
			world.clock = 102.5006
			world.infer.answer(World.chat("<think>hidden</think>and more words"))
			helpers.assert_eq(#ok.calls, 1)
			helpers.assert_eq(#ok.calls[1][1], 1)
			helpers.assert_eq(ok.calls[1][1][1].nw, " and more words")
			helpers.assert_eq({ ok.calls[1][2], ok.calls[1][3] }, { 2500, true })
			helpers.assert_eq(#fail.calls, 0)
			helpers.assert_eq(#world.metrics, 1)
			local metric = world.metrics[1]
			helpers.assert_eq({ metric[1], metric[2], metric[4] }, { "ok", "typed context" })
			helpers.assert_true(metric[3] == ok.calls[1][1], "the metrics read the published predictions")
			helpers.assert_eq(metric[5], { backend = "ollama", model = "llama3:1b", system_prompt = "Continue.",
				user_prompt = "typed context" })
			world.expect_logs({ "debug: HTTP_RESPONSE status=200, body_len=", "debug: RAW (2500ms, 14 chars) -> and more words",
				"debug: PARSED -> 1 result(s)",
				"info: Résumé prédictions [batch]: demandées=1, candidates=1, doublons=0, retenues=1" })
		end)
	end)

	helpers.it("fails once on every unusable answer and says why", function()
		local cases = {
			{ { status = 500, body = "oops" }, "error: HTTP_ERROR status=500", reason = "http_500", size = 4 },
			{ { body = nil }, "error: HTTP_ERROR status=-1", reason = "http_unknown", size = 0, status = -1 },
			{ { status = 200, body = "{" }, "error: JSON_DECODE_ERROR", size = 1 },
			{ { status = 200, body = "3" }, "error: RESPONSE_INVALID: resp type=number", size = 1 },
			{ { status = 200, body = "{}" }, "error: MESSAGE_INVALID: message type=nil", size = 2 },
			{ World.chat(nil, "because"), "debug: reasoning-only response" },
			{ World.chat("", "because"), "debug: reasoning-only response" },
			{ World.chat("", nil), "error: CONTENT_INVALID: content type=string" },
			{ World.chat(3, 4), "error: CONTENT_INVALID: content type=number" },
			{ World.chat("<think>x</think>"), "debug: RAW (0ms, 0 chars)", "debug: PARSED -> 0 result" },
		}
		World.run(nil, function(world)
			for index, case in ipairs(cases) do
				local ok, fail = batch(world, {})
				world.logs, world.metrics = {}, {}
				world.infer.answer(case[1])
				helpers.assert_eq({ #ok.calls, #fail.calls }, { 0, 1 }, "case " .. index)
				local expected = { "debug: HTTP_RESPONSE status=" .. (case.status or case[1].status) .. ", body_len="
					.. (case.size or #case[1].body), case[2], case[3] }
				world.expect_logs(expected)
				if case.reason then
					helpers.assert_eq(#world.metrics, 1)
					local metric = world.metrics[1]
					helpers.assert_eq({ metric[1], metric[2], metric[3] }, { "failed", "typed context", nil })
					helpers.assert_eq(metric[4], { backend = "ollama", model = "llama3:1b", system_prompt = "Continue.",
						user_prompt = "typed context", failure_reason = case.reason })
				else
					helpers.assert_eq(#world.metrics, 0)
				end
				batch(world, { no_fail = true })
				world.logs = {}
				world.infer.answer(case[1])
				world.expect_logs(expected)
			end
		end)
	end)

	helpers.it("works without a metrics engine", function()
		local cases = { {}, { log_llm = 1, log_llm_failed = 1 } }
		for _, metrics in ipairs(cases) do
			World.run({ configure = function(loaded) loaded["metrics.engine"] = metrics end }, function(world)
				local ok = batch(world, {})
				world.infer.answer(World.chat("and more"))
				local _, fail = batch(world, {})
				world.infer.answer({ status = 500 })
				helpers.assert_eq({ #ok.calls, #fail.calls }, { 1, 1 })
				for _, line in ipairs(world.logs) do
					helpers.assert_eq(line.text:find("raised", 1, true), nil, line.text)
				end
			end)
		end
	end)
end)

helpers.describe("Ollama buffered answer handlers", function()
	helpers.it("still publishes when the metrics owner raises", function()
		World.run({ configure = function(loaded)
			loaded["metrics.engine"] = { log_llm = function() error("disk") end,
				log_llm_failed = function() error("disk") end }
		end }, function(world)
			local ok = batch(world, {})
			world.infer.answer(World.chat("and more"))
			local _, fail = batch(world, {})
			world.infer.answer({ status = 500 })
			helpers.assert_eq({ #ok.calls, #fail.calls }, { 1, 1 })
		end)
	end)

	helpers.it("logs a handler that raises, and answers nobody", function()
		World.run(nil, function(world)
			local ok, fail = batch(world, {})
			world.expect_logs({ "debug: PROMPT" })
			world.on_decode = function() error("codec broke") end
			world.infer.answer({ status = 200, body = "{}" })
			helpers.assert_eq({ #ok.calls, #fail.calls }, { 0, 0 })
			world.expect_logs({ "debug: HTTP_RESPONSE", "error: response handler raised" })
		end)
	end)

	helpers.it("sends nothing when the body cannot be encoded", function()
		World.run(nil, function(world)
			world.encode_error = "not a string"
			local ok, fail = batch(world, {})
			helpers.assert_eq({ #ok.calls, #fail.calls, #world.infer.requests }, { 0, 1, 0 })
			world.expect_logs({ "debug: PROMPT", "error: Failed to encode Ollama payload — not a string" })
			batch(world, { no_fail = true })
			world.expect_logs({ "debug: PROMPT", "error: Failed to encode Ollama payload" })
		end)
	end)

	helpers.it("caps a batch at the requested count and drops duplicates", function()
		World.run(nil, function(world)
			local answer = World.chat("one\n===\none\n===\ntwo\n===\nthree")
			local profile = { system = "x", batch = true }
			local ok = batch(world, { count = 2, profile = profile, streaming = false })
			world.logs = {}
			world.infer.answer(answer)
			helpers.assert_eq(#world.reveals, 1, "several buffered results are revealed one by one")
			local reveal = world.reveals[1]
			helpers.assert_eq({ #reveal[1], reveal[2] == ok.fn, reveal[3], reveal[4]() }, { 2, true, 0, true })
			helpers.assert_eq({ reveal[1][1].nw, reveal[1][2].nw }, { " one", " two" })
			helpers.assert_eq(#ok.calls, 0, "the reveal owns the delivery")
			helpers.assert_true(world.logs[#world.logs].text:find("demandées=2, candidates=3, doublons=1, retenues=2", 1, true) ~= nil)
			batch(world, { count = 1, profile = profile, no_success = true })
			world.logs = {}
			world.infer.answer(World.chat("one"))
			world.expect_logs({ "debug: HTTP", "debug: RAW", "debug: PARSED -> 1", "info: [batch]" })
		end)
	end)

	helpers.it("drops an answer whose request identifier changed", function()
		World.run(nil, function(world)
			local id = 7
			local ok = batch(world, { id = function() return id end })
			world.infer.answer(World.chat("fresh words"))
			helpers.assert_eq(#ok.calls, 1)
			local stale = batch(world, { id = function() return id end })
			id = 8
			world.infer.answer(World.chat("fresh words"))
			helpers.assert_eq(#stale.calls, 0)
			local current = nil
			local unnamed = batch(world, { id = function() return current end })
			current = 9
			world.infer.answer(World.chat("fresh words"))
			helpers.assert_eq(#unnamed.calls, 1, "a request without an initial identifier is not fenced")
		end)
	end)
end)

helpers.describe("Ollama buffered answer fallbacks", function()
	helpers.it("answers when the metrics engine cannot be loaded", function()
		without_metrics(function(world)
			local ok = batch(world, {})
			world.infer.answer(World.chat("and more"))
			local _, fail = batch(world, {})
			world.infer.answer({ status = 500 })
			helpers.assert_eq({ #ok.calls, #fail.calls }, { 1, 1 })
		end)
	end)

	helpers.it("reads one prediction from an answer of a profile that is not a batch", function()
		World.run(nil, function(world)
			local ok = batch(world, { count = 2 })
			world.infer.answer(World.chat("one\n===\ntwo"))
			helpers.assert_eq({ #ok.calls, #ok.calls[1][1], #world.reveals }, { 1, 1, 0 })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Raw requests =======
-- ===============================
-- ===============================

helpers.describe("Ollama raw requests", function()
	helpers.it("hands back the unparsed answer and logs no chat text", function()
		World.run(nil, function(world)
			local raw, fail = World.recorder(), World.recorder()
			world.api.request_raw("m", "s", "private question", "", 0.7, 50, raw.fn, fail.fn, { chat = true })
			helpers.assert_eq(World.decode(world.infer.requests[1].body).options,
				{ temperature = 0.7, num_predict = 50, thinking_budget = 0, stop = BATCH_STOPS })
			world.expect_logs({ "debug: mode_line=false -> (not logged)" })
			world.infer.answer(World.chat("<think>x</think>private\nanswer"))
			helpers.assert_eq({ raw.calls[1].n, raw.calls[1][1], #fail.calls, #world.metrics }, { 1, "private\nanswer", 0, 0 })
			world.expect_logs({ "debug: HTTP_RESPONSE", "debug: chars) -> (not logged)" })
		end)
	end)

	helpers.it("keeps line mode without the chat option", function()
		World.run(nil, function(world)
			local raw = World.recorder()
			for index, options in ipairs({ { chat = "yes" }, { chat = false }, "chat" }) do
				world.api.request_raw("m", "s", "question", "", 0.7, 50, raw.fn, nil, options)
				helpers.assert_eq(World.decode(world.infer.requests[index].body).options.stop, LINE_STOPS)
			end
			world.logs = {}
			world.infer.answer(World.chat(string.rep("a", 249) .. "bZ"))
			helpers.assert_true(world.logs[2].text:sub(-251) == " " .. string.rep("a", 249) .. "b", world.logs[2].text)
		end)
	end)

	helpers.it("refuses a missing answer callback", function()
		World.run(nil, function(world)
			local ok, message = pcall(world.api.request_raw, "m", "s", "f", "t", 0.1, 5, nil, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(message):find("on_raw must be a function", 1, true) ~= nil, tostring(message))
			helpers.assert_eq(#world.infer.requests, 0)
		end)
	end)

	helpers.it("sends through the injected inference client, and refuses a partial one", function()
		World.run(nil, function(world)
			local posted = World.recorder(true)
			local injected = { post = posted.fn, cancel = function() end }
			world.api.set_inference_client(injected)
			batch(world, {})
			helpers.assert_eq({ #posted.calls, #world.infer.requests }, { 1, 0 })
			helpers.assert_eq(pcall(world.api.set_inference_client, { post = posted.fn }), false)
			batch(world, {})
			helpers.assert_eq(#posted.calls, 2, "a refused client replaces nothing")
		end)
	end)

	helpers.it("asks for one answer", function()
		World.run(nil, function(world)
			world.api.request_raw("m", "Give {n}", "question", "", 0.7, 50, World.recorder().fn, nil)
			helpers.assert_eq(World.decode(world.infer.requests[1].body).messages[1].content, "Give 1")
		end)
	end)
end)
