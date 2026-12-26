--- tests/unit/hotstrings/adapters/test_selection_outcomes.lua

--- ==============================================================================
--- MODULE: Selected Text for a New Hotstring, Its Outcomes
--- DESCRIPTION:
--- Where the text came from as the log says it, how long a copy is waited for,
--- and which copy an editor marks as a whole line rather than a selection.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")

local MARK = ('"isFromEmptySelection":true'):gsub(".", "%0\0")

--- Runs one capture over these doubles and records what it asked and said.
local function capture(world)
	local record = { logs = {}, answers = {} }
	local original = _G.hs
	_G.hs = { pasteboard = { readDataForUTI = function(_, uti)
		record.uti = uti
		if world.pasteboard_fails then error("no pasteboard") end
		return world.pasteboard
	end } }
	local ok, failure = pcall(helpers.with_fresh_modules, { "hotstrings.adapters.editor_selection",
		"hotstrings.adapters.template_desktop", "platform.focus.secure_field_detector",
		"core.ui.adapters.ax_caret_text", "core.events.timer_scheduler", "core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function()
			return function(_, message, ...) record.logs[#record.logs + 1] = string.format(message, ...) end
		end })
		package.loaded["platform.focus.secure_field_detector"] = { refresh = function() end,
			isSecureField = function() return false end, isSecureApp = function() return false end }
		package.loaded["hotstrings.adapters.template_desktop"] = {
			frontmost = function(with_title) record.with_title = with_title; return world.front end,
			selection_ax = function() return world.direct, world.answered end,
			selection_copy = function(done, is_selection)
				record.is_selection = is_selection
				if world.copy_refused then return false end
				done(world.copied)
				return true
			end,
		}
		package.loaded["core.ui.adapters.ax_caret_text"] = { read = function() return world.field end }
		package.loaded["core.events.timer_scheduler"] = { after = function(delay) record.wait = delay end }
		require("hotstrings.adapters.editor_selection").capture(function(text)
			record.answers[#record.answers + 1] = text or false
		end)
		if record.is_selection then record.counted = record.is_selection() end
	end)
	_G.hs = original
	if not ok then error(failure, 0) end
	return record
end

local FRONT = { name = "Notes", bundle_id = "com.example.notes" }

local function said(outcome, how)
	return "Selection for a new hotstring: " .. outcome .. " (" .. how .. ")."
end

helpers.describe("selected text for a new hotstring: its outcomes", function()
	helpers.it("says where the text came from", function()
		local cases = {
			{ { front = FRONT, direct = "abc" }, "accessibility" },
			{ { front = FRONT, field = { before = "a word", after = "" } }, "caret" },
			{ { front = FRONT, copied = "picked" }, "copy" },
			{ { front = FRONT, copy_refused = true }, "unavailable" },
			{ {}, "withheld" },
		}
		for _, case in ipairs(cases) do
			local record = capture(case[1])
			helpers.assert_eq(#record.answers, 1, case[2])
			local found = false
			for _, line in ipairs(record.logs) do
				if line:find("(" .. case[2] .. ").", 1, true) then found = true end
			end
			helpers.assert_true(found, case[2] .. ": " .. table.concat(record.logs, " | "))
			helpers.assert_eq(record.with_title, false, "the window title is not needed")
		end
	end)

	helpers.it("waits for the copy as long as the two settings together", function()
		local record = capture({ front = FRONT, copied = "x" })
		helpers.assert_eq(record.wait, Timings.sec("debounce", "clipboard_copy_settle_ms")
			+ Timings.sec("hotstrings", "editor_selection_timeout_ms"))
	end)

	helpers.it("takes a marked line copy for no selection", function()
		local record = capture({ front = FRONT, copied = "x", pasteboard = "..{" .. MARK .. "}" })
		helpers.assert_eq(record.counted, false)
		helpers.assert_eq(record.uti, "org.chromium.web-custom-data")
		helpers.assert_eq(capture({ front = FRONT, copied = "x", pasteboard = MARK }).counted, false,
			"a mark at the first byte counts")
		for _, world in ipairs({ { pasteboard = '"isFromEmptySelection":true' }, { pasteboard = 7 }, {},
			{ pasteboard_fails = true } }) do
			world.front, world.copied = FRONT, "x"
			helpers.assert_eq(capture(world).counted, true)
		end
	end)
end)
