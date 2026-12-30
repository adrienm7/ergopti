--- tests/unit/ai/engine/remote_api/test_remote_waiters_answered_once.lua

--- ==============================================================================
--- MODULE: Remote Token Waiters, One Answer Each (macOS)
--- DESCRIPTION:
--- An entry change answers the callers waiting for a key or an access token. An
--- answer may itself cancel another caller, bring the awaited token, or ask for
--- a stop: each caller still hears at most one answer, a canceled one none, and
--- a canceled lease stays settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

--- Runs a callback over two callers waiting for one access token.
--- @param callback function Receives (world, waiters): waiters[i] = { lease,
---   answers, on_answer }; on_answer runs inside the answer.
local function two_exchange_waiters(callback)
	World.with(nil, function(world)
		World.add_exchange_provider(world)
		world.select(Cases.entry("a", "key", { provider = "exchange" }))
		local waiters = {}
		for index = 1, 2 do
			local waiter = { answers = {} }
			waiters[index] = waiter
			waiter.lease = world.remote.resolve_active_entry(function(ok, _, reason)
				waiter.answers[#waiter.answers + 1] = ok or reason
				if waiter.on_answer then waiter.on_answer() end
			end)
		end
		helpers.assert_eq(#world.requests, 1, "one exchange for both")
		callback(world, waiters)
	end)
end

helpers.describe("remote access token: waiters of a changed entry", function()
	helpers.it("a waiter canceled from its sibling's answer hears nothing", function()
		two_exchange_waiters(function(world, waiters)
			-- Whichever is answered first cancels the other
			waiters[1].on_answer = waiters[2].lease.cancel
			waiters[2].on_answer = waiters[1].lease.cancel
			world.remote.set_active_entry_id("")
			helpers.assert_eq(#waiters[1].answers + #waiters[2].answers, 1)
		end)
	end)

	helpers.it("each is answered once when the token arrives inside the first answer", function()
		two_exchange_waiters(function(world, waiters)
			local exchange = world.last()
			local function arrive() world.reply(exchange, 200, { access_token = "fresh", expires_in = 3600 }) end
			waiters[1].on_answer, waiters[2].on_answer = arrive, arrive
			world.remote.set_active_entry_id("")
			helpers.assert_eq({ #waiters[1].answers, #waiters[2].answers }, { 1, 1 })
		end)
	end)
end)

helpers.describe("remote key read: waiters of a changed entry", function()
	helpers.it("a waiter canceled from its sibling's answer hears nothing", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a", "keychain:a"))
			local second
			world.remote.resolve_active_entry(function() second.lease.cancel() end)
			second = Cases.resolve(world)
			world.remote.set_active_entry_id("")
			helpers.assert_eq(#second.answers, 0)
		end)
	end)

	helpers.it("no read starts after a stop asked from inside an answer", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a", "keychain:a"))
			local inner
			world.remote.resolve_active_entry(function()
				world.remote.stop_warmup()
				inner = Cases.resolve(world)
			end)
			world.remote.set_entries({ Cases.entry("a", "keychain:b") })
			Cases.assert_refused(inner, "resolver_quiesced")
			helpers.assert_eq(#world.reads, 1)
		end)
	end)

	helpers.it("a lease canceled beside its sibling stays settled whatever the read does", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a", "keychain:a"))
			local first = Cases.resolve(world)
			Cases.resolve(world)
			helpers.assert_eq(first.lease.cancel(), true)
			world.read_cancel = false
			helpers.assert_eq(world.remote.stop_warmup(), false)
			local cancels = world.reads[1].cancels
			helpers.assert_eq(first.lease.cancel(), true)
			helpers.assert_eq(world.reads[1].cancels, cancels, "the read is no longer its to cancel")
		end)
	end)
end)

return true
