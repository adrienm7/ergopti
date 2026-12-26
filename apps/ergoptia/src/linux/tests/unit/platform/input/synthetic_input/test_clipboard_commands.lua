--- tests/unit/platform/input/synthetic_input/test_clipboard_commands.lua

--- ==============================================================================
--- MODULE: Reading And Writing the Session's Clipboard
--- DESCRIPTION:
--- Each plain use of the clipboard over a simulated session that answers only the
--- exact commands of its tools: which tool serves which session, what is read,
--- and every way of having nothing to answer.
--- ==============================================================================

local h = require("tests.helpers")
local with_session = require("tests.support.platform.input.synthetic_input.session_double").run

local KINDS = { "wayland", "xclip", "xsel" }
local NO_TOOL = "no clipboard tool installed (wl-clipboard on Wayland, xclip or xsel on X11)"

--- Runs a case in a session that has no clipboard tool, for each reason why.
local function without_tools(body)
	for _, changes in ipairs({ { kind = "wayland", tools = { ["wl-copy"] = true, xclip = true, xsel = true } }, { kind = "wayland", tools = { ["wl-paste"] = true } },
		{ tools = { ["wl-copy"] = true, ["wl-paste"] = true } }, { display = "tty", tools = { xclip = true, xsel = true, ["wl-copy"] = true, ["wl-paste"] = true } } }) do
		with_session(changes, body)
	end
end

h.describe("clipboard session", function()
	h.it("is served by its own tools, xclip before xsel", function()
		for _, kind in ipairs(KINDS) do
			with_session({ kind = kind }, function(clipboard)
				h.assert_eq({ clipboard.is_available() }, { true })
				h.assert_eq(clipboard.read(), "mine")
			end)
		end
		with_session({ kind = "xclip", tools = { xclip = true, xsel = true } }, function(clipboard) h.assert_eq(clipboard.read(), "mine") end)
	end)

	h.it("says why it has no clipboard, and answers nothing", function()
		without_tools(function(clipboard, s)
			h.assert_eq({ clipboard.is_available() }, { false, NO_TOOL })
			h.assert_eq({ clipboard.read(), clipboard.write("x"), clipboard.write_transient("x") }, { "", false, false })
			h.assert_eq({ clipboard.read_checked() }, { false, "", NO_TOOL })
			h.assert_eq({ clipboard.read_for_display() }, { nil, "unreadable" })
			h.assert_eq(s.ops, {})
		end)
		with_session({ display = "unknown" }, function(clipboard) h.assert_eq({ clipboard.is_available() }, { false, "no display server" }) end)
	end)

	h.it("gives a borrowed clipboard back before each use", function()
		with_session(nil, function(clipboard, s)
			local uses = { clipboard.read, clipboard.read_checked, clipboard.read_for_display, clipboard.change_counter,
				function() clipboard.write("x") end, function() clipboard.write_transient("x") end }
			for index, use in ipairs(uses) do
				local ops
				s.on.settle = function() ops = #s.ops end
				local before = #s.ops
				use()
				h.assert_eq({ s.settles, ops }, { index, before }, "use " .. index)
			end
		end)
	end)
end)

h.describe("clipboard reads and writes", function()
	h.it("tell an empty clipboard from one that cannot be read", function()
		for _, kind in ipairs(KINDS) do
			with_session({ kind = kind }, function(clipboard, s)
				s.copy("")
				h.assert_eq({ clipboard.read_checked() }, { true, "" })
				s.formats = nil
				h.assert_eq({ clipboard.read_checked() }, { false, "", "nothing is copied" })
				h.assert_eq(clipboard.read(), "")
			end)
		end
	end)

	h.it("write the exact text, and only an exact success is one", function()
		for _, kind in ipairs(KINDS) do
			with_session({ kind = kind }, function(clipboard, s)
				h.assert_eq({ clipboard.write("a'b\nç"), s.text() }, { true, "a'b\nç" })
				h.assert_eq({ clipboard.write(nil), s.text() }, { true, "" })
				for _, refuse in ipairs({ function() return 1 end, function() return false end, function() error("gone") end }) do
					s.on.write = refuse
					h.assert_eq(clipboard.write("x"), false)
				end
				s.on.write, s.on.compose = nil, function() error("a NUL byte") end
				h.assert_eq(clipboard.write("x"), false)
			end)
		end
	end)

	h.it("show the user a text, never a password manager's", function()
		for _, kind in ipairs({ "wayland", "xclip" }) do
			with_session({ kind = kind }, function(clipboard, s)
				h.assert_eq({ clipboard.read_for_display() }, { "mine" })
				h.assert_eq(s.ops, { "list", "read", "list" })
				s.copy("")
				h.assert_eq({ clipboard.read_for_display() }, { nil, "empty" })
				s.formats = nil
				h.assert_eq({ clipboard.read_for_display() }, { nil, "empty" })
				s.formats = { { name = "text/plain", data = "pw" }, { name = "x-kde-passwordManagerHint", data = "secret" } }
				s.ops = {}
				h.assert_eq({ clipboard.read_for_display() }, { nil, "concealed" })
				h.assert_eq(s.ops, { "list" }, "the secret is not even read")
				s.formats = { { name = "image/png", data = "x" } }
				h.assert_eq({ clipboard.read_for_display() }, { nil, "unreadable" })
				s.copy("t")
				s.on.list = function() return false, "", "refused" end
				h.assert_eq({ clipboard.read_for_display() }, { nil, "unreadable" })
			end)
			with_session({ kind = kind }, function(clipboard, s)
				s.on.read = function() s.formats = { { name = "x-kde-passwordManagerHint", data = "" } }; return true, "pw" end
				h.assert_eq({ clipboard.read_for_display() }, { nil, "concealed" }, "a secret that came in between")
			end)
			with_session({ kind = kind }, function(clipboard, s)
				s.on.read = function() s.formats = nil; return true, "gone" end
				h.assert_eq({ clipboard.read_for_display() }, { nil, "unreadable" })
			end)
		end
		with_session({ kind = "xsel" }, function(clipboard, s)
			h.assert_eq({ clipboard.read_for_display() }, { nil, "unreadable" }, "a tool that cannot tell a secret shows nothing")
			h.assert_eq(s.ops, {})
		end)
	end)
end)

h.describe("clipboard selection and counter", function()
	h.it("read the selection without a keystroke, through the session's reader", function()
		for _, kind in ipairs(KINDS) do
			with_session({ kind = kind, primary = "sel" }, function(clipboard, s)
				h.assert_eq({ clipboard.has_primary_reader(), { clipboard.read_primary() } }, { true, { true, "sel" } })
				s.primary = ""
				h.assert_eq({ clipboard.read_primary() }, { true, "" })
				s.primary = nil
				h.assert_eq({ clipboard.read_primary() }, { false, "", "nothing selected" })
			end)
		end
		with_session({ kind = "wayland", tools = { ["wl-paste"] = true }, primary = "sel" }, function(clipboard)
			h.assert_eq({ clipboard.read_primary() }, { true, "sel" }, "reading needs no writer")
		end)
		for _, changes in ipairs({ { kind = "wayland", tools = { ["wl-copy"] = true, xclip = true } }, { tools = { ["wl-paste"] = true } },
			{ display = "tty", tools = { xclip = true, xsel = true, ["wl-paste"] = true } } }) do
			with_session(changes, function(clipboard)
				h.assert_eq({ clipboard.has_primary_reader(), { clipboard.read_primary() } }, { false, { false, "", "no PRIMARY selection reader on this session" } })
			end)
		end
	end)

	h.it("count the clipboard's changes as each session can", function()
		with_session({ kind = "wayland" }, function(clipboard) h.assert_eq({ clipboard.change_counter() }, { "watched" }) end)
		with_session({ kind = "xsel" }, function(clipboard) h.assert_eq({ clipboard.change_counter() }, { "native", 0.5 }) end)
		with_session({ display = "tty" }, function(clipboard) h.assert_eq({ clipboard.change_counter() }, { nil, "unsupported" }) end)
		for stamp, counter in pairs({ ["1234"] = 1234, [" 77\n"] = 77, ["\1\2\3\4"] = 67305985, ["\1\0\0\0\0\0\0\0"] = 1, ["\0\0\0\255"] = 4278190080 }) do
			with_session({ stamp = stamp }, function(clipboard) h.assert_eq({ clipboard.change_counter() }, { counter }) end)
		end
		for _, stamp in ipairs({ "", "abc", "12 34 5", "\1\2\3", "\1\2\3\4\5", "none" }) do
			with_session({ stamp = stamp ~= "none" and stamp or nil }, function(clipboard)
				h.assert_eq({ clipboard.change_counter() }, { nil, "unreadable" })
			end)
		end
	end)
end)

h.describe("clipboard text hidden from the histories", function()
	h.it("goes through the owner of every format, asked for once", function()
		with_session({ owner = {} }, function(clipboard, s)
			h.assert_eq(clipboard.write_transient("x"), true)
			h.assert_eq(s.ops, { "write" }, "not before the daemon armed it")
			clipboard.arm_transient_hint()
			s.ops = {}
			h.assert_eq({ clipboard.write_transient("a"), clipboard.write_transient("b") }, { true, true })
			h.assert_eq(s.ops, { "owner?", "own", "own" })
			h.assert_eq(s.formats, clipboard.transient_targets("b"))
			h.assert_eq(s.logs, {})
		end)
	end)

	h.it("is armed once", function()
		with_session(nil, function(clipboard)
			clipboard.arm_transient_hint()
			local ok, err = pcall(function() clipboard.arm_transient_hint() end)
			h.assert_eq(ok, false)
			h.assert_contains(err, "test_clipboard_commands.lua")
			h.assert_contains(err, "the transient clipboard hint is already armed")
			clipboard._reset_transient_hint_for_tests()
			clipboard.arm_transient_hint()
		end)
	end)

	h.it("goes through the session's writer without that owner, said once", function()
		with_session(nil, function(clipboard, s)
			clipboard.arm_transient_hint()
			h.assert_eq({ clipboard.write_transient("a"), clipboard.write_transient("b"), s.text() }, { true, true, "b" })
			h.assert_eq(s.ops, { "owner?", "write", "write" })
			h.assert_eq(s.logs, { "info: No multi-format clipboard owner on this session: pasted text is not hidden from clipboard managers." })
		end)
	end)

	h.it("gives up on an owner that fails, said once", function()
		with_session({ owner = {} }, function(clipboard, s)
			clipboard.arm_transient_hint()
			s.on.own = function() return 1 end
			h.assert_eq({ clipboard.write_transient("a"), clipboard.write_transient("b"), s.text() }, { true, true, "b" })
			h.assert_eq(s.ops, { "owner?", "own", "write", "write" })
			h.assert_eq(s.logs, { "warn: The multi-format clipboard owner failed: pasted text goes through xclip from now on"
				.. " and is no longer hidden from clipboard managers." })
			clipboard._reset_transient_hint_for_tests()
			s.ops = {}
			clipboard.write_transient("c")
			h.assert_eq(s.ops, { "write" })
		end)
	end)
end)
