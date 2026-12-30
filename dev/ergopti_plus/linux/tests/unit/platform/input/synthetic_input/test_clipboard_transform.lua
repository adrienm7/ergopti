--- tests/unit/platform/input/synthetic_input/test_clipboard_transform.lua

--- ==============================================================================
--- MODULE: Replacing the Focused Selection
--- DESCRIPTION:
--- transform_selection() over a simulated session and application: the document
--- gets the transformed text only while its selection and its field are the ones
--- that were read, and the clipboard ends as the user left it.
--- ==============================================================================

local h = require("tests.helpers")
local with_session = require("tests.support.platform.input.synthetic_input.session_double").run

--- Runs a case over an application whose document is its selection.
--- @param changes table|nil The session's; `here` = function deciding the destination.
--- @param body function Receives (clipboard, s, replace): replace(transform) runs the transform.
local function with_document(changes, body)
	local merged = { document = "sel", primary = "sel" }
	for name, value in pairs(changes or {}) do merged[name] = value end
	with_session(merged, function(clipboard, s)
		s.combos, s.asked = {}, 0
		s.publication = { current = function()
			s.asked = s.asked + 1
			if s.here then return s.here(s.asked) end
			return true
		end }
		function s.emit(combo, publication)
			assert(publication == s.publication, "the chord keeps its destination")
			s.combos[#s.combos + 1] = combo
			if s.on[combo] then
				local answer = s.on[combo]()
				if answer ~= nil then return answer end
			end
			if combo == "ctrl+c" then s.copy(s.document) else s.document = s.text() end
			return true
		end
		body(clipboard, s, function(transform)
			return { clipboard.transform_selection(transform or string.upper, s.emit, s.sleep, s.publication) }
		end)
	end)
end

h.describe("clipboard selection transform", function()
	h.it("replaces the selection and leaves the clipboard as it was", function()
		with_document(nil, function(_, s, replace)
			h.assert_eq({ replace(), s.document, s.text() }, { { true }, "SEL", "mine" })
			h.assert_eq({ s.combos, s.waits, s.logs }, { { "ctrl+c", "ctrl+v" }, { 80, 30, 120 }, { "debug: Replaced a 3-byte selection via xclip." } })
		end)
		with_document(nil, function(clipboard, s)
			s.publication = nil
			h.assert_eq({ clipboard.transform_selection(string.upper, s.emit, s.sleep) }, { true })
			h.assert_eq({ s.document, s.asked }, { "SEL", 0 })
		end)
	end)

	h.it("says that an application does not publish its range", function()
		for _, primary in ipairs({ "other", "none" }) do
			with_document({ primary = primary }, function(_, s, replace)
				if primary == "none" then s.primary = nil end
				h.assert_eq({ replace(), s.document }, { { true }, "SEL" })
				h.assert_eq(s.logs[1], "debug: The selected range is not published as PRIMARY; only the field is rechecked.")
			end)
		end
	end)

	h.it("needs its helpers, a clipboard and a transform", function()
		with_document(nil, function(clipboard, s)
			h.assert_eq({ clipboard.transform_selection("x", s.emit, s.sleep) }, { false, "invalid_dependencies" })
			h.assert_eq({ clipboard.transform_selection(string.upper, "x", s.sleep) }, { false, "invalid_dependencies" })
			h.assert_eq({ clipboard.transform_selection(string.upper, s.emit, 7) }, { false, "invalid_dependencies" })
			h.assert_eq(s.ops, {})
		end)
		with_document({ display = "unknown" }, function(_, _, replace) h.assert_eq(replace(), { false, "no display server" }) end)
		with_document({ kind = "xsel" }, function(_, s, replace) h.assert_eq({ replace(), s.combos }, { { false, "clipboard_formats_unknown" }, {} }) end)
		with_document({ owned = "unknown" }, function(_, s, replace)
			s.on.read = function() return false, "" end
			h.assert_eq(replace(), { false, "clipboard_snapshot_failed" })
		end)
	end)

	h.it("replaces nothing with no text", function()
		for _, transform in ipairs({ function() error("bad") end, function() return nil end, function() return 7 end }) do
			with_document(nil, function(_, s, replace)
				h.assert_eq({ replace(transform), s.document, s.text(), s.combos }, { { false, "selection_transform_failed" }, "sel", "mine", { "ctrl+c" } })
			end)
		end
	end)
end)

h.describe("clipboard selection transform: another place", function()
	h.it("types nothing in a field that is not the original, wherever it changes", function()
		local asked
		with_document(nil, function(_, s, replace) replace(); asked = s.asked end)
		h.assert_eq(asked, 13, "each step looks once")
		for lost_at = 1, asked do
			with_document({ here = function(count) return count < lost_at end }, function(_, s, replace)
				h.assert_eq({ replace(), s.text() }, { { false, "destination_changed" }, "mine" }, "lost at " .. lost_at)
				h.assert_eq(s.document == "SEL", lost_at >= asked - 1, "lost at " .. lost_at)
			end)
		end
		for _, here in ipairs({ function() return 1 end, function() error("gone") end }) do
			with_document({ here = here }, function(_, s, replace) h.assert_eq({ replace(), s.ops }, { { false, "destination_changed" }, {} }) end)
		end
		with_document(nil, function(clipboard, s)
			s.publication = {}
			h.assert_eq({ clipboard.transform_selection(string.upper, s.emit, s.sleep, s.publication) }, { true }, "a destination that names no check")
		end)
	end)

	h.it("types nothing over another range", function()
		for _, change in ipairs({ function(s) s.primary = "other" end, function(s) s.primary = nil end }) do
			with_document(nil, function(_, s, replace)
				s.on.sleep = function(_, count) if count == 2 then change(s) end end
				h.assert_eq({ replace(), s.document, s.text() }, { { false, "selection_changed" }, "sel", "mine" })
				h.assert_eq(s.logs, { "warn: The selection changed before the paste; the transformed text was not pasted." })
			end)
		end
	end)
end)

h.describe("clipboard selection transform: failures", function()
	--- Runs one failure and checks the document and the clipboard after it.
	local function fails(hooks, reason, clipboard_text, document)
		with_document(nil, function(_, s, replace)
			hooks(s)
			h.assert_eq({ replace(), s.text(), s.document }, { { false, reason }, clipboard_text, document or "sel" }, reason)
		end)
	end
	--- Fails the numbered write.
	local function failing_write(number, before)
		return function(s)
			local writes = 0
			s.on.write = function(text)
				writes = writes + 1
				if writes ~= number then return end
				if before then before(s, text) end
				return false
			end
		end
	end

	h.it("give the clipboard back when it still holds the driver's bytes", function()
		fails(function(s) s.on["ctrl+c"] = function() return false end end, "copy_chord_failed", "mine")
		fails(function(s) s.on.sleep = function(_, count) return count ~= 2 end end, "paste_chord_failed", "mine")
		fails(function(s) s.on["ctrl+v"] = function() return false end end, "paste_chord_failed", "mine")
		fails(function(s) s.on["ctrl+v"] = function() error("wire") end end, "paste_chord_failed", "mine")
		fails(function(s) s.on.sleep = function(_, count) return count ~= 3 end end, "paste_chord_failed", "mine", "SEL")
		fails(failing_write(1), "clipboard_probe_write_failed", "mine")
		fails(failing_write(1, function(s, text) s.copy(text) end), "clipboard_probe_write_failed", "mine")
		fails(failing_write(2), "replacement_write_failed", "mine")
		fails(failing_write(2, function(s, text) s.copy(text) end), "replacement_write_failed", "mine")
	end)

	h.it("keep another application's copy", function()
		fails(failing_write(1, function(s) s.copy("theirs") end), "clipboard_probe_write_failed", "theirs")
		fails(failing_write(2, function(s) s.copy("theirs") end), "replacement_write_failed", "theirs")
		fails(function(s) s.on.sleep = function(_, count) if count == 2 then s.copy("theirs") end end end, "paste_chord_failed", "theirs")
		with_document(nil, function(_, s, replace)
			h.assert_eq({ replace(function(text) s.copy("theirs"); return text .. "!" end), s.text(), s.document }, { { false, "clipboard_changed" }, "theirs", "sel" })
		end)
		with_document(nil, function(_, s, replace)
			s.on.sleep = function(_, count) if count == 3 then s.copy("theirs") end end
			h.assert_eq({ replace(), s.text(), s.document }, { { true }, "theirs", "SEL" })
		end)
	end)

	h.it("say when the clipboard could not be read or given back", function()
		for step, expected in pairs({ [3] = "clipboard_ownership_unknown", [4] = "clipboard_ownership_unknown" }) do
			with_document(nil, function(_, s, replace)
				local reads = 0
				s.on.read = function() reads = reads + 1; if reads >= step then return false, "" end end
				h.assert_eq(replace(), { false, expected }, "read " .. step)
			end)
		end
		with_document(nil, function(_, s, replace)
			s.on["ctrl+v"] = function() s.on.write = function() return false end end
			h.assert_eq({ replace(), s.document }, { { false, "clipboard_restore_failed" }, "SEL" })
		end)
		with_document(nil, function(_, s, replace)
			s.on["ctrl+c"] = function() s.on.write = function() return false end; return false end
			h.assert_eq(replace(), { false, "clipboard_restore_failed" })
		end)
	end)

	h.it("leave a field's own late copy alone when the destination was lost after the chord", function()
		with_document(nil, function(_, s, replace)
			s.on["ctrl+c"] = function() s.here = function() return false end end
			s.on.sleep = function() return false end
			h.assert_eq({ replace(), s.text() }, { { false, "copy_settle_failed" }, "sel" }, "a wait that failed knows nothing more")
		end)
		with_document(nil, function(_, s, replace)
			s.on["ctrl+c"] = function() s.here = function() return false end end
			local reads = 0
			s.on.read = function() reads = reads + 1; if reads == 2 then return false, "" end end
			h.assert_eq({ replace(), s.text() }, { { false, "destination_changed" }, "sel" })
		end)
	end)
end)
