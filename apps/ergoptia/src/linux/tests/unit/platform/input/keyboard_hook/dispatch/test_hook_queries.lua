--- tests/unit/platform/input/keyboard_hook/dispatch/test_hook_queries.lua

--- ==============================================================================
--- MODULE: What The Hook Answers About The Keyboard Now
--- DESCRIPTION:
--- The text a key would type, the text modifiers held and their roles, whether
--- the idle loop may sleep, and the application in front: each answers from the
--- live capture and says so when it cannot.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")

local assert_eq = helpers.assert_eq
local KEY_A = 30
local FOCUS = "platform.focus.window_info"

helpers.describe("key text", function()
	--- What key_text answers when the layout answers `text, err`.
	local function answer(text, err)
		local result
		Dispatch.session(nil, function(s)
			s.on.layout.peek_text = function() return text, err end
			result = { s.hook.key_text(KEY_A) }
		end)
		return result
	end

	helpers.it("is what the layout types, and nothing for a key that types none", function()
		for text, expected in pairs({ a = "a", [" "] = " ", ["é"] = "é", ["~"] = "~", ["\31"] = false, ["\t"] = false, ["\127"] = false, [""] = false }) do
			assert_eq(answer(text), { expected or nil }, helpers.inspect(text))
		end
		assert_eq(answer(nil), {})
		assert_eq(answer(5), {}, "an answer that is no text")
	end)

	helpers.it("says why the layout could not answer", function()
		assert_eq(answer("a", "no keymap"), { nil, "no keymap" })
	end)

	helpers.it("is nothing under a shortcut modifier, and the level's text under the others", function()
		for code, typed in pairs({ [29] = false, [56] = false, [125] = false, [42] = "a", [100] = "a" }) do
			Dispatch.session(nil, function(s)
				s.type({ code, 1 })
				assert_eq(s.hook.key_text(KEY_A), typed or nil, "modifier " .. code)
			end)
		end
	end)

	helpers.it("asks the layout double of a replayed stream for a press", function()
		Dispatch.session({ idle = true }, function(s)
			local asked, typed = {}, nil
			s.hook._test_drive({ { type = 1, code = KEY_A, value = 1 } }, {
				captureEvent = function(code, value)
					asked[#asked + 1] = code .. ":" .. value
					if code == 99 then return nil, nil, "no keymap" end
					return "x", "x"
				end,
				onPhysical = function() typed = { s.hook.key_text(31), s.hook.key_text(99) } end,
				onEmitRaw = function() return true end,
			}, true)
			assert_eq(typed, { "x", nil, "no keymap" })
			assert_eq(asked[2], "31:1")
		end)
	end)
end)

helpers.describe("held modifiers", function()
	helpers.it("names the side of a lone Shift, whatever else is held", function()
		local cases = { { { 42 }, "left" }, { { 54 }, "right" }, { { 29, 42 }, "left" }, { { 54, 100 }, "right" }, { { 42, 54 } }, { { 29 } } }
		for index, case in ipairs(cases) do
			Dispatch.session(nil, function(s)
				for _, code in ipairs(case[1]) do s.type({ code, 1 }) end
				assert_eq(s.hook.held_shift_side(), case[2], "case " .. index)
			end)
		end
	end)

	helpers.it("are none before any capture", function()
		Dispatch.session({ idle = true }, function(s) assert_eq(s.hook.held_modifiers(), {}) end)
	end)

	helpers.it("lists the ones that choose a text level, Shift first", function()
		for _, case in ipairs({ { { 42 }, { "shift" } }, { { 100 }, { "altgr" } }, { { 100, 54 }, { "shift", "altgr" } }, { { 29, 56, 125 }, {} } }) do
			Dispatch.session(nil, function(s)
				for _, code in ipairs(case[1]) do s.type({ code, 1 }) end
				assert_eq(s.hook.held_text_modifiers(), case[2])
			end)
		end
	end)

	helpers.it("gives the role the layout chose, on the keyboard that holds it, until its release", function()
		Dispatch.session({ keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, function(s)
			s.on.layout.modifier_role = function(base, code) if code == 58 then return "ctrl" end; return base(code) end
			s.type({ 58, 1 })
			assert_eq({ s.hook.held_modifier_role(Dispatch.KEYBOARD, 58), s.hook.held_modifier_role(Dispatch.SECOND, 58),
				s.hook.held_modifier_role(Dispatch.KEYBOARD, 29) }, { "ctrl", false, false })
			s.type({ 58, 0 })
			assert_eq(s.hook.held_modifier_role(Dispatch.KEYBOARD, 58), false)
		end)
	end)
end)

helpers.describe("idle wait", function()
	helpers.it("sleeps on the reader with the caller's bound and companions", function()
		Dispatch.session(nil, function(s)
			local companions, asked = { {} }, nil
			s.on.reader.wait_any_readable = function(_, ...) asked = { n = select("#", ...), ... }; return true, false end
			assert_eq({ s.hook.idle_wait(12, companions) }, { true, false })
			assert_eq({ asked.n, asked[1], asked[2] == companions }, { 2, 12, true })
		end)
	end)

	helpers.it("cannot sleep on a stopped hook", function()
		Dispatch.session(nil, function(s)
			s.hook.stop()
			assert_eq(s.hook.idle_wait(12), nil)
		end)
	end)
end)

helpers.describe("the application in front", function()
	--- The context a hook reads from one window answer.
	local function context(prepare)
		local result
		Dispatch.session({ idle = true }, function(s)
			s.focused = { appId = "editor", windowTitle = "notes" }
			s.hook.refreshContext()
			assert_eq(s.hook.getContext(), { appId = "editor", windowTitle = "notes" })
			prepare(s)
			s.hook.refreshContext()
			result = s.hook.getContext()
		end)
		return result
	end

	helpers.it("is read at the start of a capture", function()
		Dispatch.session({ idle = true }, function(s)
			s.focused = { appId = "terminal", windowTitle = "shell" }
			s.hook.start(s.start)
			assert_eq(s.hook.getContext().appId, "terminal")
		end)
	end)

	helpers.it("has empty names for a window that gives none", function()
		assert_eq(context(function(s) s.focused = {} end), { appId = "", windowTitle = "" })
	end)

	helpers.it("keeps the last one when none can be read", function()
		local kept = { appId = "editor", windowTitle = "notes" }
		assert_eq(context(function(s) s.focused = nil end), kept, "no window")
		assert_eq(context(function(s) s.focused = "error" end), kept, "an answer that is no window")
		assert_eq(context(function() package.loaded[FOCUS] = { getFocused = function() error("no desktop") end } end), kept, "a failed read")
		local preload = package.preload[FOCUS]
		local ok, result = pcall(context, function()
			package.loaded[FOCUS] = nil
			package.preload[FOCUS] = function() error("unavailable") end
		end)
		package.preload[FOCUS] = preload
		assert_eq({ ok, result }, { true, kept }, "no window reader")
	end)
end)

helpers.describe("hook queries: a replayed list of events", function()
	helpers.it("leaves none of its keys down behind it", function()
		Dispatch.session({ idle = true }, function(s)
			s.hook._test_drive({ { type = Dispatch.EV_KEY, code = 30, value = 1 } }, { onEmitRaw = function() return true end }, true)
			assert_eq(s.hook.held_forwarded_keys(), {})
		end)
	end)
end)
