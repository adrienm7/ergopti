--- tests/unit/shortcuts/engine/screenshots/test_screen_capture_verdict_table.lua

--- ==============================================================================
--- MODULE: Screen capture verdict table
--- DESCRIPTION:
--- Every answer of the verdict rules for one finished screencapture: which flags
--- let the user cancel or target the clipboard, what counts as a saved file, a
--- copy, a cancel or a failure, and the reason given with each failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.screenshots.screen_capture_flow_world")

local IMAGE = { status = "ok", attributes = { mode = "file", size = 1 } }
local EMPTY = { status = "ok", attributes = { mode = "file", size = 0 } }
local ABSENT = { status = "absent" }

--- Merges scripted answers.
local function with(base, extra)
	local merged = {}
	for _, source in ipairs({ base, extra }) do
		for key, value in pairs(source) do merged[key] = value end
	end
	return merged
end

--- Settles one capture and checks its outcome and failure detail.
--- @param case table name, world, capture overrides, outcome, detail.
local function check(case)
	World.run(case.world, function(flow, f)
		local capture = with({ path = "/tmp/shot", mark = 3, exit_code = 0, stderr = "",
			interactive = true, destination = "file" }, case.capture or {})
		if case.no_path ~= nil then capture.path = case.no_path or nil end
		local outcome, detail = flow.settle(capture)
		helpers.assert_eq(outcome, case.outcome, case.name)
		if case.detail then
			helpers.assert_contains(detail, case.detail, case.name)
		else
			helpers.assert_nil(detail, case.name)
		end
		if case.after then case.after(f) end
	end)
end

helpers.describe("screen capture verdict table", function()
	helpers.it("names its four outcomes", function()
		World.run({}, function(flow)
			helpers.assert_eq(flow.OUTCOME_COPIED, "copied")
			helpers.assert_eq(flow.OUTCOME_SAVED, "saved")
			helpers.assert_eq(flow.OUTCOME_CANCELLED, "cancelled")
			helpers.assert_eq(flow.OUTCOME_FAILED, "failed")
		end)
	end)

	helpers.it("reads interactive and clipboard flags", function()
		World.run({}, function(flow)
			local cases = {
				{ { "-i" }, true, false }, { { "-w" }, true, false }, { { "-W" }, true, false },
				{ { "-xi" }, true, false }, { { "-x", "-R", "0,0,1,1" }, false, false },
				{ { "-c" }, false, true }, { { "-ic" }, true, true }, { { "--ic" }, false, false },
				{ { "ic" }, false, false }, { {}, false, false }, { { 7 }, false, false },
			}
			for _, case in ipairs(cases) do
				local label = table.concat(case[1], " ")
				helpers.assert_eq(flow.is_interactive(case[1]), case[2], "interactive " .. label)
				helpers.assert_eq(flow.targets_clipboard(case[1]), case[3], "clipboard " .. label)
			end
			for _, value in ipairs({ "-ic", 7, false }) do
				helpers.assert_eq(flow.is_interactive(value), false, "not a flag table")
				helpers.assert_eq(flow.targets_clipboard(value), false, "not a flag table")
			end
		end)
	end)

	helpers.it("snapshots the pasteboard count, logging an unreadable one", function()
		World.run({ count = 9 }, function(flow, f)
			helpers.assert_eq(flow.clipboard_mark(), 9)
			helpers.assert_eq(f.log("error"), "")
		end)
		World.run({ count_detail = "no pasteboard" }, function(flow, f)
			helpers.assert_nil(flow.clipboard_mark())
			helpers.assert_contains(f.log("error"),
				"Pasteboard change count is unreadable before capture: no pasteboard.")
		end)
	end)

	helpers.it("fails a capture file it cannot prove, with the reason", function()
		local unreadable = "capture file is unreadable: "
		local cases = {
			{ name = "no path", world = IMAGE, no_path = false, detail = unreadable .. "capture path is missing" },
			{ name = "empty path", world = IMAGE, no_path = "", detail = unreadable .. "capture path is missing" },
			{ name = "path of another type", world = IMAGE, no_path = 4, detail = "capture path is missing" },
			{ name = "stat raises", world = { classify_raises = true }, detail = "stat exploded" },
			{ name = "refused with detail", world = { status = "refused", status_detail = "EACCES",
				attributes = IMAGE.attributes }, detail = unreadable .. "EACCES" },
			{ name = "refused without detail", world = { status = "refused" }, detail = unreadable .. "refused" },
			{ name = "ok without attributes", world = { status = "ok" }, detail = unreadable .. "ok" },
			{ name = "directory", world = { status = "ok", attributes = { mode = "directory", size = 96 } },
				detail = unreadable .. "capture path is not a regular file" },
		}
		for _, case in ipairs(cases) do
			case.outcome = "failed"
			check(case)
		end
	end)
end)

helpers.describe("screen capture verdict table, part 2", function()
	helpers.it("tells a cancel from a failed exit", function()
		local cases = {
			{ name = "Escape", world = ABSENT, capture = { exit_code = 1 }, outcome = "cancelled" },
			{ name = "Escape with a newline", world = ABSENT, capture = { exit_code = 1, stderr = " \n" },
				outcome = "cancelled" },
			{ name = "stderr missing", world = ABSENT, capture = { exit_code = 1, stderr = false },
				outcome = "cancelled" },
			{ name = "reason printed", world = ABSENT, capture = { exit_code = 1, stderr = "denied\n" },
				outcome = "failed", detail = "screencapture exited with code 1: denied" },
			{ name = "full screen", world = ABSENT, capture = { exit_code = 2, interactive = false },
				outcome = "failed", detail = "screencapture exited with code 2: no error output" },
			{ name = "partial file", world = IMAGE, capture = { exit_code = 1 }, outcome = "failed",
				detail = "exited with code 1" },
			{ name = "clipboard changed", world = with(ABSENT, { count = 4, has_image = true }),
				capture = { exit_code = 1 }, outcome = "failed", detail = "exited with code 1" },
		}
		for _, case in ipairs(cases) do check(case) end
	end)

	helpers.it("judges a successful exit by the file and the pasteboard", function()
		local no_image = "screencapture exited with code 0 but produced no image "
		local cases = {
			{ name = "saved", world = IMAGE, outcome = "saved" },
			{ name = "size unreadable", world = { status = "ok", attributes = { mode = "file" } },
				outcome = "cancelled" },
			{ name = "Control held", world = with(EMPTY, { count = 4, has_image = true }), outcome = "copied",
				after = function(f)
					helpers.assert_contains(f.log("info"), "screencapture sent the image to the clipboard")
				end },
			{ name = "count unchanged", world = with(ABSENT, { count = 3, has_image = true }),
				outcome = "cancelled" },
			{ name = "no image after the change", world = with(ABSENT, { count = 4, has_image = false }),
				outcome = "cancelled" },
			{ name = "no mark", world = with(ABSENT, { count = 4, has_image = true }),
				capture = { mark = false }, outcome = "cancelled" },
			{ name = "count unreadable now", world = with(ABSENT, { has_image = true }), outcome = "cancelled" },
			{ name = "Escape", world = EMPTY, outcome = "cancelled" },
			{ name = "refusal printed", world = ABSENT, capture = { stderr = "denied" }, outcome = "failed",
				detail = no_image .. "(interactive=true, stderr=denied)" },
			{ name = "full screen", world = ABSENT, capture = { interactive = false }, outcome = "failed",
				detail = no_image .. "(interactive=false, stderr=empty)" },
		}
		for _, case in ipairs(cases) do
			if case.capture and case.capture.mark == false then
				World.run(case.world, function(flow)
					helpers.assert_eq(flow.settle({ path = "/tmp/shot", exit_code = 0, interactive = true }),
						case.outcome, case.name)
				end)
			else
				check(case)
			end
		end
	end)

	helpers.it("copies to the clipboard only while authorized, and reports an unverified write", function()
		check({ name = "copied", world = with(IMAGE, { copied = true }), capture = { destination = "clipboard" },
			outcome = "copied", after = function(f)
				helpers.assert_eq(f.copies[1].path, "/tmp/shot")
			end })
		check({ name = "unverified", world = with(IMAGE, { copied = false, copy_detail = "no image back" }),
			capture = { destination = "clipboard" }, outcome = "failed",
			detail = "clipboard write not verified: no image back" })
		check({ name = "revoked", world = IMAGE, outcome = "cancelled",
			capture = { destination = "clipboard", authorized = function() return false end },
			after = function(f) helpers.assert_eq(#f.copies, 0) end })
		local allow = function() return true end
		check({ name = "authorized", world = with(IMAGE, { copied = true }), outcome = "copied",
			capture = { destination = "clipboard", authorized = allow },
			after = function(f) helpers.assert_eq(f.copies[1].authorized, allow) end })
	end)
end)
