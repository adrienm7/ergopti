--- tests/unit/platform/input/synthetic_input/test_clipboard_edges.lua

--- ==============================================================================
--- MODULE: Edges of the Borrowed Clipboard
--- DESCRIPTION:
--- The narrow moments of a borrow over a simulated session: a destination that
--- is away for one look only, a clipboard whose owner cannot be told, formats
--- that vanish while they are saved, and the last millisecond of a delay.
--- ==============================================================================

local h = require("tests.helpers")
local with_session = require("tests.support.platform.input.synthetic_input.session_double").run

local IMAGE = { { name = "image/png", data = "\137PNG" } }
local RICH = { { name = "text/html", data = "<b>" }, { name = "UTF8_STRING", data = "mine" } }

--- An application that answers Ctrl+C with a text and Ctrl+V by taking one.
local function chords(s, selected)
	s.combos = {}
	return function(combo)
		s.combos[#s.combos + 1] = combo
		if combo == "ctrl+c" and selected then s.copy(selected) end
		if combo == "ctrl+v" then s.document = s.text() end
		return true
	end
end

--- Whether the destination is there, away at one look only.
local function away_once(at)
	local asked = 0
	return function() asked = asked + 1; return asked ~= at end, function() return asked end
end

h.describe("clipboard edges: a destination away for one look", function()
	h.it("ends a paste as surely as one that is gone", function()
		for at = 1, 6 do
			with_session(nil, function(clipboard, s)
				h.assert_eq({ clipboard.paste_text("é", s.channel, s.sleep, (away_once(at))) }, { false }, "away at " .. at)
				h.assert_eq({ s.text(), #s.keys }, { "mine", at == 6 and 4 or 0 }, "away at " .. at)
			end)
		end
	end)

	h.it("ends a prepared paste, wherever it is", function()
		local whole
		with_session(nil, function(clipboard, s)
			local current, count = away_once(0)
			local stage = clipboard.new_paste_stage("é", s.sleep, 47, current)
			h.assert_eq({ stage.prepare(), stage.paste(s.channel) }, { true, true })
			whole = count()
		end)
		for at = 1, whole do
			with_session(nil, function(clipboard, s)
				local stage = clipboard.new_paste_stage("é", s.sleep, 47, (away_once(at)))
				local prepared = stage.prepare()
				h.assert_eq(prepared and stage.paste(s.channel), false, "away at " .. at)
				h.assert_true(#s.keys == 0 or at == whole, "away at " .. at)
				h.assert_eq({ stage.close(), s.text() }, { true, "mine" }, "away at " .. at)
				h.assert_eq(stage.paste(s.channel), false, "a closed stage pastes nothing")
			end)
		end
	end)

	h.it("ends a replacement, and types nothing it did not check for", function()
		local whole
		with_session(nil, function(clipboard, s)
			local current, count = away_once(0)
			h.assert_eq(clipboard.transform_selection(string.upper, chords(s, "sel"), s.sleep, { current = current }), true)
			whole = count()
		end)
		for at = 1, whole do
			with_session(nil, function(clipboard, s)
				local ok = clipboard.transform_selection(string.upper, chords(s, "sel"), s.sleep, { current = (away_once(at)) })
				h.assert_eq(ok, false, "away at " .. at)
				h.assert_true(s.document == nil or at > whole - 2, "nothing was replaced, away at " .. at)
			end)
		end
	end)

	h.it("undoes nothing before it changed something, even when it can no longer read", function()
		with_session(nil, function(clipboard, s)
			local current = away_once(3)
			s.on.primary = function() s.on.read = function() return false, "" end end
			h.assert_eq({ clipboard.transform_selection(string.upper, chords(s, "sel"), s.sleep, { current = current }) }, { false, "destination_changed" })
			h.assert_eq({ s.combos, s.text() }, { {}, "mine" })
		end)
	end)

	h.it("waits once for a copy whose field went away during that wait", function()
		with_session(nil, function(clipboard, s)
			local here = true
			s.on.sleep = function() here = false end
			h.assert_eq({ clipboard.transform_selection(string.upper, chords(s, "sel"), s.sleep, { current = function() return here end }) }, { false, "destination_changed" })
			h.assert_eq({ s.waits, s.text() }, { { 80 }, "mine" })
		end)
	end)
end)

h.describe("clipboard edges: what cannot be saved", function()
	h.it("borrows nothing whose owner cannot be told", function()
		with_session({ kind = "wayland", formats = IMAGE, owner = {} }, function(clipboard, s)
			h.assert_eq({ clipboard.paste_text("é", s.channel, s.sleep) }, { false })
			h.assert_eq({ s.formats, s.keys }, { IMAGE, {} })
		end)
	end)

	h.it("passes on why the text could not be read when the formats cannot be listed either", function()
		with_session({ formats = IMAGE, owner = {} }, function(clipboard, s)
			s.on.read = function() return false, "", "broken pipe" end
			s.on.list = function() return false, "" end
			h.assert_eq({ clipboard.read_selection(chords(s, "sel"), s.sleep) }, { false, "", "broken pipe" })
		end)
	end)

	h.it("says that a text or a format cannot come back whole", function()
		with_session({ formats = { { name = "TEXT", data = "a\0b" } } }, function(clipboard, s)
			h.assert_eq({ clipboard.read_selection(chords(s, "sel"), s.sleep) }, { false, "", "clipboard_snapshot_not_restorable" })
			h.assert_eq(s.logs, { "warn: Clipboard snapshot cannot be restored through the text writer." })
		end)
		with_session({ formats = RICH, owner = {} }, function(clipboard, s)
			s.on["format text/html"] = function() return false, "" end
			h.assert_eq({ clipboard.read_selection(chords(s, "sel"), s.sleep) }, { false, "", "clipboard_snapshot_not_restorable" })
		end)
	end)

	h.it("invents no text for an image its owner cannot take back", function()
		with_session({ formats = IMAGE, owner = {} }, function(clipboard, s)
			local written = {}
			s.on.write = function(text) written[#written + 1] = text end
			s.on.own = function() return false end
			h.assert_eq({ clipboard.paste_text("é", s.channel, s.sleep) }, { true, "clipboard restoration failed" })
			h.assert_eq(written, { "é" })
		end)
	end)

	h.it("clears a clipboard nobody owned when a failed write left it empty", function()
		with_session({ formats = false }, function(clipboard, s)
			s.on.write = function() s.copy(""); return false end
			h.assert_eq({ clipboard.paste_text("é", s.channel, s.sleep) }, { false })
			h.assert_eq({ s.formats, clipboard.restore_failures() }, { nil, 0 })
		end)
	end)
end)

h.describe("clipboard edges: the paste's delay", function()
	--- A session whose owner tells when a text is taken: `left` ms before the delay ends.
	local function with_report(left, body)
		local s_of
		local report = { taken = function() return s_of and #s_of.keys == 4 and s_of.due() and { "UTF8_STRING" } or {} end, close = function() end }
		with_session({ owner = { report = report } }, function(clipboard, s)
			s_of = s
			local spent = 0
			s.on.sleep = function(ms) if #s.keys == 4 then spent = spent + ms end end
			function s.due() return spent + left >= 120 end
			clipboard.arm_transient_hint()
			body(clipboard, s)
		end)
	end

	h.it("does not take what was read before the chord for the paste", function()
		local before = { { "UTF8_STRING" } }
		local report = { taken = function() return table.remove(before) or {} end, close = function() end }
		with_session({ owner = { report = report } }, function(clipboard, s)
			clipboard.arm_transient_hint()
			h.assert_eq({ clipboard.paste_text("é", s.channel, s.sleep) }, { true })
			h.assert_eq({ s.owed, s.text() }, { nil, "mine" }, "the whole delay was waited")
		end)
	end)

	h.it("gives the clipboard back at once for a stage that pasted nothing", function()
		with_session(nil, function(clipboard, s)
			local stage = clipboard.new_paste_stage("é", s.sleep, 47, function() return true end)
			h.assert_eq({ stage.prepare(), stage.close(true) }, { true, true, true })
			h.assert_eq({ s.owed, s.text() }, { nil, "mine" })
		end)
	end)

	h.it("owes what is left of it, to the last step", function()
		with_report(100, function(clipboard, s)
			h.assert_eq({ clipboard.paste_text("é", s.channel, s.sleep), s.owed ~= nil }, { true, true })
			h.assert_eq(s.text(), "é")
			s.owed.restore()
			h.assert_eq(s.text(), "mine")
		end)
	end)
end)

h.describe("clipboard edges: the text that probes a selection", function()
	h.it("names the driver, and never twice the same", function()
		local probes = {}
		for _, read in ipairs({ "read_selection", "read_selection_uri_list", "read_selection" }) do
			with_session(nil, function(clipboard, s)
				s.on.write = function(text) if text ~= "mine" then probes[#probes + 1] = text end end
				clipboard[read](chords(s), s.sleep)
			end)
		end
		for _, probe in ipairs(probes) do h.assert_true(probe:find("^__%u+_SELECTION_PROBE_.+__$") ~= nil, probe) end
		h.assert_eq({ #probes, probes[1] ~= probes[3] }, { 3, true })
	end)
end)

h.describe("clipboard edges: a file list", function()
	h.it("is not asked for when the chord failed", function()
		with_session(nil, function(clipboard, s)
			h.assert_eq({ clipboard.read_selection_uri_list(function() return false end, s.sleep) }, { false, "", "copy_chord_failed" })
			for _, operation in ipairs(s.ops) do h.assert_true(operation ~= "uri", operation) end
		end)
	end)

	h.it("that is empty leaves another application's copy alone", function()
		with_session(nil, function(clipboard, s)
			s.on.uri = function() s.copy("theirs"); return true, "" end
			h.assert_eq({ clipboard.read_selection_uri_list(chords(s), s.sleep) }, { false, "", "clipboard_ownership_unknown" })
			h.assert_eq(s.text(), "theirs")
		end)
	end)

	h.it("is unknown when an empty clipboard can no longer be read", function()
		with_session({ formats = { { name = "TEXT", data = "" } } }, function(clipboard, s)
			s.on.uri = function() s.on.read = function() return false, "" end; return false, "" end
			h.assert_eq({ clipboard.read_selection_uri_list(chords(s), s.sleep) }, { false, "", "clipboard_ownership_unknown" })
		end)
	end)

	h.it("and its selection are unknown together with nothing to show", function()
		with_session(nil, function(clipboard, s)
			local reads = 0
			s.on.read = function() reads = reads + 1; if reads == 3 then return false, "" end end
			h.assert_eq({ clipboard.read_selection(chords(s, "sel"), s.sleep) }, { false, "", "clipboard_ownership_unknown" })
		end)
	end)
end)

h.describe("clipboard edges: its change counter", function()
	h.it("is no number that a failed read printed", function()
		with_session(nil, function(clipboard, s)
			s.on.stamp = function() return false, "123" end
			h.assert_eq({ clipboard.change_counter() }, { nil, "unreadable" })
		end)
	end)
end)
