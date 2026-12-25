--- tests/unit/platform/input/synthetic_input/test_clipboard_selection.lua

--- ==============================================================================
--- MODULE: Reading And Replacing the Focused Selection
--- DESCRIPTION:
--- The three uses that copy the selection with Ctrl+C over a simulated session
--- and application: what they answer, and that the user's own clipboard, or
--- another application's newer copy, is what stays.
--- ==============================================================================

local h = require("tests.helpers")
local with_session = require("tests.support.platform.input.synthetic_input.session_double").run

local URIS = "file:///a%20b\r\nfile:///c\r\n"

--- Runs a case over an application holding a selection.
--- @param changes table|nil The session's, and `selected` (false selects nothing), `uris`.
--- @param body function Receives (clipboard, s); s.app(combo) is what a chord does.
local function with_application(changes, body)
	local merged = { selected = "sel" }
	for name, value in pairs(changes or {}) do merged[name] = value end
	with_session(merged, function(clipboard, s)
		s.combos, s.document = {}, s.selected
		function s.emit(combo, publication)
			s.combos[#s.combos + 1] = combo
			s.publication = publication
			if s.on.combo then
				local answer = s.on.combo(combo, #s.combos)
				if answer ~= nil then return answer end
			end
			if combo == "ctrl+c" then
				if s.uris then s.formats = { { name = "text/uri-list", data = s.uris }, { name = "UTF8_STRING", data = "/a b" } }
				elseif s.selected then s.copy(s.selected) end
			else s.document = s.text() end
			return true
		end
		body(clipboard, s)
	end)
end

--- Runs a call and answers its results and the user's clipboard.
local function after(s, ...) return { ... }, s.text() end
local function read_text(clipboard, s) return after(s, clipboard.read_selection(s.emit, s.sleep)) end
local function read_files(clipboard, s) return after(s, clipboard.read_selection_uri_list(s.emit, s.sleep)) end

h.describe("clipboard selection read", function()
	h.it("answers the selection and leaves the clipboard as it was", function()
		with_application(nil, function(clipboard, s)
			h.assert_eq({ read_text(clipboard, s) }, { { true, "sel" }, "mine" })
			h.assert_eq({ s.combos, s.waits, s.logs, s.settles }, { { "ctrl+c" }, { 80 }, { "debug: Read a 3-byte selection via xclip." }, 1 })
		end)
		with_application({ selected = "mine" }, function(clipboard, s) h.assert_eq({ read_text(clipboard, s) }, { { true, "mine" }, "mine" }) end)
	end)

	h.it("knows that nothing was selected", function()
		with_application({ selected = false }, function(clipboard, s) h.assert_eq({ read_text(clipboard, s) }, { { false, "", "no_selection" }, "mine" }) end)
		with_application({ selected = false, formats = false }, function(clipboard, s)
			h.assert_eq({ read_text(clipboard, s), s.formats }, { { false, "", "no_selection" } })
		end)
	end)

	h.it("needs its two helpers and a clipboard it can give back", function()
		with_application(nil, function(clipboard, s)
			h.assert_eq({ clipboard.read_selection("x", s.sleep) }, { false, "", "invalid_dependencies" })
			h.assert_eq({ clipboard.read_selection(s.emit) }, { false, "", "invalid_dependencies" })
			h.assert_eq(s.ops, {})
		end)
		with_application({ display = "unknown" }, function(clipboard, s) h.assert_eq((read_text(clipboard, s)), { false, "", "no display server" }) end)
		with_application({ kind = "xsel" }, function(clipboard, s)
			h.assert_eq({ read_text(clipboard, s), s.combos }, { { false, "", "clipboard_formats_unknown" }, {} })
		end)
		with_application({ owned = "unknown" }, function(clipboard, s)
			s.on.read = function() return false, "" end
			h.assert_eq((read_text(clipboard, s)), { false, "", "clipboard_snapshot_failed" })
		end)
	end)
end)

h.describe("clipboard selection read: interruptions", function()
	h.it("gives the clipboard back after each failed step", function()
		for name, case in pairs({
			probe = { "write", function(s) return function() s.on.write = nil; return false end end, "clipboard_probe_write_failed" },
			chord = { "combo", function() return function() return false end end, "copy_chord_failed" },
			raise = { "combo", function() return function() error("wire") end end, "copy_chord_failed" },
			wait = { "sleep", function() return function() return false end end, "copy_settle_failed", "sel" },
		}) do
			with_application({ selected = case[4] or "sel" }, function(clipboard, s)
				s.on[case[1]] = case[2](s)
				local results, text = read_text(clipboard, s)
				h.assert_eq(results, { false, "", case[3] }, name)
				h.assert_eq(text, case[4] or "mine", name)
			end)
		end
	end)

	h.it("keeps a copy made after its own", function()
		with_application(nil, function(clipboard, s)
			local reads = 0
			s.on.read = function() reads = reads + 1; if reads == 3 then s.copy("theirs") end end
			h.assert_eq({ read_text(clipboard, s) }, { { true, "sel" }, "theirs" })
		end)
	end)

	h.it("says when it lost track of the clipboard or could not give it back", function()
		for failed, expected in pairs({ [2] = "unreadable", [3] = "clipboard_ownership_unknown" }) do
			with_application(nil, function(clipboard, s)
				local reads = 0
				s.on.read = function() reads = reads + 1; if reads == failed then return false, "", "unreadable" end end
				local results = read_text(clipboard, s)
				h.assert_eq({ results[1], results[3] }, { false, expected }, "read " .. failed)
			end)
		end
		with_application({ selected = false }, function(clipboard, s)
			local reads = 0
			s.on.read = function() reads = reads + 1; if reads == 3 then return false, "" end end
			h.assert_eq((read_text(clipboard, s)), { false, "", "clipboard_ownership_unknown" })
		end)
		with_application(nil, function(clipboard, s)
			s.on.sleep = function() s.on.write = function() return false end end
			h.assert_eq((read_text(clipboard, s)), { false, "", "clipboard_restore_failed" })
		end)
		with_application(nil, function(clipboard, s)
			local reads = 0
			s.on.read = function() reads = reads + 1; if reads == 2 then return false, "" end end
			h.assert_eq((read_text(clipboard, s))[3], "selection_read_failed")
		end)
	end)
end)

h.describe("clipboard file selection read", function()
	h.it("answers the file manager's list and leaves the clipboard as it was", function()
		for _, kind in ipairs({ "wayland", "xclip" }) do
			with_application({ kind = kind, uris = URIS }, function(clipboard, s)
				h.assert_eq({ read_files(clipboard, s) }, { { true, URIS }, "mine" })
				h.assert_eq({ s.combos, s.waits }, { { "ctrl+c" }, { 80 } })
				h.assert_eq(s.logs, { "debug: Read a " .. #URIS .. "-byte uri-list selection via " .. (kind == "wayland" and "wl-clipboard" or "xclip") .. "." })
			end)
		end
	end)

	h.it("knows that no file was selected", function()
		with_application({ selected = false }, function(clipboard, s) h.assert_eq({ read_files(clipboard, s) }, { { false, "", "no_file_selection" }, "mine" }) end)
		for _, answer in ipairs({ "text", "" }) do
			with_application({ selected = false }, function(clipboard, s)
				s.on.uri = function() return true, answer == "text" and s.text() or "" end
				h.assert_eq({ read_files(clipboard, s) }, { { false, "", "no_file_selection" }, "mine" }, "a tool that answers every format with its text")
			end)
		end
	end)

	h.it("needs a tool that can ask for the list, and a clipboard it can give back", function()
		with_application({ kind = "xsel" }, function(clipboard, s)
			h.assert_eq({ read_files(clipboard, s), s.ops }, { { false, "", "xsel cannot read a text/uri-list" }, {} })
		end)
		with_application({ display = "unknown" }, function(clipboard, s) h.assert_eq((read_files(clipboard, s)), { false, "", "no display server" }) end)
		with_application({ formats = { { name = "TEXT", data = "\0" } } }, function(clipboard, s)
			h.assert_eq({ read_files(clipboard, s), s.combos }, { { false, "", "clipboard_snapshot_not_restorable" }, {} })
		end)
		with_application({ owned = "unknown" }, function(clipboard, s)
			s.on.read = function() return false, "" end
			h.assert_eq((read_files(clipboard, s)), { false, "", "clipboard_snapshot_failed" })
		end)
	end)
end)

h.describe("clipboard file selection read: interruptions", function()
	h.it("gives the clipboard back after a failed probe, chord or wait", function()
		for name, case in pairs({
			untouched = { "write", function(s) return function() s.on.write = nil; return false end end, "clipboard_probe_write_failed", "mine" },
			taken = { "write", function(s) return function(text) s.on.write = nil; s.copy(text); return false end end, "clipboard_probe_write_failed", "mine" },
			foreign = { "write", function(s) return function() s.copy("theirs"); return false end end, "clipboard_probe_write_failed", "theirs" },
			chord = { "combo", function() return function() return false end end, "copy_chord_failed", "mine" },
			raise = { "combo", function() return function() error("wire") end end, "copy_chord_failed", "mine" },
			unclear = { "combo", function() return function() return 1 end end, "copy_chord_failed", "mine" },
			lost = { "combo", function(s) return function() s.copy("theirs"); return false end end, "clipboard_ownership_unknown", "theirs" },
		}) do
			with_application({ uris = URIS }, function(clipboard, s)
				s.on[case[1]] = case[2](s)
				h.assert_eq({ read_files(clipboard, s) }, { { false, "", case[3] }, case[4] }, name)
			end)
		end
		with_application({ selected = false }, function(clipboard, s)
			s.on.sleep = function() return false end
			h.assert_eq({ read_files(clipboard, s) }, { { false, "", "copy_chord_failed" }, "mine" })
		end)
	end)

	h.it("answers nothing when the list changed, or the clipboard could not be read or given back", function()
		with_application({ uris = URIS }, function(clipboard, s)
			local lists = 0
			s.on.uri = function() lists = lists + 1; if lists == 2 then return true, "file:///other\r\n" end end
			h.assert_eq((read_files(clipboard, s)), { false, "", "clipboard_ownership_unknown" })
		end)
		with_application({ uris = URIS }, function(clipboard, s)
			local lists = 0
			s.on.uri = function() lists = lists + 1; if lists == 2 then return false, URIS end end
			h.assert_eq((read_files(clipboard, s)), { false, "", "clipboard_ownership_unknown" })
		end)
		for _, step in ipairs({ "write", "combo" }) do
			with_application(nil, function(clipboard, s)
				s.on[step] = function() s.on.read = function() return false, "" end; return false end
				h.assert_eq((read_files(clipboard, s)), { false, "", "clipboard_ownership_unknown" }, step)
			end)
		end
		for _, step in ipairs({ "write", "sleep" }) do
			with_application({ uris = step == "sleep" and URIS or nil }, function(clipboard, s)
				s.on[step] = function(text)
					s.on.write = function() return false end
					if step == "write" then s.copy(text); return false end
				end
				h.assert_eq((read_files(clipboard, s)), { false, "", "clipboard_restore_failed" }, step)
			end)
		end
	end)
end)
