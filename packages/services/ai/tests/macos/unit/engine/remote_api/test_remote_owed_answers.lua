--- tests/unit/ai/engine/remote_api/test_remote_owed_answers.lua

--- ==============================================================================
--- MODULE: What The Remote Backend Still Owes (macOS)
--- DESCRIPTION:
--- A caller waiting for a key is answered even when its reading ends while the
--- callers of another reading are told the entry changed. A pause that lands while
--- a resumed warmup is being sent keeps that warmup to resume. A valid answer that
--- finds the backend ready already is no refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")
local world_of = Fixture.active

helpers.describe("remote key readings: two for one entry", function()
	helpers.it("answers each caller once when the entry changes", function()
		local w = world_of(Fixture.entry({ token = Fixture.KEYCHAIN_PREFIX .. "old" }))
		local entry = w.api.get_active_entry()
		local answers = { {}, {} }
		local function caller(index)
			w.api.resolve_active_entry(function(ok, _, reason)
				answers[index][#answers[index] + 1] = ok or reason
				-- The other reading ends inside this answer.
				w.reads[3 - index].finish(true, "clear")
			end)
		end
		caller(1)
		entry.token = Fixture.KEYCHAIN_PREFIX .. "new"
		caller(2)
		helpers.assert_eq(#w.reads, 2, "the edited key is read on its own")
		w.api.set_active_entry_id("")
		helpers.assert_eq(answers, { { "identity_changed" }, { "identity_changed" } })
	end)
end)

helpers.describe("remote warmup: a pause inside a resumed one", function()
	helpers.it("resumes it after that pause", function()
		local w = world_of()
		w.api.warmup("m")
		w.api.pause_warmup()
		w.clients.warmup.on_send = function()
			w.clients.warmup.on_send = nil
			w.paused, w.epoch = true, w.epoch + 1
			w.api.pause_warmup()
		end
		w.api.resume_warmup()
		helpers.assert_eq(#w.sent, 2)
		w.fire_timers()
		helpers.assert_eq(#w.sent, 2, "nothing is sent during the pause")
		w.paused, w.epoch = false, w.epoch + 1
		helpers.assert_eq(w.api.resume_warmup(), true)
		w.fire_timers()
		helpers.assert_eq(#w.sent, 3)
		w.sent[3].answer(Fixture.models_answer("a"))
		helpers.assert_eq(w.api.is_ready(), true)
	end)

	helpers.it("resumes nothing after a stop", function()
		local w = world_of()
		w.api.warmup("m")
		w.api.pause_warmup()
		w.clients.warmup.on_send = function()
			w.clients.warmup.on_send = nil
			w.api.stop_warmup()
		end
		w.api.resume_warmup()
		w.api.pause_warmup()
		w.api.resume_warmup()
		w.fire_timers()
		helpers.assert_eq(#w.sent, 2)
	end)
end)

helpers.describe("remote warmup: an answer that finds the backend ready", function()
	helpers.it("logs no refusal of a valid answer", function()
		local w = world_of()
		w.api.warmup("m")
		w.sent[1].answer(Fixture.models_answer("a"))
		helpers.assert_eq(w.api.is_ready(), true)
		local lines = #w.logs
		w.sent[1].answer(Fixture.models_answer("a"))
		helpers.assert_eq(w.api.is_ready(), true)
		helpers.assert_eq(#w.logs, lines)
	end)
end)
