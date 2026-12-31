--- tests/unit/metrics/engine/collector/test_restored_generated_rows.lua

--- ==============================================================================
--- MODULE: Generated Text in a Write Handed Back (Linux)
--- DESCRIPTION:
--- A refused write gives its rows back, before the keys typed meanwhile. Every
--- key must keep its own time through that, also behind text the driver typed: a
--- lost time ends the session too early and files the keys under a wrong hour.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Timings = require("core.timing.engine.timings")
local RowFormat = require("metrics.engine.journal.row_format")

local APP = "editor"
local SESSION_GAP_MS = Timings.ms("keystats", "session_gap_ms")

helpers.describe("a refused write keeps the time of the keys behind generated text", function()
	for label, generate in pairs({
		["an erased trigger"] = function(w) w.kl.record_synthetic_output(APP, "y", "clipboard", w.now, 1) end,
		["characters"] = function(w) w.kl.record_synthetic_output(APP, "yz", "clipboard", w.now, 0) end,
		["bytes that are no text"] = function(w) w.kl.record_synthetic_output(APP, "\255", "clipboard", w.now, 0) end,
	}) do
		World.it("starting with " .. label, function(w)
			-- Slow keys of one row and one session, over more than a session's gap
			local pause = math.floor(RowFormat.IDLE_CUT_MS * 0.9)
			local slow = math.ceil(SESSION_GAP_MS / pause) + 1
			w.type(APP, "k")
			w.kl.flush()
			generate(w)
			for _ = 1, slow do w.kl.on_keydown("a", w.advance(pause), APP) end
			w.mode = "refuse"
			w.on_start = function()
				w.on_start = nil
				w.type(APP, "b")
			end
			helpers.assert_eq(w.kl.flush(), false)
			w.mode = "commit"
			w.type(APP, "c")
			w.kl.flush()
			helpers.assert_eq(w.texts(), { "k", string.rep("a", slow) .. "bc" })
			w.kl.stop()
			local sessions = w.upserts("session")
			helpers.assert_eq(#sessions, 1, "no pause between two keys was long enough to end the session")
			helpers.assert_eq(sessions[1][1].longest_chars, slow + 3)
			local hours = {}
			for _, args in ipairs(w.upserts("hourly")) do
				hours[args[1].hour] = (hours[args[1].hour] or 0) + args[1].c
			end
			helpers.assert_eq(hours, { ["12"] = slow + 3 })
		end)
	end
end)
