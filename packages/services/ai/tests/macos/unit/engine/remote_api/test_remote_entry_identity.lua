--- tests/unit/ai/engine/remote_api/test_remote_entry_identity.lua

--- ==============================================================================
--- MODULE: Remote Entry Identity And Keys (macOS)
--- DESCRIPTION:
--- Pins which stored entries the remote backend keeps, which one is active,
--- when an entry lacks its key, and everything a change of entry or of active
--- id cancels: the listing, the warmup, the Keychain reads and the native
--- requests of the previous identity.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local entry, recorder = Cases.entry, Cases.recorder

local MODELS = '{"data":[{"id":"m1"}]}'




-- =========================================
-- =========================================
-- ======= 1/ Entries And Active Id ========
-- =========================================
-- =========================================

helpers.describe("remote identity: entries and active id", function()
	helpers.it("keeps the table entries in order and drops the rest", function()
		World.with(nil, function(world)
			local a, b = entry("a"), entry("b")
			world.remote.set_entries({ a, "text", b })
			local kept = world.remote.get_entries()
			helpers.assert_eq(#kept, 2)
			helpers.assert_true(rawequal(kept[1], a) and rawequal(kept[2], b))
			local generation = world.remote.get_identity_generation()
			world.remote.set_entries("text")
			helpers.assert_true(rawequal(world.remote.get_entries(), kept), "a scalar changes nothing")
			helpers.assert_eq(world.remote.get_identity_generation(), generation)
			world.remote.set_entries({})
			helpers.assert_eq(world.remote.get_entries(), {})
			helpers.assert_eq(world.remote.get_identity_generation(), generation + 1)
		end)
	end)

	helpers.it("finds the active entry by its exact id only", function()
		World.with(nil, function(world)
			local remote, a, b = world.remote, entry("a"), entry("b")
			helpers.assert_eq(remote.get_active_entry_id(), "", "no entry is active at start")
			helpers.assert_nil(remote.get_active_entry())
			remote.set_entries({ a, b, entry("") })
			helpers.assert_nil(remote.get_active_entry(), "an empty id is No Model, even for an entry stored without id")
			remote.set_active_entry_id("b")
			helpers.assert_true(rawequal(remote.get_active_entry(), b))
			helpers.assert_eq(remote.get_active_entry_id(), "b")
			remote.set_active_entry_id("unknown")
			helpers.assert_nil(remote.get_active_entry())
			remote.set_active_entry_id("a")
			remote.set_active_entry_id(12)
			helpers.assert_eq(remote.get_active_entry_id(), "a", "a non-string id is ignored")
			remote.set_entries({})
			helpers.assert_nil(remote.get_active_entry())
		end)
	end)
end)

helpers.describe("remote identity: what a new identity leaves behind", function()
	helpers.it("starts a new identity on a new id, not on the same one", function()
		World.with(nil, function(world)
			world.remote.set_entries({ entry("a") })
			local generation = world.remote.get_identity_generation()
			world.remote.set_active_entry_id("a")
			helpers.assert_eq(world.remote.get_identity_generation(), generation + 1)
			world.remote.set_active_entry_id("a")
			helpers.assert_eq(world.remote.get_identity_generation(), generation + 1)
		end)
	end)

	helpers.it("starts with no readiness, no identity and nothing to clean up or resume", function()
		World.with(nil, function(world)
			local remote = world.remote
			helpers.assert_eq(remote.is_ready(), false)
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(remote.get_identity_generation(), 0)
			helpers.assert_eq(remote.stop_warmup(), true)
			helpers.assert_eq(world.logged("debug", "Remote warmup stopped (generation 1)"), 1)
		end)
		World.with(nil, function(world)
			local warmups = 0
			world.remote.warmup = function() warmups = warmups + 1; return true end
			world.remote.pause_warmup()
			helpers.assert_eq(world.remote.resume_warmup(), true)
			helpers.assert_eq(warmups, 0, "no warmup was running")
			helpers.assert_eq(world.clients.check.cancels, 1)
		end)
		World.with(nil, function(world)
			local warmups = 0
			world.remote.warmup = function() warmups = warmups + 1; return true end
			world.clients.warmup.active = true
			world.remote.pause_warmup()
			world.remote.resume_warmup()
			helpers.assert_eq(warmups, 1, "a native request still running is a warmup to resume")
		end)
		World.with(nil, function(world)
			world.remote.check_availability(nil, nil, nil, nil)
			helpers.assert_eq(world.clients.check.cancels, 0)
		end)
	end)

	helpers.it("a new identity owes no resume for the request the old one left running", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			world.remote.warmup("m")
			world.clients.warmup.active = true
			world.remote.set_entries({ entry("a") })
			local before = #world.requests
			world.remote.pause_warmup()
			world.remote.resume_warmup()
			helpers.assert_eq(#world.requests, before)
		end)
	end)
end)

helpers.describe("remote identity: the work of the old identity", function()
	helpers.it("a new identity cancels each owned client once and reports a refusal by name", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			world.clients.check.cancel_result = false
			world.clients.listing.cancel_result = "throw"
			world.remote.set_active_entry_id("")
			for _, name in ipairs({ "infer", "check", "listing", "warmup" }) do
				helpers.assert_eq(world.clients[name].cancels, 1, name)
			end
			for _, name in ipairs({ "vision", "probe", "access" }) do
				helpers.assert_eq(world.clients[name].cancels, 0, name .. " belongs to no entry identity")
			end
			helpers.assert_eq(world.logged("error", "Remote availability cancellation failed during identity change: false"), 1)
			helpers.assert_eq(world.logged("error", "Remote listing cancellation failed during identity change:"), 1)
			helpers.assert_eq(world.logged("error", ""), 2, "a settled cancellation is no error")
		end)
	end)

	helpers.it("a new identity forgets the readiness and the late answers of the old one", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			helpers.assert_eq(world.remote.warmup("m"), true)
			world.reply(world.last(), 200, MODELS)
			helpers.assert_eq(world.remote.is_ready(), true)
			world.remote.set_active_entry_id("")
			helpers.assert_eq(world.remote.is_ready(), false)
			world.remote.set_active_entry_id("a")
			helpers.assert_eq(world.remote.is_ready(), false, "coming back needs a new probe")
			world.remote.warmup("m")
			local late = world.last()
			world.remote.set_entries({ entry("a") })
			world.reply(late, 200, MODELS)
			helpers.assert_eq(world.remote.is_ready(), false)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Missing Keys =================
-- =========================================
-- =========================================

helpers.describe("remote identity: missing keys", function()
	helpers.it("asks a key of every provider but a local server or a loopback endpoint", function()
		World.with(nil, function(world)
			local missing = world.remote.entry_key_missing
			helpers.assert_eq(missing(nil), true)
			helpers.assert_eq(missing("text"), true)
			helpers.assert_eq(missing(entry("a", "")), true)
			helpers.assert_eq(missing(entry("a", "key")), false)
			helpers.assert_eq(missing(entry("a", "", { provider = "lmstudio" })), false)
			helpers.assert_eq(missing(entry("a", "", { base_url = "http://127.0.0.1:9000/v1" })), false)
			helpers.assert_eq(missing(entry("a", "", { base_url = "http://remote.example/v1" })), true)
		end)
	end)

	helpers.it("remembers a key the Keychain no longer holds until its reference changes", function()
		World.with(nil, function(world)
			local remote, stored = world.remote, entry("a", "keychain:gone")
			world.select(stored)
			helpers.assert_eq(remote.entry_key_absent(stored), false)
			local done, calls = recorder()
			remote.resolve_active_entry(done)
			world.reads[1].done(false, nil, "absent")
			helpers.assert_eq({ calls[1][1], calls[1][2], calls[1][3] }, { false, nil, "absent" })
			helpers.assert_eq(remote.entry_key_absent(stored), true)
			helpers.assert_eq(remote.entry_key_missing(stored), true)
			helpers.assert_eq(remote.entry_key_absent(entry("b", "keychain:other")), false)
			helpers.assert_eq(remote.entry_key_absent(nil), false)
			helpers.assert_eq(remote.entry_key_absent({ token = 4 }), false)
			helpers.assert_eq(world.logged("warn", "Keychain key is absent"), 1)

			remote.resolve_active_entry(done)
			helpers.assert_eq(calls[2][3], "missing_token")
			helpers.assert_eq(#world.reads, 1, "an absent key is not read again")

			remote.set_entries({ stored, entry("b") })
			helpers.assert_eq(remote.entry_key_absent(stored), true, "still named by an entry")
			remote.set_entries({ entry("b"), { id = "c", token = 5 } })
			helpers.assert_eq(remote.entry_key_absent(stored), false, "no entry names it any more")
		end)
	end)

	helpers.it("another read failure does not mark the key absent", function()
		World.with(nil, function(world)
			local stored = entry("a", "keychain:locked")
			world.select(stored)
			local done, calls = recorder()
			world.remote.resolve_active_entry(done)
			world.reads[1].done(false, nil, "locked")
			helpers.assert_eq(calls[1][3], "locked")
			helpers.assert_eq(world.remote.entry_key_absent(stored), false)
			helpers.assert_eq(world.logged("warn", "absent"), 0)
		end)
	end)

	helpers.it("a key read absent in two siblings is reported once", function()
		World.with(nil, function(world)
			world.remote.set_entries({ entry("a", "keychain:same"), entry("b", "keychain:same") })
			world.remote.set_active_entry_id("a")
			local done = recorder()
			world.remote.resolve_active_entry(done)
			world.reads[1].done(false, nil, "absent")
			helpers.assert_eq(world.remote.entry_key_absent(entry("b", "keychain:same")), true)
			helpers.assert_eq(world.logged("warn", "Keychain key is absent"), 1)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ Listing Ownership ============
-- =========================================
-- =========================================

helpers.describe("remote identity: the model listing of a replaced identity", function()
	for _, change in ipairs({ "set_entries", "set_active_entry_id" }) do
		helpers.it(change .. " ends the listing as stale once, after the new identity is in place", function()
			World.with(nil, function(world)
				local remote = world.remote
				world.select(entry("a"))
				local seen = {}
				helpers.assert_eq(remote.list_active_models(function(ok, detail)
					seen[#seen + 1] = { ok, detail, remote.get_active_entry_id(), #remote.get_entries() }
				end), true)
				helpers.assert_eq(remote.listing_state("a").state, "pending")
				local request = world.last()
				if change == "set_entries" then remote.set_entries({ entry("a"), entry("b") })
				else remote.set_active_entry_id("b") end
				helpers.assert_eq(seen, { { false, "stale_identity", change == "set_entries" and "a" or "b",
					change == "set_entries" and 2 or 1 } })
				helpers.assert_nil(remote.listing_state("a"))
				world.reply(request, 200, MODELS)
				helpers.assert_eq(#seen, 1, "the late answer is ignored")
				helpers.assert_nil(remote.listing_state("a"))
				helpers.assert_eq(remote.list_active_models(function() end), true, "the next listing is free to start")
			end)
		end)
	end

	helpers.it("a finished listing is not reported again by the next identity", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			local done, calls = recorder()
			world.remote.list_active_models(done)
			world.reply(world.last(), 200, MODELS)
			helpers.assert_eq({ calls[1][1], calls[1][2] }, { true, { "m1" } })
			helpers.assert_eq(world.remote.listed_models("a"), { "m1" })
			world.remote.set_active_entry_id("")
			helpers.assert_eq(#calls, 1)
			helpers.assert_nil(world.remote.listed_models("a"), "a listing belongs to its identity")
		end)
	end)

	helpers.it("a listing started while its identity ends does not claim the old one", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			local old, old_calls = recorder()
			world.remote.list_active_models(old)
			world.remote.check_availability(nil, nil, nil, function() world.remote.list_active_models(function() end) end)
			world.remote.set_active_entry_id("b")
			helpers.assert_eq(#old_calls, 1)
			helpers.assert_eq(old_calls[1][2], "stale_identity")
		end)
	end)
end)

helpers.describe("remote identity: listing callbacks", function()
	helpers.it("names the callback that raised", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			world.remote.list_active_models(function() error("caller") end)
			world.reply(world.last(), 200, MODELS)
			helpers.assert_eq(world.logged("error", "Callback 'Remote model listing' raised"), 1)
			local function check() world.remote.check_availability(nil, error, error, error) end
			check()
			world.reply(world.last(), 200, MODELS)
			helpers.assert_eq(world.logged("error", "Callback 'on_available' raised"), 1)
			check()
			world.reply(world.last(), 500, "{}")
			helpers.assert_eq(world.logged("error", "Callback 'on_missing' raised"), 1)
			check()
			world.remote.set_active_entry_id("")
			helpers.assert_eq(world.logged("error", "Callback 'on_cancelled' raised"), 1)
		end)
	end)

	helpers.it("a second listing supersedes the first, whose answer is then ignored", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			local first, first_calls = recorder()
			local second, second_calls = recorder()
			world.remote.list_active_models(first)
			world.remote.list_active_models(second)
			helpers.assert_eq({ first_calls[1][1], first_calls[1][2] }, { false, "superseded" })
			world.reply(world.requests[1], 200, MODELS)
			helpers.assert_eq(#first_calls, 1)
			helpers.assert_eq(#second_calls, 0)
			world.reply(world.requests[2], 200, MODELS)
			helpers.assert_eq(second_calls[1][1], true)
		end)
	end)
end)
