--- tests/unit/shortcuts/engine/screenshots/test_ocr_capture_action.lua

--- ==============================================================================
--- MODULE: Capture to text action (Ctrl+O)
--- DESCRIPTION:
--- Runs the « Capture → texte » action on macOS against a scripted selector,
--- vision worker and clipboard: what each outcome puts on the clipboard, which
--- notice it shows, what it logs and that the temporary image never stays.
--- ==============================================================================

local helpers = require("tests.helpers")

local PATH = "/tmp/ergopti-ocr-capture.png"
local LOG = "shortcuts.actions.ocr_capture"

local MODULES = {
	"core.logger.engine.shim",
	"core.logger.engine.logger",
	"core.fs.adapters.file_system",
	"core.i18n.engine.i18n",
	"core.ui.engine.notifications",
	"platform.system.screen_capture",
	"platform.system.screen_text_ports",
	"platform.system.auto_click_ports",
	"shortcuts.engine.actions.auto_click",
	"shortcuts.engine.actions.screen_capture_flow",
	"shortcuts.engine.actions.ocr_capture",
}

local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

local TRANSLATIONS = {
	["ocr_capture.copied"] = "Copied {1} line(s)",
	["ocr_capture.failed"] = "Capture failed",
	["ocr_capture.nothing_recognised"] = "Nothing read",
}

--- Runs one scenario against the real action and capture flow.
--- @param opts table Scripted answers.
--- @param scenario function Receives (action, fixture).
local function with_action(opts, scenario)
	helpers.with_fresh_modules(MODULES, function()
		local f = { logs = {}, notices = {}, removed = {}, clipboard = {}, selections = {}, reads = {} }
		local logger = {}
		for _, level in ipairs(LEVELS) do
			logger[level] = function(tag, message, ...)
				f.logs[#f.logs + 1] = { level = level, tag = tag, text = string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.shim"] = logger
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return TRANSLATIONS[key] or key end }
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(body, title, level)
				f.notices[#f.notices + 1] = { body = body, title = title, level = level }
				return true
			end,
		}
		package.loaded["core.fs.adapters.file_system"] = {
			remove_exact = function(path) f.removed[#f.removed + 1] = path return true end,
			classify_no_follow = function()
				if not opts.written then return nil, "absent" end
				return { mode = "file", size = 64 }, "ok"
			end,
		}
		package.loaded["platform.system.screen_capture"] = {
			permission_state = function() return opts.granted ~= false end,
			bundle_id = function() return nil, "none" end,
			request_permission = function() return true end,
			open_permission_settings = function() return true end,
			clipboard_change_count = function() return opts.count or 1 end,
			clipboard_has_image = function() return true end,
		}
		package.loaded["platform.system.screen_text_ports"] = {
			select_region = function(path, on_done)
				f.selections[#f.selections + 1] = { path = path, done = on_done }
				return opts.selector ~= false
			end,
			set_clipboard = function(text)
				f.clipboard[#f.clipboard + 1] = text
				return true
			end,
		}
		package.loaded["platform.system.auto_click_ports"] = { languages = function() return { "fr-FR" } end }
		package.loaded["shortcuts.engine.actions.auto_click"] = {
			vision = function()
				return {
					new_capture_path = function() return PATH end,
					recognize_file = function(path, options, callback)
						f.reads[#f.reads + 1] = { path = path, options = options }
						callback(opts.words, opts.ocr_reason)
					end,
				}
			end,
		}

		--- Returns the joined log lines the action wrote at one level.
		function f.log(level)
			local lines = {}
			for _, entry in ipairs(f.logs) do
				if entry.level == level and entry.tag == LOG then lines[#lines + 1] = entry.text end
			end
			return table.concat(lines, "\n")
		end

		scenario(require("shortcuts.engine.actions.ocr_capture"), f)
	end)
end

helpers.describe("capture to text action", function()
	helpers.it("copies the recognized lines and names their number", function()
		local words = { { text = "Hello", line = 1 }, { text = "world", line = 2 } }
		with_action({ written = true, words = words }, function(action, f)
			helpers.assert_eq(action.run(), true)
			helpers.assert_eq(f.selections[1].path, PATH)
			f.selections[1].done(0, "")
			helpers.assert_eq(f.reads[1].path, PATH)
			helpers.assert_eq(f.reads[1].options.layout, "block")
			helpers.assert_eq(f.reads[1].options.languages[1], "fr-FR")
			helpers.assert_eq(f.clipboard[1], "Hello\nworld")
			helpers.assert_eq(f.notices[1].body, "Copied 2 line(s)")
			helpers.assert_nil(f.notices[1].title)
			helpers.assert_eq(f.notices[1].level, "info")
			helpers.assert_eq(f.removed[1], PATH)
			helpers.assert_contains(f.log("info"), "OCR capture copied 2 line(s)")
		end)
	end)

	helpers.it("says so when nothing is read and leaves the clipboard", function()
		with_action({ written = true, words = {} }, function(action, f)
			action.run()
			f.selections[1].done(0, "")
			helpers.assert_eq(f.notices[1].body, "Nothing read")
			helpers.assert_eq(#f.clipboard, 0)
			helpers.assert_eq(f.removed[1], PATH)
		end)
	end)

	helpers.it("stays silent on Escape and removes the capture path", function()
		with_action({}, function(action, f)
			action.run()
			f.selections[1].done(1, "")
			helpers.assert_eq(#f.notices, 0)
			helpers.assert_eq(f.removed[1], PATH)
			helpers.assert_eq(#f.reads, 0)
			helpers.assert_contains(f.log("info"), "OCR capture cancelled.")
			helpers.assert_eq(f.log("warn"), "")
			helpers.assert_eq(action.run(), true, "the next run is accepted")
		end)
	end)
end)

helpers.describe("capture to text action, part 2", function()
	helpers.it("answers its own reason for each capture that cannot be read", function()
		local cases = {
			{ name = "refused capture", opts = {}, exit = { 1, "could not create image" },
				reason = "capture_refused", removed = 1 },
			{ name = "no permission", opts = { granted = false }, reason = "capture_permission_missing",
				removed = 0, selections = 0 },
			{ name = "no selector", opts = { selector = false }, reason = "capture_unavailable", removed = 0 },
		}
		for _, case in ipairs(cases) do
			with_action(case.opts, function(action, f)
				helpers.assert_eq(action.run(), true, case.name)
				helpers.assert_eq(#f.selections, case.selections or 1, case.name)
				if case.exit then f.selections[1].done(case.exit[1], case.exit[2]) end
				helpers.assert_contains(f.log("warn"), "OCR capture failed: reason=" .. case.reason, case.name)
				local failures = 0
				for _, notice in ipairs(f.notices) do
					if notice.body == "Capture failed" then
						failures = failures + 1
						helpers.assert_eq(notice.level, "error", case.name)
					end
				end
				helpers.assert_eq(failures, 1, case.name)
				helpers.assert_eq(#f.removed, case.removed, case.name)
				helpers.assert_eq(#f.clipboard, 0, case.name)
			end)
		end
		with_action({}, function(action, f)
			action.run()
			f.selections[1].done(1, "could not create image")
			helpers.assert_contains(f.log("warn"),
				"The region capture failed: screencapture exited with code 1: could not create image.")
		end)
	end)

	helpers.it("names the text capture when the grant is missing", function()
		with_action({ granted = false }, function(action, f)
			action.run()
			local refusals = {}
			for _, entry in ipairs(f.logs) do
				if entry.level == "warn" then refusals[#refusals + 1] = entry.text end
			end
			helpers.assert_contains(table.concat(refusals, "\n"), "Text capture refused")
		end)
	end)

	helpers.it("treats a copy made by the selector itself as no file to read", function()
		with_action({ count = 1 }, function(action, f)
			local package_count = package.loaded["platform.system.screen_capture"]
			local count = 1
			package_count.clipboard_change_count = function() return count end
			action.run()
			count = 2
			f.selections[1].done(0, "")
			helpers.assert_eq(#f.reads, 0, "a copied image is not a saved file")
			helpers.assert_contains(f.log("warn"), "The region capture failed: ")
		end)
	end)
end)

helpers.describe("capture to text action, part 3", function()
	helpers.it("refuses a second run while the selection is open and lets tests bind ports", function()
		with_action({}, function(action, f)
			helpers.assert_eq(action.run(), true)
			helpers.assert_eq(action.run(), false)
			helpers.assert_eq(#f.selections, 1)
			helpers.assert_contains(f.log("info"), "a selection is already open")
			local selected = 0
			action._set_ports({ select = function() selected = selected + 1 end, recognize = function() end,
				set_clipboard = function() end, notify = function() end, remove = function() end,
				log = function() end })
			helpers.assert_eq(action.run(), true)
			helpers.assert_eq(selected, 1)
			helpers.assert_eq(#f.selections, 1, "the bound ports replace the native ones")
		end)
	end)

	helpers.it("logs a port that raises under its own name", function()
		with_action({}, function(action, f)
			action._set_ports({ select = function() error("selector exploded") end, recognize = function() end,
				set_clipboard = function() end, notify = function() end, remove = function() end,
				log = function() end })
			helpers.assert_eq(action.run(), false)
			helpers.assert_contains(f.log("error"), "selector exploded")
		end)
	end)
end)
