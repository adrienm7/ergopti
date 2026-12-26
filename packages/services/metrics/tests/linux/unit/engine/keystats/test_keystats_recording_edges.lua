--- tests/unit/metrics/engine/keystats/test_keystats_recording_edges.lua

--- ==============================================================================
--- MODULE: Keystats Recording Edges (Linux)
--- DESCRIPTION:
--- Smaller promises of the collector that a changed line would break silently:
--- the hour a key is filed under, the row the periodic write leaves open, what
--- a restart forgets, the custom password list and the health figures.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")
local Consent = require("tests.support.metrics.consent_fixture")

local APP = "editor"

helpers.describe("keystats files a key under the hour it was typed", function()
	local function hours(w)
		local found = {}
		for _, args in ipairs(w.upserts("hourly")) do
			local row = args[1]
			found[row.hour] = (found[row.hour] or 0) + row.c
		end
		return found
	end

	World.it("takes the hour of the key, not of the write, for typed and generated text", function(w)
		w.type(APP, "ab")
		w.advance(3 * 3600 * 1000)
		w.kl.record_synthetic_output(APP, "cd", "llm", w.now, 1)
		w.advance(3600 * 1000)
		w.kl.flush()
		helpers.assert_eq(hours(w)["12"], 2)
		local slots = {}
		for _, args in ipairs(w.upserts("hourly_min5")) do slots[#slots + 1] = args[1].slot end
		table.sort(slots)
		helpers.assert_eq(slots[1], "12:00")
		for _, slot in ipairs(slots) do helpers.assert_true(slot == "12:00" or slot == "15:00", slot) end
	end)
end)

helpers.describe("keystats keeps an open row through the periodic write", function()
	World.it("measures the idle time from the last key, not from the first", function(w)
		local RowFormat = require("metrics.engine.journal.row_format")
		local step = math.floor(RowFormat.IDLE_CUT_MS * 0.7)
		w.kl.on_keydown("a", w.advance(100), APP)
		w.kl.on_keydown("b", w.advance(step), APP)
		w.advance(step)
		w.kl.flush_periodic()
		helpers.assert_eq(#w.raw("typing"), 0, "the row's last key is recent")
		helpers.assert_eq(w.app_day(APP).chars, 2, "its counts are written all the same")
		w.kl.on_keydown("c", w.advance(10), APP)
		w.kl.flush()
		helpers.assert_eq(w.texts(), { "abc" })
	end)
end)

helpers.describe("keystats keys that type nothing", function()
	World.it("add neither speed nor a session keystroke", function(w)
		w.kl.record_marker(APP, "[ESC]", w.advance(100), 1)
		for _ = 1, 30 do w.kl.record_marker(APP, "[LEFT]", w.advance(100), 105) end
		helpers.assert_eq(w.kl.get_session_stats().keystrokes, 0)
		helpers.assert_eq(w.kl.get_live_stats(w.now).wpm, 0)
		helpers.assert_eq(w.kl.get_wpm(), 0)
	end)

	World.it("are recorded even without a time stamp", function(w)
		w.kl.on_keydown("a", nil, APP)
		w.kl.flush()
		helpers.assert_eq(w.texts(), { "a" })
		helpers.assert_eq(w.app_day(APP).chars, 1)
	end)

	World.it("keeps a single millisecond between two keys as typing time", function(w)
		w.kl.on_keydown("a", w.advance(100), APP)
		w.kl.on_keydown("b", w.advance(1), APP)
		helpers.assert_eq(w.kl.get_app_stats()[APP].typing_time_ms, 1)
	end)
end)

helpers.describe("keystats after a restart", function()
	World.it("starts from the stored choices, a consent given before included", function(w)
		local Preferences = require("tests.support.metrics.preferences_fixture")
		helpers.assert_eq(w.kl.is_enabled(), false, "nothing is recorded before consent")
		Preferences.with(function()
			helpers.assert_eq(w.kl.init(Home.options()), true)
			helpers.assert_eq(w.kl.is_enabled(), true)
		end, { initial = { ["metrics.enabled"] = true } })
	end, { consent = false })

	World.it("says it did not start when the preferences or the database refuse", function(w)
		local preferences = require("metrics.engine.preferences")
		local admit = preferences.admit
		preferences.admit = function() return false end
		local answer = w.kl.init(Home.options())
		preferences.admit = admit
		helpers.assert_eq(answer, false)
		local writer = require("metrics.engine.journal.sqlite_writer")
		local register = writer.register_device
		writer.register_device = function() return false end
		helpers.assert_eq(w.kl.init(Home.options()), false)
		writer.register_device = register
		helpers.assert_eq(w.kl.init(Home.options()), true)
	end)

	World.it("forgets the focused application of the previous run", function(w)
		w.kl.observe_hold_focus(APP)
		local token = w.kl.hold_accounting_token()
		helpers.assert_true(token ~= nil and token == w.kl.hold_accounting_token())
		w.kl.init(Home.options())
		Consent.enable(w.kl)
		helpers.assert_nil(w.kl.last_app())
		helpers.assert_true(w.kl.hold_accounting_token() ~= token, "a measurement begun before cannot be credited")
	end)

	World.it("dates the session export from the start, in milliseconds", function(w)
		local before = os.time() * 1000
		w.kl.init(Home.options())
		local export = w.kl.export_session()
		local after = os.time() * 1000
		helpers.assert_true(export.session_started_ms >= before and export.session_started_ms <= after,
			tostring(export.session_started_ms))
		helpers.assert_true(export.exported_at_ms >= before and export.exported_at_ms <= after)
	end)

	World.it("keeps every shared password manager beside two custom ones", function(w)
		w.kl.init(Home.options({ password_apps = { "First-Vault", "Second-Vault" } }))
		helpers.assert_true(w.kl.is_password_app("first-vault"))
		helpers.assert_true(w.kl.is_password_app("second-vault"))
		for _, identity in ipairs(require("apps.engine.secure_apps").linux_fragments()) do
			helpers.assert_true(w.kl.is_password_app(identity), identity)
		end
		for _, prompt in ipairs({ "gpg", "ssh-agent", "polkit", "sudo" }) do
			helpers.assert_true(w.kl.is_password_app(prompt), prompt)
		end
	end)
end)

helpers.describe("keystats health figures", function()
	World.it("counts each ingested key and each write once", function(w)
		local Perf = require("core.logger.engine.perf_counters")
		local before = Perf.snapshot()
		w.kl.on_keydown("a", w.advance(100), APP)
		w.kl.record_marker(APP, "[ESC]", w.advance(100), 1)
		w.kl.flush()
		local after = Perf.snapshot()
		helpers.assert_eq(after.counts["keystats.ingests"] - before.counts["keystats.ingests"], 2)
		helpers.assert_eq(after.counts["keystats.flushes"] - before.counts["keystats.flushes"], 1)
		helpers.assert_eq(after.spans["keystats.ingest"].n - before.spans["keystats.ingest"].n, 2)
		helpers.assert_eq(after.spans["keystats.flush"].n - before.spans["keystats.flush"].n, 1)
	end)
end)
