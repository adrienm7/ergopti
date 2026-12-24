--- tests/unit/hotstrings/engine/expander/terminators/test_word_reset_policy.lua

--- ==============================================================================
--- MODULE: Word Reset After A Pause Or A Click
--- DESCRIPTION:
--- After a pause without typing, the keymap kept the previous word: its timeout
--- was derived from the largest expansion delay and was "never" as soon as one
--- delay was 0, which every shipped configuration has. The first key after the
--- pause was read as the middle of that word, so word-start hotstrings stayed
--- silent. A mouse click emptied the buffer but declared the new run mid-word,
--- with the same effect. Both now follow hotstrings.idle_reset_seconds (default
--- 3 s, 0 = never) and hotstrings.click_resets_word (default true), driven here
--- through the real keyDown and mouse taps.
--- ==============================================================================

local helpers = require("tests.helpers")
local Manifest = require("menu.engine.manifest_reader")
local HotstringCore = require("hotstrings.engine.matcher.engine")

--- Loads the real keymap with its taps captured and its LLM bridge inert.
--- @return table fixture
local function load_keymap()
	for name in pairs(package.loaded) do
		if type(name) == "string" and (helpers.in_module_family(name, "hotstrings.engine.expander") or helpers.in_module_family(name, "ai.engine")
			or name == "platform.input.synthetic_input" or name == "diagnostics.adapters.event_provenance") then
			package.loaded[name] = nil
		end
	end
	package.loaded["ai.engine.bridge"] = setmetatable({
		init = function() return true end,
		handle_llm_keys = function() return false end,
		check_escape_reset = function() return false end,
		get_llm_enabled = function() return false end,
		is_runtime_available = function() return true end,
		reset_for_action_epoch = function() return true end,
	}, { __index = function() return function() end end })

	local scheduler = require("core.events.timer_scheduler")
	local scheduler_hs = hs
	local original_awake = scheduler.hotstring_time
	scheduler.hotstring_time = function() return original_awake() + 10000 end
	local state = nil
	local RealState = require("hotstrings.engine.expander.state")
	package.loaded["hotstrings.engine.expander.state"] = setmetatable({
		new = function(...)
			state = RealState.new(...)
			return state
		end,
	}, { __index = RealState })

	package.loaded["tests.stubs.hs"] = nil
	local base_hs = require("tests.stubs.hs")
	local taps = {}
	local eventtap = {}
	for key, value in pairs(base_hs.eventtap) do eventtap[key] = value end
	eventtap.new = function(types, callback)
		local tap = {
			types = types, callback = callback, enabled = true,
			start = function(self) self.enabled = true; return self end,
			stop = function(self) self.enabled = false; return self end,
			isEnabled = function(self) return self.enabled end,
		}
		taps[#taps + 1] = tap
		return tap
	end
	local keymap = helpers.load_with_stubs("hotstrings.engine.expander", { eventtap = eventtap })
	local Utils = require("hotstrings.engine.expander.utils")
	Utils.is_ignored_window = function() return false, 1 end
	Utils.is_secure_field = function() return false, 1 end
	local hs_stub = require("hs")
	local types = hs_stub.eventtap.event.types
	local keydown, mouse = nil, nil
	for _, tap in ipairs(taps) do
		if #tap.types == 1 and tap.types[1] == types.keyDown then keydown = tap.callback end
		if tap.types[1] == types.leftMouseDown then mouse = tap.callback end
	end
	helpers.assert_not_nil(keydown, "the production keyDown tap must be created")
	helpers.assert_not_nil(mouse, "the production mouse tap must be created")
	helpers.assert_not_nil(state, "the keymap must build its state through the state module")

	local function event(event_type, keycode, chars)
		local properties = hs_stub.eventtap.event.properties
		return {
			getType = function() return event_type end,
			getKeyCode = function() return keycode end,
			getFlags = function() return {} end,
			getCharacters = function() return chars or "" end,
			getProperty = function(_self, property)
				if property == properties.eventSourceUserData then return 0 end
				return hs_stub.processInfo.processID
			end,
		}
	end
	return {
		keymap = keymap,
		state = state,
		clock_hs = scheduler_hs,
		now = function() return scheduler.hotstring_time() end,
		type_char = function(chars) return keydown(event(types.keyDown, 0, chars)) end,
		press = function(keycode, chars) return keydown(event(types.keyDown, keycode, chars)) end,
		backspace = function() return keydown(event(types.keyDown, 51, "")) end,
		click = function() return mouse(event(types.leftMouseDown, 0)) end,
		cleanup = function()
			scheduler.hotstring_time = original_awake
			for name in pairs(package.loaded) do
				if type(name) == "string" and helpers.in_module_family(name, "hotstrings.engine.expander") then package.loaded[name] = nil end
			end
		end,
	}
end

--- Runs a body against a fresh keymap and always unloads it.
--- @param body function Receives the fixture.
local function with_keymap(body)
	local fixture = load_keymap()
	-- The first key binds the window context, which itself starts a new run;
	-- type it before the scenario so only the pause or the click is observed.
	local ok, err = pcall(fixture.type_char, "x")
	if ok then ok, err = pcall(body, fixture) end
	fixture.cleanup()
	if not ok then error(err, 0) end
end

--- Leaves the buffer mid-word, as if "abc" had been typed `pause` seconds ago.
--- @param fixture table
--- @param pause number Seconds since the previous key.
local function mid_word(fixture, pause)
	fixture.state.buffer = "abc"
	fixture.state.start_is_word_boundary = false
	fixture.state.last_key_time = fixture.now() - pause
end

helpers.describe("hotstring backspace with composed characters (hotstring-grapheme-backspace)", function()
	helpers.it("does not retain a fragment of a deleted combining sequence", function()
		with_keymap(function(f)
			for _, text in ipairs({
				"ze" .. utf8.char(0x0301), "z👍🏽", "z👨‍👩‍👧", "z🇫🇷", "z❤️", "zé", "za",
			}) do
				f.state.buffer = text
				f.state.start_is_word_boundary = true
				f.backspace()
				helpers.assert_eq(f.state.buffer, "z", "Backspace removes exactly the final composed character")
			end
			f.state.buffer = "e" .. utf8.char(0x0301)
			f.backspace()
			helpers.assert_eq(f.state.buffer, "", "the app deletes the composed character, not just its mark")
			f.state.buffer = "z" .. string.char(0xFF)
			f.state.start_is_word_boundary = true
			f.backspace()
			helpers.assert_eq(f.state.buffer, "")
			helpers.assert_eq(f.state.start_is_word_boundary, false, "invalid UTF-8 cannot prove a word boundary")
		end)
	end)
end)

helpers.describe("hotstring Unicode buffer cap (hotstring-buffer-codepoints)", function()
	helpers.it("keeps at most 500 codepoints without dropping shorter multibyte text", function()
		with_keymap(function(f)
			f.state.buffer = ""
			f.type_char(string.rep("a", 501))
			helpers.assert_eq(f.state.buffer, string.rep("a", 500), "ASCII is capped by characters, not bytes")
			helpers.assert_eq(f.state.start_is_word_boundary, false)
			f.state.buffer, f.state.start_is_word_boundary = "", true
			f.type_char(string.rep("é", 300))
			helpers.assert_eq(f.state.buffer, string.rep("é", 300), "300 multibyte characters fit")
			helpers.assert_eq(f.state.start_is_word_boundary, true, "an untrimmed boundary remains valid")
			f.state.buffer = ""
			f.type_char(string.rep("😀", 501))
			helpers.assert_eq(f.state.buffer, string.rep("😀", 500), "emoji count as codepoints")
		end)
	end)
end)

helpers.describe("hotstrings.idle_reset_seconds: a pause starts a new word", function()
	helpers.it("ships 3 s and a click that starts a word, from the manifest", function()
		helpers.assert_eq(Manifest.default_for("hotstrings.idle_reset_seconds"), 3)
		helpers.assert_eq(Manifest.default_for("hotstrings.click_resets_word"), true)
		with_keymap(function(f)
			helpers.assert_eq(f.keymap.get_idle_reset_seconds(), 3)
			helpers.assert_eq(f.state.WORD_TIMEOUT_SEC, 3,
				"the delays must no longer turn the shipped pause into never")
			helpers.assert_eq(f.keymap.is_click_resets_word_enabled(), true)
		end)
	end)

	helpers.it("expires suppression after wall-clock rollback on the real key tap (hotstring-clock-regression)", function()
		with_keymap(function(f)
			local scheduler = require("core.events.timer_scheduler")
			local old_awake, old_wall = scheduler.hotstring_time, hs.timer.secondsSinceEpoch
			local awake, wall = 1000, 1000
			scheduler.hotstring_time = function() return awake end
			hs.timer.secondsSinceEpoch = function() return wall end
			local ok, err = pcall(function()
				f.state.suppress_rescan(0.5)
				awake, wall = 1001, 941
				f.type_char("d")
				helpers.assert_eq(f.state.buffer, "d", "a civil clock rollback must not extend suppression")
			end)
			scheduler.hotstring_time, hs.timer.secondsSinceEpoch = old_awake, old_wall
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("expires suppression after sleep on the real key tap (hotstring-clock-wake)", function()
		with_keymap(function(f)
			local scheduler = require("core.events.timer_scheduler")
			local old_awake, old_wall = scheduler.awake_time, f.clock_hs.timer.secondsSinceEpoch
			local awake, wall = 20000, 50000
			scheduler.awake_time = function() return awake end
			f.clock_hs.timer.secondsSinceEpoch = function() return wall end
			local ok, err = pcall(function()
				f.state.suppress_rescan(0.5)
				awake, wall = 20000.1, 50060.1
				f.type_char("d")
				helpers.assert_eq(f.state.buffer, "d", "sleep must consume the suppression window")
			end)
			scheduler.awake_time, f.clock_hs.timer.secondsSinceEpoch = old_awake, old_wall
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("a pause of the configured length restarts the buffer at a word start", function()
		with_keymap(function(f)
			mid_word(f, 3)
			helpers.assert_eq(f.type_char("d"), false, "the letter is typed")
			helpers.assert_eq(f.state.buffer, "d", "the previous word is forgotten")
			helpers.assert_eq(f.state.start_is_word_boundary, true,
				"a word-start hotstring may fire on the new run")
		end)
	end)

	helpers.it("a shorter pause keeps the word in progress", function()
		with_keymap(function(f)
			mid_word(f, 2)
			f.type_char("d")
			helpers.assert_eq(f.state.buffer, "abcd")
			helpers.assert_eq(f.state.start_is_word_boundary, false)
		end)
	end)

	-- A new window or title starts a word, as a new focused control does on
	-- Windows and a focus change on Linux: at an unknown start the mid-word
	-- `rrê` > `rru` beat its word-start mask `arrê`, so « arrête » typed after
	-- a window change became « arrute » (maintainer report of 2026-12-06).
	helpers.it("a window change restarts the buffer at a word start", function()
		with_keymap(function(f)
			mid_word(f, 0)
			local Utils = require("hotstrings.engine.expander.utils")
			Utils.is_ignored_window = function() return false, 2 end
			Utils.focus_moved_since = function() return true end
			helpers.assert_eq(f.type_char("d"), false, "the letter is typed")
			helpers.assert_eq(f.state.buffer, "d", "the other window's word is forgotten")
			helpers.assert_eq(f.state.start_is_word_boundary, true,
				"a word-start mask such as « arrê » applies to the first word typed there")
		end)
	end)

	-- A browser's address bar raises title, focused-element and cache changes
	-- while a word is typed, in the same window. Declaring a word start there
	-- made « ab », reset, « c » offer and fire « c’est » mid-word (maintainer
	-- report of 2026-12-09, macOS): such a reset keeps an unknown start.
	helpers.it("a context change in the same window keeps the run mid-word (same-window-reset-mid-word)", function()
		with_keymap(function(f)
			local Registry = require("hotstrings.engine.expander.registry")
			local Expander = require("hotstrings.engine.expander.expander")
			Registry.add("c" .. f.state.magic_key, "c’est", { auto_expand = true, is_word = true })
			Registry.sort_mappings()
			f.state.buffer = "ab"
			f.state.start_is_word_boundary = false
			f.state.last_key_time = f.now()
			local Utils = require("hotstrings.engine.expander.utils")
			Utils.is_ignored_window = function() return false, 2 end
			Utils.focus_moved_since = function() return false end
			Utils.field_changed_since = function() return true end
			helpers.assert_eq(f.type_char("c"), false, "the letter is typed")
			helpers.assert_eq(f.state.buffer, "c", "the text before the change is no longer trusted")
			helpers.assert_eq(f.state.start_is_word_boundary, false,
				"the caret did not move: « c » may be the end of « abc »")
			helpers.assert_nil(Expander.resolve_magic_action(f.state.buffer),
				"« abc » must not offer « c’est », in the preview or on the magic key")
		end)
	end)

	-- Tab and Shift+Tab move to the next field of a form: the key itself starts
	-- a word, and the focused-element change that follows it is that move, so
	-- « ab », Tab, « c★ » still gives « c’est » (maintainer, 2026-12-09).
	helpers.it("Tab starts a word, also across the focus change it causes (tab-starts-a-word)", function()
		with_keymap(function(f)
			local Registry = require("hotstrings.engine.expander.registry")
			local Expander = require("hotstrings.engine.expander.expander")
			local Keycodes = require("platform.input.keycodes")
			Registry.add("c" .. f.state.magic_key, "c’est", { auto_expand = true, is_word = true })
			Registry.sort_mappings()
			f.type_char("a")
			f.type_char("b")
			f.press(Keycodes.TAB, "\t")
			helpers.assert_eq(f.state.buffer, "", "Tab forgets the previous field's word")
			helpers.assert_eq(f.state.start_is_word_boundary, true, "Tab starts a word by itself")
			local Utils = require("hotstrings.engine.expander.utils")
			Utils.is_ignored_window = function() return false, 2 end
			Utils.focus_moved_since = function() return false end
			Utils.field_changed_since = function() return false end
			f.type_char("c")
			helpers.assert_eq(f.state.buffer, "c", "a retitle after Tab keeps no older text")
			helpers.assert_eq(f.state.start_is_word_boundary, true,
				"the focused-element change after Tab is the move to the next field")
			local resolution = Expander.resolve_magic_action(f.state.buffer)
			helpers.assert_not_nil(resolution, "« ab », Tab, « c★ » offers « c’est »")
			helpers.assert_eq(resolution.winner.eff_plain, "c’est")
		end)
	end)

	-- The same address bar retitles its window while « abc » is typed. Emptying
	-- the buffer there lost « ab », so a personal « abc★ » did not expand
	-- (maintainer report of 2026-12-09): a title change of the same window and
	-- focused element keeps the typed buffer and its start.
	helpers.it("a title change of the same field keeps the typed word (same-window-retitle-keeps-word)", function()
		with_keymap(function(f)
			local Registry = require("hotstrings.engine.expander.registry")
			local Expander = require("hotstrings.engine.expander.expander")
			Registry.add("abc" .. f.state.magic_key, "alphabet", { auto_expand = true, is_word = true })
			Registry.add("c" .. f.state.magic_key, "c’est", { auto_expand = true, is_word = true })
			Registry.sort_mappings()
			f.type_char(" ")
			f.type_char("a")
			f.type_char("b")
			local Utils = require("hotstrings.engine.expander.utils")
			Utils.is_ignored_window = function() return false, 2 end
			Utils.focus_moved_since = function() return false end
			Utils.field_changed_since = function() return false end
			helpers.assert_eq(f.type_char("c"), false, "the letter is typed")
			helpers.assert_eq(f.state.buffer:sub(-3), "abc", "« ab » typed before the retitle is kept")
			local resolution = Expander.resolve_magic_action(f.state.buffer)
			helpers.assert_not_nil(resolution, "« abc★ » is offered across the retitle")
			helpers.assert_eq(resolution.winner.eff_plain, "alphabet", "« abc★ », never « c’est » mid-word")
		end)
	end)

	-- The AI completes its own copy of the text: emptying it at a retitle left
	-- the prediction with the letters typed after it only.
	helpers.it("a title change of the same field keeps the text the AI reads (same-window-retitle-keeps-ai-text)", function()
		for _, case in ipairs({ { changed = false, expected = "abc" }, { changed = true, expected = "c" } }) do
			with_keymap(function(f)
				f.type_char(" ")
				f.type_char("a")
				f.type_char("b")
				local Utils = require("hotstrings.engine.expander.utils")
				Utils.is_ignored_window = function() return false, 2 end
				Utils.focus_moved_since = function() return false end
				Utils.field_changed_since = function() return case.changed end
				f.type_char("c")
				helpers.assert_eq(f.state.llm_buffer:match("%S*$"), case.expected,
					case.changed and "another field starts a new text" or "the same field keeps its text")
			end)
		end
	end)

	-- A key that reached an unclassified window passed through unbuffered, so
	-- the buffer no longer matches the field even when only the title changed.
	helpers.it("a title change seen while unclassified still empties the buffer (same-window-retitle-unclassified)", function()
		with_keymap(function(f)
			mid_word(f, 0)
			local Utils = require("hotstrings.engine.expander.utils")
			Utils.is_ignored_window = function() return nil, 2 end
			Utils.focus_moved_since = function() return false end
			Utils.field_changed_since = function() return false end
			f.type_char("d")
			helpers.assert_eq(f.state.buffer, "", "a key passed through an unclassified window is not trusted")
			helpers.assert_eq(f.state.start_is_word_boundary, false, "the caret did not move")
		end)
	end)

	-- Return submits a form field or an address bar; the title change it causes
	-- is that navigation landing, so the next run starts a word (maintainer).
	helpers.it("Return then a title change starts a word (same-window-retitle-after-return)", function()
		with_keymap(function(f)
			local Keycodes = require("platform.input.keycodes")
			f.type_char("a")
			f.type_char("b")
			f.press(Keycodes.RETURN, "\r")
			local Utils = require("hotstrings.engine.expander.utils")
			Utils.is_ignored_window = function() return false, 2 end
			Utils.focus_moved_since = function() return false end
			Utils.field_changed_since = function() return false end
			f.type_char("c")
			helpers.assert_eq(f.state.buffer, "c", "the word typed before Return is forgotten")
			helpers.assert_eq(f.state.start_is_word_boundary, true, "Return then the retitle start a word")
		end)
	end)

	-- A click starts a word whatever title change follows it.
	helpers.it("a click then a title change starts a word (same-window-retitle-after-click)", function()
		with_keymap(function(f)
			f.type_char("a")
			f.type_char("b")
			f.click()
			local Utils = require("hotstrings.engine.expander.utils")
			Utils.is_ignored_window = function() return false, 2 end
			Utils.focus_moved_since = function() return false end
			Utils.field_changed_since = function() return false end
			f.type_char("c")
			helpers.assert_eq(f.state.buffer, "c", "the word typed before the click is forgotten")
			helpers.assert_eq(f.state.start_is_word_boundary, true, "the click starts a word")
		end)
	end)

	helpers.it("the same abbreviation after a space is still offered (same-window-reset-word-start)", function()
		with_keymap(function(f)
			local Registry = require("hotstrings.engine.expander.registry")
			local Expander = require("hotstrings.engine.expander.expander")
			Registry.add("c" .. f.state.magic_key, "c’est", { auto_expand = true, is_word = true })
			Registry.sort_mappings()
			f.type_char(" ")
			f.type_char("c")
			local resolution = Expander.resolve_magic_action(f.state.buffer)
			helpers.assert_not_nil(resolution, "« c » typed as a word is offered")
			helpers.assert_eq(resolution.winner.eff_plain, "c’est")
		end)
	end)

	helpers.it("0 disables the reset whatever the pause", function()
		with_keymap(function(f)
			helpers.assert_eq(f.keymap.set_idle_reset_seconds(0), true)
			mid_word(f, 3600)
			f.type_char("d")
			helpers.assert_eq(f.state.buffer, "abcd")
			helpers.assert_eq(f.state.start_is_word_boundary, false)
		end)
	end)

	helpers.it("a custom delay is applied live", function()
		with_keymap(function(f)
			helpers.assert_eq(f.keymap.set_idle_reset_seconds(7.5), true)
			mid_word(f, 5)
			f.type_char("d")
			helpers.assert_eq(f.state.buffer, "abcd", "5 s is no pause under a 7.5 s setting")
			mid_word(f, 8)
			f.type_char("d")
			helpers.assert_eq(f.state.buffer, "d")
		end)
	end)

	helpers.it("the first key ever is never a pause", function()
		with_keymap(function(f)
			f.state.buffer = "abc"
			f.state.start_is_word_boundary = false
			f.state.last_key_time = 0
			f.type_char("d")
			helpers.assert_eq(f.state.buffer, "abcd")
		end)
	end)

	for _, invalid in ipairs({ -1, 0 / 0, math.huge, "3", true }) do
		helpers.it("refuses the idle value " .. tostring(invalid), function()
			with_keymap(function(f)
				helpers.assert_eq(f.keymap.set_idle_reset_seconds(invalid), false)
				helpers.assert_eq(f.keymap.get_idle_reset_seconds(), 3)
			end)
		end)
	end
end)

helpers.describe("hotstrings.cascade_max_arrows: how many expansions a chain may hold", function()
	helpers.it("ships at three arrows, the manifest default", function()
		helpers.assert_eq(Manifest.default_for("hotstrings.cascade_max_arrows"), 3)
		with_keymap(function(f)
			helpers.assert_eq(f.keymap.get_cascade_max_arrows(), 3)
			helpers.assert_eq(f.state.CASCADE_MAX_ARROWS, 3, "the expander reads the state field")
		end)
	end)

	helpers.it("is applied live and read back", function()
		with_keymap(function(f)
			helpers.assert_eq(f.keymap.set_cascade_max_arrows(2), true)
			helpers.assert_eq(f.keymap.get_cascade_max_arrows(), 2)
			helpers.assert_eq(f.state.CASCADE_MAX_ARROWS, 2)
			helpers.assert_eq(f.keymap.set_cascade_max_arrows(1), true)
			helpers.assert_eq(f.state.CASCADE_MAX_ARROWS, 1)
		end)
	end)

	for _, invalid in ipairs({ 0, 11, -1, 1.5, 0 / 0, math.huge, "2", true }) do
		helpers.it("refuses the cascade arrow count " .. tostring(invalid), function()
			with_keymap(function(f)
				helpers.assert_eq(f.keymap.set_cascade_max_arrows(1), true)
				helpers.assert_eq(f.keymap.set_cascade_max_arrows(invalid), false)
				helpers.assert_eq(f.keymap.get_cascade_max_arrows(), 1, "a refused arrow count leaves the live one")
			end)
		end)
	end
end)

helpers.describe("hotstrings.click_resets_word: a click starts a new word", function()
	helpers.it("on, the run after a click starts a word", function()
		with_keymap(function(f)
			mid_word(f, 0)
			f.click()
			helpers.assert_eq(f.state.buffer, "")
			helpers.assert_eq(f.state.start_is_word_boundary, true)
		end)
	end)

	helpers.it("off, the click still empties the buffer but the run is mid-word", function()
		with_keymap(function(f)
			helpers.assert_eq(f.keymap.set_click_resets_word(false), true)
			mid_word(f, 0)
			f.click()
			helpers.assert_eq(f.state.buffer, "")
			helpers.assert_eq(f.state.start_is_word_boundary, false)
		end)
	end)

	helpers.it("refuses a non-boolean", function()
		with_keymap(function(f)
			helpers.assert_eq(f.keymap.set_click_resets_word("yes"), false)
			helpers.assert_eq(f.keymap.is_click_resets_word_enabled(), true)
		end)
	end)
end)

helpers.describe("hotstrings.backspace_restore_*: the keymap owns the Backspace undo (backspace-restore-keymap)", function()
	helpers.it("seeds the option and the window from the manifest and validates their setters", function()
		with_keymap(function(f)
			helpers.assert_eq(f.keymap.is_backspace_restore_enabled(),
				Manifest.default_for("hotstrings.backspace_restore_enabled"))
			helpers.assert_eq(f.keymap.get_backspace_restore_window_ms(),
				Manifest.default_for("hotstrings.backspace_restore_window_ms"))
			helpers.assert_eq(f.state.backspace_restore_enabled, true, "the expander reads the seeded option")
			for _, invalid in ipairs({ 10, 20000, 1.5, "500", true }) do
				helpers.assert_eq(f.keymap.set_backspace_restore_window_ms(invalid), false,
					"the shared value check refuses " .. tostring(invalid))
			end
			helpers.assert_eq(f.keymap.get_backspace_restore_window_ms(), 500, "a refusal keeps the window")
			helpers.assert_eq(f.keymap.set_backspace_restore_window_ms(2000), true)
			helpers.assert_eq(f.state.backspace_restore_window_ms, 2000)
			helpers.assert_eq(f.keymap.set_backspace_restore_enabled("yes"), false)
			f.state.undoable = { trigger = "adn", typed = "ADN ", buffer_after = f.state.buffer }
			helpers.assert_eq(f.keymap.set_backspace_restore_enabled(false), true)
			helpers.assert_nil(f.state.undoable, "switching the option off drops a kept record")
		end)
	end)

	helpers.it("another key in between drops the record before the Backspace", function()
		with_keymap(function(f)
			f.state.buffer = "ADN "
			f.state.undoable = { trigger = "adn", typed = "ADN ", replayed = " ", buffer_after = "ADN ",
				committed_ms = f.now() * 1000 }
			f.type_char("x")
			helpers.assert_nil(f.state.undoable, "the keystroke takes the record off")
			helpers.assert_eq(f.backspace(), false, "the Backspace is a plain Backspace")
			helpers.assert_eq(f.state.buffer, "ADN ", "it deletes the x only")
		end)
	end)
end)

helpers.describe("shared idle-reset rule as the macOS driver uses it", function()
	helpers.it("resets at the delay, not before, and never when disabled", function()
		helpers.assert_eq(HotstringCore.idle_resets_word(1000, 4000, 3, 0), true)
		helpers.assert_eq(HotstringCore.idle_resets_word(1000, 3999, 3, 0), false)
		helpers.assert_eq(HotstringCore.idle_resets_word(nil, 999999, 3, 0), false)
		helpers.assert_eq(HotstringCore.idle_resets_word(0, 999999, 0, 0), false)
		helpers.assert_eq(HotstringCore.idle_resets_word(1000, 4000, 3, 1000), false,
			"a gap no wider than the clock resolution plus the delay is no proven pause")
	end)

	helpers.it("validates the stored value", function()
		helpers.assert_eq(HotstringCore.valid_idle_reset_seconds(0), true)
		helpers.assert_eq(HotstringCore.valid_idle_reset_seconds(2.5), true)
		for _, invalid in ipairs({ -0.5, 0 / 0, math.huge, "3", nil }) do
			helpers.assert_eq(HotstringCore.valid_idle_reset_seconds(invalid), false)
		end
		local ok, err = pcall(HotstringCore.idle_resets_word, 0, 1, -1, 0)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("idle delay", 1, true) ~= nil, "the refusal names the idle delay")
	end)
end)

require("tests.lua.hotstrings.idle_clock_contract").register(helpers)

return true
