--- tests/unit/shortcuts/test_ocr_capture_flow.lua

--- ==============================================================================
--- MODULE: OCR Capture Shared Flow (Linux)
--- DESCRIPTION:
--- The answers of _shared/shortcuts/engine/ocr_capture.lua: the clipboard text
--- of the words read, the one outcome of each run with its notice and log
--- line, and the owner that admits one run at a time.
--- ==============================================================================

local helpers = require("tests.helpers")
local Flow = require("shortcuts.engine.ocr_capture")

--- Ports that record every call; `case` drives the selection and the reading.
local function recording_ports(case)
	local seen = { notices = {}, lines = {}, removed = {}, done = {} }
	seen.ports = {
		select = function(callback) callback(case.path, case.select_reason) end,
		recognize = function(_, callback) callback(case.words, case.ocr_reason) end,
		set_clipboard = function(text)
			seen.clipboard = text
			return not case.clipboard_refuses
		end,
		notify = function(key, level, lines) seen.notices[#seen.notices + 1] = { key, level, lines } end,
		remove = function(path) seen.removed[#seen.removed + 1] = path end,
		log = function(level, message, ...)
			seen.lines[#seen.lines + 1] = level .. " " .. string.format(message, ...)
		end,
	}
	return seen
end

local function run(case)
	local seen = recording_ports(case)
	Flow.run(seen.ports, function(outcome, reason) seen.done[#seen.done + 1] = { outcome, reason } end)
	return seen
end

local WORDS = { { text = " two ", line = 2 }, { text = "words", line = 2 }, { text = "one", line = 1 } }

helpers.describe("OCR capture clipboard text (shared Lua)", function()
	helpers.it("joins words by line in reading order, trimmed", function()
		local text, lines = Flow.text(WORDS)
		helpers.assert_eq(text, "two words\none")
		helpers.assert_eq(lines, 2)
	end)

	helpers.it("skips blank and textless words, and keeps words without a line together", function()
		local text, lines = Flow.text({ { text = "a" }, { text = "  " }, { text = 12 }, {}, { text = "b", line = "" } })
		helpers.assert_eq(text, "a b")
		helpers.assert_eq(lines, 1)
	end)

	helpers.it("answers nothing for no visible word", function()
		local text, lines = Flow.text({ { text = " " } })
		helpers.assert_nil(text)
		helpers.assert_eq(lines, 0)
	end)

	helpers.it("refuses anything but a list of words", function()
		local ok, err = pcall(Flow.text, "words")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "the OCR words are a list")
	end)
end)

helpers.describe("OCR capture outcomes (shared Lua)", function()
	local CASES = {
		{ name = "copied", words = WORDS, outcome = "copied", notice = { "ocr_capture.copied", "info", 2 },
			log = "info OCR capture copied 2 line(s), 13 character(s)." },
		{ name = "clipboard refused", words = WORDS, clipboard_refuses = true, outcome = "failed",
			reason = "clipboard_write_failed", notice = { "ocr_capture.failed", "error" },
			log = "warn OCR capture failed: reason=clipboard_write_failed." },
		{ name = "nothing read", words = {}, outcome = "nothing_recognised",
			notice = { "ocr_capture.nothing_recognised", "warning" },
			log_end = "the clipboard is unchanged." },
		{ name = "engine refusal", ocr_reason = "ocr_timed_out", outcome = "failed", reason = "ocr_timed_out",
			notice = { "ocr_capture.failed", "error" }, log = "warn OCR capture failed: reason=ocr_timed_out." },
		{ name = "engine silence", outcome = "failed", reason = "ocr_failed",
			notice = { "ocr_capture.failed", "error" }, log = "warn OCR capture failed: reason=ocr_failed." },
		{ name = "Escape", no_path = true, select_reason = "cancelled", outcome = "cancelled",
			reason = "cancelled", log = "info OCR capture cancelled." },
		{ name = "no tool", no_path = true, select_reason = "capture_tool_missing", outcome = "failed",
			reason = "capture_tool_missing", notice = { "ocr_capture.failed", "error" },
			log = "warn OCR capture failed: reason=capture_tool_missing." },
		{ name = "no file and no reason", no_path = true, outcome = "failed", reason = "capture_empty",
			notice = { "ocr_capture.failed", "error" }, log = "warn OCR capture failed: reason=capture_empty." },
	}

	for _, case in ipairs(CASES) do
		helpers.it("ends one way: " .. case.name, function()
			if not case.no_path then case.path = "/tmp/shot.png" end
			local seen = run(case)
			helpers.assert_eq(seen.done, { { case.outcome, case.reason } })
			helpers.assert_eq(seen.notices, { case.notice })
			helpers.assert_eq(#seen.lines, 1)
			if case.log_end then
				helpers.assert_eq(seen.lines[1]:sub(-#case.log_end), case.log_end)
				helpers.assert_eq(seen.lines[1]:match("^%S+"), "info")
			else
				helpers.assert_eq(seen.lines[1], case.log)
			end
			helpers.assert_eq(seen.removed, { case.path })
			helpers.assert_eq(Flow.OUTCOMES[case.outcome], case.outcome)
		end)
	end

	helpers.it("needs no completion callback", function()
		local seen = recording_ports({ path = "/tmp/shot.png", words = WORDS })
		Flow.run(seen.ports)
		helpers.assert_eq(seen.clipboard, "two words\none")
	end)

	helpers.it("names a missing port before anything is selected", function()
		for _, name in ipairs({ "select", "recognize", "set_clipboard", "notify", "remove", "log" }) do
			local seen = recording_ports({})
			local selected = false
			seen.ports.select = function() selected = true end
			seen.ports[name] = nil
			local ok, err = pcall(Flow.run, seen.ports)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "the OCR capture needs the port " .. name)
			helpers.assert_eq(selected, false)
		end
	end)
end)

helpers.describe("OCR capture owner (shared Lua)", function()
	--- An owner whose native selection stays open until the test answers it.
	local function open_owner()
		local state = { lines = {}, built = 0 }
		state.owner = Flow.owner(function()
			state.built = state.built + 1
			local seen = recording_ports({ words = WORDS })
			seen.ports.select = function(callback) state.answer = callback end
			return seen.ports
		end, function(level, message, ...)
			state.lines[#state.lines + 1] = level .. " " .. string.format(message, ...)
		end)
		return state
	end

	helpers.it("admits one run at a time and the next one after it ended", function()
		local state = open_owner()
		helpers.assert_eq(state.owner.run(), true)
		helpers.assert_eq(state.owner.run(), false)
		helpers.assert_eq(state.lines, { "info OCR capture refused: a selection is already open." })
		state.answer(nil, "cancelled")
		helpers.assert_eq(state.owner.run(), true)
		helpers.assert_eq(state.built, 2)
	end)

	helpers.it("runs the bound ports in place of the native ones, forgetting an open run", function()
		local state = open_owner()
		state.owner.run()
		local seen = recording_ports({ path = "/tmp/shot.png", words = WORDS })
		state.owner.set_ports(seen.ports)
		helpers.assert_eq(state.owner.run(), true)
		helpers.assert_eq(seen.clipboard, "two words\none")
		helpers.assert_eq(state.built, 1)
	end)

	helpers.it("reports a run that raised, and admits the next", function()
		local state = open_owner()
		state.owner.set_ports({})
		helpers.assert_eq(state.owner.run(), false)
		helpers.assert_contains(state.lines[1], "error OCR capture raised: ")
		helpers.assert_contains(state.lines[1], "the OCR capture needs the port select")
		state.owner.set_ports(nil)
		helpers.assert_eq(state.owner.run(), true)
	end)

	helpers.it("admits a new run after one that raised", function()
		local calls = 0
		local owner = Flow.owner(function()
			calls = calls + 1
			return {}
		end, function() end)
		owner.run()
		helpers.assert_eq(owner.run(), false)
		helpers.assert_eq(calls, 2, "the second press was tried, not refused as busy")
	end)

	helpers.it("refuses to exist without its ports and log", function()
		for _, args in ipairs({ { nil, function() end }, { function() end, nil } }) do
			local ok, err = pcall(Flow.owner, args[1], args[2])
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "an OCR capture owner needs its ports and log")
		end
	end)
end)
