--- tests/unit/ai/engine/api/ollama/test_ollama_warmup.lua

--- ==============================================================================
--- MODULE: Ollama Warmup
--- DESCRIPTION:
--- Pins the warmup request, the readiness it publishes, the reuse of a pending
--- one, and the discard of an answer whose endpoint, daemon or generation is no
--- longer the current one.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

local OTHER_ORIGIN = "http://127.0.0.1:12000"
local OK = { status = 200 }

--- Calls warmup and returns its two results as a list.
--- @param world table
--- @param model any
--- @param on_acquired function|nil
--- @return table results { accepted, acquired }
local function warm(world, model, on_acquired)
	return { world.api.warmup(model, on_acquired) }
end

helpers.describe("Ollama warmup publication", function()
	helpers.it("posts one token of work and publishes readiness once", function()
		World.run(nil, function(world)
			local acquired = World.recorder()
			helpers.assert_eq(warm(world, "phi", acquired.fn), { true, true })
			helpers.assert_eq({ #acquired.calls, acquired.calls[1][1] }, { 1, true })
			local request = world.warmup.requests[1]
			helpers.assert_eq({ request.method, request.url, request.headers },
				{ "POST", World.ORIGIN .. "/api/chat", { ["Content-Type"] = "application/json" } })
			helpers.assert_eq(World.decode(request.body), { model = "phi", stream = false, think = false,
				keep_alive = "30m", messages = { { role = "user", content = " " } },
				options = { num_predict = 1, temperature = 0 } })
			helpers.assert_eq({ world.api.is_ready(), #world.notifications }, { false, 0 })
			world.expect_logs({ "debug: Warming up model 'phi'" })
			world.warmup.answer(OK)
			helpers.assert_eq(world.api.is_ready(), true)
			helpers.assert_eq(world.notifications, { { "llm.server_ready_title", "llm.server_ollama_ready_body", "success" } })
			world.expect_logs({ "info: Model 'phi' warmed up — GPU cache ready." })
			helpers.assert_eq(world.api.migration_idle(), true)
			warm(world, "phi")
			world.warmup.answer(OK)
			helpers.assert_eq({ #world.warmup.requests, #world.notifications }, { 2, 1 }, "ready is announced once")
			warm(world, "phi")
			world.logs = {}
			world.warmup.answer({ status = 404 })
			helpers.assert_eq({ world.api.is_ready(), world.api.migration_idle() }, { false, true })
			world.expect_logs({ "debug: Warmup request returned 404" })
		end)
	end)

	helpers.it("refuses a missing model without touching the previous warmup", function()
		World.run(nil, function(world)
			for _, model in ipairs({ "", 3, false }) do
				local acquired = World.recorder()
				helpers.assert_eq(warm(world, model, acquired.fn), { false, false })
				helpers.assert_eq({ #acquired.calls, acquired.calls[1][1] }, { 1, false })
			end
			helpers.assert_eq({ #world.warmup.requests, world.warmup.cancels }, { 0, 0 })
		end)
	end)

	helpers.it("keeps a pending warmup of the same model, endpoint and daemon", function()
		World.run(nil, function(world)
			warm(world, "phi")
			world.logs = {}
			helpers.assert_eq({ warm(world, "phi"), #world.warmup.requests }, { { true, false }, 1 })
			world.expect_logs({ "debug: Warmup retry retains the pending request for 'phi'." })
			helpers.assert_eq({ warm(world, "phi", function() end), #world.warmup.requests }, { { true, true }, 2 },
				"a resume needs its own acquisition")
			helpers.assert_eq({ warm(world, "llama"), #world.warmup.requests }, { { true, true }, 3 })
			world.warmup.active = false
			helpers.assert_eq({ warm(world, "llama"), #world.warmup.requests }, { { true, true }, 4 })
			world.origin = OTHER_ORIGIN
			helpers.assert_eq({ warm(world, "llama"), world.warmup.requests[5].url }, { { true, true }, OTHER_ORIGIN .. "/api/chat" })
			world.api.reset_ready()
			helpers.assert_eq({ warm(world, "llama"), #world.warmup.requests }, { { true, true }, 6 })
			world.api.ensure_running()
			helpers.assert_eq({ warm(world, "llama"), #world.warmup.requests }, { { true, true }, 7 })
			world.api.stop_warmup()
			world.warmup.active = true
			helpers.assert_eq({ warm(world, "llama"), #world.warmup.requests }, { { true, true }, 8 })
			world.warmup.answer(OK)
			world.warmup.active = true
			helpers.assert_eq({ warm(world, "llama"), #world.warmup.requests }, { { true, true }, 9 },
				"a finished warmup is no pending one")
		end)
	end)
end)

helpers.describe("Ollama warmup endpoint checks", function()
	helpers.it("stops reusing a pending warmup revoked while it was checked", function()
		-- Which endpoint read or diagnostic revokes, and what then remains to send
		local revocations = {
			reset = function(world) world.api.reset_ready() end,
			daemon = function(world) world.api.ensure_running() end,
		}
		for name, revoke in pairs(revocations) do
			for read = 1, 3 do
				World.run(nil, function(world)
					warm(world, "phi")
					local reads = 0
					world.on_origin = function()
						reads = reads + 1
						if reads == read then revoke(world) end
					end
					helpers.assert_eq(warm(world, "phi"), { false, false }, name .. " at read " .. read)
					helpers.assert_eq(#world.warmup.requests, 1)
					local retained = false
					for _, line in ipairs(world.logs) do
						retained = retained or line.text:find("retains the pending", 1, true) ~= nil
					end
					helpers.assert_eq(retained, read == 3,
						"a revoked request is not said to be retained")
				end)
			end
			World.run(nil, function(world)
				warm(world, "phi")
				world.on_log = function() world.on_log = nil; revoke(world) end
				helpers.assert_eq({ warm(world, "phi"), #world.warmup.requests }, { { false, false }, 1 }, name)
			end)
		end
		World.run(nil, function(world)
			warm(world, "phi")
			world.on_log = function() world.on_log = nil; world.warmup.answer(OK) end
			helpers.assert_eq({ warm(world, "phi"), #world.warmup.requests }, { { false, false }, 1 },
				"the pending answer arrived meanwhile")
		end)
		World.run(nil, function(world)
			warm(world, "phi")
			world.on_log = function() world.warmup.active = false end
			helpers.assert_eq({ warm(world, "phi"), #world.warmup.requests }, { { false, false }, 1 })
		end)
		World.run(nil, function(world)
			warm(world, "phi")
			world.on_log = function() world.origin = OTHER_ORIGIN end
			helpers.assert_eq({ warm(world, "phi"), #world.warmup.requests }, { { false, false }, 1 })
		end)
	end)

	helpers.it("posts again when the endpoint moved while the pending one was checked", function()
		World.run(nil, function(world)
			warm(world, "phi")
			local reads = 0
			world.on_origin = function()
				reads = reads + 1
				world.origin = reads == 2 and OTHER_ORIGIN or World.ORIGIN
			end
			helpers.assert_eq({ warm(world, "phi"), #world.warmup.requests }, { { true, true }, 2 })
		end)
	end)
end)

helpers.describe("Ollama warmup revocation", function()
	helpers.it("sends nothing once revoked while the body was prepared", function()
		local cases = {
			{ "on_origin", function(world) world.api.reset_ready() end },
			{ "on_encode", function(world) world.api.reset_ready() end },
			{ "on_encode", function(world) world.origin = OTHER_ORIGIN end },
			{ "on_encode", function(world) world.api.ensure_running() end },
			{ "on_encode", function(world) world.encode_error = "bad" end, "error: warmup: encode failed — bad" },
		}
		for index, case in ipairs(cases) do
			World.run(nil, function(world)
				world[case[1]] = function() world[case[1]] = nil; case[2](world) end
				local acquired = World.recorder()
				helpers.assert_eq(warm(world, "phi", acquired.fn), { false, false }, "case " .. index)
				helpers.assert_eq({ #acquired.calls, acquired.calls[1][1], #world.warmup.requests, world.api.is_ready() },
					{ 1, false, 0, false })
				if case[3] then helpers.assert_true(world.logs[#world.logs].text:find("encode failed — bad", 1, true) ~= nil) end
			end)
		end
	end)

	helpers.it("retires a POST the owner did not accept", function()
		local refusals = {
			{ function() return true, false end, "error: POST acquisition failed: false." },
			{ function() return true, nil end, "error: POST acquisition failed: nil." },
			{ function() error("native") end, "error: Ollama warmup acquisition failed: " },
		}
		for _, refusal in ipairs(refusals) do
			World.run(nil, function(world)
				world.warmup.on_send = refusal[1]
				local acquired = World.recorder()
				helpers.assert_eq(warm(world, "phi", acquired.fn), { false, false })
				helpers.assert_eq({ #acquired.calls, acquired.calls[1][1], world.warmup.cancels, world.api.migration_idle() },
					{ 1, false, 1, true })
				world.expect_logs({ "debug: Warming up", refusal[2] })
			end)
		end
		World.run(nil, function(world)
			world.warmup.on_send = function() return true, false end
			world.warmup.on_cancel = function() return false, "busy" end
			helpers.assert_eq({ warm(world, "phi"), world.api.migration_idle() }, { { false, false }, false })
			world.expect_logs({ "debug: Warming up", "error: POST acquisition failed",
				"error: Withdrawn warmup retains its original HTTP cleanup debt." })
			world.warmup.on_cancel = function() error("native") end
			helpers.assert_eq(warm(world, "phi"), { false, false })
			world.expect_logs({ "debug: Warming up", "error: POST acquisition failed", "error: Ollama warmup rollback failed: " })
			world.warmup.on_cancel, world.warmup.on_send = nil, nil
			helpers.assert_eq(warm(world, "phi"), { true, true }, "the fence is lifted")
		end)
	end)

	helpers.it("admits one acquisition at a time", function()
		World.run(nil, function(world)
			-- Assertions raised inside the POST would read as its own failure: record, then check
			local nested_acquired = World.recorder()
			local nested, stopped, resumed, logs
			world.warmup.on_send = function()
				world.logs = {}
				nested = warm(world, "llama", nested_acquired.fn)
				stopped = world.api.stop_warmup()
				local cancels = world.warmup.cancels
				resumed = { world.api.resume_warmup(), world.warmup.cancels - cancels }
				logs = world.logs
				return true, true
			end
			helpers.assert_eq(warm(world, "phi"), { false, false }, "stopped during its own acquisition")
			helpers.assert_eq({ nested, nested_acquired.calls[1][1], #world.warmup.requests }, { { false, false }, false, 1 })
			helpers.assert_eq({ stopped, resumed }, { false, { false, 0 } })
			world.logs = { logs[1], logs[2] }
			world.expect_logs({ "error: Warmup acquisition refused while the original transaction remains on-stack.",
				"error: waiting for the original POST acquisition to unwind." })
			world.warmup.on_send = nil
			local chained
			helpers.assert_eq(warm(world, "phi", function() chained = warm(world, "llama") end), { true, true })
			helpers.assert_eq(chained, { true, true }, "an acquisition observer may start the next one")
		end)
	end)
end)

helpers.describe("Ollama warmup acquisition observers", function()
	helpers.it("applies an answer delivered inside the POST only once accepted", function()
		World.run(nil, function(world)
			local early
			world.warmup.on_send = function(request)
				request.callback(OK)
				early = world.api.is_ready()
				return true, true
			end
			helpers.assert_eq({ warm(world, "phi"), world.api.is_ready(), #world.notifications }, { { true, true }, true, 1 })
			helpers.assert_eq(early, false)
			world.api.reset_ready()
			world.warmup.on_send = function(request)
				request.callback(OK)
				return true, false
			end
			helpers.assert_eq({ warm(world, "phi"), world.api.is_ready() }, { { false, false }, false })
			world.warmup.on_send = function(request)
				request.callback(OK)
				return true, true
			end
			world.on_notify = function() world.api.reset_ready() end
			helpers.assert_eq({ warm(world, "phi"), world.api.is_ready() }, { { false, false }, false },
				"a notified observer revoked it")
		end)
	end)

	helpers.it("logs an acquisition observer that raises", function()
		World.run(nil, function(world)
			helpers.assert_eq(warm(world, "phi", function() error("gone") end), { true, true })
			world.expect_logs({ "debug: Warming up", "error: Ollama warmup acquisition callback raised: " })
		end)
	end)
end)

helpers.describe("Ollama warmup stale answers", function()
	helpers.it("discards an answer that is no longer the current one", function()
		local revocations = {
			function(world) world.api.stop_warmup() end,
			function(world) world.api.reset_ready() end,
			function(world) world.origin = OTHER_ORIGIN end,
			function(world) world.api.ensure_running() end,
			function(world) warm(world, "llama") end,
		}
		for index, revoke in ipairs(revocations) do
			World.run(nil, function(world)
				warm(world, "phi")
				revoke(world)
				world.logs = {}
				world.warmup.requests[1].callback(OK)
				helpers.assert_eq({ world.api.is_ready(), #world.notifications }, { false, 0 }, "revocation " .. index)
				world.expect_logs({ "debug: Discarding withdrawn Ollama warmup response." })
			end)
		end
		for read, expected in ipairs({ { "debug: Discarding withdrawn" }, {} }) do
			World.run(nil, function(world)
				warm(world, "phi")
				local reads = 0
				world.on_origin = function()
					reads = reads + 1
					if reads == read then world.on_origin = nil; world.origin = OTHER_ORIGIN end
				end
				world.logs = {}
				world.warmup.answer(OK)
				helpers.assert_eq({ world.api.is_ready(), #world.notifications }, { false, 0 })
				world.expect_logs(expected)
			end)
		end
		World.run(nil, function(world)
			warm(world, "phi")
			local reads = 0
			world.on_origin = function()
				reads = reads + 1
				world.origin = reads == 2 and OTHER_ORIGIN or World.ORIGIN
			end
			world.logs = {}
			world.warmup.answer(OK)
			helpers.assert_eq({ world.api.is_ready(), world.api.migration_idle() }, { false, true })
			world.expect_logs({ "debug: Discarding Ollama warmup response from a superseded endpoint." })
		end)
		World.run(nil, function(world)
			warm(world, "phi")
			world.on_log = function() world.on_log = nil; world.api.reset_ready() end
			world.warmup.answer(OK)
			helpers.assert_eq({ world.api.is_ready(), #world.notifications }, { false, 0 }, "no notice for a revoked one")
		end)
	end)

	helpers.it("drops the readiness of another endpoint", function()
		World.run(nil, function(world)
			warm(world, "phi")
			world.warmup.answer(OK)
			world.origin = OTHER_ORIGIN
			world.logs = {}
			helpers.assert_eq(world.api.is_ready(), false)
			world.expect_logs({ "debug: Ollama readiness flag reset — next warmup must re-confirm (gen 1)." })
			world.origin = World.ORIGIN
			helpers.assert_eq(world.api.is_ready(), false, "the verdict is gone, not hidden")
			world.expect_logs({})
		end)
	end)

	helpers.it("keeps the readiness of loaded weights when it stops", function()
		World.run(nil, function(world)
			warm(world, "phi")
			world.warmup.answer(OK)
			world.logs = {}
			helpers.assert_eq({ world.api.stop_warmup(), world.api.is_ready(), world.warmup.cancels }, { true, true, 1 })
			world.expect_logs({ "debug: stop_warmup() — gen bumped to 1, in-flight warmup invalidated." })
		end)
	end)
end)

helpers.describe("Ollama warmup stop", function()
	helpers.it("accepts only a settled or pending HTTP stop", function()
		local cases = {
			{ function() return false, "pending" end, true }, { function() return false, "busy" end, false },
			{ function() return nil, "pending" end, false }, { function() error("pending") end, false },
		}
		for _, case in ipairs(cases) do
			World.run(nil, function(world)
				warm(world, "phi")
				world.warmup.on_cancel = case[1]
				world.logs = {}
				helpers.assert_eq(world.api.stop_warmup(), case[2])
				world.expect_logs({ case[2] and "debug: stop_warmup()" or "error: could not retire its HTTP owner: " })
			end)
		end
	end)
end)
