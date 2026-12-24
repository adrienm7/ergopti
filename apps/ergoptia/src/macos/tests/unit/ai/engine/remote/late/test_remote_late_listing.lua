--- tests/unit/ai/engine/remote/late/test_remote_late_listing.lua

--- ==============================================================================
--- MODULE: Remote API Model Listing
--- DESCRIPTION:
--- The model selector lists what a provider serves. These tests pin the state
--- each entry shows while a listing runs, succeeds, is refused or superseded,
--- and what its caller receives.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")
local world_of = Fixture.active

local STORED = Fixture.KEYCHAIN_PREFIX .. "e1"

--- Asserts one callback call.
local function assert_done(calls, ok, detail)
	helpers.assert_eq(#calls, 1)
	helpers.assert_eq(calls[1][1], ok)
	helpers.assert_eq(calls[1][2], detail)
end

--- Asserts the failed state an entry shows.
local function assert_failed(w, reason)
	local state = w.api.listing_state("e1")
	helpers.assert_eq(state.state, "failed")
	helpers.assert_eq(state.reason, reason)
	helpers.assert_nil(w.api.listed_models("e1"))
end

helpers.describe("remote model listing", function()

	helpers.it("shows the entry pending, then its sorted models", function()
		local w = world_of()
		helpers.assert_nil(w.api.listing_state("e1"))
		helpers.assert_nil(w.api.listed_models("e1"))
		local calls, on_done = Fixture.recorder()
		helpers.assert_eq(w.api.list_active_models(on_done), true)
		helpers.assert_eq(w.api.listing_state("e1").state, "pending")
		helpers.assert_nil(w.api.listed_models("e1"))
		helpers.assert_eq(w.sent[1].client, "listing")
		helpers.assert_eq(w.sent[1].url, "https://api.openai.com/v1/models")
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer sk-one")
		w.sent[1].answer(Fixture.models_answer("b", "a"))
		helpers.assert_eq(#calls, 1)
		helpers.assert_eq(calls[1][1], true)
		helpers.assert_eq(table.concat(calls[1][2], ","), "a,b")
		helpers.assert_eq(w.api.listing_state("e1").state, "listed")
		helpers.assert_eq(table.concat(w.api.listed_models("e1"), ","), "a,b")
		w.assert_logged("info", "Remote model listing: 2 model(s) for provider openai.")
		w.sent[1].answer({ ok = false, status = 500 })
		helpers.assert_eq(w.api.listing_state("e1").state, "listed", "a second answer changes nothing")
		helpers.assert_eq(#calls, 1)
	end)

	helpers.it("requires a callback", function()
		local w = world_of()
		Fixture.assert_raises(function() w.api.list_active_models(nil) end, "api_remote.list_active_models requires on_done")
		helpers.assert_eq(#w.sent, 0)
	end)

	helpers.it("does not start during a pause or while its state is unreadable", function()
		for _, state in ipairs({ true, "unknown" }) do
			local w = world_of()
			w.paused = state
			local calls, on_done = Fixture.recorder()
			helpers.assert_eq(w.api.list_active_models(on_done), false)
			helpers.assert_eq(#calls, 0)
			helpers.assert_eq(#w.sent, 0)
			helpers.assert_nil(w.api.listing_state("e1"))
		end
	end)

	helpers.it("answers at once without an active entry", function()
		local w = Fixture.new()
		local calls, on_done = Fixture.recorder()
		helpers.assert_eq(w.api.list_active_models(on_done), true)
		assert_done(calls, false, "no_active_entry")
	end)

	helpers.it("answers at once for a resolution that failed or lost its entry", function()
		for _, case in ipairs({ { false, Fixture.entry() }, { true, nil } }) do
			local w = world_of()
			w.api.resolve_active_entry = function(callback)
				callback(case[1], case[2], "why")
				return { cancel = function() return true end }
			end
			local calls, on_done = Fixture.recorder()
			w.api.list_active_models(on_done)
			assert_done(calls, false, "no_active_entry")
			helpers.assert_eq(#w.sent, 0)
		end
	end)
end)

helpers.describe("remote model listing (part 2)", function()

	helpers.it("names a provider it cannot list", function()
		for _, fields in ipairs({ { provider = "backboard" }, { provider = "ghost" }, { base_url = "ftp://x.test" } }) do
			local w = world_of(Fixture.entry(fields))
			local calls, on_done = Fixture.recorder()
			w.api.list_active_models(on_done)
			assert_done(calls, false, "listing_unsupported")
			assert_failed(w, "unsupported")
			helpers.assert_eq(#w.sent, 0)
		end
	end)

	helpers.it("tells a refused listing from an unavailable one", function()
		for _, case in ipairs({
			{ response = { ok = false, status = 401 }, reason = "refused", status = "401" },
			{ response = { ok = false, status = 1 }, reason = "refused", status = "1" },
			{ response = { ok = false, status = 0 }, reason = "unavailable", status = "0" },
			{ response = { ok = false }, reason = "unavailable", status = "nil" },
			{ response = "no table", reason = "unavailable", status = "nil" },
			{ response = { ok = true, status = 200, body = "<html>" }, reason = "refused", status = "200" },
		}) do
			local w = world_of()
			local calls, on_done = Fixture.recorder()
			w.api.list_active_models(on_done)
			w.sent[1].answer(case.response)
			assert_done(calls, false, "listing_refused")
			assert_failed(w, case.reason)
			w.assert_logged("info", "Remote model listing unavailable (provider=openai, status=" .. case.status .. ", reason=")
		end
	end)

	helpers.it("names a listing the native decoder cannot read", function()
		for _, decode in ipairs({ function() error("decoder gone") end, function() return nil end }) do
			local w = world_of()
			local calls, on_done = Fixture.recorder()
			w.api.list_active_models(on_done)
			_G.hs.json.decode = decode
			w.sent[1].answer(Fixture.models_answer("a"))
			assert_done(calls, false, "listing_unreadable")
			assert_failed(w, "unreadable")
			w.assert_logged("warn", "Remote model listing could not be read: ")
		end
	end)

	helpers.it("shows the entry unavailable when the request is refused", function()
		local w = world_of()
		w.clients.listing.accept = false
		local calls, on_done = Fixture.recorder()
		helpers.assert_eq(w.api.list_active_models(on_done), true)
		assert_done(calls, false, "dispatch_refused")
		assert_failed(w, "unavailable")
	end)

	helpers.it("keeps the answer a refused dispatch already delivered", function()
		local w = world_of()
		w.clients.listing.accept = false
		w.clients.listing.reply = Fixture.models_answer("a")
		local calls, on_done = Fixture.recorder()
		w.api.list_active_models(on_done)
		helpers.assert_eq(#calls, 1)
		helpers.assert_eq(calls[1][1], true)
		helpers.assert_eq(w.api.listing_state("e1").state, "listed")
	end)

	helpers.it("answers false when the resolver returns no lease", function()
		local w = world_of()
		w.api.resolve_active_entry = function() return nil end
		helpers.assert_eq(w.api.list_active_models(function() end), false)
	end)
end)

helpers.describe("remote model listing: superseded", function()

	helpers.it("a newer listing ends the older one and its pending state", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		local first, on_first = Fixture.recorder()
		w.api.list_active_models(on_first)
		w.reads[1].finish(true, "sk-stored")
		helpers.assert_eq(w.api.listing_state("e1").state, "pending")
		-- The key of the second listing is asked again: the state must not stay
		-- pending for a request that is gone
		w.api.stop_warmup()
		local second, on_second = Fixture.recorder()
		w.api.list_active_models(on_second)
		assert_done(first, false, "superseded")
		helpers.assert_nil(w.api.listing_state("e1"))
		w.sent[1].answer(Fixture.models_answer("old"))
		helpers.assert_nil(w.api.listing_state("e1"), "the older answer is dropped")
		helpers.assert_eq(#first, 1)
		w.reads[2].finish(true, "sk-stored")
		w.sent[2].answer(Fixture.models_answer("new"))
		helpers.assert_eq(second[1][2][1], "new")
	end)

	helpers.it("a superseded listing sends nothing when its key arrives", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		w.api.list_active_models(function() end)
		w.api.list_active_models(function() end)
		w.reads[1].finish(true, "sk-stored")
		helpers.assert_eq(#w.sent, 1)
	end)

	helpers.it("yields to a listing its predecessor's callback started", function()
		local w = world_of()
		local inner
		w.api.list_active_models(function()
			if inner == nil then inner = w.api.list_active_models(function() end) end
		end)
		local outer, on_outer = Fixture.recorder()
		helpers.assert_eq(w.api.list_active_models(on_outer), false)
		helpers.assert_eq(inner, true)
		assert_done(outer, false, "superseded")
		helpers.assert_eq(#w.sent, 2, "the superseded listing sends no request")
	end)

	helpers.it("an identity change ends the listing and drops its late answer", function()
		local w = world_of()
		local calls, on_done = Fixture.recorder()
		w.api.list_active_models(on_done)
		w.api.set_entries({ Fixture.entry() })
		assert_done(calls, false, "stale_identity")
		w.sent[1].answer(Fixture.models_answer("a"))
		helpers.assert_eq(#calls, 1)
		helpers.assert_nil(w.api.listing_state("e1"))
	end)

	helpers.it("an identity change seen from its own callback already hides the old state", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		local calls, on_done = Fixture.recorder()
		w.api.list_active_models(on_done)
		local late = w.reads[1].finish
		w.api.set_active_entry_id("")
		assert_done(calls, false, "stale_identity")
		late(true, "sk-stored")
		helpers.assert_eq(#w.sent, 0)
		helpers.assert_eq(#calls, 1)
	end)
end)
