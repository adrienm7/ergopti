--- tests/unit/ai/engine/remote/late/test_remote_late_availability.lua

--- ==============================================================================
--- MODULE: Remote API Availability Check
--- DESCRIPTION:
--- The menu's health dot reads this check. These tests pin which verdict each
--- answer gives, what a caller hears when it lost the check, and which
--- refusals never reach the network.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")
local world_of = Fixture.active

local STORED = Fixture.KEYCHAIN_PREFIX .. "e1"

--- Starts one check and records its three outcomes.
--- @return table outcome { started, available, missing, cancelled }
local function check(w)
	local outcome = {}
	local on_available, on_missing, on_cancelled
	outcome.available, on_available = Fixture.recorder()
	outcome.missing, on_missing = Fixture.recorder()
	outcome.cancelled, on_cancelled = Fixture.recorder()
	outcome.started = w.api.check_availability("ignored", on_available, on_missing, on_cancelled)
	return outcome
end

local function assert_counts(outcome, available, missing, cancelled)
	helpers.assert_eq(#outcome.available, available, "available")
	helpers.assert_eq(#outcome.missing, missing, "missing")
	helpers.assert_eq(#outcome.cancelled, cancelled, "cancelled")
end

helpers.describe("remote availability: verdicts", function()

	helpers.it("is available on a models list", function()
		local w = world_of()
		local outcome = check(w)
		helpers.assert_eq(outcome.started, true)
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(w.sent[1].client, "check")
		helpers.assert_eq(w.sent[1].url, "https://api.openai.com/v1/models")
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer sk-one")
		assert_counts(outcome, 0, 0, 0)
		w.sent[1].answer(Fixture.models_answer("a"))
		assert_counts(outcome, 1, 0, 0)
		w.sent[1].answer({ ok = false, status = 500 })
		assert_counts(outcome, 1, 0, 0)
		helpers.assert_eq(w.logged("warn", ""), 0, "an answered check hears nothing more")
	end)

	helpers.it("tells an unreachable endpoint from one that refused", function()
		for _, case in ipairs({
			{ response = { ok = false, status = 0 }, unreachable = true, status = 0, line = "answered HTTP 0." },
			{ response = { ok = false, status = 401 }, unreachable = false, status = 401, line = "answered HTTP 401." },
			{ response = "no table", unreachable = false, status = nil, line = "answered HTTP nil." },
		}) do
			local w = world_of()
			local outcome = check(w)
			w.sent[1].answer(case.response)
			assert_counts(outcome, 0, 1, 0)
			helpers.assert_eq(outcome.missing[1][1], case.unreachable)
			helpers.assert_eq(outcome.missing[1][2], case.status)
			w.assert_logged("warn", "Availability check failed: provider 'openai' " .. case.line)
		end
	end)

	helpers.it("refuses a 200 that is no models list, and names why", function()
		local w = world_of()
		local outcome = check(w)
		w.sent[1].answer({ ok = true, status = 200, body = "<html>" })
		assert_counts(outcome, 0, 1, 0)
		helpers.assert_eq(outcome.missing[1][1], false)
		helpers.assert_eq(outcome.missing[1][2], 200)
		w.assert_logged("warn", "Remote availability check received an invalid models response (provider=openai, status=200")
		helpers.assert_eq(w.logged("warn", "Availability check failed"), 0)
	end)

	helpers.it("asks Backboard for an assistant instead, and reads its refusal", function()
		local w = world_of(Fixture.entry({ provider = "backboard", model = "openai/x" }))
		local outcome = check(w)
		helpers.assert_eq(w.sent[1].url, "https://app.backboard.io/api/assistants")
		w.sent[1].answer({ ok = false, status = 401 })
		assert_counts(outcome, 0, 1, 0)
		helpers.assert_eq(outcome.missing[1][1], false)
		helpers.assert_eq(outcome.missing[1][2], 401)
		-- No answer at all: nothing was sent, so the endpoint reads unreachable
		require("core.fs.adapters.json_codec").encode = function() return nil, "bad value" end
		outcome = check(w)
		assert_counts(outcome, 0, 1, 0)
		helpers.assert_eq(outcome.missing[1][1], true)
		helpers.assert_eq(outcome.missing[1][2], 0)
		w.assert_logged("warn", "Availability check failed: provider 'backboard' answered HTTP 0.")
	end)
end)

helpers.describe("remote availability: verdicts (part 2)", function()

	helpers.it("reports each refusal before the network", function()
		for _, case in ipairs({
			{ entry = { token = "" }, unreachable = true, level = "warn", line = "active API entry could not be resolved" },
			{ entry = { provider = "ghost" }, unreachable = true, level = "warn", line = "names provider 'ghost'" },
			{ entry = { base_url = "ftp://x.test" }, unreachable = true, level = "error",
				line = "Remote availability check refused invalid endpoint" },
			{ entry = { provider = "typesafe" }, unreachable = false, level = "warn", line = "serves the agent's System 1 only" },
		}) do
			local w = world_of(Fixture.entry(case.entry))
			local outcome = check(w)
			helpers.assert_eq(outcome.started, false, case.line)
			assert_counts(outcome, 0, 1, 0)
			helpers.assert_eq(outcome.missing[1][1], case.unreachable, case.line)
			w.assert_logged(case.level, case.line)
			helpers.assert_eq(w.logged("error", ""), case.level == "error" and 1 or 0, "nothing follows the refusal")
			helpers.assert_eq(#w.sent, 0)
		end
	end)
end)

--- Starts a check from the cancellation of an older one, which a third check
--- then supersedes without having seen it.
local function reentrant(w)
	local inner
	w.api.check_availability(nil, nil, nil, function() inner = inner or check(w) end)
	local outer = check(w)
	return inner, outer
end

helpers.describe("remote availability: lost checks", function()

	helpers.it("does not start during a pause or while its state is unreadable", function()
		for _, state in ipairs({ true, "unknown" }) do
			local w = world_of()
			w.paused = state
			local outcome = check(w)
			helpers.assert_eq(outcome.started, false)
			assert_counts(outcome, 0, 0, 0)
			helpers.assert_eq(#w.sent, 0)
		end
	end)

	helpers.it("a newer check supersedes the older one", function()
		local w = world_of()
		local first, second = check(w), nil
		second = check(w)
		assert_counts(first, 0, 0, 1)
		helpers.assert_eq(first.cancelled[1][1], "superseded")
		w.sent[1].answer(Fixture.models_answer("a"))
		assert_counts(first, 0, 0, 1)
		w.sent[2].answer(Fixture.models_answer("a"))
		assert_counts(second, 1, 0, 0)
	end)

	helpers.it("a superseded check sends nothing when its key arrives", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		local first = check(w)
		check(w)
		helpers.assert_eq(#w.reads, 1, "both checks share one Keychain read")
		w.reads[1].finish(true, "sk-stored")
		helpers.assert_eq(#w.sent, 1, "only the newest check reaches the network")
		assert_counts(first, 0, 0, 1)
	end)

	helpers.it("a check started from a cancellation is superseded before its request", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		local inner, outer = reentrant(w)
		w.reads[1].finish(true, "sk-stored")
		assert_counts(inner, 0, 0, 1)
		helpers.assert_eq(inner.cancelled[1][1], "superseded")
		helpers.assert_eq(#w.sent, 1)
		w.sent[1].answer(Fixture.models_answer("a"))
		assert_counts(outer, 1, 0, 0)
	end)

	helpers.it("a check started from a cancellation gives no verdict after its request", function()
		local w = world_of()
		local inner, outer = reentrant(w)
		helpers.assert_eq(#w.sent, 3)
		w.sent[2].answer(Fixture.models_answer("a"))
		assert_counts(inner, 0, 0, 1)
		helpers.assert_eq(inner.cancelled[1][1], "stale_identity")
		w.sent[3].answer(Fixture.models_answer("a"))
		assert_counts(outer, 1, 0, 0)
	end)
end)

helpers.describe("remote availability: lost checks (part 2)", function()

	helpers.it("gives no verdict when the script paused, its state broke or the entry was swapped", function()
		for _, change in ipairs({
			function(w) w.paused = true end,
			function(w) w.paused = "unknown" end,
			function(w) w.api.get_entries()[1] = Fixture.entry({ token = "sk-other" }) end,
		}) do
			local w = world_of()
			local outcome = check(w)
			change(w)
			w.sent[1].answer(Fixture.models_answer("a"))
			assert_counts(outcome, 0, 0, 1)
			helpers.assert_eq(outcome.cancelled[1][1], "stale_identity")
			helpers.assert_eq(w.logged("warn", ""), 0)

			local failed = world_of()
			outcome = check(failed)
			change(failed)
			failed.sent[1].answer({ ok = false, status = 500 })
			assert_counts(outcome, 0, 0, 1)
			helpers.assert_eq(failed.logged("warn", ""), 0, "a lost check names no failure")
		end
	end)

	helpers.it("a request the HTTP client refuses is a cancellation, not a verdict", function()
		for _, case in ipairs({ { accept = false, line = "failed: false." }, { raise = "socket gone", line = "failed: socket gone" } }) do
			local w = world_of()
			w.clients.check.accept, w.clients.check.raise = case.accept, case.raise
			local outcome = check(w)
			helpers.assert_eq(outcome.started, false)
			assert_counts(outcome, 0, 0, 1)
			helpers.assert_eq(outcome.cancelled[1][1], "dispatch_refused")
			helpers.assert_eq(w.logged("error", "Remote availability GET acquisition " .. case.line), 1)
		end
	end)

	helpers.it("refuses a resolution that failed, lost its entry or gave no key", function()
		for _, case in ipairs({
			{ resolved = false, entry = Fixture.entry(), line = "active API entry could not be resolved" },
			{ resolved = true, entry = nil, line = "active API entry could not be resolved" },
			{ resolved = true, entry = Fixture.entry({ token = "" }), line = "provider 'openai' needs a key for this endpoint." },
		}) do
			local w = world_of()
			w.api.resolve_active_entry = function(callback)
				callback(case.resolved, case.entry, "why")
				return { cancel = function() return true end }
			end
			local outcome = check(w)
			helpers.assert_eq(outcome.started, false)
			assert_counts(outcome, 0, 1, 0)
			helpers.assert_eq(outcome.missing[1][1], true)
			helpers.assert_eq(#w.sent, 0)
			w.assert_logged("warn", case.line)
		end
	end)

	helpers.it("refuses a resolver that returns no lease", function()
		for _, lease in ipairs({ "text", {} }) do
			local w = world_of()
			w.api.resolve_active_entry = function() return lease end
			local outcome = check(w)
			helpers.assert_eq(outcome.started, false)
			assert_counts(outcome, 0, 0, 1)
			helpers.assert_eq(outcome.cancelled[1][1], "resolver_lease_missing")
		end
	end)
end)
