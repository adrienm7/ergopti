--- tests/unit/shortcuts/test_ocr_capture_module.lua

--- ==============================================================================
--- MODULE: OCR Capture Module Tests (Linux)
--- DESCRIPTION:
--- Drives shortcuts/engine/actions/ocr_capture.lua: the region selection hands the cascade a
--- private folder (kept on a capture, removed on a cancel or a failure, whose
--- reason reaches the caller), and the action with fake ports copies the
--- recognised lines, keeps the clipboard when nothing is read and refuses a
--- second selection while one is open.
--- ==============================================================================

local helpers = require("tests.helpers")

local function fake_ports(answer)
	local state = { notices = {}, clipboard = nil, removed = {} }
	state.ports = {
		select = function(callback) state.select = callback end,
		recognize = function(_, callback) callback(answer.words, answer.reason) end,
		set_clipboard = function(text) state.clipboard = text; return true end,
		notify = function(key, _, lines) state.notices[#state.notices + 1] = key; state.lines = lines end,
		remove = function(path) state.removed[#state.removed + 1] = path end,
		log = function() end,
	}
	return state
end

helpers.describe("OCR capture module (Linux)", function()
	local Capture = require("shortcuts.engine.actions.ocr_capture")

	--- Region ports whose cascade answers at once.
	local function region_ports(answer)
		return function(destination)
			return {
				wayland = true, destination = destination,
				run = function(_, file, callback)
					if answer.ok then
						local handle = assert(io.open(file, "wb")); handle:write("png"); handle:close()
					end
					callback(answer)
				end,
				log = function() end,
			}
		end
	end

	local function folder_of(path) return path:match("^(.*)/[^/]+$") end

	helpers.it("ocr capture: the drawn region reaches a private file", function()
		local path
		Capture.select_region(function(p) path = p end, region_ports({ ok = true, code = 0 }))
		helpers.assert_true(path ~= nil and path:match("/ergopti%-ocr%.[^/]+/capture%.png$") ~= nil, tostring(path))
		helpers.assert_eq(io.open(path, "rb") ~= nil, true, "the capture is kept for the OCR")
		Capture.remove_capture(path)
		helpers.assert_nil(require("luv").fs_stat(folder_of(path)), "the private folder leaves with the capture")
	end)

	helpers.it("ocr capture: a cancel or a missing tool leaves no folder, and the reason reaches the caller", function()
		for _, case in ipairs({ { answer = { ok = false, code = 3 }, reason = "cancelled" },
			{ answer = { ok = false, code = 127 }, reason = "capture_tool_missing" } }) do
			local destination
			local make = region_ports(case.answer)
			local path, reason
			Capture.select_region(function(p, r) path, reason = p, r end, function(file)
				destination = file
				return make(file)
			end)
			helpers.assert_nil(path)
			helpers.assert_eq(reason, case.reason)
			helpers.assert_nil(require("luv").fs_stat(folder_of(destination)), "the folder is removed")
		end
	end)

	helpers.it("ocr capture: the recognised lines reach the clipboard with a notice", function()
		local state = fake_ports({ words = { { text = "Bonjour", line = "1" }, { text = "le", line = "2" },
			{ text = "monde", line = "2" } } })
		Capture._set_ports(state.ports)
		helpers.assert_eq(Capture.run(), true, "the action starts")
		helpers.assert_eq(Capture.run(), false, "a second selection is refused while one is open")
		state.select("/tmp/ergopti-ocr.x/capture.png")
		helpers.assert_eq(state.clipboard, "Bonjour\nle monde", "the line break is kept")
		helpers.assert_eq(state.notices[1], "ocr_capture.copied", "the copy is announced")
		helpers.assert_eq(state.lines, 2, "with its line count")
		helpers.assert_eq(state.removed[1], "/tmp/ergopti-ocr.x/capture.png", "the capture is removed")
		helpers.assert_eq(Capture.run(), true, "the next capture is admitted once this one ended")
		Capture._set_ports(nil)
	end)

	helpers.it("ocr capture: nothing recognised keeps the clipboard and says so", function()
		local state = fake_ports({ words = {} })
		Capture._set_ports(state.ports)
		Capture.run()
		state.select("/tmp/ergopti-ocr.x/capture.png")
		helpers.assert_nil(state.clipboard, "the clipboard is untouched")
		helpers.assert_eq(state.notices[1], "ocr_capture.nothing_recognised", "the user is told")
		Capture._set_ports(nil)
	end)

	helpers.it("ocr capture: Escape shows nothing", function()
		local state = fake_ports({ words = {} })
		Capture._set_ports(state.ports)
		Capture.run()
		state.select(nil, "cancelled")
		helpers.assert_eq(#state.notices, 0, "a cancelled selection is quiet")
		Capture._set_ports(nil)
	end)

	helpers.it("ocr capture: the notice escapes the line count it substitutes", function()
		-- A '%' in a gsub replacement is a capture reference: the count must be
		-- escaped as macOS's gsub-replacement gate requires of the same notice.
		local source = assert(helpers.read_module_source("shortcuts.engine.actions.ocr_capture"))
		helpers.assert_true(source:find('body:gsub("{1}", text_utils.escape_gsub_replacement(tostring(lines)))', 1, true) ~= nil,
			"the {1} count is routed through text_utils.escape_gsub_replacement")
		helpers.assert_true(source:find('body:gsub("{1}", tostring(lines))', 1, true) == nil,
			"no bare count is a gsub replacement")
	end)
end)
