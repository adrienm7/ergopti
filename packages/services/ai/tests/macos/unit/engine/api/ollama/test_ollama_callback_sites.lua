--- tests/unit/ai/engine/api/ollama/test_ollama_callback_sites.lua

--- ==============================================================================
--- MODULE: Ollama Callback Sites
--- DESCRIPTION:
--- A raising callback is reported under its own name on the less common ways a
--- request ends: unusable answers, refused admissions, replaced endpoints and
--- the two multi-candidate strategies.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
package.loaded["tests.support.ai.ollama.ollama_raised_callbacks"] = nil
local Raised = require("tests.support.ai.ollama.ollama_raised_callbacks")
local World, raising, raised = Raised.World, Raised.raising, Raised.names

local UNPARSABLE = "<think>x</think>"

--- Starts one batch request whose callbacks raise.
local function batch(world, streaming, provider)
	world.api.fetch_batch("typed context", "context", "m", 0.1, 8, 1, { system = "x" }, raising, raising,
		provider, streaming, raising)
end

--- Runs one multi-candidate strategy whose callbacks raise.
local function strategy(world, name, streaming)
	world.api[name]("typed context", "context", "m", 0.1, 8, 1, { system = "x" }, raising, raising, nil,
		streaming, raising, function() return 0.1 end)
end

--- Ends one curl task as ShellRunner does.
local function finish(task, code, remaining)
	task.settled = true
	task.on_done(code, remaining or "", "")
end

--- A request id provider that raises once the request was admitted.
local function failing_provider()
	local reads = 0
	return function()
		reads = reads + 1
		if reads > 1 then error("SCRIPTED_PROVIDER") end
		return 1
	end
end

helpers.describe("Ollama unusable and refused request callbacks", function()
	local cases = {
		{ "a buffered answer without a prediction", { "on_fail" }, function(world)
			batch(world, false)
			world.infer.answer(World.chat(UNPARSABLE))
		end },
		{ "a streamed answer without a prediction", { "on_partial", "on_fail" }, function(world)
			batch(world, true)
			finish(world.tasks[1], 0, World.record(UNPARSABLE, true))
		end },
		{ "an empty stream", { "on_fail" }, function(world)
			batch(world, true)
			finish(world.tasks[1], 0, World.record("", true))
		end },
		{ "a buffered delivery that raises", { "on_success" }, function(world)
			batch(world, false, failing_provider())
			world.infer.answer(World.chat("and more"))
		end },
		{ "a streamed delivery that raises", { "on_partial", "on_success" }, function(world)
			batch(world, true, failing_provider())
			finish(world.tasks[1], 0, World.record("and more", true))
		end },
		{ "a stream behind one that will not stop", { "on_fail" }, function(world)
			batch(world, true)
			world.tasks[1].on_terminate = function() return true, "pending" end
			batch(world, true)
		end },
		{ "a group behind a stream that will not stop", { "on_fail" }, function(world)
			batch(world, true)
			world.tasks[1].on_terminate = function() return true, "pending" end
			strategy(world, "fetch_parallel", false)
		end },
		{ "a stream behind a payload that cannot be removed", { "on_fail", "on_fail" }, function(world)
			batch(world, true)
			world.refuse_unlink = true
			finish(world.tasks[1], 1)
			batch(world, true)
		end },
		{ "a payload that cannot be written", { "on_fail" }, function(world)
			world.allocation = { "/fixture/absent/payload", nil, { dev = 1, ino = 2 } }
			batch(world, true)
		end },
	}
	for _, case in ipairs(cases) do
		helpers.it("names the callback of " .. case[1], function()
			helpers.assert_eq(raised(case[3]), case[2])
		end)
	end
end)

helpers.describe("Ollama multi-candidate callbacks", function()
	for _, name in ipairs({ "fetch_parallel", "fetch_sequential" }) do
		local function client(world) return name == "fetch_parallel" and world.candidate1 or world.infer end

		helpers.it("names the callbacks of an answered " .. name, function()
			helpers.assert_eq(raised(function(world)
				strategy(world, name, false)
				client(world).answer(World.chat("and more"))
			end), { "on_success", "on_success" })
		end)

		helpers.it("names the failure callback of a refused " .. name, function()
			helpers.assert_eq(raised(function(world)
				strategy(world, name, false)
				client(world).answer({ status = 500 })
				client(world).answer({ status = 500 })
			end), { "on_fail" })
		end)

		helpers.it("names the preview callbacks of an answered stream of " .. name, function()
			local expected = name == "fetch_parallel" and { "on_partial", "on_partial", "on_success", "on_success" }
				or { "on_partial", "on_success", "on_success" }
			helpers.assert_eq(raised(function(world)
				strategy(world, name, true)
				finish(world.tasks[1], 0, World.record("and more", true))
			end), expected)
		end)

		helpers.it("names the preview withdrawal of a failed stream of " .. name, function()
			helpers.assert_eq(raised(function(world)
				strategy(world, name, true)
				finish(world.tasks[1], 1)
			end), { "on_partial" })
		end)
	end
end)

--- Sends one chat request and moves the endpoint at its nth read.
--- @return table names Callbacks reported as raised.
local function chat_moved_at(nth, listed, installed_first)
	return raised(function(world)
		if installed_first then
			world.api.refresh_local_models()
			world.listing.answer(World.tags("phi"))
		end
		local reads = 0
		world.on_origin = function()
			reads = reads + 1
			if reads == nth then world.origin = "http://127.0.0.1:19999" end
		end
		world.api.request_chat({ model = "phi" }, raising, raising)
		local request = world.vision.requests[1]
		if request and request.method == "GET" then world.vision.answer(listed) end
		if #world.vision.requests > (request and request.method == "GET" and 1 or 0) then
			world.vision.answer(World.chat("hello"))
		end
	end)
end

helpers.describe("Ollama prebuilt request callbacks under a moving endpoint", function()
	local cases = {
		{ label = "a model to be listed", listed = World.tags("phi"), last = "on_text" },
		{ label = "a model already listed", listed = World.tags("phi"), installed = true, last = "on_text" },
		{ label = "a model the server lacks", listed = World.tags("other"), last = "on_fail" },
	}
	for _, case in ipairs(cases) do
		helpers.it("names the one callback told for " .. case.label .. ", at every endpoint read", function()
			for nth = 1, 40 do
				local names = chat_moved_at(nth, case.listed, case.installed)
				helpers.assert_eq(#names, 1, "read " .. nth .. ": " .. table.concat(names, ", "))
				helpers.assert_true(names[1] == "on_fail" or names[1] == case.last, "read " .. nth .. ": " .. names[1])
			end
		end)
	end

	helpers.it("names the failure callback of a request its producer withdrew", function()
		for _, move in ipairs({ false, true }) do
			helpers.assert_eq(raised(function(world)
				world.api.request_chat({ model = "phi" }, raising, raising, function()
					if move then world.origin = "http://127.0.0.1:19999" end
					return move
				end)
				world.vision.answer(World.tags("phi"))
			end), { "on_fail" })
		end
	end)
end)

return true
