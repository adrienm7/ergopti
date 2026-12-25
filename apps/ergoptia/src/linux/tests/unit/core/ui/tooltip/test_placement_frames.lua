--- tests/unit/core/ui/tooltip/test_placement_frames.lua

--- ==============================================================================
--- MODULE: Preview Placement Frames (Linux)
--- DESCRIPTION:
--- The screen and the focused window a tooltip is placed by. The daemon's own X
--- connection answers; xdotool runs only when that connection is in trouble, as
--- a child process on the loop that reads the keyboard delays the next key.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.ui.ui.tooltip.placement_frames"
local SCREEN_COMMAND = "/opt/bin/xdotool getdisplaygeometry 2>/dev/null"
local WINDOW_COMMAND = "/opt/bin/xdotool getactivewindow getwindowgeometry --shell 2>/dev/null"
local FRAME = { x = 5, y = 6, w = 700, h = 500 }
local GEOMETRY = "WINDOW=62914561\nX=%s\nY=%s\nWIDTH=%s\nHEIGHT=%s\nSCREEN=0\n"

--- Asks one frame over a scripted X connection and command runner.
--- @param method string "screen" or "focused_window".
--- @param case table { x11?, frame?, trouble?, output? }
--- @return table|nil frame
--- @return string[] commands What was run.
local function ask(method, case)
	local commands = {}
	local restore = helpers.keep_loaded({ MODULE, "core.ui.engine.display_server", "platform.focus.x11_focus",
		"core.process.engine.system_commands" })
	local Shell = require("core.process.adapters.shell_runner")
	--- The X connection's answer to either question.
	local function answer() return case.frame, case.trouble end
	package.loaded["core.ui.engine.display_server"] = { is_x11 = function() return case.x11 ~= false end }
	package.loaded["platform.focus.x11_focus"] = {
		screen_frame = method == "screen" and answer or nil,
		active_frame = method == "focused_window" and answer or nil,
	}
	package.loaded["core.process.engine.system_commands"] = { path = function(name) return "/opt/bin/" .. name end }
	package.loaded[MODULE] = nil
	Shell._set_runner(function(command)
		commands[#commands + 1] = command
		return case.output or ""
	end)
	local ok, frame = pcall(function() return require(MODULE)[method]() end)
	Shell._reset_runner()
	restore()
	if not ok then error(frame, 0) end
	return frame, commands
end

helpers.describe("preview placement frames", function()
	for method, command in pairs({ screen = SCREEN_COMMAND, focused_window = WINDOW_COMMAND }) do
		helpers.it(method .. ": answers from the X connection without a child process", function()
			local frame, commands = ask(method, { frame = FRAME })
			helpers.assert_eq(frame, FRAME)
			helpers.assert_eq(commands, {})
			frame, commands = ask(method, { frame = FRAME, trouble = "late reply" })
			helpers.assert_eq(frame, FRAME, "a frame that came is used whatever is said with it")
			helpers.assert_eq(commands, {})
		end)

		helpers.it(method .. ": does not ask again when the server answered that there is none", function()
			local frame, commands = ask(method, { output = "1920 1080\n" .. GEOMETRY:format(1, 2, 3, 4) })
			helpers.assert_nil(frame)
			helpers.assert_eq(commands, {})
		end)

		helpers.it(method .. ": asks nothing at all outside X11", function()
			local frame, commands = ask(method, { x11 = false, frame = FRAME, trouble = "no X transport" })
			helpers.assert_nil(frame)
			helpers.assert_eq(commands, {})
		end)

		helpers.it(method .. ": runs xdotool once, by its resolved path, when the connection fails", function()
			local _, commands = ask(method, { trouble = "connection lost" })
			helpers.assert_eq(commands, { command })
		end)
	end

	helpers.it("reads the screen size xdotool prints, and nothing else", function()
		local frame = ask("screen", { trouble = "connection lost", output = "2560 1440\n" })
		helpers.assert_eq(frame, { x = 0, y = 0, w = 2560, h = 1440 })
		for _, output in ipairs({ "", "2560\n", "2560 1440 60\n", "Error: 2560 1440\n", "w h\n" }) do
			helpers.assert_nil((ask("screen", { trouble = "connection lost", output = output })), output)
		end
	end)

	helpers.it("reads a window's geometry, left of and above the first screen too", function()
		local frame = ask("focused_window", { trouble = "connection lost", output = GEOMETRY:format(-1280, -40, 800, 600) })
		helpers.assert_eq(frame, { x = -1280, y = -40, w = 800, h = 600 })
	end)

	helpers.it("answers no window when one of the four numbers is missing", function()
		for index = 1, 4 do
			local values = { 10, 20, 800, 600 }
			values[index] = "unknown"
			local frame = ask("focused_window", { trouble = "connection lost",
				output = GEOMETRY:format(values[1], values[2], values[3], values[4]) })
			helpers.assert_nil(frame, "number " .. index)
		end
	end)
end)
