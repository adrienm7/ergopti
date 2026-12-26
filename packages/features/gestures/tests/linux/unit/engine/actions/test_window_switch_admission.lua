--- tests/unit/gestures/engine/actions/test_window_switch_admission.lua

--- ==============================================================================
--- MODULE: Window Switch Availability And Defaults
--- DESCRIPTION:
--- The reason the menu shows when the switch cannot work on this computer, and
--- what the owner uses when the driver gives it no stand-in ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Display = require("core.ui.engine.display_server")
local Runner = require("core.process.adapters.program_runner")
local Shell = require("core.process.adapters.shell_runner")
local Fs = require("tests.unit.gestures.engine.actions.window_switch_fs")

local MODULE = "shortcuts.adapters.window_switch"
local TOOLS = { "timeout", "xdotool", "xrandr", "xprop", "xwininfo", "sha256sum" }

--- Loads a private copy of the owner over a stand-in luv, then restores.
--- @param luv table|function|nil Stand-in module, or a loader that refuses.
--- @param body function body(Switch)
local function with_module(luv, body)
	local previous, loaded = package.loaded[MODULE], package.loaded.luv
	local preload, kind = package.preload.luv, Display.kind()
	package.loaded[MODULE], package.loaded.luv = nil, nil
	if type(luv) == "function" then package.preload.luv = luv else package.loaded.luv = luv end
	local ok, failure = pcall(function() body(require(MODULE)) end)
	package.loaded[MODULE], package.loaded.luv, package.preload.luv = previous, loaded, preload
	Display._set_for_test(kind, "restored")
	if not ok then error(failure, 0) end
end

--- Answers the runner and the shell of a computer, then restores them.
local function on_computer(computer, body)
	local supported, has_command, run = Runner.supported, Shell.has_command, Shell.run
	Runner.supported = function() return computer.runner ~= false end
	Shell.has_command = function(tool) return tool ~= computer.missing end
	Shell.run = function() return true, "" end
	local ok, failure = pcall(body)
	Runner.supported, Shell.has_command, Shell.run = supported, has_command, run
	if not ok then error(failure, 0) end
end

local function available(luv, display, computer)
	local answer = nil
	with_module(luv, function(Switch)
		Display._set_for_test(display, "admission fixture")
		on_computer(computer, function() answer = { Switch.available() } end)
	end)
	return answer
end

helpers.describe("Window switch: whether this computer can do it", function()
	local luv = require("luv")

	helpers.it("can, on X11 with the runner and every tool", function()
		helpers.assert_eq(available(luv, Display.X11, {}), { true })
	end)

	helpers.it("needs X11", function()
		helpers.assert_eq(available(luv, Display.WAYLAND, {}), { false, "dialog.action_picker.requires_x11" })
	end)

	helpers.it("needs the program runner", function()
		helpers.assert_eq(available(luv, Display.X11, { runner = false }),
			{ false, "platform_reason.program_runner_unavailable" })
	end)

	helpers.it("needs luv, whose absence does not stop the driver from loading it", function()
		helpers.assert_eq(available(function() error("no luv here") end, Display.X11, {}),
			{ false, "platform_reason.program_runner_unavailable" })
	end)

	for _, tool in ipairs(TOOLS) do
		helpers.it("names the missing tool " .. tool, function()
			helpers.assert_eq(available(luv, Display.X11, { missing = tool }),
				{ false, "dialog.action_picker.requires_tool", tool })
		end)
	end
end)

helpers.describe("Window switch: with the driver's own ports", function()
	local Constants = require("luv").constants

	--- One switch up to its first child, over the module's own luv and runner.
	local function started(ports, body)
		local fs = Fs.new()
		local native = fs.native
		native.exepath = function() return "/fixture/luajit" end
		native.new_timer = function() return {} end
		native.timer_start = function() return 0 end
		local children = {}
		local spawn, getenv = Runner.spawn, os.getenv
		Runner.spawn = function(_, arguments)
			local child = { arguments = arguments }
			children[#children + 1] = child
			return {
				start = function() return true end,
				isSettled = function() return false end,
				terminate = function() return false end,
				onSettled = function() return true end,
			}
		end
		os.getenv = function(name)
			if name == "DISPLAY" then return ":7.0" end
			if name == "TMPDIR" then return nil end
			return getenv(name)
		end
		local ok, failure = pcall(with_module, native, function(Switch)
			Display._set_for_test(Display.X11, "default ports")
			local capture = function() return function() return true end end
			local owner = Switch.new(capture, ports and ports(native))
			helpers.assert_true(owner.run("binding"))
			body(fs, children)
		end)
		Runner.spawn, os.getenv = spawn, getenv
		if not ok then error(failure, 0) end
	end

	helpers.it("takes the session's display, the temporary folder and the program runner", function()
		started(nil, function(fs, children)
			helpers.assert_eq(children[1].arguments[7], ":7.0")
			helpers.assert_not_nil(fs.nodes["/tmp/ergopti-window-000001"])
		end)
	end)

	helpers.it("takes luv's open flags when the given native port names none", function()
		local reader = nil
		started(function(native)
			local partial = {}
			for name, value in pairs(native) do partial[name] = value end
			partial.constants = nil
			partial.timer_start = function(_, _, _, tick) reader = tick; return 0 end
			return { native = partial }
		end, function(fs)
			local previous = #fs.opens
			fs.nodes["/tmp/ergopti-window-000001/request"].bytes = "READY 1\n"
			helpers.assert_not_nil(reader)
			helpers.assert_eq(previous, 5)
			helpers.assert_eq(Constants.O_RDONLY, 0)
		end)
	end)
end)
