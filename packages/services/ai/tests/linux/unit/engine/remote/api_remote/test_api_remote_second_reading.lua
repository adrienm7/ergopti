--- tests/unit/ai/engine/remote/api_remote/test_api_remote_second_reading.lua

--- ==============================================================================
--- MODULE: Remote Requests Reported Unsent
--- DESCRIPTION:
--- A transport can refuse a request and still hand its reply back while the
--- caller's authorization is being asked. The caller was already being told the
--- request could not be sent: that outcome stands, and it hears nothing else.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")

local MESSAGES = { { role = "user", content = "u" } }
local OPENAI = { provider = "openai", model = "gpt-4o-mini", token = "k" }
local JEV = { provider = "typesafe", token = "k", model = "jev-1" }
local QUESTIONS = { q = { type = "boolean" } }

--- Refuses the only post, then hands its reply back from inside the next
--- authorization check.
--- @param start function start(remote, on_done, admission) -> boolean dispatched
--- @param reply table The late reply's body.
--- @return any sent, table calls, boolean replied
local function refused_then_answered(start, reply)
	local sent, calls, replied = nil, nil, false
	World.run(function(remote, world)
		world.refuse = "post"
		local on_done
		on_done, calls = World.sink()
		sent = start(remote, on_done, function()
			if world.posts[1] and not replied then
				replied = true
				World.answer(world.posts[1], reply)
			end
			return true
		end)
		helpers.assert_eq(remote.is_active(), false, "nothing stays in flight")
	end)
	return sent, calls, replied
end

helpers.describe("api_remote second reading: a refused request answered late", function()

	helpers.it("keeps a chat reported unsent", function()
		local sent, calls, replied = refused_then_answered(function(remote, on_done, admission)
			return remote.chat(OPENAI, nil, MESSAGES, { authorized = admission }, nil, on_done)
		end, { choices = { { message = { content = "late" } } } })
		helpers.assert_true(replied, "the reply came during the authorization check")
		helpers.assert_eq(sent, false)
		helpers.assert_eq(#calls, 1)
		helpers.assert_eq(calls[1][1], "")
		helpers.assert_eq(calls[1][2], "HTTP transport unavailable")
	end)

	helpers.it("keeps a decision reported unsent", function()
		local sent, calls, replied = refused_then_answered(function(remote, on_done, admission)
			return remote.decide(JEV, "s", QUESTIONS, on_done, admission)
		end, { answers = { q = true } })
		helpers.assert_true(replied, "the reply came during the authorization check")
		helpers.assert_eq(sent, false)
		helpers.assert_eq(#calls, 1)
		helpers.assert_eq(calls[1][1], nil)
		helpers.assert_eq(calls[1][2], "HTTP transport unavailable")
	end)

end)
