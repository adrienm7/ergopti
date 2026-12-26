--- tests/unit/gestures/engine/engine/test_running_system.lua

--- ==============================================================================
--- MODULE: Actions That Press Keys, Click or Drive the System
--- DESCRIPTION:
--- A catalogue combination reaches the virtual keyboard and is observed only
--- when it was acknowledged, the X11 fallback is used only when no key was
--- acquired, screenshots and fixed commands run once in the background, and
--- a held click toggle is refused while its binding is being changed.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local EMITTER = "gestures.engine.combo_emitter"

--- A click-hold port that records toggles.
local function holds()
	local port = { toggled = {} }
	function port.toggle(button, binding)
		port.toggled[#port.toggled + 1] = { button, binding }
		return true
	end
	function port.pump() end
	function port.holding() return port.held == true end
	function port.release_all()
		port.released = (port.released or 0) + 1
		return port.release_refused ~= true
	end
	function port.capture_retirement() return function() end end
	function port.capture_binding_retirement() return function() end end
	function port.retire_binding() end
	return port
end

--- Runs a case with a recording click-hold port.
local function with_holds(options, body)
	local port = holds()
	options.modules = options.modules or {}
	options.modules["gestures.engine.click_hold"] = { new = function() return port end }
	World.run(options, function(world) body(world, port) end)
end

helpers.describe("running: key combinations", function()
	helpers.it("presses the combination of a catalogue action once and tells the observer", function()
		World.run({}, function(world)
			local seen = {}
			world.M.set_effect_observer(function(action, combo, binding) seen[#seen + 1] = { action, combo, binding } end)
			local combo = world.M.emit_combo_for("enter")
			helpers.assert_true(world.M.execute_action("enter", "tap_3"))
			helpers.assert_eq(world.pressed, { combo })
			helpers.assert_eq(seen, { { "enter", combo, "tap_3" } })
			helpers.assert_eq(#world.executed, 0, "uinput needs no X11 tool")
			World.assert_quiet(world)
		end)
	end)

	helpers.it("builds a modifier chord from the shared matrix", function()
		World.run({}, function(world)
			local combo = world.M.emit_combo_for("ctrl_a")
			helpers.assert_contains(combo, "ctrl")
			helpers.assert_eq(combo:sub(-2), "+a")
			world.M.execute_action("ctrl_a")
			helpers.assert_eq(world.pressed, { combo })
		end)
	end)

	helpers.it("falls back to xdotool only when no key was acquired, and observes it", function()
		World.run({}, function(world)
			local seen = 0
			world.M.set_effect_observer(function() seen = seen + 1 end)
			world.press_result, world.fallback = false, true
			world.M.execute_action("enter")
			helpers.assert_eq(world.executed,
				{ "/usr/bin/xdotool key " .. world.M.emit_combo_for("enter") .. " 2>/dev/null &" })
			helpers.assert_eq(seen, 1)
		end)
	end)

	helpers.it("refuses a second producer after a native refusal", function()
		World.run({}, function(world)
			local seen = 0
			world.M.set_effect_observer(function() seen = seen + 1 end)
			world.press_result, world.fallback = false, false
			world.M.execute_action("enter")
			helpers.assert_eq(#world.executed, 0)
			helpers.assert_eq(seen, 0, "nothing was emitted")
			helpers.assert_eq(World.count(world, "warn", "refused another output producer"), 1)
		end)
	end)
end)

helpers.describe("running: combinations that are not sent or observed", function()
	helpers.it("uses no second producer when the first one's outcome is unknown", function()
		World.run({}, function(world)
			world.press_result, world.fallback = "unknown", true
			world.M.execute_action("enter")
			helpers.assert_eq(#world.executed, 0)
			helpers.assert_eq(World.count(world, "warn", "refused another output producer"), 1)
		end)
	end)

	helpers.it("needs the emitter's own leave to fall back, before and after asking", function()
		local port = { press = function() return false end, modifier_codes = {} }
		World.run({ modules = { [EMITTER] = port } }, function(world)
			world.M.execute_action("enter")
			helpers.assert_eq(#world.executed, 0, "no certifier, no fallback")
		end)
		local swapped = { press = function() return false end }
		swapped.can_fallback = function()
			package.loaded[EMITTER] = {}
			return true
		end
		World.run({ modules = { [EMITTER] = swapped } }, function(world)
			world.M.execute_action("enter")
			helpers.assert_eq(#world.executed, 0, "replaced while it was asked")
		end)
	end)

	helpers.it("refuses to press through an emitter that was replaced", function()
		World.run({}, function(world)
			package.loaded[EMITTER] = { press = function() return true end, can_fallback = function() return true end }
			world.M.execute_action("enter")
			helpers.assert_eq(#world.pressed + #world.executed, 0)
			helpers.assert_eq(World.count(world, "error", "The gesture emitter is unavailable"), 1)
		end)
	end)

	helpers.it("sends nothing to a terminal that has no key for the action", function()
		World.run({ late = { ["gestures.engine.terminal_chords"] = { for_focus = function() return nil end } } },
			function(world)
				helpers.assert_eq(world.M.execute_action("enter"), false)
				helpers.assert_eq(#world.pressed, 0)
				helpers.assert_eq(World.count(world, "info", "'enter' sent nothing"), 1)
			end)
	end)

	helpers.it("logs an observer that raises after an acknowledged key", function()
		World.run({}, function(world)
			world.M.set_effect_observer(function() error("context gone", 0) end)
			world.M.execute_action("enter")
			helpers.assert_eq(World.count(world, "error", "The action effect observer raised for 'enter': context gone."), 1)
		end)
	end)

	helpers.it("accepts only a function or nil as an observer", function()
		World.run({}, function(world)
			for _, setter in ipairs({ "set_effect_observer", "set_click_observer" }) do
				helpers.assert_eq(pcall(world.M[setter], "no"), false, setter)
				helpers.assert_true(pcall(world.M[setter], nil), setter)
			end
			local calls = 0
			world.M.set_effect_observer(function() calls = calls + 1 end)
			world.M.set_effect_observer(nil)
			world.M.execute_action("enter")
			helpers.assert_eq(calls, 0, "a removed observer hears nothing")
		end)
	end)
end)

--- Runs a case with the desktop's pictures folder pinned.
local function with_pictures(value, body)
	local real = os.getenv
	os.getenv = function(name)
		if name == "XDG_PICTURES_DIR" then return value end
		return real(name)
	end
	local ok, failure = pcall(body)
	os.getenv = real
	if not ok then error(failure, 0) end
end

helpers.describe("running: screenshots and fixed commands", function()
	helpers.it("saves each capture under its own tag in the pictures folder", function()
		with_pictures("/pics", function()
			World.run({}, function(world)
				for action, tag in pairs({ screenshot_fullscreen_save = "full", screenshot_region_save = "reg",
					screenshot_window_save = "win", screen_capture_instant = "win" }) do
					local before = #world.background
					world.M.execute_action(action)
					helpers.assert_eq(#world.background, before + 1, action)
					local job = world.background[#world.background]
					helpers.assert_eq(job.label, action)
					helpers.assert_contains(job.command, "'/pics/ergopti_" .. tag .. "_")
					helpers.assert_contains(job.command, '&& trap - 0 )')
				end
			end)
		end)
	end)

	helpers.it("falls back to ~/Pictures without a declared pictures folder", function()
		for _, value in ipairs({ "", false }) do
			with_pictures(value or nil, function()
				World.run({ late = { ["settings.engine.paths"] = { home = function() return "/home/u" end } } },
					function(world)
						world.M.execute_action("screenshot_fullscreen_save")
						helpers.assert_contains(world.background[1].command, "'/home/u/Pictures/ergopti_full_")
					end)
			end)
		end
	end)

	helpers.it("copies to the clipboard without a destination file", function()
		World.run({}, function(world)
			world.M.execute_action("screenshot_fullscreen_clipboard")
			local job = world.background[1]
			helpers.assert_contains(job.command, "gnome-screenshot -c ||")
			helpers.assert_eq(job.command:find("Pictures", 1, true), nil)
		end)
	end)

	helpers.it("fills every destination of the region command of a workflow", function()
		World.run({}, function(world)
			local command = world.M.region_screenshot_command("'/tmp/shot.png'")
			helpers.assert_eq(command:find("@{", 1, true), nil)
			helpers.assert_contains(command, "gnome-screenshot -af '/tmp/shot.png'")
			helpers.assert_contains(command, "[ -s '/tmp/shot.png' ]")
		end)
	end)
end)

helpers.describe("running: fixed desktop and system commands", function()
	helpers.it("runs a fixed desktop command once", function()
		World.run({}, function(world)
			world.M.execute_action("open_file_manager")
			helpers.assert_eq(world.background, { { command = '/usr/bin/xdg-open "$HOME"', label = "open_file_manager" } })
		end)
	end)

	helpers.it("locks the session and opens the user's download folder", function()
		World.run({}, function(world)
			world.M.execute_action("lock_screen")
			world.M.execute_action("open_downloads")
			helpers.assert_eq(world.background[1].command,
				"/usr/bin/loginctl lock-session 2>/dev/null || /usr/bin/xdg-screensaver lock")
			helpers.assert_eq(world.background[2].command, '/usr/bin/xdg-open "$(/usr/bin/xdg-user-dir DOWNLOAD)"')
		end)
	end)

	helpers.it("asks first for a system action the catalogue confirms, and only for it", function()
		World.run({}, function(world)
			world.M.execute_action("empty_trash")
			helpers.assert_eq(world.background[1].label, "empty_trash")
			helpers.assert_contains(world.background[1].command, "--question")
			world.M.execute_action("sleep_computer")
			helpers.assert_eq(world.background[2].command:find("--question", 1, true), nil)
		end)
	end)

	helpers.it("gives a system handler a private command runner, and logs one that raises", function()
		local system = require("gestures.engine.system_actions")
		local got
		local stub = { COMMANDS = system.COMMANDS, command_for = system.command_for, HANDLERS = {
			zz_probe = function(ports)
				got = ports
				ports.run_background("cat secret")
			end,
			zz_broken = function() error("no port", 0) end } }
		World.run({ modules = { ["gestures.engine.system_actions"] = stub },
			late = { ["clipboard.adapters.clipboard"] = { read_primary = function() end },
				["core.events.loop"] = { sleep_ms = function() end, defer = function() return true end },
				["shortcuts.engine.open_selection"] = { capture_file_manager = function() return "captured" end } } },
			function(world)
				world.M.execute_action("zz_probe")
				helpers.assert_eq(world.background, { { command = "cat secret", label = "zz_probe", private = true } })
				helpers.assert_eq(got.capture_file_manager(), "captured")
				helpers.assert_eq(got.emit_combo, package.loaded[EMITTER].press)
				world.M.execute_action("zz_broken")
				helpers.assert_eq(World.count(world, "error", "Action 'zz_broken' failed: no port."), 1)
			end)
	end)
end)

helpers.describe("running: pointer, workspace and media actions", function()
	helpers.it("hands a pointer action the click observer, the holds and the modifiers", function()
		local ran
		with_holds({ late = {
			["gestures.adapters.pointer_actions"] = { run = function(name, ports) ran = { name, ports } end },
			["gestures.engine.neutral_modifiers"] = { new = function(ports) return ports end },
			["platform.input.uinput_writer"] = { id = "writer" },
			["platform.input.modifier_broker"] = { id = "broker" },
			["platform.input.keyboard_hook"] = { emergency_stop = function() end },
		} }, function(world, port)
			local observer = function() end
			world.M.set_click_observer(observer)
			world.M.execute_action("double_click")
			helpers.assert_eq(ran[1], "double_click")
			helpers.assert_eq(ran[2].on_click, observer)
			helpers.assert_eq(ran[2].holding, port.holding)
			helpers.assert_eq(ran[2].without_modifiers.writer.id, "writer")
			helpers.assert_eq(ran[2].without_modifiers.broker.id, "broker")
			helpers.assert_eq(ran[2].without_modifiers.emergency_stop,
				package.loaded["platform.input.keyboard_hook"].emergency_stop)
		end)
	end)

	helpers.it("switches workspace in the asked direction, wrapping only when asked", function()
		local asked = {}
		local navigation = require("keyboard.engine.desktop_navigation")
		World.run({ late = { ["gestures.adapters.workspace_switcher"] = {
			switch = function(direction, wrap, press) asked[#asked + 1] = { direction, wrap, press } end } } },
			function(world)
				for _, action in ipairs({ "desktop_prev", "desktop_next", "desktop_prev_wrap", "desktop_next_wrap" }) do
					world.M.execute_action(action)
				end
				helpers.assert_eq(#asked, 4)
				for index, expected in ipairs({ { navigation.PREVIOUS, false }, { navigation.NEXT, false },
					{ navigation.PREVIOUS, true }, { navigation.NEXT, true } }) do
					helpers.assert_eq({ asked[index][1], asked[index][2] }, expected, "call " .. index)
				end
				helpers.assert_eq(asked[1][3]("super+Left"), true, "the switcher learns the key went out")
				world.press_result = false
				helpers.assert_eq(asked[1][3]("super+Left"), false)
				world.pressed = { world.pressed[1] }
				helpers.assert_eq(world.pressed, { "super+Left" }, "the fallback presses through the emitter")
			end)
	end)

	helpers.it("presses the media key only when the media tool fails", function()
		World.run({}, function(world)
			world.shell_succeeds = true
			world.M.execute_action("vol_up")
			helpers.assert_eq(#world.pressed, 0)
			helpers.assert_contains(world.shell[1], "set-sink-volume @DEFAULT_SINK@ +5%")
			world.shell_succeeds = false
			world.M.execute_action("vol_up")
			helpers.assert_eq(world.pressed, { "XF86AudioRaiseVolume" })
		end)
	end)
end)

helpers.describe("running: held clicks", function()
	helpers.it("toggles the left and right button for the binding that asked", function()
		with_holds({}, function(world, port)
			helpers.assert_true(world.M.execute_action("left_click_toggle", "keyboard__ctrl_k"))
			helpers.assert_true(world.M.execute_action("right_click_toggle", "tap_3"))
			helpers.assert_eq(port.toggled, { { "1", "keyboard__ctrl_k" }, { "3", "tap_3" } })
		end)
	end)

	helpers.it("refuses a gesture's click toggle while its bindings are being changed", function()
		with_holds({}, function(world, port)
			local finish = world.M.capture_scope_click_retirement()
			for _, action in ipairs({ "left_click_toggle", "right_click_toggle" }) do
				helpers.assert_eq(world.M.execute_action(action, "tap_3"), false, action)
				helpers.assert_true(world.M.execute_action(action, "keyboard__ctrl_k"), "other owners still click")
			end
			helpers.assert_eq(#port.toggled, 2)
			finish(false)
			helpers.assert_true(world.M.execute_action("left_click_toggle", "tap_3"))
			local owner = {}
			helpers.assert_true(world.M.acquire_parameter_configuration(owner))
			helpers.assert_eq(world.M.execute_action("left_click_toggle", "tap_3"), false)
			helpers.assert_eq(world.M.execute_action("right_click_toggle", "tap_3"), false)
			helpers.assert_eq(#port.toggled, 3)
		end)
	end)

	helpers.it("releases held buttons on a key press only when one is held", function()
		with_holds({}, function(world, port)
			helpers.assert_true(world.M.release_clicks_on_activity())
			helpers.assert_eq(port.released, nil)
			port.held = true
			helpers.assert_true(world.M.release_clicks_on_activity())
			helpers.assert_eq(port.released, 1)
			port.release_refused = true
			helpers.assert_eq(world.M.release_clicks_on_activity(), false)
		end)
	end)

	helpers.it("releases held buttons on every pump while the script is paused", function()
		local paused = false
		with_holds({ init = { is_paused = function() return paused end } }, function(world, port)
			world.M.pump()
			helpers.assert_eq(port.released, nil)
			paused = true
			world.M.pump()
			helpers.assert_eq(port.released, 1)
		end)
	end)
end)
