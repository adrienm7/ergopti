--- tests/unit/shortcuts/engine/mouse_and_pixel/test_pixel_color_copy.lua

--- ==============================================================================
--- MODULE: Pixel Color Copy and Interactive Screenshot
--- DESCRIPTION:
--- The color under the cursor is captured, decoded, copied and announced; every
--- failed step says so and copies nothing. The screenshot reports copied,
--- canceled and failed apart, and removes its temporary file.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.pixel_capture_fixture")

--- Runs both phases of one pixel read.
local function read_color(fx, code, stdout)
	helpers.assert_eq(fx.subject.copy_pixel_color(), true)
	fx.tasks[1].deliver(0, "", "")
	fx.tasks[2].deliver(code, stdout, "")
end

--- Asserts that nothing is owned and every created file was removed once.
local function assert_settled(fx)
	helpers.assert_eq(fx.subject.has_pending_pixel_action(), false)
	helpers.assert_eq(fx.removed, fx.created)
end

helpers.describe("pixel color copy", function()
	helpers.it("captures the three pixels around the cursor, copies and announces", function()
		F.with_pixel(function(fx)
			read_color(fx, 0, "#A1b2C3\n")
			local capture, extractor = fx.tasks[1], fx.tasks[2]
			helpers.assert_eq(capture.executable, "/usr/sbin/screencapture")
			helpers.assert_eq(capture.label, "Pixel screencapture")
			helpers.assert_eq(capture.args,
				{ "-x", "-t", "png", "-R", "9,19,3,3", "/private/tmp/capture-1" })
			helpers.assert_eq({ extractor.executable, extractor.label, extractor.args[1],
				extractor.args[3] },
				{ "/opt/native/python3", "Pixel extractor", "-c", "/private/tmp/capture-1" })
			helpers.assert_eq(fx.clipboard, { "#A1b2C3" })
			helpers.assert_eq(fx.notifications, { { "shortcuts.color_copied #A1b2C3", "success" } })
			helpers.assert_eq(fx.permissions, { "Pixel color read" })
			helpers.assert_true(fx.logged("trace", "Pixel color read started"))
			helpers.assert_true(fx.logged("done", "Pixel color read — #A1b2C3."))
			helpers.assert_eq(fx.tags, { ["shortcuts.actions.system"] = true })
			assert_settled(fx)
		end)
	end)

	helpers.it("floors a cursor left of and above the main screen", function()
		F.with_pixel(function(fx)
			fx.position = { x = -3.5, y = -0.5 }
			fx.subject.copy_pixel_color()
			helpers.assert_eq(fx.tasks[1].args[5], "-5,-2,3,3")
		end)
	end)

	for _, case in ipairs({
		{ name = "the capture fails", capture = 1, log = "exited with code 1 — pixel read aborted" },
		{ name = "the decoder fails", code = 1, stdout = "#a1b2c3", warn = "valid hex code (exit 1)" },
		{ name = "the decoder prints no color", code = 0, stdout = "none", warn = "(exit 0)" },
		{ name = "the decoder prints nothing", code = 0, warn = "(exit 0)" },
	}) do
		helpers.it("notifies and copies nothing when " .. case.name, function()
			F.with_pixel(function(fx)
				helpers.assert_eq(fx.subject.copy_pixel_color(), true)
				fx.tasks[1].deliver(case.capture or 0, "", "")
				if not case.capture then fx.tasks[2].deliver(case.code, case.stdout, "") end
				helpers.assert_eq(fx.clipboard, {})
				helpers.assert_eq(fx.notifications, { { "shortcuts.pixel_read_error", "error" } })
				if case.log then helpers.assert_true(fx.logged("error", case.log)) end
				if case.warn then helpers.assert_true(fx.logged("warn", case.warn)) end
				helpers.assert_eq(fx.count("done", "Pixel color read"), 0)
				assert_settled(fx)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "refused", result = false, log = "— false." },
		{ name = "a truthy non-boolean", result = 1, log = "— 1." },
		{ name = "raising", result = "throw", log = "clipboard write exploded" },
	}) do
		helpers.it("notifies an error when the clipboard write is " .. case.name, function()
			F.with_pixel(function(fx)
				fx.write_result = case.result
				read_color(fx, 0, "#a1b2c3")
				helpers.assert_eq(fx.notifications, { { "shortcuts.pixel_read_error", "error" } })
				helpers.assert_true(fx.logged("error", "clipboard write failed", case.log))
			end)
		end)
	end
end)

helpers.describe("pixel color copy, part 2", function()
	for _, case in ipairs({
		{ name = "a raising read", position = "throw" },
		{ name = "no position", position = false },
		{ name = "no x", position = { y = 5 } },
		{ name = "no y", position = { x = 5 } },
		{ name = "an x beyond integers", position = { x = 1e300, y = 5 } },
		{ name = "the smallest integer, which has no neighbor", position = { x = math.mininteger, y = 5 } },
	}) do
		helpers.it("refuses a cursor with " .. case.name, function()
			F.with_pixel(function(fx)
				fx.position = case.position
				helpers.assert_eq(fx.subject.copy_pixel_color(), false)
				helpers.assert_eq({ #fx.tasks, #fx.created, #fx.removed }, { 0, 0, 0 })
				helpers.assert_true(fx.logged("error", "failed to read mouse position"))
				helpers.assert_eq(fx.subject.has_pending_pixel_action(), false)
			end)
		end)
	end

	helpers.it("offers Python and captures nothing without a native interpreter", function()
		F.with_pixel(function(fx)
			fx.python = nil
			helpers.assert_eq(fx.subject.copy_pixel_color(), false)
			helpers.assert_eq(fx.offers, { "missing" })
			helpers.assert_eq({ #fx.tasks, #fx.created, #fx.removed }, { 0, 0, 0 })
			helpers.assert_eq(fx.subject.has_pending_pixel_action(), false)
		end)
	end)

	for _, action in ipairs({ "copy_pixel_color", "interactive_screenshot" }) do
		helpers.it(action .. " does nothing without Screen Recording", function()
			F.with_pixel(function(fx)
				fx.permission = false
				helpers.assert_eq(fx.subject[action](), false)
				helpers.assert_eq({ #fx.tasks, #fx.created }, { 0, 0 })
			end)
		end)
	end
end)

helpers.describe("temporary capture file", function()
	for _, action in ipairs({ "copy_pixel_color", "interactive_screenshot" }) do
		for _, case in ipairs({
			{ name = "refused", create = function() return false, "disk full" end, detail = "disk full" },
			{ name = "unnamed", create = function() return "", "disk full" end, detail = "disk full" },
			{ name = "raising", create = function() error("disk gone") end, detail = "disk gone" },
		}) do
			helpers.it(action .. " stops when the file is " .. case.name, function()
				F.with_pixel(function(fx)
					fx.on_create = case.create
					helpers.assert_eq(fx.subject[action](), false)
					helpers.assert_eq({ #fx.tasks, #fx.removed }, { 0, 0 })
					helpers.assert_true(fx.logged("error", "temporary-file allocation failed", case.detail))
					if action == "interactive_screenshot" then
						helpers.assert_eq(fx.notifications, { { "shortcuts.screenshot_failed", "error" } })
					end
					helpers.assert_eq(fx.subject.has_pending_pixel_action(), false)
				end)
			end)
		end
	end

	for _, case in ipairs({
		{ name = "refused", remove = function() return false, "busy" end, detail = "busy" },
		{ name = "raising", remove = function() error("unlink gone") end, detail = "unlink gone" },
		{ name = "a truthy non-boolean", remove = function() return 1, "odd" end, detail = "odd" },
	}) do
		helpers.it("stays owned while removal is " .. case.name, function()
			F.with_pixel(function(fx)
				fx.on_remove = case.remove
				read_color(fx, 0, "#a1b2c3")
				helpers.assert_eq(fx.subject.has_pending_pixel_action(), true)
				helpers.assert_true(fx.logged("error", "retained '/private/tmp/capture-1'", case.detail))
				helpers.assert_eq(fx.subject.copy_pixel_color(), false)
				helpers.assert_true(fx.logged("warn", "Pixel color read refused while prior pixel work"))
				helpers.assert_eq(fx.subject.pause_pixel_actions(), false)
				helpers.assert_eq(fx.count("warn", "Pixel color read cancel"), 0, "nothing is left to cancel")
			end)
		end)
	end

	helpers.it("counts a file already gone as removed", function()
		F.with_pixel(function(fx)
			fx.on_remove = function() return false, "no such file" end
			fx.on_classify = function() return nil, "absent" end
			read_color(fx, 0, "#a1b2c3")
			helpers.assert_eq(fx.subject.has_pending_pixel_action(), false)
			helpers.assert_eq(fx.count("error", "cleanup retained"), 0)
		end)
	end)
end)

helpers.describe("interactive screenshot", function()
	for _, case in ipairs({
		{ outcome = "copied", level = "done", log = "copied to the clipboard",
			notice = { "shortcuts.screenshot_copied", "success" } },
		{ outcome = "cancelled", level = "info", log = "exit code 1" },
		{ outcome = "failed", level = "error", log = "screenshot failed: verdict detail",
			notice = { "shortcuts.screenshot_clipboard_failed", "error" } },
	}) do
		helpers.it("reports a " .. case.outcome .. " capture", function()
			F.with_pixel(function(fx)
				fx.outcome = case.outcome
				helpers.assert_eq(fx.subject.interactive_screenshot(), true)
				local task = fx.tasks[1]
				helpers.assert_eq({ task.label, task.executable, task.args },
					{ "Interactive screenshot", "/usr/sbin/screencapture",
						{ "-i", "-t", "png", "/private/tmp/capture-1" } })
				task.deliver(1, "", "why")
				local capture = fx.settles[1]
				helpers.assert_eq({ capture.path, capture.mark, capture.exit_code, capture.stderr,
					capture.interactive, capture.destination },
					{ "/private/tmp/capture-1", 41, 1, "why", true, "clipboard" })
				helpers.assert_eq(fx.notifications, case.notice and { case.notice } or {})
				helpers.assert_true(fx.logged(case.level, case.log), case.log)
				helpers.assert_true(fx.logged("trace", "Interactive screenshot started"))
				helpers.assert_eq(fx.permissions, { "Interactive screenshot" })
				assert_settled(fx)
			end)
		end)
	end

	helpers.it("lets the verdict ask whether it may still write the clipboard", function()
		F.with_pixel(function(fx)
			local before, after
			fx.on_settle = function(capture)
				before = capture.authorized()
				fx.subject.pause_pixel_actions()
				after = capture.authorized()
			end
			fx.subject.interactive_screenshot()
			fx.tasks[1].deliver(0, "", "")
			helpers.assert_eq({ before, after }, { true, false })
			helpers.assert_eq(fx.notifications, {})
		end)
	end)

	helpers.it("logs a verdict that raises and releases the capture", function()
		F.with_pixel(function(fx)
			fx.on_settle = function() error("verdict broke") end
			fx.subject.interactive_screenshot()
			fx.tasks[1].deliver(0, "", "")
			helpers.assert_true(fx.logged("error",
				"Interactive screenshot terminal handler raised", "verdict broke"))
			assert_settled(fx)
		end)
	end)
end)
