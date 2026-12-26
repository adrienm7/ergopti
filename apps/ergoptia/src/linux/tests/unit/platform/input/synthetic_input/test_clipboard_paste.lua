--- tests/unit/platform/input/synthetic_input/test_clipboard_paste.lua

--- ==============================================================================
--- MODULE: Pasting Through a Borrowed Clipboard
--- DESCRIPTION:
--- paste_text() and the prepared paste stage over a simulated session: what the
--- application receives, what the user finds in the clipboard afterwards, and
--- what each interruption between two steps leaves behind.
--- ==============================================================================

local h = require("tests.helpers")
local with_session = require("tests.support.platform.input.synthetic_input.session_double").run

local CTRL, V = 29, 47
local CHORD = { "29:1", "47:1", "47:0", "29:0" }
local RICH = { { name = "TARGETS", data = "" }, { name = "text/html", data = "<b>" }, { name = "UTF8_STRING", data = "mine" } }

--- Pastes and answers its results and what the user has copied afterwards.
local function paste(clipboard, s, admission)
	return { clipboard.paste_text("é", s.channel, s.sleep, admission) }, s.text()
end

h.describe("clipboard paste", function()
	h.it("lends the clipboard for one chord and gives it back", function()
		for _, kind in ipairs({ "wayland", "xclip" }) do
			with_session({ kind = kind }, function(clipboard, s)
				local pasted
				s.on.key = function(code, value) if code == V and value == 1 then pasted = s.text() end; return true end
				local results, text = paste(clipboard, s)
				h.assert_eq({ results, text, pasted, s.keys, s.waits }, { { true }, "mine", "é", CHORD, { 30, 120 } })
				h.assert_eq(s.logs, { "debug: Pasted 2 byte(s) via " .. (kind == "wayland" and "wl-clipboard" or "xclip") .. "." })
				h.assert_eq({ s.settles, clipboard.restore_failures() }, { 1, 0 })
			end)
		end
	end)

	h.it("presses the key that types a v on the user's layout", function()
		with_session({ key = 33 }, function(clipboard, s)
			h.assert_eq(clipboard.paste_keycode(), 33)
			paste(clipboard, s)
			h.assert_eq(s.keys, { "29:1", "33:1", "33:0", "29:0" })
		end)
	end)

	h.it("needs a text, a channel and a clipboard", function()
		with_session(nil, function(clipboard, s)
			for _, text in ipairs({ "", 7, false }) do h.assert_eq({ clipboard.paste_text(text, s.channel, s.sleep) }, { false }) end
			h.assert_eq(s.logs, {})
			for _, channel in ipairs({ 7, {}, { emit = "x" } }) do h.assert_eq({ clipboard.paste_text("x", channel, s.sleep) }, { false }) end
			h.assert_eq({ s.logs[1], #s.logs, s.ops }, { "error: paste_text(): no uinput channel to press the paste chord with.", 3, {} })
		end)
		with_session({ display = "unknown" }, function(clipboard, s)
			h.assert_eq({ paste(clipboard, s)[1], s.logs }, { false, { "error: paste_text(): no display server." } })
		end)
	end)

	h.it("touches nothing it could not give back", function()
		local cases = {
			unreadable = { { kind = "xsel", formats = false }, "xsel — nothing is copied", nil },
			unlisted = { { kind = "xsel" }, "xsel — clipboard_formats_unknown", "mine" },
			binary = { { formats = { { name = "TEXT", data = "a\0b" } } }, "xclip — clipboard_snapshot_not_restorable", "a\0b" },
			rich = { { formats = RICH }, "xclip — clipboard_snapshot_not_restorable", "mine" },
			silent = { { on = { read = function() return false, "" end }, owned = "unknown" }, "xclip — command failed", "mine" },
		}
		for name, case in pairs(cases) do
			with_session(case[1], function(clipboard, s)
				local results, text = paste(clipboard, s)
				h.assert_eq({ results, text, s.keys }, { { false }, case[3], {} }, name)
				h.assert_eq(s.logs[#s.logs], "error: paste_text(): could not snapshot the clipboard via " .. case[2] .. ".", name)
			end)
		end
	end)
end)

-- The question to the owner starts a process: another application has the time
-- to copy meanwhile, and its formats are the ones the user expects back.
h.describe("clipboard paste: a copy made while the owner is asked", function()
	--- Pastes over RICH while another application copies during the question.
	local function paste_over(formats, body)
		with_session({ formats = RICH, owner = {} }, function(clipboard, s)
			local owner = package.loaded["clipboard.adapters.owner"]
			local available = owner.available
			owner.available = function() s.formats = formats; return available() end
			body(paste(clipboard, s)[1], s)
		end)
	end

	h.it("gives back every format of that copy", function()
		paste_over({ RICH[1], RICH[2], RICH[3], { name = "image/png", data = "\137PNG" } }, function(accepted, s)
			h.assert_eq(accepted, true)
			h.assert_eq(s.formats, { RICH[2], RICH[3], { name = "image/png", data = "\137PNG" } })
		end)
	end)

	h.it("borrows nothing when that copy offers nothing to give back", function()
		for name, formats in pairs({ bookkeeping = { RICH[1] }, unowned = false }) do
			paste_over(formats or nil, function(accepted, s)
				h.assert_eq({ accepted, s.keys, s.formats }, { false, {}, formats or nil }, name)
				h.assert_eq(s.logs[#s.logs], "error: paste_text(): could not snapshot the clipboard via xclip — clipboard_snapshot_not_restorable.", name)
			end)
		end
	end)
end)

h.describe("clipboard paste: an empty clipboard and an early take", function()
	h.it("gives an empty clipboard back empty and without an owner", function()
		for _, kind in ipairs({ "wayland", "xclip" }) do
			with_session({ kind = kind, formats = false }, function(clipboard, s)
				h.assert_eq({ paste(clipboard, s)[1], s.formats }, { true })
			end)
		end
		with_session({ formats = false }, function(clipboard, s)
			s.on.disown = function() return false end
			h.assert_eq(paste(clipboard, s), { true, "clipboard restoration failed" })
			h.assert_eq(clipboard.restore_failures(), 1)
		end)
	end)

	h.it("gives a longer wait to its timer when the text was taken early", function()
		local looks, closed = { {}, {}, { "UTF8_STRING" } }, 0
		local report = { taken = function() return table.remove(looks, 1) or {} end, close = function() closed = closed + 1 end }
		with_session({ owner = { report = report } }, function(clipboard, s)
			clipboard.arm_transient_hint()
			h.assert_eq({ paste(clipboard, s) }, { { true }, "é" })
			h.assert_true(s.owed.ms > 0 and s.owed.ms < 120, "what is left of the fixed delay")
			h.assert_eq(closed, 1)
			s.owed.restore()
			h.assert_eq(s.text(), "mine")
			h.assert_eq(clipboard.restore_failures(), 0)
		end)
	end)
end)

h.describe("clipboard paste: interruptions", function()
	h.it("keeps another application's copy, whenever it comes", function()
		for name, hook in pairs({
			settling = { "sleep", function(s) return function(_, count) if count == 1 then s.copy("theirs") end end end, false, 0 },
			delay = { "sleep", function(s) return function(_, count) if count == 2 then s.copy("theirs") end end end, true, 4 },
		}) do
			with_session(nil, function(clipboard, s)
				s.on[hook[1]] = hook[2](s)
				local results, text = paste(clipboard, s)
				h.assert_eq({ results[1], results[2], text, #s.keys, clipboard.restore_failures() }, { hook[3], nil, "theirs", hook[4], 0 }, name)
				h.assert_eq(s.logs[1], "info: Another application copied during the paste; its content is kept, not restored over.", name)
			end)
		end
	end)

	h.it("presses nothing for a destination that went away, and gives the clipboard back", function()
		for lost_at = 1, 6 do
			with_session(nil, function(clipboard, s)
				local asked = 0
				local results, text = paste(clipboard, s, function() asked = asked + 1; return asked < lost_at end)
				h.assert_eq({ results, text }, { { false }, "mine" }, "lost at " .. lost_at)
				h.assert_eq(#s.keys, lost_at == 6 and 4 or 0, "lost at " .. lost_at)
				h.assert_eq(#s.ops > 0, lost_at > 1, "lost at " .. lost_at)
				h.assert_eq(s.logs, {}, "its owner tells the user")
			end)
		end
		for _, admission in ipairs({ 7, function() error("gone") end, function() return 1 end }) do
			with_session(nil, function(clipboard, s) h.assert_eq({ paste(clipboard, s, admission), s.ops }, { { false }, {} }) end)
		end
		with_session(nil, function(clipboard, s) h.assert_eq(paste(clipboard, s, function() return true end), { true }) end)
	end)

	h.it("stops at the first key or wait that fails", function()
		for failed = 1, 4 do
			with_session(nil, function(clipboard, s)
				s.on.key = function(_, _, count) return count ~= failed end
				local results, text = paste(clipboard, s)
				h.assert_eq({ results, text, #s.keys }, { { false }, "mine", failed })
				h.assert_eq(s.logs, { "error: paste_text(): checked paste chord emission failed." })
			end)
		end
		for _, refuse in ipairs({ function() return false end, function() error("clock") end }) do
			for failed = 1, 2 do
				with_session(nil, function(clipboard, s)
					s.on.sleep = function(_, count) if count == failed then return refuse() end end
					h.assert_eq({ paste(clipboard, s) }, { { false }, "mine" })
					h.assert_eq(#s.keys, failed == 1 and 0 or 4)
				end)
			end
		end
	end)
end)

h.describe("clipboard paste: writes and restores that fail", function()
	h.it("undoes a write that failed when the bytes are its own", function()
		for name, case in pairs({
			untouched = { function() end, { false }, "mine", 0 },
			taken = { function(s) s.copy("é") end, { false }, "mine", 0 },
			foreign = { function(s) s.copy("theirs") end, { false, "clipboard restoration failed" }, "theirs", 1 },
			unreadable = { function(s) s.on.read = function() return false, "" end end, { false, "clipboard restoration failed" }, "mine", 1 },
		}) do
			with_session(nil, function(clipboard, s)
				local writes = 0
				s.on.write = function() writes = writes + 1; if writes == 1 then case[1](s); return false end end
				local results, text = paste(clipboard, s)
				h.assert_eq({ results, text, clipboard.restore_failures() }, { case[2], case[3], case[4] }, name)
				h.assert_eq(s.logs, { "error: paste_text(): could not set the clipboard via xclip." }, name)
			end)
		end
	end)

	h.it("says when the clipboard could not be given back", function()
		for name, spoil in pairs({
			unreadable = function(s) s.on.sleep = function(_, count) if count == 2 then s.on.read = function() return false, "" end end end end,
			unwritten = function(s) s.on.sleep = function(_, count) if count == 2 then s.on.write = function() return false end end end end,
		}) do
			with_session(nil, function(clipboard, s)
				spoil(s)
				h.assert_eq(paste(clipboard, s), { true, "clipboard restoration failed" }, name)
				h.assert_eq(clipboard.restore_failures(), 1, name)
				h.assert_eq(s.logs[1], "error: paste_text(): the previous clipboard content could not be put back.", name)
			end)
		end
	end)
end)

h.describe("clipboard paste over several formats", function()
	--- A copy of the saved formats, without the owner's own bookkeeping.
	local function saved() return { { name = "text/html", data = "<b>" }, { name = "UTF8_STRING", data = "mine" } } end

	h.it("gives every format back through the owner", function()
		for _, kind in ipairs({ "wayland", "xclip" }) do
			with_session({ kind = kind, formats = RICH, owner = {} }, function(clipboard, s)
				h.assert_eq(paste(clipboard, s), { true })
				h.assert_eq(s.formats, saved())
			end)
		end
		with_session({ formats = { { name = "image/png", data = "\0P" } }, owner = {} }, function(clipboard, s)
			h.assert_eq({ paste(clipboard, s), s.formats }, { { true }, { { name = "image/png", data = "\0P" } } }, "a screenshot has no text")
		end)
	end)

	h.it("reads each format once, spaces and empty lines aside", function()
		with_session({ formats = RICH, owner = {} }, function(clipboard, s)
			s.on.list = function() return true, " text/html \r\n\n  \nTIMESTAMP\nUTF8_STRING\ntext/html\n" end
			paste(clipboard, s)
			local reads = {}
			for _, operation in ipairs(s.ops) do if operation:find("^format") then reads[#reads + 1] = operation end end
			h.assert_eq(reads, { "format text/html", "format UTF8_STRING" })
		end)
	end)

	h.it("borrows nothing it could not save whole", function()
		with_session({ formats = RICH, owner = {} }, function(clipboard, s)
			s.on["format UTF8_STRING"] = function() return false, "" end
			h.assert_eq({ paste(clipboard, s)[1], s.formats }, { false, RICH })
			h.assert_eq(s.logs[1], "warn: The clipboard owner refused its UTF8_STRING format; borrowing refused.")
		end)
		for extra, borrowed in pairs({ [0] = true, [1] = false }) do
			with_session({ formats = RICH, owner = {} }, function(clipboard, s)
				local huge = ("x"):rep(64 * 1024 * 1024 - 4 + extra)
				s.on["format text/html"] = function() return true, huge end
				h.assert_eq(paste(clipboard, s)[1], borrowed)
				if not borrowed then h.assert_eq(s.logs[1], "warn: Clipboard formats exceed 67108864 bytes; borrowing refused.") end
			end)
		end
		with_session({ formats = { { name = "text/html", data = "" }, { name = "image/png", data = "" }, { name = "TEXT", data = "t" } } }, function(clipboard, s)
			paste(clipboard, s)
			h.assert_eq(s.logs[1], "warn: Clipboard also holds text/html, image/png, and no multi-format owner runs on this session; borrowing refused.")
		end)
		for _, kind in ipairs({ "xsel" }) do
			with_session({ kind = kind }, function(clipboard, s)
				paste(clipboard, s)
				h.assert_eq(s.logs[1], "warn: Clipboard formats cannot be listed via xsel; borrowing refused (install xclip).")
			end)
		end
		with_session({ kind = "wayland" }, function(clipboard, s)
			s.on.list = function() return false, "" end
			paste(clipboard, s)
			h.assert_eq(s.logs[1], "warn: Clipboard formats cannot be listed via wl-clipboard; borrowing refused (install wl-clipboard).")
		end)
	end)
end)

h.describe("clipboard paste over several formats: refusals", function()
	h.it("refuses a text its owner offers but does not give", function()
		for _, formats in ipairs({ { { name = "TEXT", data = "x" } }, { { name = "image/png", data = "p" }, { name = "TEXT", data = "x" } }, { { name = "TARGETS", data = "" } } }) do
			with_session({ formats = formats, owner = {} }, function(clipboard, s)
				s.on.read = function() return false, "", "refused" end
				h.assert_eq({ paste(clipboard, s)[1], s.formats }, { false, formats })
				h.assert_contains(s.logs[1], "refused")
			end)
		end
		with_session({ owner = {} }, function(clipboard, s)
			s.on.read = function() return false, "", "refused" end
			s.on.list = function() return false, "" end
			h.assert_eq({ paste(clipboard, s)[1], #s.logs }, { false, 1 }, "the first reason is the one said")
		end)
	end)

	h.it("saves at least the text when the owner fails to take it all back", function()
		local LOST = "warn: Only the text of the previous clipboard is put back; its other formats are lost."
		for name, case in pairs({
			refused = { function() end, { true }, "mine", LOST },
			manager = { function(s) s.copy("mine") end, { true }, "mine", nil },
			unreadable = { function(s) s.on.read = function() return false, "" end end, { true }, "mine", LOST },
		}) do
			with_session({ formats = RICH, owner = {} }, function(clipboard, s)
				s.on.own = function() case[1](s); return false end
				h.assert_eq({ paste(clipboard, s), s.text() }, { case[2], case[3] }, name)
				h.assert_eq(s.logs[1] == LOST, case[4] ~= nil, name)
			end)
		end
		for _, text in ipairs({ "", "a\0b" }) do
			with_session({ formats = { { name = "text/html", data = "<b>" }, { name = "TEXT", data = text } }, owner = {} }, function(clipboard, s)
				s.on.own = function() return false end
				h.assert_eq({ paste(clipboard, s), s.text() }, { { true, "clipboard restoration failed" }, "é" })
			end)
		end
	end)
end)
