--- tests/unit/ai/engine/api/ollama/test_ollama_late_fences.lua

--- ==============================================================================
--- MODULE: Ollama Inventory And Request Fences
--- DESCRIPTION:
--- Pins every ownership check of a model listing and of a prebuilt request one
--- by one: the endpoint moves at each successive read of it, for good or for that
--- one read, and from then on nothing is sent, logged or published but one refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

local STALE = "model_list_unavailable"
local OTHER_ORIGIN = "http://127.0.0.1:12000"
-- More endpoint reads than any scenario makes: a sweep must end before it
local MAX_READS = 200

--- Refreshes the menu listing and records its outcome.
--- @param world table
--- @return table recorder
local function refresh(world)
	local done = World.recorder()
	world.api.refresh_local_models(done.fn)
	return done
end

--- Sends one agent request and records its outcome.
--- @param world table
--- @return table calls { text, fail } recorders.
local function chat(world)
	local calls = { text = World.recorder(), fail = World.recorder() }
	world.api.request_chat({ model = "phi", messages = {} }, calls.text.fn, calls.fail.fn, function() return true end)
	return calls
end

--- Sends one agent request up to its post, listing the models only when needed.
--- @param world table
--- @return table calls { text, fail } recorders.
local function posted_chat(world)
	local calls = chat(world)
	if world.vision.requests[#world.vision.requests].method == "GET" then world.vision.answer(World.tags("phi")) end
	helpers.assert_eq(world.vision.requests[#world.vision.requests].method, "POST")
	return calls
end

--- Moves the endpoint at its Nth read from now, and keeps what was done by then.
--- @param world table
--- @param nth number
--- @param returns boolean Whether the endpoint is back at the next read.
--- @return table moved { done, logs, requests } once the endpoint moved.
local function move_endpoint_at(world, nth, returns)
	local moved, reads = { done = false }, 0
	world.on_origin = function()
		reads = reads + 1
		if reads ~= nth then
			if returns then world.origin = World.ORIGIN end
			return
		end
		world.origin = OTHER_ORIGIN
		moved.done, moved.logs = true, #world.logs
		moved.requests = #world.vision.requests + #world.listing.requests
	end
	return moved
end

--- Requires that nothing was logged or sent after the endpoint moved.
--- @param world table
--- @param moved table
--- @param label string
local function assert_silent_since(world, moved, label)
	helpers.assert_eq(#world.logs, moved.logs, label .. ": a stale read describes nothing")
	helpers.assert_eq(#world.vision.requests + #world.listing.requests, moved.requests, label .. ": nor asks anything")
end

--- Runs a scenario with the endpoint moved at each successive read, up to the
--- run whose reads all came first.
--- @param first number The first read to move at.
--- @param returns boolean Whether the endpoint is back at the next read.
--- @param scenario function Receives the read number; returns whether the endpoint moved.
local function sweep_reads(first, returns, scenario)
	for nth = first, MAX_READS do
		if not scenario(nth, returns) then
			helpers.assert_true(nth > first, "the scenario reads the endpoint")
			return
		end
	end
	error("the endpoint is read without end")
end

--- Sweeps a scenario with an endpoint gone for good, then one gone for one read.
--- @param first number The first read to move at.
--- @param scenario function
local function sweep(first, scenario)
	sweep_reads(first, false, scenario)
	sweep_reads(first, true, scenario)
end





-- ==================================
-- ==================================
-- ======= 1/ Moved endpoints =======
-- ==================================
-- ==================================

helpers.describe("Ollama endpoint moved at each read", function()
	helpers.it("refuses a listing once and in silence, whatever the server answered", function()
		local answers = { World.tags("phi"), { status = 500, body = "down" }, { status = 200, body = "{" } }
		for index, answer in ipairs(answers) do
			sweep(1, function(nth, returns)
				local moved
				World.run(nil, function(world)
					local done = refresh(world)
					moved = move_endpoint_at(world, nth, returns)
					world.listing.answer(answer)
					helpers.assert_eq(#done.calls, 1)
					if not moved.done then
						helpers.assert_eq(done.calls[1][1], index == 1)
						return
					end
					local label = "answer " .. index .. ", read " .. nth .. (returns and " only" or " on")
					helpers.assert_eq({ done.calls[1][1], done.calls[1][2] }, { false, STALE }, label)
					assert_silent_since(world, moved, label)
				end)
				return moved.done
			end)
		end
	end)

	helpers.it("refuses a prebuilt request once and in silence at every step", function()
		local scenarios = {
			{ World.tags("phi"), World.chat("the answer"), text = "the answer" },
			{ World.tags("phi"), World.chat(""), reason = "empty_answer" },
			{ World.tags("phi"), { status = 500, body = "boom" }, reason = "http_500" },
			{ World.tags("phi"), { status = 404, body = '{"error":"model \'phi\' not found"}' }, reason = "model_missing" },
			{ World.tags("other"), reason = "model_missing" },
			{ { status = 503, body = "down" }, reason = "http_503" },
		}
		for index, scenario in ipairs(scenarios) do
			-- The first read captures the endpoint the whole request then keeps
			sweep(2, function(nth, returns)
				local moved
				World.run(nil, function(world)
					moved = move_endpoint_at(world, nth, returns)
					local calls = chat(world)
					for _, answer in ipairs(scenario) do
						if world.vision.active then world.vision.answer(answer) end
					end
					if not moved.done then
						helpers.assert_eq({ calls.text.calls[1] and calls.text.calls[1][1],
							calls.fail.calls[1] and calls.fail.calls[1][1] }, { scenario.text, scenario.reason })
						return
					end
					local label = "scenario " .. index .. ", read " .. nth .. (returns and " only" or " on")
					helpers.assert_eq({ #calls.text.calls, #calls.fail.calls }, { 0, 1 }, label)
					helpers.assert_eq({ calls.fail.calls[1][1], calls.fail.calls[1][2] }, { STALE, nil }, label)
					assert_silent_since(world, moved, label)
				end)
				return moved.done
			end)
		end
	end)

	helpers.it("refuses an inventory whose endpoint moved while its receipt was logged", function()
		World.run(nil, function(world)
			local done = refresh(world)
			world.on_log = function(_, text)
				if text:find("readable model list", 1, true) then world.origin = OTHER_ORIGIN end
			end
			world.listing.answer(World.tags("phi"))
			helpers.assert_eq({ #done.calls, done.calls[1][1], done.calls[1][2] }, { 1, false, STALE })
		end)
	end)
end)

helpers.describe("Ollama retired endpoint reads", function()
	helpers.it("reads no endpoint for a retired daemon or a replaced module", function()
		World.run(nil, function(world)
			refresh(world)
			world.listing.answer(World.tags("phi"))
			local reads = 0
			world.on_origin = function() reads = reads + 1 end
			helpers.assert_eq({ world.api.local_model_installed("phi"), reads }, { true, 1 })
			package.loaded[World.MODULE] = {}
			helpers.assert_eq({ world.api.local_model_installed("phi"), reads }, { nil, 1 })
			package.loaded[World.MODULE] = world.api
			world.api.stop_owned_server()
			reads = 0
			helpers.assert_eq({ world.api.local_model_installed("phi"), reads }, { nil, 0 })
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Listing identity =======
-- ===================================
-- ===================================

helpers.describe("Ollama listing read order", function()
	helpers.it("never takes an older read for the current one", function()
		-- A menu read and a request's read have two HTTP owners, so the older
		-- answer still arrives after any mix of newer reads and forgets.
		local newer = {
			{ "read", "forget" }, { "forget", "read" }, { "forget", "forget" }, { "read", "read" },
			{ "read", "forget", "read", "forget" },
		}
		for index, steps in ipairs(newer) do
			World.run(nil, function(world)
				local done = refresh(world)
				for _, step in ipairs(steps) do
					if step == "read" then chat(world) else world.api.forget_local_models() end
				end
				world.listing.answer(World.tags("phi"))
				helpers.assert_eq({ #done.calls, done.calls[1][1], done.calls[1][2] }, { 1, false, STALE }, "mix " .. index)
				helpers.assert_eq(world.api.local_model_installed("phi"), nil, "mix " .. index)
			end)
		end
	end)

	helpers.it("posts once when the listing answer is delivered twice", function()
		World.run(nil, function(world)
			local calls = chat(world)
			world.vision.answer(World.tags("phi"), 1)
			world.vision.answer(World.tags("phi"), 1)
			helpers.assert_eq({ #world.vision.requests, world.vision.requests[2].method }, { 2, "POST" })
			world.vision.answer(World.chat("the answer"))
			helpers.assert_eq({ #calls.text.calls, #calls.fail.calls }, { 1, 0 })
		end)
	end)

	helpers.it("tells every waiter why the read failed, even once the inventory is forgotten", function()
		World.run(nil, function(world)
			local later = World.recorder()
			world.api.refresh_local_models(function() world.api.forget_local_models() end)
			world.api.refresh_local_models(later.fn)
			world.listing.answer({ status = 503, body = "down" })
			helpers.assert_eq({ later.calls[1][1], later.calls[1][2] }, { false, "http_503" })
			world.listing.on_send = function(request)
				request.callback({ status = 502, body = "down" })
				return true, true
			end
			local done = refresh(world)
			helpers.assert_eq({ #done.calls, done.calls[1][1], done.calls[1][2] }, { 1, false, "http_502" },
				"a failure delivered inside the request keeps its reason")
		end)
	end)
end)

helpers.describe("Ollama stale listing answers", function()
	helpers.it("does not read the body of a stale answer", function()
		World.run(nil, function(world)
			local decoded, clocked = 0, 0
			local function count()
				world.on_decode = function() decoded = decoded + 1 end
				world.on_now = function() clocked = clocked + 1 end
			end
			refresh(world)
			world.api.forget_local_models()
			count()
			world.listing.answer({ status = 500, body = "{}" })
			helpers.assert_eq({ decoded, clocked }, { 0, 0 }, "a forgotten listing")

			for _, answer in ipairs({ World.chat("late"), { status = 500, body = "{}" } }) do
				local calls = posted_chat(world)
				count()
				decoded, clocked = 0, 0
				world.origin = OTHER_ORIGIN
				world.vision.answer(answer)
				helpers.assert_eq({ decoded, clocked, #calls.fail.calls }, { 0, 0, 1 }, "a request of another endpoint")
				world.origin = World.ORIGIN

				calls = posted_chat(world)
				decoded = 0
				world.on_now = function() world.origin = OTHER_ORIGIN end
				world.vision.answer(answer)
				helpers.assert_eq({ decoded, #calls.fail.calls }, { 0, 1 }, "moved while the answer was timed")
				world.origin, world.on_now = World.ORIGIN, nil
			end
		end)
	end)

	helpers.it("describes no unreadable list that went stale while it was read", function()
		World.run({ configure = function()
			local policy = require("ai.engine.ollama.local_model_policy")
			local read = policy.list_receipt
			policy.list_receipt = function(...)
				local outcome = table.pack(read(...))
				policy.list_receipt = read
				package.loaded[World.MODULE].forget_local_models()
				return table.unpack(outcome, 1, outcome.n)
			end
		end }, function(world)
			local done = refresh(world)
			world.listing.answer({ status = 200, body = "{" })
			helpers.assert_eq({ done.calls[1][1], done.calls[1][2] }, { false, STALE })
			world.expect_logs({})
		end)
	end)

	helpers.it("does not call a model missing from a list a newer read replaced", function()
		World.run(nil, function(world)
			local calls = chat(world)
			world.on_log = function(_, text)
				if not text:find("readable model list", 1, true) then return end
				world.on_log = nil
				refresh(world)
			end
			world.logs = {}
			world.vision.answer(World.tags("other"))
			helpers.assert_eq({ #calls.fail.calls, calls.fail.calls[1][1] }, { 1, STALE })
			world.expect_logs({ "debug: readable" })
		end)
	end)
end)

helpers.describe("Ollama forgotten listing", function()
	helpers.it("prepares no post for an inventory forgotten during any check", function()
		sweep_reads(2, false, function(nth)
			local forgotten = false
			World.run(nil, function(world)
				local calls = chat(world)
				local reads, clocked = 0, 0
				world.on_origin = function()
					reads = reads + 1
					if reads ~= nth then return end
					forgotten = #world.vision.requests == 1
					world.on_now = function() clocked = clocked + 1 end
					world.api.forget_local_models()
				end
				world.vision.answer(World.tags("phi"))
				if not forgotten then return end
				helpers.assert_eq({ #world.vision.requests, #calls.fail.calls, calls.fail.calls[1][1], clocked },
					{ 1, 1, STALE, 0 }, "read " .. nth)
			end)
			return forgotten
		end)
	end)

	helpers.it("announces the recovery after a single failed read, once", function()
		World.run(nil, function(world)
			refresh(world)
			world.listing.answer({ status = 0, error = "refused" })
			world.logs = {}
			refresh(world)
			world.listing.answer(World.tags("phi"))
			world.expect_logs({ "info: available again after 1 failed read(s)", "debug: readable" })
			refresh(world)
			world.listing.answer(World.tags("phi"))
			world.expect_logs({ "debug: readable" })
		end)
	end)

	helpers.it("publishes the shared policy's reason and name rule", function()
		World.run(nil, function(world)
			helpers.assert_eq(world.api.MODEL_MISSING, "model_missing")
			helpers.assert_eq({ world.api.normalize_model_name("PHI"), world.api.normalize_model_name("Org/Phi:2B"),
				world.api.normalize_model_name("") }, { "phi:latest", "org/phi:2b", nil })
		end)
	end)
end)
