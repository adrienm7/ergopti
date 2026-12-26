--- tests/unit/hotstrings/engine/dynamic/personal_info/test_combo_matches_buffer.lua

--- ==============================================================================
--- MODULE: Regression — a pending @-combo must still be on screen to fire
--- DESCRIPTION:
--- personal_info kept two independent answers to "what @-combo is pending": a
--- private state machine fed only from keyDown, and the preview provider, which
--- reads the keymap buffer. The state machine resets on modifiers, navigation,
--- backspace and any non-letter — but a MOUSE CLICK produces no keyDown at all,
--- and neither does a focus change.
---
--- ROOT CAUSE ENCODED:
--- do_expand derives its backspace count from #_combo alone and never checks that
--- the buffer still ends with "@" .. combo. A combo begun in one place and
--- triggered after the caret moved therefore erased that many characters wherever
--- the caret now sat, and injected the personal data there. Two representations
--- of the same fact, one of which cannot observe the event that invalidates it.
---
--- The fix makes the keymap buffer the single authority, the same move the
--- 2026-07-21 pass made for would_fire. These cases drive the real interceptor.
--- ==============================================================================

local helpers = require("tests.helpers")

local TRIGGER = "\u{2605}"


--- Fake keymap capturing the interceptor and every inject_dynamic call.
--- @return table
local function make_fake_keymap()
	local rec = { interceptors = {}, injects = {} }
	rec.km = {
		get_trigger_char          = function() return TRIGGER end,
		is_section_enabled        = function() return true end,
		is_group_enabled          = function() return true end,
		register_lua_group        = function() end,
		set_post_load_hook        = function() end,
		set_group_context         = function() end,
		sort_mappings             = function() end,
		add                       = function() end,
		register_preview_provider = function(fn) rec.preview = fn end,
		register_interceptor      = function(fn) rec.interceptors[#rec.interceptors + 1] = fn end,
		dynamic_rule_within_delay = function() return true end,
		inject_dynamic            = function(deletes, text)
			rec.injects[#rec.injects + 1] = { deletes = deletes, text = text }
			return true
		end,
	}
	return rec
end


--- @param char string
--- @return table Fake keyDown event.
local function key(char)
	return {
		getFlags      = function() return { cmd = false, ctrl = false } end,
		getKeyCode    = function() return 0 end,
		getCharacters = function() return char end,
	}
end


--- Boots personal_info alone against a fake keymap.
--- @return table interceptor, table rec
local function boot(source)
	package.loaded["hotstrings.engine.dynamic.personal_info"] = nil
	local PI  = helpers.load_with_stubs("hotstrings.engine.dynamic.personal_info")
	local rec = make_fake_keymap()
	local path = os.tmpname()
	local fh = assert(io.open(path, "w"))
	fh:write(source or '[info]\nemail_address = "a@b.fr"\n\n[letters]\ne = "email_address"\n')
	fh:close()
	PI.start("", rec.km, path, function(_, publish) return publish() end)
	PI.enable()
	os.remove(path)
	helpers.assert_type(rec.interceptors[1], "function", "personal_info must register an interceptor")
	return rec.interceptors[1], rec
end




-- ==========================================================
-- ==========================================================
-- ======= 1/ The buffer is the authority ===================
-- ==========================================================
-- ==========================================================

helpers.describe("personal_info: a pending @-combo the buffer no longer shows must not expand", function()

	helpers.it("does not expand when the caret moved away between the combo and the trigger", function()
		local interceptor, rec = boot()

		-- The user types "@e" …
		interceptor(key("@"), "")
		interceptor(key("e"), "@")
		-- … then CLICKS somewhere else. No keyDown is delivered for that, so the
		-- state machine still believes "@e" is pending; only the buffer knows.
		local verdict = interceptor(key(TRIGGER), "Bonjour")

		helpers.assert_eq(#rec.injects, 0,
			"a combo the keymap buffer no longer shows must not expand — its backspaces would "
			.. "erase unrelated text and drop the personal data at the wrong caret")
		helpers.assert_eq(verdict, nil,
			"the trigger keystroke must fall through rather than be consumed, so the user still "
			.. "gets the character they typed")
	end)

	helpers.it("(hotstrings-disabled-apps-dynamic) an application without hotstrings expands no tag", function()
		local interceptor, rec = boot()
		local Filter = require("hotstrings.engine.expander.language_filter")
		local function type_tag()
			interceptor(key("@"), "")
			interceptor(key("e"), "@")
			return interceptor(key(TRIGGER), "@e")
		end
		Filter.publish({ disabled_apps = { "com.apple.Terminal" }, personal_only_apps = { "com.microsoft.VSCode" } })
		local ok, err = pcall(function()
			Filter.set_front("com.apple.Terminal")
			helpers.assert_eq(type_tag(), nil, "the keys reach the terminal")
			helpers.assert_eq(#rec.injects, 0)
			Filter.set_front("com.microsoft.VSCode")
			helpers.assert_eq(type_tag(), "consume", "the user's own tag fires where only personal ones run")
			helpers.assert_eq(#rec.injects, 1)
		end)
		Filter.set_front(nil)
		Filter.publish({})
		if not ok then error(err, 0) end
	end)

	helpers.it("still expands normally when the buffer does show the combo", function()
		local interceptor, rec = boot()

		interceptor(key("@"), "")
		interceptor(key("e"), "@")
		local verdict = interceptor(key(TRIGGER), "@e")

		helpers.assert_eq(verdict, "consume", "the ordinary path must keep working")
		helpers.assert_eq(#rec.injects, 1,
			"without this case the check above would pass against an engine that never expands")
		helpers.assert_eq(rec.injects[1].deletes, 2,
			"the two erased characters are the '@' and the one combo letter")
	end)

	helpers.it("does not expand when the buffer shows the combo without its @ sentinel", function()
		local interceptor, rec = boot()

		interceptor(key("@"), "")
		interceptor(key("e"), "@")
		-- A buffer ending in "e" but not "@e": the '@' was erased by something the
		-- interceptor never saw. Erasing two characters here eats a real one.
		local verdict = interceptor(key(TRIGGER), "une")

		helpers.assert_eq(#rec.injects, 0,
			"the '@' sentinel is part of what gets erased, so its absence must block the expansion")
		helpers.assert_eq(verdict, nil)
	end)

end)

helpers.describe("personal_info Unicode aliases", function()
	local source = '[info]\ncity = "Lyon"\nfirst_name = "Marie"\n[letters]\n'
		.. '"é" = "city"\n"ü" = "first_name"\n"ω" = "city"\n"𐐨" = "first_name"\n'

	helpers.it("personal-unicode-alias: collects cased scalars and erases characters rather than bytes", function()
		local interceptor, rec = boot(source)
		local buffer = ""
		for _, character in ipairs({ "@", "É", "ü", "Ω", "𐐀" }) do
			interceptor(key(character), buffer)
			buffer = buffer .. character
		end
		helpers.assert_not_nil(rec.preview(buffer), "the collected Unicode combo has a preview")
		helpers.assert_eq(interceptor(key(TRIGGER), buffer), "consume")
		helpers.assert_eq(#rec.injects, 1)
		helpers.assert_eq(rec.injects[1].deletes, 5, "the sentinel and four scalars")
		-- Each upper letter types its field in capitals (HCD-5).
		helpers.assert_eq(rec.injects[1].text, "LYONMarieLYONMARIE")
	end)

	helpers.it("personal-unicode-alias: Backspace removes a whole supplementary scalar", function()
		local interceptor, rec = boot(source)
		interceptor(key("@"), "")
		interceptor(key("é"), "@")
		interceptor(key("𐐀"), "@é")
		local backspace = key("")
		backspace.getKeyCode = function() return 51 end
		interceptor(backspace, "@é𐐀")
		helpers.assert_not_nil(rec.preview("@é"))
		helpers.assert_eq(interceptor(key(TRIGGER), "@é"), "consume")
		helpers.assert_eq(rec.injects[1].deletes, 2)
		helpers.assert_eq(rec.injects[1].text, "Lyon")
	end)

	helpers.it("personal-unicode-alias: refuses conflicting case twins without erasing the tag", function()
		local interceptor, rec = boot(source .. '"É" = "first_name"\n')
		interceptor(key("@"), "")
		interceptor(key("é"), "@")
		helpers.assert_nil(rec.preview("@é"))
		helpers.assert_nil(interceptor(key(TRIGGER), "@é"))
		helpers.assert_eq(#rec.injects, 0)
	end)

	for _, character in ipairs({ "1", "_", "😀", "\u{0301}", "éü" }) do
		helpers.it("personal-unicode-alias: a non-letter or grouped payload ends collection " .. character, function()
			local interceptor, rec = boot(source)
			interceptor(key("@"), "")
			interceptor(key("é"), "@")
			interceptor(key(character), "@é")
			helpers.assert_nil(rec.preview("@é" .. character))
			helpers.assert_nil(interceptor(key(TRIGGER), "@é" .. character))
			helpers.assert_eq(#rec.injects, 0)
		end)
	end
end)

helpers.describe("personal_info Unicode aliases: preview and expansion agree while erasing", function()
	-- The Mac check « Personal aliases » (TODO, To confirm on the Mac): a cased
	-- Unicode combo typed, then erased one scalar at a time, previews at every
	-- length exactly the fields its expansion types, and erasing past the last
	-- scalar ends the combo so neither previews nor expands.
	local source = '[info]\ncity = "Lyon"\nfirst_name = "Marie"\n[letters]\n'
		.. '"é" = "city"\n"ü" = "first_name"\n"𐐨" = "city"\n'
	local typed = { "É", "Ü", "𐐀" }
	-- The letters are typed upper, so each field types in capitals (HCD-5).
	local fields = { "LYON", "MARIE", "LYON" }

	--- Types "@" and the cased combo, then Backspace until `kept` scalars remain.
	--- @param kept integer
	--- @return function interceptor, table rec, string buffer
	local function erase_to(kept)
		local interceptor, rec = boot(source)
		local buffer = ""
		for _, character in ipairs({ "@", typed[1], typed[2], typed[3] }) do
			interceptor(key(character), buffer)
			buffer = buffer .. character
		end
		for _ = #typed, kept + 1, -1 do
			local backspace = key("")
			backspace.getKeyCode = function() return 51 end
			interceptor(backspace, buffer)
			buffer = buffer:sub(1, utf8.offset(buffer, -1) - 1)
		end
		return interceptor, rec, buffer
	end

	for kept = #typed, 1, -1 do
		helpers.it("personal-unicode-alias: " .. kept .. " scalar(s) left preview what they expand", function()
			local interceptor, rec, buffer = erase_to(kept)
			local expected = {}
			for index = 1, kept do expected[index] = fields[index] end
			helpers.assert_eq(rec.preview(buffer), table.concat(expected, " ⇥ "),
				"the preview names each field the remaining combo resolves to")
			helpers.assert_eq(interceptor(key(TRIGGER), buffer), "consume")
			helpers.assert_eq(#rec.injects, 1)
			helpers.assert_eq(rec.injects[1].deletes, kept + 1, "the sentinel and the remaining scalars")
			helpers.assert_eq(rec.injects[1].text, table.concat(expected), "the expansion types what was previewed")
		end)
	end

	helpers.it("personal-unicode-alias: erasing past the last scalar ends the combo", function()
		local interceptor, rec, buffer = erase_to(0)
		helpers.assert_eq(buffer, "@")
		local backspace = key("")
		backspace.getKeyCode = function() return 51 end
		interceptor(backspace, buffer)
		helpers.assert_nil(rec.preview(""), "nothing previews once the sentinel is erased")
		helpers.assert_nil(interceptor(key(TRIGGER), ""), "the trigger falls through")
		helpers.assert_eq(#rec.injects, 0)
	end)
end)
