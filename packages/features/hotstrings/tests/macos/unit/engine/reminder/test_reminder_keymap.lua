--- tests/unit/hotstrings/engine/reminder/test_reminder_keymap.lua

--- ==============================================================================
--- MODULE: Hotstring Reminder Through the Keymap (macOS)
--- DESCRIPTION:
--- Drives the real keymap eventtap with hotstrings.reminder_mode on. Pinned: a
--- text typed by hand is reminded and left alone; strict mode erases it and
--- holds the space back; one Backspace while the reminder is up, or Cmd+Z,
--- keeps the text for good; an expansion, a terminal, a secure field, a
--- disabled group and a private output are no missed opportunity.
--- ==============================================================================

local helpers = require("tests.helpers")
local KeymapWorld = require("tests.support.keymap_world")

local NOTICE = "hotstrings.adapters.reminder_notice"
local KEYCODE_BACKSPACE = 51
local KEYCODE_LEFT = 123
local REMIND, ERASED = "notice", "erased"

--- Runs a case with the reminder in a mode and always restores the graph.
--- @param opts table { mode, secure, terminal }
--- @param body function (world, notices)
local function with_reminder(opts, body)
	local notices = {}
	local notice = { show = function(text, seconds)
		notices[#notices + 1] = text
		assert(seconds > 0, "a notice must stay a while")
		return true
	end }
	local world = KeymapWorld.new({ secure = opts.secure, keep = { [NOTICE] = notice } })
	local i18n = package.loaded["core.i18n.engine.i18n"]
	local get = i18n.get
	i18n.get = function(key, ...)
		if key == "hotstring_reminder.notice" then return REMIND .. " {1} {2}" end
		if key == "hotstring_reminder.notice_erased" then return ERASED .. " {1} {2}" end
		return get(key, ...)
	end
	local ok, err = xpcall(function()
		local keymap = world.keymap
		keymap.add("ct★", "c’était", { is_word = true, auto_expand = true })
		keymap.add("rdv", "rendez-vous", { is_word = true })
		keymap.add("iban", "FR7612345678", { is_word = true, is_private = true })
		keymap.sort_mappings()
		keymap.focused_input_is_terminal = function() return opts.terminal == true end
		assert(keymap.set_reminder_mode(opts.mode), "the mode must commit")
		-- The index is built on the turn after the first key that asks for it.
		world.press(" ")
		world.press(" ")
		world.effects.emitted = {}
		body(world, notices)
	end, debug.traceback)
	i18n.get = get
	package.loaded[NOTICE] = nil
	world.restore()
	if not ok then error(err, 0) end
end

helpers.describe("hotstring reminder through the keymap (macOS)", function()
	helpers.it("a text typed by hand is reminded once and left as typed", function()
		with_reminder({ mode = "reminder" }, function(w, notices)
			w.type("c'était")
			helpers.assert_eq(w.press(" "), false, "the space reaches the application")
			helpers.assert_eq(notices, { REMIND .. " c'était ct★" })
			w.type("c'était ")
			helpers.assert_eq(#notices, 1, "silent for its pause")
			helpers.assert_eq(#w.effects.emitted, 0, "nothing is typed or erased")
		end)
	end)

	helpers.it("(leave-text-alone) reminds of nothing while the text is left alone", function()
		with_reminder({ mode = "strict" }, function(w, notices)
			local Quiet = require("hotstrings.engine.matcher.quiet_typing")
			Quiet.toggle()
			w.type("c'était")
			helpers.assert_eq(w.press(" "), false, "nothing is erased")
			helpers.assert_eq(notices, {})
			Quiet.toggle()
			w.type("c'était")
			helpers.assert_eq(w.press(" "), true, "and it is back")
			helpers.assert_eq(#notices, 1)
		end)
	end)

	helpers.it("strict mode erases the text and its mark, and holds the space back", function()
		with_reminder({ mode = "strict" }, function(w, notices)
			w.type("hier c'était.")
			helpers.assert_eq(w.press(" "), true, "the space never reaches the application")
			helpers.assert_eq(#w.effects.emitted, 1)
			helpers.assert_eq(w.effects.emitted[1].deletes, 8, "seven letters and the period")
			helpers.assert_eq(w.effects.emitted[1].text, "")
			helpers.assert_eq(notices, { ERASED .. " c'était ct★" })
			w.type("ct★")
			helpers.assert_eq(w.effects.emitted[2].text, "c’était", "the trigger types it")
		end)
	end)

	helpers.it("a Backspace while the reminder is up gives the text back, for good", function()
		with_reminder({ mode = "strict" }, function(w, notices)
			w.type("hier c'était ")
			w.advance(2)
			helpers.assert_eq(w.press("\b", KEYCODE_BACKSPACE), true, "the Backspace is the undo, not a deletion")
			helpers.assert_eq(w.effects.emitted[2].text, "c'était ")
			helpers.assert_eq(w.effects.emitted[2].deletes, 0, "nothing before the text is erased")
			w.type("c'était ")
			helpers.assert_eq(#w.effects.emitted, 2, "typed again, it is the user's choice")
			helpers.assert_eq(#notices, 1)
		end)
	end)

	helpers.it("a later Backspace is an ordinary one", function()
		with_reminder({ mode = "strict" }, function(w)
			w.type("hier c'était ")
			w.advance(60)
			helpers.assert_eq(w.press("\b", KEYCODE_BACKSPACE), false)
			helpers.assert_eq(#w.effects.emitted, 1)
		end)
	end)

	helpers.it("Cmd+Z right after an erase keeps the text the application brings back", function()
		with_reminder({ mode = "strict" }, function(w)
			w.type("hier c'était ")
			helpers.assert_eq(w.press("z", 6, { cmd = true }), false, "the application undoes it itself")
			w.type("c'était ")
			helpers.assert_eq(#w.effects.emitted, 1)
		end)
	end)
end)

helpers.describe("hotstring reminder through the keymap: what counts as typed by hand (macOS)", function()
	helpers.it("a terminal and Return are reminded, never erased", function()
		with_reminder({ mode = "strict", terminal = true }, function(w, notices)
			w.type("c'était")
			helpers.assert_eq(w.press(" "), false)
			helpers.assert_eq(notices, { REMIND .. " c'était ct★" })
		end)
		with_reminder({ mode = "strict" }, function(w, notices)
			w.type("c'était")
			helpers.assert_eq(w.press("\r", 36), false)
			helpers.assert_eq(notices, { REMIND .. " c'était ct★" })
		end)
	end)

	helpers.it("an expansion and a text around a caret move are not typed by hand", function()
		with_reminder({ mode = "reminder" }, function(w, notices)
			w.type("ct★ rdv ")
			helpers.assert_eq(#notices, 0)
			w.keymap.set_arrow_resets_word(false)
			w.type("rendez-")
			w.press("", KEYCODE_LEFT)
			w.type("vous ")
			helpers.assert_eq(#notices, 0, "the word was kept, the caret moved")
		end)
	end)

	helpers.it("a word corrected with Backspace is still typed by hand", function()
		with_reminder({ mode = "reminder" }, function(w, notices)
			w.type("c'étaot")
			w.press("\b", KEYCODE_BACKSPACE)
			w.press("\b", KEYCODE_BACKSPACE)
			w.type("it ")
			helpers.assert_eq(#notices, 1)
		end)
	end)

	helpers.it("(hotstrings-personal-only-apps) an application's own scope decides which triggers are named", function()
		local TERMINAL, EDITOR = "com.apple.Terminal", "com.microsoft.VSCode"
		with_reminder({ mode = "reminder" }, function(w, notices)
			local Filter = require("hotstrings.engine.expander.language_filter")
			Filter.publish({ disabled_apps = { TERMINAL }, personal_only_apps = { EDITOR } })
			local ok, err = pcall(function()
				Filter.set_front(EDITOR)
				w.type("c'était ")
				helpers.assert_eq(#notices, 0, "a pack trigger types nothing there")
				Filter.set_front(TERMINAL)
				w.type("rendez-vous ")
				helpers.assert_eq(#notices, 0, "no hotstring runs there")
				Filter.set_front("com.apple.Notes")
				w.type("c'était ")
				helpers.assert_eq(#notices, 1, "elsewhere it is reminded")
			end)
			Filter.set_front(nil)
			Filter.publish({})
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("off, a secure field, a private output and a mapping just removed stay silent", function()
		with_reminder({ mode = "off" }, function(w, notices)
			w.type("c'était ")
			helpers.assert_eq(#notices, 0, "off")
		end)
		with_reminder({ mode = "strict", secure = true }, function(w, notices)
			w.type("c'était ")
			helpers.assert_eq(#notices + #w.effects.emitted, 0, "secure")
		end)
		with_reminder({ mode = "reminder" }, function(w, notices)
			w.type("FR7612345678 ")
			helpers.assert_eq(#notices, 0, "private")
			w.keymap.set_repeat_feature_enabled(true)
			w.type("c'était ")
			helpers.assert_eq(#notices, 0, "a changed registry silences the old index")
			w.type("c'était ")
			helpers.assert_eq(#notices, 1, "until the new one is built")
		end)
	end)
end)
