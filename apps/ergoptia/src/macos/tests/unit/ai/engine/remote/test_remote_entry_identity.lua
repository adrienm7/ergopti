--- tests/unit/ai/engine/remote/test_remote_entry_identity.lua

--- ==============================================================================
--- MODULE: Remote Entry Identity And Keys (macOS)
--- DESCRIPTION:
--- Pins which stored entries the remote backend keeps, which one is active,
--- when an entry lacks its key, and everything a change of entry or of active
--- id cancels: the listing, the availability check, the warmup, the Keychain
--- reads and the native requests of the previous identity.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

local MODELS = '{"data":[{"id":"m1"}]}'

local function entry(id, token, changes)
	local made = { id = id, provider = "openai", token = token or "plain", model = "gpt-4o-mini" }
	for key, value in pairs(changes or {}) do made[key] = value end
	return made
end

--- A callback that records its arguments.
local function recorder()
	local calls = {}
	return function(...) calls[#calls + 1] = table.pack(...) end, calls
end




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




-- =========================================
-- =========================================
-- ======= 4/ Availability Verdicts ========
-- =========================================
-- =========================================

--- Starts an availability check and records its three outcomes.
local function check(world, with_cancelled)
	local verdicts = {}
	local accepted = world.remote.check_availability(nil,
		function(...) verdicts[#verdicts + 1] = { "available", ... } end,
		function(...) verdicts[#verdicts + 1] = { "missing", select("#", ...), ... } end,
		with_cancelled ~= false and function(...) verdicts[#verdicts + 1] = { "cancelled", ... } end or nil)
	return verdicts, accepted
end

helpers.describe("remote identity: availability verdicts", function()
	helpers.it("answers one verdict: available, refused with its status, or silent", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			local verdicts, accepted = check(world)
			helpers.assert_eq(accepted, true)
			world.reply(world.last(), 200, MODELS)
			world.reply(world.last(), 200, MODELS)
			helpers.assert_eq(verdicts, { { "available" } })
			verdicts = check(world)
			world.reply(world.last(), 401, "{}")
			helpers.assert_eq(verdicts, { { "missing", 2, false, 401 } })
			verdicts = check(world)
			world.last().done({ ok = false, status = 0, body = "" })
			helpers.assert_eq(verdicts, { { "missing", 2, true, 0 } })
			verdicts = check(world)
			world.last().done("no response table")
			helpers.assert_eq(verdicts, { { "missing", 2, false } })
			verdicts = check(world)
			world.last().done({ ok = false, status = "503" })
			helpers.assert_eq(verdicts, { { "missing", 2, false } }, "only a number is a status")
		end)
	end)

	helpers.it("ends as cancelled when superseded or when the identity changes", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			local first = check(world)
			local second = check(world)
			helpers.assert_eq(first, { { "cancelled", "superseded" } })
			world.reply(world.requests[1], 200, MODELS)
			helpers.assert_eq(#first, 1)
			world.remote.set_active_entry_id("")
			helpers.assert_eq(second, { { "cancelled", "identity_changed" } })
			world.reply(world.requests[2], 200, MODELS)
			helpers.assert_eq(#second, 1)
		end)
	end)

	helpers.it("needs no cancellation callback, and never calls the missing one instead", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			local verdicts = check(world, false)
			world.remote.set_active_entry_id("")
			helpers.assert_eq(verdicts, {})
			world.remote.set_active_entry_id("a")
			helpers.assert_eq(world.remote.check_availability(nil, nil, nil, nil), true)
			world.reply(world.last(), 200, MODELS)
			helpers.assert_eq(world.remote.check_availability(nil, nil, nil, nil), true)
			world.reply(world.last(), 500, "{}")
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("the identity that ended a check leaves the next check its own owner", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			local inner
			world.remote.check_availability(nil, function() end, function() end, function()
				if not inner then inner = check(world) end
			end)
			world.remote.set_active_entry_id("b")
			helpers.assert_type(inner, "table")
			helpers.assert_eq(#inner, 1, "a check started while the identity changes ends too")
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 5/ Script Pause State ===========
-- =========================================
-- =========================================

helpers.describe("remote identity: the script pause state admits or refuses work", function()
	--- Whether an availability check and a resolution are admitted right now.
	local function admitted(world)
		local done, calls = recorder()
		world.remote.resolve_active_entry(done)
		local _, accepted = check(world)
		helpers.assert_eq(calls[1][1], accepted, "both paths read the same state")
		if accepted == false then helpers.assert_eq(calls[1][3], "resolver_quiesced") end
		return accepted
	end

	helpers.it("runs without a script control, or with one that exposes no state", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			package.loaded["shortcuts.engine.script_control"] = nil
			helpers.assert_eq(admitted(world), true)
			package.loaded["shortcuts.engine.script_control"] = true
			helpers.assert_eq(admitted(world), true)
			package.loaded["shortcuts.engine.script_control"] = {}
			helpers.assert_eq(admitted(world), true)
			package.loaded["shortcuts.engine.script_control"] = { get_pause_epoch = function() return 3 end }
			helpers.assert_eq(admitted(world), true)
		end)
	end)

	helpers.it("refuses while paused and while the state cannot be read", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			helpers.assert_eq(admitted(world), true)
			for _, state in ipairs({ { paused = true, epoch = 0 }, { paused = "throw", epoch = 0 }, { paused = "yes", epoch = 0 },
				{ paused = false, epoch = "throw" }, { paused = false, epoch = "7" } }) do
				world.paused, world.epoch = state.paused, state.epoch
				local sent = #world.requests
				helpers.assert_eq(admitted(world), false, tostring(state.paused) .. "/" .. tostring(state.epoch))
				helpers.assert_eq(#world.requests, sent)
			end
			world.paused, world.epoch = false, 0
			helpers.assert_eq(admitted(world), true)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 6/ Uses And Retired Providers ===
-- =========================================
-- =========================================

helpers.describe("remote identity: uses and retired providers", function()
	helpers.it("answers the uses of one provider and lists those serving a use", function()
		World.with(nil, function(world)
			helpers.assert_eq(world.remote.provider_serves("openai", "vision"), true)
			helpers.assert_eq(world.remote.provider_serves("typesafe", "vision"), false)
			helpers.assert_eq(world.remote.provider_serves("unknown", "vision"), false)
			local ids = world.remote.provider_ids("system2")
			helpers.assert_eq(ids[1], world.remote.PROVIDER_ORDER[1])
			for _, id in ipairs(ids) do helpers.assert_true(id ~= "typesafe") end
		end)
	end)

	helpers.it("names each retired provider entry once, and another entry again", function()
		World.with(nil, function(world)
			local function warm(id, provider)
				world.remote.set_entries({ entry(id, "k", { provider = provider, model = "m" }) })
				world.remote.set_active_entry_id(id)
				helpers.assert_eq(world.remote.warmup("m"), false)
			end
			warm("a", "gone")
			world.remote.warmup("m")
			helpers.assert_eq(world.logged("warn", "API entry 'gone/m' names provider 'gone'"), 1)
			warm("b", "gone")
			helpers.assert_eq(world.logged("warn", "API entry 'gone/m' names provider 'gone'"), 2, "another entry")
			warm("a", "also_gone")
			helpers.assert_eq(world.logged("warn", "API entry 'also_gone/m' names provider 'also_gone'"), 1)
		end)
	end)
end)
