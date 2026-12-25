--- tests/unit/ai/engine/runtime/serving/test_api_ollama_admission_outcomes.lua

--- ==============================================================================
--- MODULE: Linux Ollama Admission Outcomes
--- DESCRIPTION:
--- Candidates, replacement, duplicate and refused requests, local model
--- verification, and the module startup over broken shared files.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local LocalModelPolicy = require("ai.engine.ollama.local_model_policy")
local World = require("tests.support.ai.engine.ollama_outcomes_world")

local URL = World.URL
local ENGINE = World.ENGINE
local isolated = World.isolated
local begin = World.begin
local case = World.case

helpers.describe("Ollama candidates and replacement", function()
	for label, candidate in pairs({ ["no group"] = { index = 1 }, ["index zero"] = { group = 1, index = 0 },
		["a fractional index"] = { group = 1, index = 1.5 }, ["a text index"] = { group = 1, index = "1" },
		["no table"] = "first" }) do
		case("raises for a candidate with " .. label, function(api, world)
			local ok, err = pcall(begin, api, { candidate = candidate })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "a candidate needs a group")
			helpers.assert_eq(#world.posts, 0)
		end)
	end

	case("refuses a duplicate candidate index and keeps the first", function(api, world)
		begin(api, { candidate = { group = 1, index = 1 } })
		helpers.assert_eq(begin(api, { candidate = { group = 1, index = 1 } }).sent, false)
		helpers.assert_eq(#world.posts, 1)
		helpers.assert_eq(#world.cancels, 0)
		helpers.assert_contains(world.errors[1], "candidate 1 is already in flight")
	end)

	case("a new prediction reusing an index replaces the old one", function(api, world)
		local old = begin(api, { candidate = { group = 1, index = 1 } })
		helpers.assert_true(begin(api, { candidate = { group = 2, index = 1 } }).sent)
		helpers.assert_eq(old.terminals[1].err, "cancelled")
		helpers.assert_eq(#world.posts, 2)
	end)
end)

helpers.describe("Ollama cancellation", function()
	case("sends nothing while the previous request refuses to be cancelled", function(api, world)
		local old = begin(api)
		world.cancel_result = nil
		helpers.assert_eq(begin(api).sent, false)
		helpers.assert_eq(#world.posts, 1)
		helpers.assert_eq(#old.terminals, 0)
		helpers.assert_true(api.is_active())
	end)

	case("cancel succeeds with nothing in flight", function(api)
		helpers.assert_eq(api.cancel(), true)
	end)

	case("never cancels the transport of a request a terminal callback already settled", function(api, world)
		local second
		api.chat(URL, "m", {}, { candidate = { group = 1, index = 1 } }, nil, function() api.cancel() end)
		second = begin(api, { candidate = { group = 1, index = 2 } })
		helpers.assert_true(api.cancel())
		helpers.assert_eq(#world.cancels, 2, "one native termination per request")
		helpers.assert_eq(#second.terminals, 1)
	end)
end)

helpers.describe("Ollama local model verification", function()
	case("hands the request's receipt to the probe", function(api, world)
		begin(api, { verify_local_model = true, runtime_response = "caller-receipt" })
		helpers.assert_eq(world.probes[1].receipt, "caller-receipt")
		helpers.assert_eq(#world.posts, 0)
		world.probes[1].done(true)
		helpers.assert_eq(#world.posts, 1)
	end)

	case("ignores a probe answer received while not current", function(api, world)
		local seen = begin(api, { verify_local_model = true })
		world.current = false
		world.probes[1].done(false)
		helpers.assert_eq(#seen.terminals, 0)
		helpers.assert_true(api.is_active())
	end)

	case("settles with the probe's reason, or the missing-model failure", function(api, world)
		local unknown = begin(api, { verify_local_model = true })
		world.probes[1].done(nil, "catalogue unreadable")
		helpers.assert_eq(unknown.terminals[1].err, "catalogue unreadable")
		local missing = begin(api, { verify_local_model = true })
		world.probes[2].done(false)
		helpers.assert_eq(Json.encode(missing.terminals[1].err),
			Json.encode(LocalModelPolicy.failure("fixture-model", URL)))
		helpers.assert_eq(#world.posts, 0)
		helpers.assert_eq(api.is_active(), false)
	end)
end)

helpers.describe("Ollama shared inference constants", function()
	--- Loads over shared files { paths = false|nil, root, defaults = {text, status}, inference }.
	local function over(files, body)
		local paths = { shared_root = function() return files.root end }
		local reader = { read_classified = function(path)
			local entry = path:find("defaults.json", 1, true) and files.defaults or files.inference
			return entry[1], entry[2] or "ok"
		end }
		local stubs = { ["core.text.engine.toml_codec.writer"] = reader }
		if files.paths ~= false then stubs["core.fs.engine.paths"] = paths end
		local saved_loaded, saved_preload = package.loaded["core.fs.engine.paths"], package.preload["core.fs.engine.paths"]
		if files.paths == false then
			package.loaded["core.fs.engine.paths"] = nil
			package.preload["core.fs.engine.paths"] = function() error("paths unavailable") end
		end
		local ok, err = pcall(isolated, { stubs = stubs }, body)
		if files.paths == false then
			package.loaded["core.fs.engine.paths"], package.preload["core.fs.engine.paths"] = saved_loaded, saved_preload
		end
		assert(ok, err)
	end

	--- The body of one request.
	local function request(api, world, opts)
		begin(api, opts)
		return Json.decode(world.posts[#world.posts].body)
	end

	local DEFAULTS = { '{"llm_ollama_keep_alive":"7m"}' }
	local INFERENCE = { '{"stop_sequences":{"batch":["B"],"line":["L","\\n"]}}' }

	helpers.it("sends the shared keep-alive and the stop list of the request's mode", function()
		over({ root = "/r", defaults = DEFAULTS, inference = INFERENCE }, function(api, world)
			local batch = request(api, world, {})
			helpers.assert_eq(batch.keep_alive, "7m")
			helpers.assert_eq(table.concat(batch.options.stop, "|"), table.concat({ "B" }, "|"))
			api.cancel()
			helpers.assert_eq(table.concat(request(api, world, { line_mode = true }).options.stop, "|"), table.concat({ "L", "\n" }, "|"))
			helpers.assert_eq(#world.warnings, 0)
		end)
	end)

	local broken = {
		["no paths module"] = { paths = false, defaults = DEFAULTS, inference = INFERENCE },
		["no shared root"] = { defaults = DEFAULTS, inference = INFERENCE },
		["a failed read"] = { root = "/r", defaults = { DEFAULTS[1], "io_error" }, inference = { INFERENCE[1], "io_error" } },
		["files that are not objects"] = { root = "/r", defaults = { "5" }, inference = { "5" } },
		["empty values"] = { root = "/r", defaults = { '{"llm_ollama_keep_alive":""}' }, inference = { '{}' } },
	}
	for label, files in pairs(broken) do
		helpers.it("loads with " .. label .. ", warns, and sends neither keep-alive nor stop", function()
			over(files, function(api, world)
				local body = request(api, world, {})
				helpers.assert_nil(body.keep_alive)
				helpers.assert_nil(body.options.stop)
				helpers.assert_eq(#world.warnings, 2)
			end)
		end)
	end

	helpers.it("sends the thinking level the model's family needs", function()
		local stub = { ollama_think = function(model) return model == "fixture-model" and "low" or false end }
		isolated({ stubs = { ["ai.engine.api.api_remote"] = stub } }, function(api, world)
			helpers.assert_eq(request(api, world, {}).think, "low")
		end)
	end)

	helpers.it("refuses to load without both runtime response owners", function()
		local name = "ai.engine.api.api_ollama"
		local saved_api, saved_engine = package.loaded[name], package.loaded[ENGINE]
		for _, engine in ipairs({ { capture_runtime_response = function() end },
			{ runtime_response_current = function() end } }) do
			package.loaded[name], package.loaded[ENGINE] = nil, engine
			local ok, err = pcall(require, name)
			package.loaded[name], package.loaded[ENGINE] = saved_api, saved_engine
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "original runtime response owner unavailable")
		end
	end)
end)
