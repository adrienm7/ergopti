--- tests/unit/shortcuts/actions/test_take_note_refusals.lua

--- ==============================================================================
--- MODULE: Daily Note Refusals Tests (Linux)
--- DESCRIPTION:
--- Every way a daily note can be refused tells the user which one it was, logs
--- it and launches nothing; a note that opens creates its folder, keeps the
--- day in the name and hands both to the registered editor. Every desktop
--- effect is a recording stand-in.
--- ==============================================================================

local helpers = require("tests.helpers")

local DEPENDENCIES = {
	"core.logger.engine.shim", "core.process.adapters.shell_runner", "core.fs.adapters.file_system",
	"settings.engine.paths", "core.i18n.engine.i18n", "platform.focus.application_notifier",
	"apps.engine.parameter",
}

--- Runs `body` against a fresh take_note whose desktop is described by `world`.
local function with_note(world, body)
	local saved = {}
	for _, name in ipairs(DEPENDENCIES) do saved[name] = package.loaded[name] or false end
	local seen = { commands = {}, launches = {}, notices = {}, logs = {}, tags = {}, appended = {} }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(tag, message)
			seen.logs[#seen.logs + 1] = level .. ": " .. message
			seen.tags[#seen.tags + 1] = tag
		end
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["core.process.adapters.shell_runner"] = {
		exec_checked = function(command)
			seen.commands[#seen.commands + 1] = command
			return world.query_ok ~= false, world.handler
		end,
		run = function(command)
			seen.commands[#seen.commands + 1] = command
			return world.mkdir_ok ~= false
		end,
		quote = function(value) return "<" .. value .. ">" end,
	}
	package.loaded["core.fs.adapters.file_system"] = {
		append = function(path, text)
			seen.appended[#seen.appended + 1] = { path, text }
			return world.append_ok ~= false
		end,
	}
	package.loaded["settings.engine.paths"] = { data = function(relative) return "/data/" .. relative end }
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "text of " .. key end }
	package.loaded["platform.focus.application_notifier"] = {
		send = function(text, options) seen.notices[#seen.notices + 1] = { text, options }; return true end,
	}
	package.loaded["apps.engine.parameter"] = nil
	local ok, err = pcall(function()
		local TakeNote = helpers.fresh_module("shortcuts.engine.take_note")
		local function launch(command)
			seen.launches[#seen.launches + 1] = command
			if world.launch_answer == nil then return true end
			return world.launch_answer
		end
		body(TakeNote, launch, seen)
	end)
	for name, module in pairs(saved) do package.loaded[name] = module or nil end
	if not ok then error(err, 0) end
end

local function refused(world, key, log)
	with_note(world, function(TakeNote, launch, seen)
		helpers.assert_eq(TakeNote.open(launch), false, key)
		helpers.assert_eq(seen.notices, { { "text of " .. key, { level = "error" } } })
		helpers.assert_eq(#seen.logs, 1)
		helpers.assert_contains(seen.logs[1], log)
		helpers.assert_eq(seen.tags, { "shortcuts.engine.take_note" }, "the log line names its owner")
		if world.launch_answer == nil then helpers.assert_eq(seen.launches, {}, "nothing is launched") end
	end)
end

helpers.describe("Linux daily note refusals", function()

	helpers.it("take-note: an opened note keeps the day in its name", function()
		with_note({ handler = "editor.desktop\n" }, function(TakeNote, launch, seen)
			helpers.assert_eq(TakeNote.open(launch), true)
			local day = os.date("%d_%m_%Y")
			local path = "/data/notes/Notes_" .. day .. ".txt"
			local mkdir = helpers.program("mkdir") .. " -p -- </data/notes>"
			helpers.assert_eq(seen.commands, { "/usr/bin/xdg-mime query default text/plain", mkdir })
			helpers.assert_eq(seen.appended, { { path, "" } }, "nothing is written into an existing note")
			helpers.assert_eq(seen.launches, { "/usr/bin/gtk-launch -- <editor.desktop> <" .. path .. ">" })
			helpers.assert_eq(seen.notices, {})
			helpers.assert_eq(#seen.logs, 1)
			helpers.assert_contains(seen.logs[1], "info: Opening the daily note")
		end)
	end)

	helpers.it("take-note: without a usable text editor nothing is created", function()
		for _, world in ipairs({
			{ query_ok = false, handler = "editor.desktop" },
			{ handler = "" },
			{ handler = "  \n" },
			{ handler = false },
		}) do
			refused(world, "notify.take_note_no_text_handler", "warn: Daily note refused: the desktop has no")
		end
		with_note({ handler = "" }, function(TakeNote, launch, seen)
			TakeNote.open(launch)
			helpers.assert_eq(#seen.commands, 1, "no folder is made for a note nothing can open")
		end)
	end)

	helpers.it("take-note: each failing step is told and logged", function()
		refused({ handler = "e.desktop", mkdir_ok = false }, "notify.take_note_failed",
			"error: Daily note refused: its data directory")
		refused({ handler = "e.desktop", append_ok = false }, "notify.take_note_failed",
			"error: Daily note refused: today's note could not be created")
		refused({ handler = "e.desktop", launch_answer = false }, "notify.take_note_failed",
			"error: Daily note refused: the desktop text editor")
		refused({ handler = "e.desktop", launch_answer = "started" }, "notify.take_note_failed",
			"error: Daily note refused: the desktop text editor")
	end)

	helpers.it("take-note: a missing launcher is a programming error", function()
		with_note({ handler = "e.desktop" }, function(TakeNote, _, seen)
			local ok, err = pcall(TakeNote.open, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "daily notes need a background launcher")
			helpers.assert_eq(seen.commands, {})
		end)
	end)

end)
