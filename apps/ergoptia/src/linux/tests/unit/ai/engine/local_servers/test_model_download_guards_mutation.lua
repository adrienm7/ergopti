--- tests/unit/ai/engine/local_servers/test_model_download_guards_mutation.lua

--- ==============================================================================
--- MODULE: Ollama Model Download Guard Tests
--- DESCRIPTION:
--- Orders consent revocations, late callbacks, repeated completions and
--- reentrant calls around one pull, and observes what still reaches the
--- transport, the window and the caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ollama_pull_mutation_world")

local SUCCESS = '{"status":"success"}\n'

--- A consent that answers false for exactly one question.
local function consent()
	local state = { calls = 0, deny_next = false }
	function state.ask()
		state.calls = state.calls + 1
		if state.on_ask then state.on_ask() end
		if state.deny_next then state.deny_next = false; return false end
		return not state.revoked
	end
	return state
end

helpers.describe("Ollama model download: consent guards", function()
	helpers.it("refuses a consent that is not a function", function()
		World.run(function(world)
			local callable = setmetatable({}, { __call = function() return true end })
			helpers.assert_eq(world.start(callable), false)
			helpers.assert_eq(#world.pulls, 0, "no pull is sent without a consent function")
		end)
	end)

	helpers.it("sends nothing when consent is withdrawn just before dispatch, and closes the window", function()
		World.run(function(world)
			local state = consent()
			-- The body is encoded right before the last consent check.
			local Json = require("core.text.engine.json")
			local encode = Json.encode
			Json.encode = function(value)
				if value.stream then state.deny_next = true end
				return encode(value)
			end
			local ok, err = pcall(function() helpers.assert_eq(world.start(state.ask), false) end)
			Json.encode = encode
			assert(ok, err)
			helpers.assert_eq(#world.pulls, 0, "a revoked pull never reaches the transport")
			helpers.assert_eq(world.window.retired_session, 11, "the orphan progress window is retired")
		end)
	end)

	helpers.it("drops a progress chunk and a result delivered while consent is withdrawn", function()
		World.run(function(world)
			local state, done = consent(), 0
			helpers.assert_true(world.start(state.ask, function() done = done + 1 end))
			state.deny_next = true
			world.pulls[1].chunk('{"status":"pulling","completed":1,"total":2}\n')
			helpers.assert_eq(#world.window.updates, 0, "no progress is shown for a refused question")
			state.deny_next = true
			world.pulls[1].done({ ok = false })
			helpers.assert_eq(#world.window.completions, 0, "no result is shown for a refused question")
			helpers.assert_eq(done, 0)
		end)
	end)
end)

helpers.describe("Ollama model download: consent lost around settlement", function()
	helpers.it("retires the window when consent is gone once the transport settles", function()
		World.run(function(world)
			local state = consent()
			helpers.assert_true(world.start(state.ask))
			state.revoked = true
			world.pulls[1].op:settle()
			helpers.assert_eq(world.window.retired_session, 11)
			helpers.assert_eq(world.Download.is_active(), false)
		end)
	end)

	helpers.it("retires the window when consent is gone as the result is published", function()
		World.run(function(world)
			local state = consent()
			helpers.assert_true(world.start(state.ask))
			world.pulls[1].chunk(SUCCESS)
			world.pulls[1].op:settle()
			-- The first question admits the result, the next one publishes it.
			state.on_ask = function()
				state.on_ask = function() state.revoked = true end
			end
			world.pulls[1].done({ ok = true })
			helpers.assert_eq(world.window.retired_session, 11)
			helpers.assert_eq(world.window.completions[1][2], false, "a revoked success is shown as cancelled")
		end)
	end)

	helpers.it("leaves a refused transport to settle by itself when consent goes with it", function()
		World.run(function(world)
			local state = consent()
			world.hold = true
			world.on_post = function(pull)
				pull.op.started = false
				state.on_ask = function() state.revoked = true end
			end
			helpers.assert_eq(world.start(state.ask), false)
			helpers.assert_eq(world.pulls[1].op.cancels, 0, "the unstarted transport keeps its slot")
			helpers.assert_true(world.Download.is_active())
			world.pulls[1].op:settle()
			helpers.assert_eq(world.Download.is_active(), false)
		end)
	end)
end)

helpers.describe("Ollama model download: repeated and late completions", function()
	helpers.it("publishes once when the completion is delivered again while it is being published", function()
		World.run(function(world)
			local state, done, armed = consent(), 0, false
			helpers.assert_true(world.start(state.ask, function() done = done + 1 end))
			world.window.updates = setmetatable({}, { __newindex = function(list, key, value)
				rawset(list, key, value)
				armed = #world.pulls == 1 and key == 1
			end })
			state.on_ask = function()
				if not armed then return end
				armed = false
				world.pulls[1].done({ ok = true })
			end
			world.pulls[1].chunk('{"status":"success"}')
			world.answer({ ok = true })
			helpers.assert_eq(#world.window.updates, 1, "the final line is reported once")
			helpers.assert_eq(#world.window.completions, 1)
			helpers.assert_eq(done, 1)
			helpers.assert_eq(World.count(world.lines, "warn", "malformed"), 0)
		end)
	end)

	helpers.it("keeps the digest retry running when the overtaken completion resumes", function()
		World.run(function(world)
			local again, done = false, 0
			helpers.assert_true(world.start(nil, function() done = done + 1 end))
			world.pulls[1].chunk('{"error":"digest mismatch"}\n{"status":"verifying"}')
			-- The window re-delivers the completion while the last line is drawn.
			world.window.updates = setmetatable({}, { __newindex = function(list, key, value)
				rawset(list, key, value)
				if again then return end
				again = true
				world.pulls[1].done({ ok = true })
			end })
			world.answer({ ok = true })
			helpers.assert_eq(#world.pulls, 2, "one retry is dispatched")
			helpers.assert_eq(world.pulls[2].op.cancels, 0, "the retry is not cancelled")
			helpers.assert_eq(#world.window.completions, 0)
			helpers.assert_eq(done, 0)
			helpers.assert_true(world.Download.is_active())
		end)
	end)

	helpers.it("asks nothing of the caller when a superseded transport settles late", function()
		World.run(function(world)
			local state = consent()
			helpers.assert_true(world.start(state.ask))
			world.pulls[1].done({ ok = false })
			world.pulls[1].op.closed = true
			helpers.assert_true(world.Download.retry())
			local asked = state.calls
			world.pulls[1].op:settle()
			helpers.assert_eq(state.calls, asked)
			helpers.assert_true(world.Download.is_active())
		end)
	end)

	helpers.it("answers that a finished pull cannot be retried without asking for consent", function()
		World.run(function(world)
			local state = consent()
			helpers.assert_true(world.start(state.ask))
			world.pulls[1].chunk(SUCCESS)
			world.answer({ ok = true })
			local asked = state.calls
			helpers.assert_eq(world.shown().can_retry(), false)
			helpers.assert_eq(state.calls, asked)
		end)
	end)

	helpers.it("does not turn a plain cancel into a shutdown when the transport settles at once", function()
		World.run(function(world)
			helpers.assert_true(world.start())
			helpers.assert_true(world.Download.cancel())
			helpers.assert_eq(world.window.retire_calls, nil, "the window keeps showing the cancellation itself")
			helpers.assert_eq(#world.window.completions, 0)
		end)
	end)
end)

helpers.describe("Ollama model download: dispatch over an unsettled or cancelled request", function()
	helpers.it("does not dispatch a digest retry over a shutdown the window refused", function()
		World.run(function(world)
			helpers.assert_true(world.start())
			world.window.retire_refused = true
			world.pulls[1].chunk('{"error":"digest mismatch"}\n{"status":"verifying"}')
			local shut = false
			world.window.updates = setmetatable({}, { __newindex = function(list, key, value)
				rawset(list, key, value)
				if shut then return end
				shut = true
				helpers.assert_eq(world.Download.shutdown(), false)
			end })
			world.answer({ ok = true })
			helpers.assert_eq(#world.pulls, 1)
			helpers.assert_eq(world.window.retire_calls, 1, "the refused retirement waits for the next request")
		end)
	end)

	helpers.it("refuses a retry whose consent question left an earlier retry's transport open", function()
		World.run(function(world)
			local state = consent()
			helpers.assert_true(world.start(state.ask))
			world.answer({ ok = false })
			state.on_ask = function()
				state.on_ask = nil
				world.hold = true
				world.on_post = function(pull) pull.op.started = false end
				helpers.assert_eq(world.Download.retry(), false)
			end
			helpers.assert_eq(world.Download.retry(), false)
			helpers.assert_eq(#world.pulls, 2, "no second transport overlaps the unsettled one")
		end)
	end)

	helpers.it("does not pull again a model an earlier retry completed during its consent question", function()
		World.run(function(world)
			local state = consent()
			helpers.assert_true(world.start(state.ask))
			world.answer({ ok = false })
			local nested
			state.on_ask = function()
				state.on_ask = nil
				nested = world.Download.retry()
				world.pulls[2].chunk(SUCCESS)
				world.answer({ ok = true })
			end
			helpers.assert_eq(world.Download.retry(), false)
			helpers.assert_true(nested, "the earlier retry ran")
			helpers.assert_eq(world.window.completions[2][2], true)
			helpers.assert_eq(#world.pulls, 2)
		end)
	end)
end)

helpers.describe("Ollama model download: reentrant completions and old transports", function()
	helpers.it("refuses another pull from a completion that runs inside the transport call", function()
		World.run(function(world)
			local nested = nil
			world.on_post = function(pull)
				world.on_post = nil
				pull.op.closed = true
				pull.done({ ok = false })
			end
			world.start(nil, function() nested = world.start(nil, nil, nil, "other:1b") end)
			helpers.assert_eq(nested, false, "the transport being acquired is not yet retired")
			helpers.assert_eq(#world.pulls, 1)
		end)
	end)

	helpers.it("never cancels the transport of an earlier attempt again", function()
		World.run(function(world)
			helpers.assert_true(world.start())
			world.answer({ ok = false })
			world.replace("ai.engine.ollama.install_state", {
				pull_refusal_key = function() return "network.relay.failed" end,
				relay_refusal = function() return "denied" end,
				direct_fallback = function() return nil end,
			})
			helpers.assert_eq(world.Download.retry(), false)
			helpers.assert_eq(world.Download.shutdown(), true)
			helpers.assert_eq(world.pulls[1].op.cancels, 0)
			local found = World.count(world.lines, "error", "the proxy sign-in relay refused (denied)")
			helpers.assert_eq(found, 1, "the refusal is logged with the relay's reason")
		end)
	end)
end)
