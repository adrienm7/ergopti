--- tests/unit/metrics/engine/capture_engine/test_stored_keys.lua

--- ==============================================================================
--- MODULE: Stored Keystroke Tests
--- DESCRIPTION:
--- What each physical key leaves in the typing row: its token, its delay, the
--- text kept beside it, and the keys that leave nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

helpers.describe("capture: typed characters", function()
	World.it("stores a character with its delay, key code and text", function(w)
		helpers.assert_eq(w.key(3, "a"), false, "the key still reaches the application")
		w.wait(40.7)
		w.key(4, "é")
		helpers.assert_eq(w.tokens(), { "a", "é" })
		helpers.assert_eq(w.state.buffer_events[1][2], 0, "nothing was typed before")
		helpers.assert_eq(w.state.buffer_events[2][2], 40, "whole milliseconds since the last key")
		helpers.assert_eq(w.state.buffer_events[1][3], { kc = 3 })
		helpers.assert_eq(w.state.buffer_text, "aé")
		helpers.assert_eq(w.state.rich_chunks, { { type = "text", text = "a" }, { type = "text", text = "é" } })
	end)

	World.it("splits a multi-character key, the delay on the first only", function(w)
		w.type("a")
		w.wait(25)
		w.key(0, " ?!")
		helpers.assert_eq(w.tokens(), { "a", " ", "?", "!" })
		helpers.assert_eq({ w.state.buffer_events[2][2], w.state.buffer_events[3][2],
			w.state.buffer_events[4][2] }, { 25, 0, 0 })
		helpers.assert_eq(w.state.buffer_text, "a ?!")
		helpers.assert_eq(w.state.rich_chunks[4], { type = "text", text = "!" })
	end)

	World.it("stores nothing for a dead key and keeps the delay baseline", function(w)
		w.type("a")
		w.wait(30)
		w.key(10, "")
		w.key(10, nil)
		w.wait(20)
		w.type("b")
		helpers.assert_eq(w.tokens(), { "a", "b" })
		helpers.assert_eq(w.state.buffer_events[2][2], 50)
	end)

	World.it("ignores the reserved signal keys", function(w)
		for _, code in ipairs({ 80, 90, 110 }) do w.key(code, "x") end
		helpers.assert_eq(w.stored(), {})
		helpers.assert_eq(#w.shortcuts, 0)
	end)

	World.it("ignores a key release", function(w)
		w.send(w.hs.eventtap.event.types.keyUp, 0, "a")
		helpers.assert_eq(w.stored(), {})
	end)
end)

helpers.describe("capture: editing and navigation keys", function()
	World.it("removes the last character on Backspace and keeps it as a correction", function(w)
		w.type("a")
		w.type("é")
		w.key(51, "\8")
		helpers.assert_eq(w.tokens(), { "a", "é", "[BS]" })
		helpers.assert_eq(w.state.buffer_text, "a")
		helpers.assert_eq(w.state.rich_chunks[3], { type = "correction", text = "é" })
	end)

	World.it("records a Backspace on an empty text without a correction", function(w)
		w.key(51, "\8")
		helpers.assert_eq(w.tokens(), { "[BS]" })
		helpers.assert_eq(w.state.rich_chunks, {})
		helpers.assert_eq(w.state.buffer_text, "")
	end)

	World.it("names Tab, Escape and Caps Lock", function(w)
		w.key(48, "\9")
		w.key(53, "\27")
		w.key(57, nil)
		helpers.assert_eq(w.stored(), { "[TAB]", "[ESC]", "[CAPS]" })
		helpers.assert_eq(w.state.buffer_text, "")
	end)

	World.it("names Enter and keeps the line break in the text", function(w)
		w.type("a")
		w.key(36, "\13")
		helpers.assert_eq(w.stored(), { "a", "[ENTER]" })
		local row = w.rows[1] or { text = w.state.buffer_text, chunks = w.state.rich_chunks }
		helpers.assert_eq(row.text, "a\n")
		helpers.assert_eq(row.chunks[2], { type = "text", text = "\n" })
	end)

	World.it("names every function and navigation key, which have no character", function(w)
		local expected = { [122] = "[F1]", [120] = "[F2]", [99] = "[F3]", [118] = "[F4]", [96] = "[F5]",
			[97] = "[F6]", [98] = "[F7]", [100] = "[F8]", [101] = "[F9]", [109] = "[F10]", [103] = "[F11]",
			[111] = "[F12]", [79] = "[F18]", [123] = "[LEFT]", [124] = "[RIGHT]", [125] = "[DOWN]",
			[126] = "[UP]", [117] = "[DELETE]", [115] = "[HOME]", [119] = "[END]", [116] = "[PAGEUP]",
			[121] = "[PAGEDOWN]" }
		for code, token in pairs(expected) do
			local before = #w.stored()
			w.key(code, nil, { fn = true })
			helpers.assert_eq(w.stored()[before + 1], token)
		end
		helpers.assert_eq(#w.shortcuts, 0, "none of them is a shortcut")
	end)

	World.it("keeps a modified arrow as an arrow", function(w)
		w.key(123, nil, { cmd = true })
		helpers.assert_eq(w.stored(), { "[LEFT]" })
		helpers.assert_eq(#w.shortcuts, 0)
	end)
end)

helpers.describe("capture: row boundaries and context", function()
	World.it("opens a new row after the idle cut, not before", function(w)
		local RowFormat = require("metrics.engine.journal.row_format")
		w.type("a")
		w.wait(RowFormat.IDLE_CUT_MS - 1)
		w.type("b")
		helpers.assert_eq(#w.rows, 0)
		w.wait(RowFormat.IDLE_CUT_MS)
		w.type("c")
		helpers.assert_eq(#w.rows, 1)
		helpers.assert_eq(w.rows[1].text, "ab")
		helpers.assert_eq(w.state.buffer_text, "c")
		helpers.assert_eq(w.state.buffer_events[1][2], RowFormat.IDLE_CUT_MS, "the silence is kept")
		w.wait(15)
		w.type("d")
		helpers.assert_eq(w.state.buffer_events[2][2], 15)
	end)

	World.it("opens a new row when the day changes", function(w)
		local Timestamp = require("metrics.engine.journal.timestamp")
		local real_day = Timestamp.day
		w.type("a")
		local opened = w.state.buffer_started_epoch
		Timestamp.day = function(epoch) return epoch == opened and "2030-01-01" or "2030-01-02" end
		local real_now = Timestamp.now_epoch
		Timestamp.now_epoch = function() return opened + 1 end
		w.type("b")
		Timestamp.day, Timestamp.now_epoch = real_day, real_now
		helpers.assert_eq(#w.rows, 1)
		helpers.assert_eq(w.state.buffer_text, "b")
	end)

	World.it("dates the row from its first key", function(w)
		local before = os.time()
		w.type("a")
		helpers.assert_true(w.state.buffer_started_epoch >= before)
	end)

	World.it("captures the window of the first key of the row", function(w)
		w.state.session_url, w.state.session_field_role = "https://old.invalid", "Old"
		w.state.last_flush_time = w.now - 1234
		w.type("a")
		w.state.active_app_name, w.state.active_win_title = "Other", "Else"
		w.type("b")
		w.click()
		local row = w.rows[1]
		helpers.assert_eq({ row.app, row.title, row.role, row.url, row.pause },
			{ "Editor", "Draft", "Unknown", nil, 1234 })
	end)

	World.it("reads Unknown when the window is not known", function(w)
		w.state.active_app_name, w.state.active_win_title = nil, nil
		w.type("a")
		helpers.assert_eq(w.state.session_app_name, "Unknown")
		helpers.assert_eq(w.state.session_win_title, "Unknown")
	end)
end)
