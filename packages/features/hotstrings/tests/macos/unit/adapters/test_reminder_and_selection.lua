--- tests/unit/hotstrings/adapters/test_reminder_and_selection.lua

--- ==============================================================================
--- MODULE: Reminder Banner and Selected Text Adapters
--- DESCRIPTION:
--- One banner at a time, read to VoiceOver, and when the text for a new hotstring
--- is taken from the word at the caret instead of a copy.
--- ==============================================================================

local helpers = require("tests.helpers")

local NOTICE = "hotstrings.adapters.reminder_notice"

local function with_notice(alert, body)
	local original = _G.hs
	_G.hs = { alert = alert }
	local ok, failure = pcall(helpers.with_fresh_modules, { NOTICE, "core.logger.engine.logger",
		"core.ui.adapters.system_accessibility" }, function()
		local record = { logs = {}, spoken = {} }
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(tag, message, ...)
				record.logs[#record.logs + 1] = level .. " " .. string.format(message, ...)
				record.tag = tag
			end
		end })
		package.loaded["core.ui.adapters.system_accessibility"] = { announce_event = function(text)
			record.spoken[#record.spoken + 1] = text
		end }
		body(require(NOTICE), record)
	end)
	_G.hs = original
	if not ok then error(failure, 0) end
end

helpers.describe("reminder banner", function()
	helpers.it("closes the previous banner before the next one, and speaks each", function()
		local shown, closed = {}, {}
		with_notice({
			show = function(text, seconds) shown[#shown + 1] = { text, seconds }; return "id" .. #shown end,
			closeSpecific = function(id, fade) closed[#closed + 1] = { id, fade } end,
		}, function(Notice, record)
			helpers.assert_eq(Notice.show("first", 3), true)
			helpers.assert_eq(closed, {})
			helpers.assert_eq(Notice.show("second", 2), true)
			helpers.assert_eq(shown, { { "first", 3 }, { "second", 2 } })
			helpers.assert_eq(closed, { { "id1", 0 } })
			helpers.assert_eq(record.spoken, { "first", "second" })
			helpers.assert_eq(record.logs, {})
			local ok, why = pcall(Notice.show, "", 1)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(why):find("reminder notice: no text", 1, true) ~= nil, tostring(why))
			helpers.assert_throws(function() Notice.show(nil, 1) end)
		end)
	end)

	helpers.it("says when a banner cannot be drawn or closed, and forgets it", function()
		local fail_show, closes = false, 0
		with_notice({
			show = function() if fail_show then error("no screen", 0) end; return "id" end,
			closeSpecific = function() closes = closes + 1; error("gone", 0) end,
		}, function(Notice, record)
			Notice.show("first", 1)
			helpers.assert_eq(Notice.show("second", 1), true)
			helpers.assert_eq(record.logs, { "warn The previous reminder could not be closed: gone." })
			helpers.assert_eq(record.tag, "hotstrings.reminder_notice")
			fail_show = true
			helpers.assert_eq(Notice.show("third", 1), false)
			helpers.assert_eq(record.logs[#record.logs], "error The reminder could not be drawn: no screen.")
			helpers.assert_eq(record.spoken, { "first", "second" })
			fail_show = false
			local before = closes
			Notice.show("fourth", 1)
			helpers.assert_eq(closes, before, "a banner never drawn is not closed")
		end)
	end)
end)

--- Captures with a field and an Accessibility selection as given.
local function capture(world)
	local outcome = { copies = 0 }
	helpers.with_fresh_modules({ "hotstrings.adapters.editor_selection", "hotstrings.adapters.template_desktop",
		"platform.focus.secure_field_detector", "core.ui.adapters.ax_caret_text",
		"core.events.timer_scheduler", "core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(tag, message, ...)
				outcome.log = { level, tag, string.format(message, ...) }
			end
		end })
		package.loaded["platform.focus.secure_field_detector"] = { refresh = function() end,
			isSecureField = function() return world.secure_field end, isSecureApp = function() return false end }
		package.loaded["hotstrings.adapters.template_desktop"] = {
			frontmost = function() return world.front end,
			selection_ax = function() return nil, world.answered end,
			selection_copy = function(done) outcome.copies = outcome.copies + 1; done(world.copied); return true end,
		}
		package.loaded["core.ui.adapters.ax_caret_text"] = { read = function() return world.field end }
		package.loaded["core.events.timer_scheduler"] = { after = function() end }
		require("hotstrings.adapters.editor_selection").capture(function(text)
			outcome.text = text
		end)
	end)
	return outcome
end

helpers.describe("selected text for a new hotstring", function()
	local FRONT = { name = "Notes", bundle_id = "com.example.notes" }

	helpers.it("copies only when Accessibility cannot tell whether something is selected", function()
		local cases = {
			{ "an empty field is not believed", { field = { before = "", after = "" }, answered = false }, 1 },
			{ "a field with a selection", { field = { selected = true, before = "a", after = "" } }, 1 },
			{ "text around the caret", { field = { before = "", after = "word" } }, 0 },
			{ "the field answered nothing selected", { answered = true }, 0 },
			{ "the Finder copies files", { front = { name = "Finder", bundle_id = "com.apple.finder" } }, 0 },
		}
		for _, case in ipairs(cases) do
			local world = { front = FRONT, copied = "picked" }
			for key, value in pairs(case[2]) do world[key] = value end
			local outcome = capture(world)
			helpers.assert_eq(outcome.copies, case[3], case[1])
			if case[3] == 1 then helpers.assert_eq(outcome.text, "picked", case[1]) end
		end
	end)

	helpers.it("reads nothing in a password field, and logs under its own name", function()
		local outcome = capture({ front = FRONT, secure_field = true, copied = "secret" })
		helpers.assert_eq({ outcome.copies, outcome.text }, { 0 })
		helpers.assert_eq(outcome.log[2], "hotstrings.adapters.editor_selection")
		helpers.assert_nil(outcome.log[3]:find("secret", 1, true))
	end)
end)
