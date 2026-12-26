--- tests/unit/hotstrings/engine/expander/keymap/test_keydown_rules.lua

--- ==============================================================================
--- MODULE: Keymap Key-Down Rules
--- DESCRIPTION:
--- What each physical key does to the typed text: the pause, Backspace, the
--- jumps and shortcuts, the interceptors and the characters the key carries.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local BACKSPACE, FORWARD_DELETE, HOME, END, PAGE_UP, PAGE_DOWN = 51, 117, 115, 119, 116, 121
local CMD = { cmd = true }

helpers.describe("keymap pause and Backspace", function()
	it("keeps the word typed before a pause for a bare Backspace", function()
		World.with(function(w)
			w.type("ab")
			w.pause_typing()
			w.down(BACKSPACE, "")
			helpers.assert_eq(w.state.buffer, "a")
		end)
	end)

	it("forgets a private mark left over an empty text after a pause", function()
		World.with(function(w)
			w.type("a")
			w.state.buffer, w.state.llm_private_mark = "", "secret"
			w.pause_typing()
			w.type("z")
			helpers.assert_eq(w.state.llm_private_mark, "")
		end)
	end)

	it("does not restore a word start that Backspace never proved", function()
		World.with(function(w)
			w.state.buffer, w.state.start_is_word_boundary = "ab", false
			w.down(BACKSPACE, "")
			helpers.assert_eq(w.state.buffer, "a")
			helpers.assert_eq(w.state.start_is_word_boundary, false)
		end)
	end)

	it("empties the text on every jump the buffer cannot follow", function()
		World.with(function(w)
			for _, code in ipairs({ FORWARD_DELETE, HOME, END, PAGE_UP, PAGE_DOWN }) do
				w.type("ab")
				helpers.assert_eq(w.down(code, ""), false)
				helpers.assert_eq(w.state.buffer, "", "key " .. code)
				helpers.assert_eq(w.state.start_is_word_boundary, false, "key " .. code)
			end
		end)
	end)
end)

helpers.describe("keymap shortcuts", function()
	it("forgets the last word on Cmd+Backspace and keeps it on Cmd+Delete", function()
		for code, word in pairs({ [FORWARD_DELETE] = "hello", [BACKSPACE] = false }) do
			World.with(function(w)
				w.type("hello")
				w.down(code, "", { flags = CMD })
				helpers.assert_eq(w.keymap.last_typed_word() or false, word, "key " .. code)
				helpers.assert_eq(w.logged("error", "Keyboard interception failure"), 0, "key " .. code)
			end)
		end
	end)

	it("handles a shortcut whose key carries no character", function()
		World.with(function(w)
			w.type("ab")
			helpers.assert_eq(w.down(1, nil, { flags = CMD }), false)
			helpers.assert_eq(w.logged("error", "Keyboard interception failure"), 0)
			helpers.assert_eq(w.state.buffer, "")
		end)
	end)
end)

helpers.describe("keymap interceptors", function()
	it("reports a throwing interceptor once and keeps typing", function()
		World.with(function(w)
			w.keymap.register_interceptor(function() error("broken") end)
			w.type("ab")
			helpers.assert_eq(w.logged("error", "Interceptor #1 raised"), 1)
			helpers.assert_eq(w.state.buffer, "ab")
		end)
	end)

	it("stops at a suppressing interceptor and expands nothing", function()
		World.with(function(w)
			local later, matched = 0, 0
			require("hotstrings.engine.expander.expander").expand_typed = function() matched = matched + 1 end
			w.keymap.register_interceptor(function() return "suppress" end)
			w.keymap.register_interceptor(function() later = later + 1 end)
			w.type("a")
			helpers.assert_eq(matched, 0)
			helpers.assert_eq(later, 0)
			helpers.assert_eq(w.state.buffer, "a")
		end)
	end)
end)

--- The number of characters the engine counts in one event carrying `chars`.
local function counted(w, chars)
	local length
	require("hotstrings.engine.expander.expander").expand_typed = function(_, char_len)
		length = char_len
		return true
	end
	w.down(0, chars)
	return length
end

helpers.describe("keymap characters", function()
	it("counts characters, not bytes, in what one key types", function()
		World.with(function(w)
			local utf8_len = require("core.text.engine.utils").utf8_len
			require("ai.engine.api.context").append = function() end
			helpers.assert_eq(counted(w, "a"), 1)
			helpers.assert_eq(counted(w, "ab"), 2)
			helpers.assert_eq(counted(w, "\195\169"), 1)
			helpers.assert_eq(counted(w, "abc"), 3)
			-- Two-byte events that are neither one scalar nor two ASCII letters.
			for _, chars in ipairs({ "\195a", "a\169", "\169a", "\128\128", "\224\169", "a\128", "\128a",
				"\194\194", "\223\192", "\193\169" }) do
				helpers.assert_eq(counted(w, chars), utf8_len(chars), (chars:gsub(".", function(c)
					return string.format("%02X ", c:byte())
				end)))
			end
		end)
	end)

	it("passes a key whose provenance and fence both fail", function()
		World.with(function(w)
			w.synthetic.claim_physical_fence = function() return nil end
			helpers.assert_eq(w.down(0, "a", { classify_error = "unreadable" }), false)
			helpers.assert_eq(w.state.buffer, "")
		end)
	end)

	it("records physical keys, not its own echoes, for integrity", function()
		local noted = {}
		World.with({ prepare = function()
			require("core.logger.engine.keystroke_integrity").note = function(kind) noted[#noted + 1] = kind end
		end }, function(w)
			w.down(0, "a", { provenance = {} })
			helpers.assert_eq(noted, {})
			w.down(0, "a")
			helpers.assert_eq(noted, { "passed" })
		end)
	end)
end)

--- A keymap whose reminder owner records the characters it is asked about.
local function with_reminder(body)
	local seen = {}
	local reminder = setmetatable({ on_char = function(chars) seen[#seen + 1] = chars return false end,
		mode = function() return "reminder" end, set_mode = function() return true end },
		{ __index = function() return function() end end })
	World.with({ modules = { ["hotstrings.engine.expander.reminder"] = { new = function() return reminder end } } },
		function(w) body(w, seen) end)
end

helpers.describe("keymap reminder", function()
	it("asks the reminder about a plain character no hotstring took", function()
		with_reminder(function(w, seen)
			w.type("a")
			helpers.assert_eq(seen, { "a" })
		end)
	end)

	it("never reminds after a mask, a cased magic key or in an unread field", function()
		with_reminder(function(w, seen)
			local Expander = require("hotstrings.engine.expander.expander")
			local typed = Expander.expand_typed
			Expander.expand_typed = function() return false, "expired" end
			w.type("a")
			Expander.expand_typed = typed
			local cased = Expander.cased_magic
			Expander.cased_magic = function() return "M" end
			w.type("M")
			Expander.cased_magic = cased
			w.secure, w.window_mode = nil, true
			w.type("b")
			helpers.assert_eq(seen, {})
		end)
	end)
end)

helpers.describe("keymap dictionary layer", function()
	it("asks the dictionary only about an end character of a classified field", function()
		World.with(function(w)
			local asked = 0
			require("dictionary.engine.dictionary_layer").correction_for = function() asked = asked + 1 end
			w.type("a")
			helpers.assert_eq(asked, 0)
			w.type(" ")
			helpers.assert_eq(asked, 1)
			w.secure, w.window_mode = nil, true
			w.type(" ")
			helpers.assert_eq(asked, 1)
		end)
	end)
end)
