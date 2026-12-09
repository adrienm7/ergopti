--- tests/unit/modules/shortcuts/system_actions/test_screenshot_save_capture_verdicts.lua

--- ==============================================================================
--- MODULE: Configurable and gesture screenshots verify their result
--- DESCRIPTION:
--- The shared screenshot owner behind the configurable shortcuts and the
--- gestures had the same defects as Ctrl+H: no Screen Recording check, `-c`
--- clipboard captures that were never verified, and every non-zero exit
--- reported as a failure even when the user pressed Escape. These cases drive
--- the real screenshot_save owner, the real capture flow and the real
--- screen_capture adapter against ShellRunner and native doubles.
--- ==============================================================================

local helpers = require("tests.helpers")

local SETTINGS_URL =
	"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"

local SUBJECT_MODULES = {
	"core.fs.adapters.file_system",
	"platform.system.screen_capture",
	"core.process.adapters.shell_runner",
	"core.i18n.engine.i18n",
	"core.logger.engine.logger",
	"core.ui.engine.notifications",
	"modules.shortcuts.actions.screenshot_save",
	"modules.shortcuts.actions.screen_capture_flow",
}





-- ==================================
-- ==================================
-- ======= 1/ Native Fixture ========
-- ==================================
-- ==================================

--- Runs one scenario against the real shared owner.
--- @param options table|nil permission (true/false), drop_image.
--- @param scenario function Receives (subject, fixture).
local function with_screenshot(options, scenario)
	local opts = options or {}
	helpers.with_fresh_modules(SUBJECT_MODULES, function()
		local saved_hs = rawget(_G, "hs")
		local f = {
			tasks = {},
			notifications = {},
			errors = {},
			infos = {},
			opened = {},
			prompts = 0,
			temp_paths = {},
			removed = {},
			refused_removals = {},
			files = {},
			pasteboard = { count = 3, image = nil, writes = {} },
		}

		package.loaded["core.fs.adapters.file_system"] = {
			expand_path = function(path)
				if path == "~" then return "/Users/alice" end
				return path
			end,
			create_secure_temp_file = function()
				local path = opts.temp_path or ("/private/tmp/ergopti-gesture-shot-" .. (#f.temp_paths + 1))
				f.temp_paths[#f.temp_paths + 1] = path
				f.files[path] = 0
				return path
			end,
			remove_exact = function(path)
				f.removed[#f.removed + 1] = path
				if opts.native_remove then
					local removed, detail = opts.native_remove(path)
					if removed == true then f.files[path] = nil end
					return removed, detail
				end
				if f.files[path] == nil then return false, "No such file or directory" end
				if f.refused_removals[path] then return false, "Permission denied" end
				f.files[path] = nil
				return true
			end,
			classify_no_follow = function(path)
				if f.files[path] == nil then return nil, "absent" end
				return { mode = "file", size = f.files[path] }, "ok"
			end,
		}
		package.loaded["core.process.adapters.shell_runner"] = {
			open = function(target)
				f.opened[#f.opened + 1] = target
				return true
			end,
			spawn = function(executable, args, on_done)
				local record = { executable = executable, args = args, on_done = on_done }
				f.tasks[#f.tasks + 1] = record
				local handle = { settled = false, observers = {} }
				function handle.start() return true end
				function handle.isSettled() return handle.settled end
				function handle.onSettled(observer)
					if handle.settled then observer()
					else handle.observers[#handle.observers + 1] = observer end
					return true
				end
				function handle.terminate() return true, "pending" end
				--- Delivers the native terminal, then settles observers.
				function record.finish(...)
					handle.settled = true
					on_done(...)
					for _, observer in ipairs(handle.observers) do observer() end
					handle.observers = {}
				end
				return handle
			end,
		}
		package.loaded["core.i18n.engine.i18n"] = { get = function(key)
			if key == "shortcuts.saved" then return "Saved %s" end
			return key
		end }
		package.loaded["core.logger.engine.logger"] = {
			debug = function() end,
			info = function(_, message, ...)
				f.infos[#f.infos + 1] = string.format(tostring(message), ...)
			end,
			warn = function() end,
			error = function(_, message, ...)
				f.errors[#f.errors + 1] = string.format(tostring(message), ...)
				if f.on_error then f.on_error() end
			end,
		}
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(title, body, kind)
				f.notifications[#f.notifications + 1] = { title = title, body = body, kind = kind }
				return true
			end,
		}
		_G.hs = {
			processInfo = { processID = 4242 },
			timer = { absoluteTime = function() return 1000 end },
			screenRecordingState = function(prompt)
				if prompt == true then
					f.prompts = f.prompts + 1
					return false
				end
				if opts.permission == nil then return true end
				return opts.permission
			end,
			-- Mirrors Hammerspoon: openURL refuses a URL lacking "://".
			urlevent = { openURL = function(url) return url:find("://", 1, true) ~= nil end },
			image = { imageFromPath = function(path)
				if (f.files[path] or 0) > 0 then return { path = path } end
				return nil
			end },
			pasteboard = {
				changeCount = function() return f.pasteboard.count end,
				readImage = function() return f.pasteboard.image end,
				writeObjects = function(image)
					f.pasteboard.writes[#f.pasteboard.writes + 1] = image
					f.pasteboard.count = f.pasteboard.count + 1
					if not opts.drop_image then f.pasteboard.image = image end
					return true
				end,
			},
		}

		--- Returns the tasks that ran one executable.
		function f.runs(executable)
			local found = {}
			for _, task in ipairs(f.tasks) do
				if task.executable == executable then found[#found + 1] = task end
			end
			return found
		end
		--- Simulates screencapture writing its image into its last argument.
		function f.write_capture(task)
			f.files[task.args[#task.args]] = 2048
		end
		--- Simulates a held Control key sending the capture to the clipboard.
		function f.capture_to_clipboard()
			f.pasteboard.count = f.pasteboard.count + 1
			f.pasteboard.image = { source = "screencapture" }
		end

		local ok, err = xpcall(function()
			scenario(require("modules.shortcuts.actions.screenshot_save"), f)
		end, debug.traceback)
		_G.hs = saved_hs
		-- with_fresh_modules restores the original entry; clearing the stub here
		-- keeps the dangling-install scanner (test_shell_runner_stub_restore) exact.
		package.loaded["core.process.adapters.shell_runner"] = nil
		if not ok then error(err, 0) end
	end)
end

--- Starts a save and completes its mkdir phase.
--- @param subject table Screenshot owner.
--- @param f table Fixture.
--- @param flags table Capture flags.
--- @return table capture Capture task record.
local function save_to_capture(subject, f, flags)
	helpers.assert_eq(subject.save(flags, "reg", "gestures"), true)
	f.runs("/bin/mkdir")[1].finish(0, "", "")
	return f.runs("/usr/sbin/screencapture")[1]
end

--- Asserts exactly one error notification with the given message key.
--- @param f table Fixture.
--- @param key string Expected locale key.
local function assert_one_error(f, key)
	helpers.assert_eq(#f.notifications, 1, "a failed capture must be announced exactly once")
	helpers.assert_eq(f.notifications[1].kind, "error")
	helpers.assert_eq(f.notifications[1].title, key)
end





-- ======================================
-- ======================================
-- ======= 2/ Permission Gate ===========
-- ======================================
-- ======================================

helpers.describe("shared screenshot owner: Screen Recording gate", function()
	helpers.it("a clipboard capture without the permission launches nothing", function()
		with_screenshot({ permission = false }, function(subject, f)
			helpers.assert_eq(subject.capture({ "-i" }, "gestures"), false)
			helpers.assert_eq(#f.tasks, 0)
			helpers.assert_eq(#f.temp_paths, 0)
			helpers.assert_eq(f.notifications[1].title, "shortcuts.screen_recording_required_title")
			helpers.assert_eq(f.notifications[1].body, "shortcuts.screen_recording_required")
			helpers.assert_eq(f.opened, { SETTINGS_URL })
			helpers.assert_eq(f.prompts, 1)
			helpers.assert_eq(subject.has_pending_screenshot_action("gestures"), false)
		end)
	end)

	helpers.it("a saved capture without the permission does not even create the folder", function()
		with_screenshot({ permission = false }, function(subject, f)
			helpers.assert_eq(subject.save({ "-i" }, "reg", "gestures"), false)
			helpers.assert_eq(#f.tasks, 0)
			helpers.assert_eq(f.notifications[1].title, "shortcuts.screen_recording_required_title")
			helpers.assert_eq(f.opened, { SETTINGS_URL })
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 3/ Clipboard Captures ========
-- ======================================
-- ======================================

helpers.describe("shared screenshot owner: verified clipboard captures", function()
	helpers.it("rejects a -c request instead of launching an unverifiable capture", function()
		with_screenshot(nil, function(subject, f)
			for _, flags in ipairs({ { "-c" }, { "-ci" }, { "-cw" } }) do
				helpers.assert_eq(subject.capture(flags, "gestures"), false)
			end
			helpers.assert_eq(#f.tasks, 0)
			helpers.assert_eq(#f.notifications, 3)
			helpers.assert_eq(f.notifications[1].kind, "error")
		end)
	end)

	helpers.it("copies the captured file to the clipboard and announces success", function()
		with_screenshot(nil, function(subject, f)
			helpers.assert_eq(subject.capture({ "-i" }, "gestures"), true)
			local capture = f.tasks[1]
			helpers.assert_eq(capture.args, { "-i", "-t", "png", f.temp_paths[1] })
			f.write_capture(capture)
			capture.finish(0, "", "")
			helpers.assert_eq(#f.pasteboard.writes, 1)
			helpers.assert_eq(f.pasteboard.image, f.pasteboard.writes[1])
			helpers.assert_eq(#f.notifications, 1)
			helpers.assert_eq(f.notifications[1].kind, "success")
			helpers.assert_eq(f.notifications[1].title, "shortcuts.screenshot_copied")
			helpers.assert_eq(f.removed, { f.temp_paths[1] })
			helpers.assert_eq(subject.has_pending_screenshot_action("gestures"), false)
		end)
	end)

	helpers.it("stays silent when an interactive capture is cancelled", function()
		with_screenshot(nil, function(subject, f)
			subject.capture({ "-w" }, "gestures")
			f.tasks[1].finish(1, "", "")
			helpers.assert_eq(#f.notifications, 0)
			helpers.assert_eq(#f.errors, 0)
			helpers.assert_eq(f.removed, { f.temp_paths[1] })
		end)
	end)

	helpers.it("notifies an interactive failure and logs its exit code", function()
		with_screenshot(nil, function(subject, f)
			subject.capture({ "-i" }, "gestures")
			f.tasks[1].finish(1, "", "could not create image from rect")
			assert_one_error(f, "shortcuts.screenshot_clipboard_failed")
			helpers.assert_contains(f.errors[1], "code 1")
		end)
	end)

	helpers.it("a full-screen capture has no cancel: a silent non-zero exit is a failure", function()
		with_screenshot(nil, function(subject, f)
			subject.capture({}, "gestures")
			helpers.assert_eq(f.tasks[1].args, { "-t", "png", f.temp_paths[1] })
			f.tasks[1].finish(1, "", "")
			assert_one_error(f, "shortcuts.screenshot_clipboard_failed")
		end)
	end)

	helpers.it("stays silent when Escape ends an interactive capture with exit 0", function()
		with_screenshot(nil, function(subject, f)
			subject.capture({ "-i" }, "gestures")
			f.tasks[1].finish(0, "", "")
			helpers.assert_eq(#f.notifications, 0, "an Escape is not an error")
			helpers.assert_contains(f.infos[#f.infos], "cancelled")
		end)
	end)

	helpers.it("treats exit 0 without an image as an error for a full-screen capture", function()
		with_screenshot(nil, function(subject, f)
			subject.capture({}, "gestures")
			f.tasks[1].finish(0, "", "")
			assert_one_error(f, "shortcuts.screenshot_clipboard_failed")
		end)
	end)

	helpers.it("reports an error when the pasteboard does not hold the image", function()
		with_screenshot({ drop_image = true }, function(subject, f)
			subject.capture({ "-i" }, "gestures")
			f.write_capture(f.tasks[1])
			f.tasks[1].finish(0, "", "")
			assert_one_error(f, "shortcuts.screenshot_clipboard_failed")
		end)
	end)

	helpers.it("accepts a capture a held Control key sent to the clipboard", function()
		with_screenshot(nil, function(subject, f)
			subject.capture({ "-i" }, "gestures")
			f.capture_to_clipboard()
			f.tasks[1].finish(0, "", "")
			helpers.assert_eq(f.notifications[1].kind, "success")
			helpers.assert_eq(#f.pasteboard.writes, 0)
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 4/ Saved Captures ============
-- ======================================
-- ======================================

helpers.describe("shared screenshot owner: verified saved captures", function()
	helpers.it("announces a save only when the file exists", function()
		with_screenshot(nil, function(subject, f)
			local capture = save_to_capture(subject, f, { "-i" })
			f.write_capture(capture)
			capture.finish(0, "", "")
			helpers.assert_eq(#f.notifications, 1)
			helpers.assert_eq(f.notifications[1].kind, "success")
			helpers.assert_contains(f.notifications[1].title, "/Users/alice/Pictures/screenshots/reg_")
		end)
	end)

	helpers.it("never claims a save when exit 0 left no file", function()
		with_screenshot(nil, function(subject, f)
			local capture = save_to_capture(subject, f, { "-i" })
			capture.finish(0, "", "")
			helpers.assert_eq(#f.notifications, 0, "an Escape is neither a save nor an error")
			helpers.assert_contains(f.infos[#f.infos], "cancelled")
		end)
	end)

	helpers.it("stays silent when an interactive save is cancelled", function()
		with_screenshot(nil, function(subject, f)
			local capture = save_to_capture(subject, f, { "-i" })
			capture.finish(1, "", "")
			helpers.assert_eq(#f.notifications, 0, "Escape is not a failure")
			helpers.assert_contains(f.infos[#f.infos], "cancelled")
		end)
	end)

	helpers.it("reports a save a held Control key sent to the clipboard as copied", function()
		with_screenshot(nil, function(subject, f)
			local capture = save_to_capture(subject, f, { "-i" })
			f.capture_to_clipboard()
			capture.finish(0, "", "")
			helpers.assert_eq(f.notifications[1].kind, "success")
			helpers.assert_eq(f.notifications[1].title, "shortcuts.screenshot_copied")
		end)
	end)

	helpers.it("rejects a save that asks for the clipboard", function()
		with_screenshot(nil, function(subject, f)
			helpers.assert_eq(subject.save({ "-ci" }, "reg", "gestures"), false)
			helpers.assert_eq(#f.tasks, 0)
			assert_one_error(f, "shortcuts.screenshot_failed")
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 5/ Gesture Actions ===========
-- ======================================
-- ======================================

helpers.describe("gesture clipboard screenshots use the verified owner", function()
	helpers.it("no gesture clipboard action passes -c", function()
		local saved_actions = package.loaded["gestures.engine.actions"]
		local saved_screenshot = package.loaded["modules.shortcuts.actions.screenshot_save"]
		local saved_hs = _G.hs
		local captures = {}
		package.loaded["modules.shortcuts.actions.screenshot_save"] = {
			capture = function(flags)
				captures[#captures + 1] = flags
				return true
			end,
			save = function() return true end,
		}
		package.loaded["gestures.engine.actions"] = nil
		local ok, err = xpcall(function()
			local actions = helpers.load_with_stubs("gestures.engine.actions")
			for _, name in ipairs({ "screenshot_window_clipboard",
				"screenshot_region_clipboard", "screenshot_fullscreen_clipboard" }) do
				helpers.assert_eq(actions.execute_single(name), true)
			end
			helpers.assert_eq(captures, { { "-w" }, { "-i" }, {} })
		end, debug.traceback)
		package.loaded["gestures.engine.actions"] = saved_actions
		package.loaded["modules.shortcuts.actions.screenshot_save"] = saved_screenshot
		_G.hs = saved_hs
		if not ok then error(err, 0) end
	end)
end)





-- ======================================
-- ======================================
-- ======= 6/ Temporary Cleanup ========
-- ======================================
-- ======================================

helpers.describe("shared screenshot owner retains temporary cleanup debt", function()
	helpers.it("retains a physical permission-denied capture until recovery (screenshot-physical-unlink-debt)", function()
		local quote = require("core.text.engine.utils").shell_quote
		local command = "/usr/bin/mktemp -d " .. quote(helpers.temp_dir() .. "/ergopti-capture-cleanup.XXXXXX")
		local process = assert(io.popen(command, "r"))
		local output = process:read("a")
		local closed, reason, status = process:close()
		helpers.assert_true(closed == true and reason == "exit" and status == 0)
		helpers.assert_eq(output:sub(-1), "\n")
		local directory = output:sub(1, -2)
		local path = directory .. "/owned-capture"
		local image = assert(io.open(path, "wb"))
		assert(image:close())
		local function mode(value)
			local ok, kind, code = os.execute("/bin/chmod " .. value .. " " .. quote(directory))
			assert(ok == true and kind == "exit" and code == 0, "fixture permission change must commit")
		end
		local ok, problem = xpcall(function()
			mode("500")
			with_screenshot({ temp_path = path, native_remove = function(candidate)
				local removed, detail = os.remove(candidate)
				return removed == true, detail
			end }, function(subject, f)
				helpers.assert_true(subject.capture({ "-i" }))
				f.tasks[1].finish(1, "", "")
				local retained = assert(io.open(path, "rb"), "physical EACCES must leave the file present")
				assert(retained:close())
				helpers.assert_true(subject.has_pending_screenshot_action(),
					"the owner must retain a real POSIX unlink refusal")
				helpers.assert_eq(subject.pause_screenshot_actions("shortcut_bindings"), false)
				mode("700")
				helpers.assert_true(subject.resume_screenshot_actions("shortcut_bindings"))
				helpers.assert_nil(io.open(path, "rb"), "the exact retained file must be removed after permission recovery")
				helpers.assert_eq(subject.has_pending_screenshot_action(), false)
				helpers.assert_eq(#f.temp_paths, 1)
			end)
		end, debug.traceback)
		mode("700")
		local remaining = io.open(path, "rb")
		if remaining then remaining:close(); assert(os.remove(path)) end
		assert(os.remove(directory))
		if not ok then error(problem, 0) end
	end)

	helpers.it("keeps a refused temporary unlink pending until the exact retry (screenshot-unlink-debt)", function()
		with_screenshot(nil, function(subject, f)
			helpers.assert_true(subject.capture({ "-i" }))
			local task, path = f.tasks[1], f.temp_paths[1]
			f.write_capture(task)
			f.refused_removals[path] = true
			task.finish(0, "", "")
			helpers.assert_true(f.files[path] ~= nil, "a refused unlink still owns the captured image")
			helpers.assert_true(subject.has_pending_screenshot_action(),
				"native process completion does not settle a retained screenshot file")
			helpers.assert_eq(subject.capture({ "-i" }), false, "cleanup debt must block another same-parent capture")
			helpers.assert_eq(#f.tasks, 1)
			helpers.assert_eq(subject.pause_screenshot_actions("shortcut_bindings"), false)
			f.refused_removals[path] = nil
			helpers.assert_true(subject.resume_screenshot_actions("shortcut_bindings"))
			helpers.assert_nil(f.files[path])
			helpers.assert_eq(subject.has_pending_screenshot_action(), false)
			for _, removed in ipairs(f.removed) do helpers.assert_eq(removed, path) end
			helpers.assert_eq(#f.temp_paths, 1, "cleanup retries must retain the original pathname")
			helpers.assert_eq(#f.notifications, 1, "cleanup retries must never repeat the completed capture")
		end)
	end)

	helpers.it("retains refused cleanup after a paused capture finally exits (screenshot-paused-unlink-debt)", function()
		with_screenshot(nil, function(subject, f)
			helpers.assert_true(subject.capture({ "-i" }))
			local task, path = f.tasks[1], f.temp_paths[1]
			f.refused_removals[path] = true
			helpers.assert_eq(subject.pause_screenshot_actions("shortcut_bindings"), false)
			task.finish(1, "", "")
			helpers.assert_true(subject.has_pending_screenshot_action())
			helpers.assert_eq(subject.resume_screenshot_actions("shortcut_bindings"), false)
			helpers.assert_eq(#f.notifications, 0, "retired capture callbacks cannot publish a verdict")
			f.refused_removals[path] = nil
			helpers.assert_true(subject.resume_screenshot_actions("shortcut_bindings"))
			helpers.assert_nil(f.files[path])
			helpers.assert_eq(subject.has_pending_screenshot_action(), false)
		end)
	end)

	helpers.it("keeps cleanup diagnostics fenced against reentrant admission (screenshot-unlink-reentry)", function()
		with_screenshot(nil, function(subject, f)
			helpers.assert_true(subject.capture({ "-i" }))
			local task, path = f.tasks[1], f.temp_paths[1]
			f.write_capture(task)
			f.refused_removals[path] = true
			local nested_capture, nested_pause
			f.on_error = function()
				f.on_error = nil
				nested_capture = subject.capture({ "-i" })
				nested_pause = subject.pause_screenshot_actions("shortcut_bindings")
			end
			task.finish(0, "", "")
			helpers.assert_eq(nested_capture, false, "a cleanup diagnostic must not admit a successor")
			helpers.assert_eq(nested_pause, false, "the exact cleanup frame is still active during its diagnostic")
			helpers.assert_eq(#f.tasks, 1)
			f.refused_removals[path] = nil
			helpers.assert_true(subject.resume_screenshot_actions("shortcut_bindings"))
			helpers.assert_nil(f.files[path])
		end)
	end)

	helpers.it("releases cleanup after independent native absence proof (screenshot-unlink-absent)", function()
		with_screenshot(nil, function(subject, f)
			helpers.assert_true(subject.capture({ "-i" }))
			local task, path = f.tasks[1], f.temp_paths[1]
			f.files[path] = nil
			task.finish(1, "", "")
			helpers.assert_eq(subject.has_pending_screenshot_action(), false)
			helpers.assert_true(subject.pause_screenshot_actions("shortcut_bindings"))
			helpers.assert_eq(#f.errors, 0, "proved absence settles the owned pathname despite ENOENT")
		end)
	end)

	helpers.it("isolates retained screenshot cleanup from another parent (screenshot-unlink-parent)", function()
		with_screenshot(nil, function(subject, f)
			helpers.assert_true(subject.capture({ "-i" }, "shortcut_bindings"))
			local first, path = f.tasks[1], f.temp_paths[1]
			f.write_capture(first)
			f.refused_removals[path] = true
			first.finish(0, "", "")
			helpers.assert_true(subject.capture({ "-i" }, "independent_parent"))
			f.write_capture(f.tasks[2])
			f.tasks[2].finish(0, "", "")
			helpers.assert_true(subject.has_pending_screenshot_action("shortcut_bindings"))
			helpers.assert_eq(subject.has_pending_screenshot_action("independent_parent"), false)
			f.refused_removals[path] = nil
			helpers.assert_true(subject.pause_screenshot_actions("shortcut_bindings"))
			helpers.assert_nil(f.files[path])
		end)
	end)
end)
