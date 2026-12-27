--- tests/unit/ai/engine/runtime/serving/test_api_ollama_edge_outcomes.lua

--- ==============================================================================
--- MODULE: Linux Ollama Edge Outcomes
--- DESCRIPTION:
--- Calls that come back inside a check, late and repeated completions, options
--- of the wrong type, and shared files read without their JSON bridge.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local World = require("tests.support.ai.engine.ollama_outcomes_world")

local URL = World.URL
local OK = World.OK
local begin = World.begin
local record = World.record
local case = World.case

local BRIDGE = "ai.engine.bridge"

--- The body of the last request sent.
--- @param world table
--- @return table
local function sent(world)
	return Json.decode(world.posts[#world.posts].body)
end

--- Loads the backend while its two shared files answer as given.
--- @param read function read(path) -> text, status
--- @param body function Receives (api, world).
local function over_files(read, body)
	World.isolated({ stubs = {
		["core.fs.engine.paths"] = { shared_root = function() return "/r" end },
		["ai.engine.api.api_remote"] = { ollama_think = function() return false end },
		["core.text.engine.toml_codec.writer"] = { read_classified = read },
	} }, body)
end

helpers.describe("Ollama shared constants at the edges", function()
	helpers.it("sends no stop list when the shared one is empty or no list", function()
		for _, batch in ipairs({ "[]", '"END"' }) do
			over_files(function(path)
				if path:find("defaults.json", 1, true) then return '{"llm_ollama_keep_alive":"7m"}', "ok" end
				return '{"stop_sequences":{"batch":' .. batch .. "}}", "ok"
			end, function(api, world)
				begin(api)
				helpers.assert_nil(sent(world).options.stop, batch)
			end)
		end
	end)

	local gone = {
		["raises nothing at all"] = function() error(nil, 0) end,
		["raises an object that offers a decoder"] = function()
			error({ json_decode = function() return { llm_ollama_keep_alive = "9h" } end }, 0)
		end,
		["answers false"] = function() return false end,
	}
	for label, loader in pairs(gone) do
		helpers.it("starts without a keep-alive when the bridge is gone and its loader " .. label, function()
			local restore = helpers.keep_loaded({ BRIDGE })
			local preload = package.preload[BRIDGE]
			local ok, err = pcall(over_files, function()
				package.loaded[BRIDGE], package.preload[BRIDGE] = nil, loader
				return '{"llm_ollama_keep_alive":"7m","stop_sequences":{"batch":["B"]}}', "ok"
			end, function(api, world)
				package.preload[BRIDGE] = preload
				restore()
				begin(api)
				helpers.assert_nil(sent(world).keep_alive)
				helpers.assert_eq(#world.warnings, 2)
				helpers.assert_contains(world.warnings[1], "keep_alive unreadable")
			end)
			package.preload[BRIDGE] = preload
			restore()
			assert(ok, err)
		end)
	end
end)

helpers.describe("Ollama options and observers of the wrong type", function()
	case("sends no temperature or token limit that is not a number", function(api, world)
		begin(api, { temperature = "hot", max_tokens = "many" })
		helpers.assert_nil(sent(world).options.temperature)
		helpers.assert_nil(sent(world).options.num_predict)
	end)

	case("blames the caller of a candidate without a group", function(api)
		local ok, err = pcall(function()
			local dispatched = api.chat(URL, "m", {}, { candidate = { index = 1 } })
			return dispatched
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(tostring(err):match("([%w_]+%.lua):%d+: "), "test_api_ollama_edge_outcomes.lua")
	end)

	case("says in the log that an origin was refused", function(api, world)
		api.chat("nonsense", "m", {}, {}, nil, nil)
		helpers.assert_eq(#world.errors, 1)
		helpers.assert_contains(world.errors[1], "invalid Ollama origin")
	end)

	case("calls only functions with the text and the end of an answer", function(api, world)
		local calls = 0
		local observer = setmetatable({}, { __call = function() calls = calls + 1 end })
		api.chat(URL, "m", {}, {}, observer, observer)
		world.posts[1].chunk(record("a", true))
		world.posts[1].done(OK)
		helpers.assert_eq(calls, 0)
		helpers.assert_eq(api.is_active(), false)
		helpers.assert_eq(#world.errors, 0, "a healthy end reports no fault")
	end)
end)

helpers.describe("Ollama repeated completions", function()
	case("asks the authority nothing more about a finished request", function(api, world)
		local seen = begin(api)
		local post = world.posts[1]
		post.chunk(record("a", true))
		post.done(OK)
		local checks = 0
		world.on_check = function() checks = checks + 1 end
		post.chunk(record("b", true))
		post.done(OK)
		helpers.assert_eq(checks, 0)
		helpers.assert_eq(#seen.terminals, 1)
		helpers.assert_eq(#seen.chunks, 1)
		helpers.assert_eq(#world.errors, 0)
	end)

	case("reads a last record that ends with a bare carriage return", function(api, world)
		local seen = begin(api)
		world.posts[1].chunk((record("a", true):gsub("\n$", "\r")))
		world.posts[1].done(OK)
		helpers.assert_eq(seen.terminals[1].text, "a")
		helpers.assert_nil(seen.terminals[1].err)
	end)

	case("skips empty lines and says when the last bytes are no record", function(api, world)
		local seen = begin(api)
		world.posts[1].chunk("\n\n" .. record("a", true) .. "\r\n")
		world.posts[1].done(OK)
		helpers.assert_eq(seen.terminals[1].text, "a")
		for _, garbage in ipairs({ "mutated", "<html>" }) do
			local broken = begin(api)
			world.posts[#world.posts].chunk(garbage)
			world.posts[#world.posts].done(OK)
			helpers.assert_eq(broken.terminals[1].err, "Invalid Ollama stream envelope")
		end
	end)

	case("reads the last record once when the end comes twice", function(api, world)
		local terminals = {}
		api.chat(URL, "m", {}, {}, function() world.current = false end,
			function(text, err) terminals[#terminals + 1] = { text = text, err = err } end)
		world.posts[1].chunk((record("x", true):gsub("\n$", "")))
		world.posts[1].done(OK)
		helpers.assert_eq(#terminals, 0)
		world.current = true
		world.posts[1].done(OK)
		helpers.assert_eq(#terminals, 1)
		helpers.assert_eq(terminals[1].text, "x")
		helpers.assert_nil(terminals[1].err)
	end)

	case("tells a request canceled while its failure is read of its cancellation only", function(api, world)
		local seen = begin(api)
		local result = setmetatable({ ok = false }, { __index = function(_, key)
			if key == "error" then api.cancel(); return "curl exploded" end
		end })
		world.posts[1].done(result)
		helpers.assert_eq(#seen.terminals, 1)
		helpers.assert_eq(seen.terminals[1].err, "cancelled")
	end)

	case("drops a terminal callback whose check admitted and canceled a successor", function(api, world)
		local seen = begin(api)
		local successor
		world.on_check = function()
			if api.is_active() then return end
			world.on_check = nil
			successor = begin(api)
			helpers.assert_true(api.cancel())
		end
		world.posts[1].chunk(record("old", true))
		world.posts[1].done(OK)
		helpers.assert_eq(successor.terminals[1].err, "cancelled")
		helpers.assert_eq(#seen.terminals, 0)
	end)
end)

--- Collects the debug lines the backend writes from now on.
--- @return table lines
local function debug_lines()
	local lines = {}
	package.loaded["core.logger.engine.shim"].debug = function(_, format, ...)
		lines[#lines + 1] = string.format(format, ...)
	end
	return lines
end

helpers.describe("Ollama debug lines", function()
	case("name the model, the streaming and the candidate of a request", function(api)
		local lines = debug_lines()
		begin(api, { stream = false })
		helpers.assert_contains(lines[1], URL .. "/api/chat (model=fixture-model stream=false)")
		api.cancel()
		begin(api, { candidate = { group = 1, index = 2 } })
		helpers.assert_contains(lines[#lines], "(model=fixture-model stream=true candidate=2)")
	end)

	case("give the size and the time of an answer, never its text", function(api, world)
		local Monotonic = require("core.logger.engine.monotonic")
		local original, now = Monotonic.now_ms, 1000
		Monotonic.now_ms = function() return now end
		local ok, err = pcall(function()
			local lines = debug_lines()
			begin(api)
			now = 1250
			world.posts[1].chunk(record("secret", true))
			world.posts[1].done(OK)
			helpers.assert_contains(lines[#lines], "(6 chars in 250 ms)")
			helpers.assert_nil(table.concat(lines, "\n"):find("secret", 1, true))
		end)
		Monotonic.now_ms = original
		assert(ok, err)
	end)

	case("name the model a warmup loads", function(api)
		local lines = debug_lines()
		api.warmup(URL, "eye", "receipt", function() end)
		helpers.assert_contains(lines[1], URL .. "/api/chat (model=eye)")
	end)

	case("say how many requests a cancellation reached and whether all ended", function(api, world)
		local lines = debug_lines()
		begin(api, { candidate = { group = 1, index = 1 } })
		begin(api, { candidate = { group = 1, index = 2 } })
		world.cancel_result = false
		helpers.assert_eq(api.cancel(), false)
		helpers.assert_contains(lines[#lines], "incomplete (2 request(s))")
		helpers.assert_eq(#world.errors, 2)
		helpers.assert_contains(world.errors[2], "ollama_prediction_candidate_2")
		world.cancel_result = true
		helpers.assert_true(api.cancel())
		helpers.assert_contains(lines[#lines], "committed (2 request(s))")
		begin(api)
		world.cancel_result = false
		api.cancel()
		helpers.assert_contains(world.errors[3], "default owner")
	end)
end)

helpers.describe("Ollama warmups and cancellations at the edges", function()
	case("sends a warmup as JSON", function(api, world)
		api.warmup(URL, "eye", "receipt", function() end)
		helpers.assert_eq(world.warmups[1].headers["Content-Type"], "application/json")
	end)

	case("logs no cancellation when nothing is in flight", function(api)
		local lines = debug_lines()
		helpers.assert_eq(api.cancel(), true)
		helpers.assert_eq(#lines, 0)
	end)

	case("keeps a finished answer while another candidate's transport ends by itself", function(api, world)
		local first = begin(api, { candidate = { group = 1, index = 1 } })
		local second = begin(api, { candidate = { group = 1, index = 2 } })
		world.posts[1].chunk(record("a", true))
		local checks = 0
		world.on_check = function()
			checks = checks + 1
			-- The completion's three gates come first; the terminal check is the fourth
			if checks < 4 then return end
			world.on_check = nil
			package.loaded["core.network.adapters.http_client"].cancel = function()
				world.posts[2].done({ ok = false, error = "stopped" })
				return true
			end
			helpers.assert_true(api.cancel())
		end
		world.posts[1].done(OK)
		helpers.assert_eq(#second.terminals, 1)
		helpers.assert_eq(second.terminals[1].err, "stopped")
		helpers.assert_eq(#first.terminals, 1)
		helpers.assert_eq(first.terminals[1].text, "a")
	end)
end)
