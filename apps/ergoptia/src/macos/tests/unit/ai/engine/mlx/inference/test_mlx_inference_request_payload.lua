--- tests/unit/ai/engine/mlx/inference/test_mlx_inference_request_payload.lua

--- ==============================================================================
--- MODULE: MLX request engine — what each request asks the server
--- DESCRIPTION:
--- Pins the endpoint, model, prompt and options of the plain POST and of its
--- streaming twin, which must stay the same request but for the stream flag.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

local LINE_STOP = {
	"<|eot_id|>", "<|im_end|>", "[/INST]", "PREFIX:", "TAIL:", "\n\n", "===", "</",
	"Suite finale", "SUITE", "NEXT_WORDS:",
}
local CHAT_STOP = { "<|eot_id|>", "<|im_end|>", "[/INST]", "PREFIX:", "TAIL:" }

--- Runs one request on both transports and hands over what the server received.
--- @param name string
--- @param request table Overrides of the fixture's request.
--- @param check function Receives (payload, url, world, transport).
--- @param prepare function|nil Changes the world before the request.
local function on_both(name, request, check, prepare)
	for _, transport in ipairs({ "post", "stream" }) do
		helpers.it(name .. " (" .. transport .. ")", function()
			World.inference(function(world)
				if prepare then prepare(world) end
				local sent = world[transport](request)
				local url = transport == "post" and sent.url or sent.args[#sent.args]
				check(sent.payload, url, world, transport)
			end)
		end)
	end
end





-- =================================
-- =================================
-- ======= 1/ Continuation =========
-- =================================
-- =================================

helpers.describe("MLX continuation request", function()
	on_both("posts the bare context to the completions endpoint",
		{ system = "Continue the text.", temperature = "0.7", tokens = "12" },
		function(payload, url, _, transport)
			helpers.assert_eq(url, World.COMPLETIONS_URL)
			helpers.assert_eq(payload, {
				model = "short-name", prompt = "typed context", stream = transport == "stream",
				temperature = 0.7, max_tokens = 12, stop = LINE_STOP,
			})
		end)

	on_both("falls back to the shared temperature and token cap",
		{ temperature = "unset", tokens = false },
		function(payload)
			helpers.assert_eq(payload.temperature, require("ai.engine.api.common").DEFAULT_TEMPERATURE)
			helpers.assert_eq(payload.max_tokens, 150)
		end)

	on_both("keeps the last 240 characters of the context", { full = "début" .. ("é"):rep(240) },
		function(payload) helpers.assert_eq(payload.prompt, ("é"):rep(240)) end)

	on_both("keeps a context of 240 characters whole", { full = "a" .. ("é"):rep(239) },
		function(payload) helpers.assert_eq(payload.prompt, "a" .. ("é"):rep(239)) end)

	on_both("sends an empty prompt without a context", { full = false },
		function(payload) helpers.assert_eq(payload.prompt, "") end)

	helpers.it("forces the line format on a batch or advanced prompt only for an explicit true", function()
		World.inference(function(world)
			local request = { system = "TAIL_CORRECTED", batch = true, line_mode = true }
			helpers.assert_eq(world.post(request).url, World.COMPLETIONS_URL)
			request.line_mode = "yes"
			helpers.assert_eq(world.post(request).url, World.CHAT_URL)
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Chat Turn =========
-- ==============================
-- ==============================

helpers.describe("MLX chat request", function()
	on_both("puts the instructions before the typed text in one user turn",
		{ system = "Give {n} of {n}: {context}{context}!", batch = true, count = 3 },
		function(payload, url, _, transport)
			helpers.assert_eq(url, World.CHAT_URL)
			helpers.assert_eq(payload, {
				model = "short-name", stream = transport == "stream", temperature = 0.2, max_tokens = 8,
				messages = { { role = "user", content = "Give 3 of 3: !\n\ntyped context" } },
				stop = CHAT_STOP,
				chat_template_kwargs = { enable_thinking = false },
				chat_template_args = { enable_thinking = false },
			})
		end)

	on_both("empties a context slot that opens the instructions", { system = "{context}Go", batch = true },
		function(payload) helpers.assert_eq(payload.messages[1].content, "Go\n\ntyped context") end)

	on_both("inserts a count holding a pattern escape as it is",
		{ system = "Give {n}", batch = true, count = "5%" },
		function(payload) helpers.assert_eq(payload.messages[1].content, "Give 5%\n\ntyped context") end)

	on_both("sends no token cap when none is configured", { batch = true, tokens = false },
		function(payload) helpers.assert_nil(payload.max_tokens) end)

	on_both("sends only the typed text without instructions", { system = "", batch = true },
		function(payload) helpers.assert_eq(payload.messages[1].content, "typed context") end)

	on_both("sends only the typed text when the instructions are missing", { system = false, batch = true },
		function(payload) helpers.assert_eq(payload.messages[1].content, "typed context") end)

	on_both("sends the instructions alone without a context", { system = "Go", full = false, batch = true },
		function(payload) helpers.assert_eq(payload.messages[1].content, "Go\n\n") end)

	for _, case in ipairs({
		{ name = "a correction prompt", system = "TAIL_CORRECTED please", chat = true },
		{ name = "a rewrite prompt", system = "Answer REWRITE:", chat = true },
		{ name = "a plain prompt", system = "Answer", chat = false },
		{ name = "missing instructions", system = false, chat = false },
	}) do
		on_both("sends " .. case.name .. " to its endpoint", { system = case.system }, function(_, url)
			helpers.assert_eq(url, case.chat and World.CHAT_URL or World.COMPLETIONS_URL)
		end)
	end

	for _, case in ipairs({
		{ system = "PREFIX TAIL", content = 'PREFIX TAIL\n\nPREFIX: "whole text"\nTAIL: "text"' },
		{ system = "TAIL", content = "TAIL\n\nwhole text" },
		{ system = "PREFIX", content = "PREFIX\n\nwhole text" },
	}) do
		on_both("quotes the context for a prompt naming " .. case.system,
			{ system = case.system, full = "whole text", tail = "text", batch = true },
			function(payload) helpers.assert_eq(payload.messages[1].content, case.content) end)
	end

	on_both("quotes nothing in place of a missing context",
		{ system = "PREFIX TAIL", full = false, tail = false, batch = true },
		function(payload)
			helpers.assert_eq(payload.messages[1].content, 'PREFIX TAIL\n\nPREFIX: ""\nTAIL: ""')
		end)

	helpers.it("forces the chat endpoint only for an explicit true", function()
		World.inference(function(world)
			local sent = world.post({ system = "Answer", chat = true, line_mode = true })
			helpers.assert_eq(sent.url, World.CHAT_URL)
			helpers.assert_eq(sent.payload.stop, CHAT_STOP)
			helpers.assert_eq(world.post({ system = "Answer", chat = "yes" }).url, World.COMPLETIONS_URL)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Model Identity =========
-- ===================================
-- ===================================

helpers.describe("MLX request model", function()
	for _, case in ipairs({
		{ name = "the argument the server was launched with", expected = "active",
			active = "active", server = "server", path = "path" },
		{ name = "the server's identifier", expected = "server", server = "server", path = "path" },
		{ name = "the Hugging Face path", expected = "path", path = "path" },
		{ name = "the requested name", expected = "short-name" },
	}) do
		for _, batch in ipairs({ false, true }) do
			on_both("names " .. case.name .. ", batch = " .. tostring(batch), { batch = batch },
				function(payload) helpers.assert_eq(payload.model, case.expected) end,
				function(world)
					world.active_model, world.server_model, world.hf_path = case.active, case.server, case.path
				end)
		end
	end
end)





-- =============================
-- =============================
-- ======= 4/ Transport ========
-- =============================
-- =============================

helpers.describe("MLX request transport", function()
	helpers.it("declares the JSON body", function()
		World.inference(function(world)
			helpers.assert_eq(world.post().headers, { ["Content-Type"] = "application/json" })
		end)
	end)

	helpers.it("runs the system curl unbuffered, bounded, over the payload file", function()
		World.inference(function(world)
			local task = world.stream()
			helpers.assert_eq(task.executable, "/usr/bin/curl")
			local args = task.args
			helpers.assert_eq({ table.unpack(args, 1, 7) },
				{ "-s", "-N", "-X", "POST", "-H", "Content-Type: application/json", "--connect-timeout" })
			helpers.assert_eq(tonumber(args[8]), 5)
			helpers.assert_eq({ args[9], tonumber(args[10]) }, { "--max-time", World.IDLE_DEADLINE })
			helpers.assert_eq({ table.unpack(args, 11) },
				{ "--data-binary", "@" .. world.paths[1], World.COMPLETIONS_URL })
		end)
	end)

	helpers.it("logs the first 250 bytes of each prompt under its number", function()
		World.inference(function(world)
			local long = ("x"):rep(300)
			world.post({ system = "", full = long, batch = true })
			world.stream({ system = "", full = long, batch = true })
			helpers.assert_true(world.logged_exactly("debug",
				"[short-name] #1 PROMPT (300 chars) -> " .. ("x"):rep(250)))
			helpers.assert_true(world.logged_exactly("debug", "[short-name] #1 MODE is_batch=true "
				.. "line_mode=false max_tokens=8 endpoint=" .. World.CHAT_URL))
			helpers.assert_true(world.logged_exactly("debug",
				"[short-name] #2 STREAM_PROMPT (300 chars) -> " .. ("x"):rep(250)))
			world.post({ system = "Continue", full = long })
			world.stream({ system = "Continue", full = long })
			helpers.assert_true(world.logged_exactly("debug",
				"[short-name] #3 PROMPT (240 chars) -> " .. ("x"):rep(240)))
			helpers.assert_true(world.logged_exactly("debug",
				"[short-name] #4 STREAM_PROMPT (240 chars) -> " .. ("x"):rep(240)))
		end)
	end)

	helpers.it("logs only the size of a chat turn", function()
		World.inference(function(world)
			world.post({ system = "", full = "PRIVATE SCREEN", chat = true, on_raw = world.on_raw })
				.answer(200, World.body({ message = { content = "PRIVATE ANSWER" } }))
			helpers.assert_true(world.logged_exactly("debug", "[short-name] #1 PROMPT (14 chars) -> (not logged)"))
			helpers.assert_true(world.logged_exactly("debug",
				"[short-name] #1 RAW (0ms, 14 chars) -> (not logged)"))
			helpers.assert_eq(world.logged("debug", "PRIVATE"), 0)
		end)
	end)
end)
