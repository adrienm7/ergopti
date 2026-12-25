--- tests/unit/ai/engine/remote_api/test_remote_access_exchange.lua

--- ==============================================================================
--- MODULE: Remote Access-Token Exchange (macOS)
--- DESCRIPTION:
--- Pins the exchange of a stored key for an access token as the remote backend
--- drives it: prepare_access for any provider, the wait of a resolution, its
--- end on refusal or on another identity, and the prewarm scheduled when the
--- entries or the active id change.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

local function entry(id, token, provider)
	return { id = id, provider = provider or "exchange", token = token or "key", model = "m" }
end

--- Runs a callback over a world holding an exchanging provider.
local function with_exchange(callback)
	World.with(nil, function(world)
		world.token_url = World.add_exchange_provider(world)
		callback(world)
	end)
end

--- Starts prepare_access and records its answers.
local function prepare(world, provider, key)
	local answers = {}
	world.remote.prepare_access(provider or "exchange", key or "key", function(ok, reason, token)
		answers[#answers + 1] = { ok = ok, reason = reason, token = token }
	end)
	return answers
end

--- Starts a resolution and records its answers.
local function resolve(world)
	local answers = {}
	local lease = world.remote.resolve_active_entry(function(ok, resolved, reason)
		answers[#answers + 1] = { ok = ok, reason = reason, token = resolved and resolved.token }
	end)
	return answers, lease
end

local GRANTED = { access_token = "access", expires_in = 3600 }




-- =========================================
-- =========================================
-- ======= 1/ prepare_access ===============
-- =========================================
-- =========================================

helpers.describe("remote access: prepare_access", function()
	helpers.it("hands the key itself to a provider without an exchange, known or not", function()
		with_exchange(function(world)
			helpers.assert_eq(prepare(world, "openai", "sk"), { { ok = true, token = "sk" } })
			helpers.assert_eq(prepare(world, "unknown", "sk"), { { ok = true, token = "sk" } })
			helpers.assert_eq(#world.requests, 0)
		end)
	end)

	helpers.it("exchanges once for concurrent callers, then answers from the slot until its margin", function()
		with_exchange(function(world)
			local first, second = prepare(world), prepare(world)
			helpers.assert_eq(#world.requests, 1)
			helpers.assert_eq(world.last().client, "access")
			helpers.assert_eq(world.last().url, world.token_url)
			helpers.assert_eq(#first + #second, 0)
			world.reply(world.last(), 200, GRANTED)
			helpers.assert_eq(first, { { ok = true, token = "access" } })
			helpers.assert_eq(second, first)
			world.now = world.now + 3000
			helpers.assert_eq(prepare(world), first)
			helpers.assert_eq(#world.requests, 1)
			world.now = world.now + 3000
			local expired = prepare(world)
			helpers.assert_eq(#expired, 0, "an expired token is never handed out")
			helpers.assert_eq(#world.requests, 2)
			helpers.assert_eq(prepare(world, "exchange", "other-key"), {}, "another key has its own token")
			helpers.assert_eq(#world.requests, 3)
		end)
	end)

	helpers.it("answers with a token granted before the request returned", function()
		with_exchange(function(world)
			world.clients.access.immediate = { ok = true, status = 200, body = world.encode(GRANTED) }
			helpers.assert_eq(prepare(world), { { ok = true, token = "access" } })
		end)
	end)

	helpers.it("answers a refusal at once during its pause and asks again after it", function()
		with_exchange(function(world)
			local first = prepare(world)
			world.reply(world.last(), 400, { error = "bad key" })
			helpers.assert_eq(#first, 1)
			helpers.assert_eq(first[1].ok, false)
			helpers.assert_nil(first[1].token)
			helpers.assert_type(first[1].reason, "string")
			world.now = world.now + 59
			helpers.assert_eq(prepare(world), first, "the same reason, at once")
			helpers.assert_eq(#world.requests, 1)
			world.now = world.now + 1
			local again = prepare(world)
			helpers.assert_eq(#world.requests, 2, "the pause is over")
			world.reply(world.last(), 200, GRANTED)
			helpers.assert_eq(again, { { ok = true, token = "access" } })
		end)
	end)
end)

helpers.describe("remote access: an exchange that cannot answer at once", function()
	helpers.it("runs each slice of a long exchange on its own zero-delay tick", function()
		with_exchange(function(world)
			local slices, armed = 0, {}
			require("ai.engine.api.token_exchange").drive = function(_, schedule)
				armed[#armed + 1] = schedule(function() slices = slices + 1 end)
				world.after_modes = { "refuse" }
				armed[#armed + 1] = schedule(function() slices = slices + 1 end)
			end
			prepare(world)
			helpers.assert_eq(armed, { true, false }, "a refused tick is told to the exchange")
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(world.timers[1].delay, 0)
			helpers.assert_eq(slices, 0, "never inside the caller's own tick")
			world.tick()
			helpers.assert_eq(slices, 1)
		end)
	end)

	helpers.it("never asks again once the transport state is unknown", function()
		with_exchange(function(world)
			world.clients.access.dispatch = "throw"
			local first = prepare(world)
			helpers.assert_eq(first, { { ok = false, reason = "the token exchange transport state is unknown" } })
			world.now = world.now + 100000
			helpers.assert_eq(prepare(world), first)
			helpers.assert_eq(#world.requests, 1)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Waiting Resolutions ==========
-- =========================================
-- =========================================

helpers.describe("remote access: a resolution waiting for its token", function()
	helpers.it("answers once with the token, then at once", function()
		with_exchange(function(world)
			world.select(entry("a"))
			local answers = resolve(world)
			helpers.assert_eq(#answers, 0)
			world.reply(world.last(), 200, GRANTED)
			helpers.assert_eq(answers, { { ok = true, token = "access" } })
			local again, lease = resolve(world)
			helpers.assert_eq(again, answers)
			helpers.assert_eq(lease.cancel(), true)
			helpers.assert_eq(#world.requests, 1)
			helpers.assert_eq(world.remote.get_active_entry().token, "key", "the stored entry keeps its key")
		end)
	end)

	helpers.it("ends on a refusal, then refuses at once during the pause", function()
		with_exchange(function(world)
			world.select(entry("a"))
			local answers = resolve(world)
			world.reply(world.last(), 400, {})
			helpers.assert_eq(answers, { { ok = false, reason = "access_token_unavailable" } })
			helpers.assert_eq(world.logged("warn", "API entry 'a' has no access token"), 1)
			local again, lease = resolve(world)
			helpers.assert_eq(again, answers)
			helpers.assert_eq(lease.cancel(), true)
			helpers.assert_eq(world.logged("warn", "API entry 'a' has no access token"), 2)
		end)
	end)

	helpers.it("ends at once when the transport state is unknown", function()
		with_exchange(function(world)
			world.select(entry("a"))
			world.clients.access.dispatch = "throw"
			helpers.assert_eq(resolve(world), { { ok = false, reason = "access_token_unavailable" } })
			helpers.assert_eq(resolve(world), { { ok = false, reason = "access_token_unavailable" } })
			helpers.assert_eq(#world.requests, 1)
		end)
	end)

	helpers.it("a cancelled wait never answers, and an identity change skips it", function()
		with_exchange(function(world)
			world.select(entry("a"))
			local cancelled, lease = resolve(world)
			local live = resolve(world)
			helpers.assert_eq(lease.cancel(), true)
			world.remote.set_active_entry_id("")
			helpers.assert_eq(live, { { ok = false, reason = "identity_changed" } })
			world.reply(world.last(), 200, GRANTED)
			helpers.assert_eq(#live, 1)
			helpers.assert_eq(#cancelled, 0)
		end)
	end)

	helpers.it("the lease of a Keychain read owns the wait that follows it", function()
		with_exchange(function(world)
			world.select(entry("a", "keychain:a"))
			local answers, lease = resolve(world)
			world.reads[1].done(true, "key")
			helpers.assert_eq(#world.requests, 1)
			helpers.assert_eq(lease.cancel(), true)
			world.reply(world.last(), 200, GRANTED)
			helpers.assert_eq(#answers, 0)
		end)
	end)

	helpers.it("a pause ends the wait silently and the token still serves the next request", function()
		with_exchange(function(world)
			world.select(entry("a"))
			local answers = resolve(world)
			helpers.assert_eq(world.remote.stop_warmup(), true)
			world.reply(world.last(), 200, GRANTED)
			helpers.assert_eq(#answers, 0)
			helpers.assert_eq(resolve(world), { { ok = true, token = "access" } })
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ Scheduled Prewarm ============
-- =========================================
-- =========================================

helpers.describe("remote access: the prewarm of a new identity", function()
	helpers.it("starts once on the next tick for the identity then active", function()
		with_exchange(function(world)
			world.remote.set_active_entry_id("a")
			helpers.assert_eq(#world.timers, 0, "no entry yet")
			world.remote.set_entries({ entry("a"), entry("b", "key-b") })
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(world.timers[1].delay, 0)
			world.remote.set_active_entry_id("b")
			helpers.assert_eq(#world.timers, 1, "one tick serves both changes")
			world.tick()
			helpers.assert_eq(#world.requests, 1)
			helpers.assert_eq(world.requests[1].body, "apikey=key-b")
			world.reply(world.last(), 200, GRANTED)
			helpers.assert_eq(world.logged("warn", ""), 0)
			world.remote.set_active_entry_id("a")
			helpers.assert_eq(#world.timers, 1, "the next change schedules again")
		end)
	end)

	helpers.it("does nothing when the identity left has no exchange", function()
		with_exchange(function(world)
			world.remote.set_entries({ entry("a"), entry("o", "keychain:o", "openai") })
			world.remote.set_active_entry_id("a")
			world.remote.set_active_entry_id("o")
			world.tick()
			helpers.assert_eq(#world.requests + #world.reads, 0)
			world.remote.set_active_entry_id("a")
			world.remote.set_active_entry_id("")
			world.tick()
			helpers.assert_eq(#world.requests, 0)
			world.remote.set_entries({ entry("x", "k", "unknown") })
			world.remote.set_active_entry_id("x")
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("warns of a refused exchange, not of a replaced identity", function()
		with_exchange(function(world)
			world.remote.set_entries({ entry("a") })
			world.remote.set_active_entry_id("a")
			world.tick()
			world.remote.set_entries({ entry("a", "key-2") })
			helpers.assert_eq(world.logged("warn", "prewarm"), 0, "identity_changed is expected")
			world.tick()
			world.reply(world.last(), 400, {})
			helpers.assert_eq(world.logged("warn",
				"Access-token prewarm of API entry 'a' did not complete: access_token_unavailable"), 1)
		end)
	end)

	helpers.it("ignores a key read that ends stale during the prewarm", function()
		with_exchange(function(world)
			local stored = entry("a", "keychain:a")
			world.remote.set_entries({ stored })
			world.remote.set_active_entry_id("a")
			world.tick()
			stored.token = "keychain:b"
			world.reads[1].done(true, "key")
			helpers.assert_eq(world.logged("warn", ""), 0)
		end)
	end)

	helpers.it("schedules again after a tick that could not be armed", function()
		with_exchange(function(world)
			world.after_modes = { "refuse" }
			world.remote.set_active_entry_id("a")
			world.remote.set_entries({ entry("a") })
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(world.logged("warn", "Access-token prewarm of API entry 'a' could not be scheduled"), 1)
			world.remote.set_entries({ entry("a") })
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(world.logged("warn", "could not be scheduled"), 1)
		end)
	end)
end)
