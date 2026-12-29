--- tests/unit/gestures/adapters/actions/test_pointer_command_emitting.lua

--- ==============================================================================
--- MODULE: The Exact Command of a Click or a Wheel Turn
--- DESCRIPTION:
--- The bounded xdotool command line of one click and one scroll, what is sent to
--- the log and the caller when it fails, and an action outside the catalogue.
--- ==============================================================================

local helpers = require("tests.helpers")
local Display = require("core.ui.engine.display_server")
local SystemCommands = require("core.process.engine.system_commands")
local Timings = require("core.timing.engine.timings")

local LOGGER = "core.logger.engine.shim"

--- Runs one action and records its command, clicks and log.
--- @param action string
--- @param options table { answer, holding, session, no_observer }
local function run(action, options)
	local world = { commands = {}, labels = {}, clicks = {}, logs = {}, tags = {} }
	local log = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "warn", "error" }) do
		log[level] = function(tag, pattern, ...)
			world.tags[#world.tags + 1] = tag
			world.logs[#world.logs + 1] = level .. ": " .. string.format(pattern, ...)
		end
	end
	local saved, saved_module = package.loaded[LOGGER], package.loaded["gestures.adapters.pointer_actions"]
	package.loaded[LOGGER] = log
	Display._set_for_test(options.session or Display.X11, "")
	local ok, err = pcall(function()
		local Pointer = helpers.load_module("gestures.adapters.pointer_actions")
		local deps = {
			holding = function() return options.holding == true end,
			without_modifiers = function(label, body)
				world.labels[#world.labels + 1] = label
				return body()
			end,
			timings = Timings,
			shell = { run = function(command)
				world.commands[#world.commands + 1] = command
				return options.answer ~= false
			end },
		}
		if not options.no_observer then
			deps.on_click = function(code) world.clicks[#world.clicks + 1] = code end
		end
		world.done = Pointer.run(action, deps)
	end)
	Display._set_for_test(nil, nil)
	package.loaded[LOGGER], package.loaded["gestures.adapters.pointer_actions"] = saved, saved_module
	if not ok then error(err, 0) end
	return world
end

helpers.describe("pointer actions: the command and its report (pointer-command)", function()
	helpers.it("bounds xdotool to one second and passes repeat, delay and button", function()
		local function expected(count, button)
			return SystemCommands.fill("@{timeout} 1 @{xdotool} click --repeat " .. count
				.. " --delay 1 " .. button .. " >/dev/null 2>&1")
		end
		local world = run("double_click", {})
		helpers.assert_eq(world.commands, { expected(2, 1) })
		helpers.assert_eq(world.labels, { "double_click" })
		helpers.assert_eq(world.done, true)
		helpers.assert_eq(world.logs, { "debug: double_click sent." })
		helpers.assert_eq(run("scroll_left", {}).commands, { expected(3, 6) })
	end)

	helpers.it("tells the failure and no click", function()
		local world = run("right_click", { answer = false })
		helpers.assert_eq(world.done, false)
		helpers.assert_eq(world.clicks, {})
		helpers.assert_eq(world.logs,
			{ "error: right_click did not reach the display (is xdotool installed?)." })
	end)

	helpers.it("clicks without a click observer", function()
		helpers.assert_eq(run("left_click", { no_observer = true }).done, true)
	end)

	helpers.it("says why a click is refused under Wayland or during a hold", function()
		local refused = run("scroll_up", { session = Display.WAYLAND })
		helpers.assert_eq(refused.done, false)
		helpers.assert_eq(refused.logs,
			{ "error: scroll_up: a Wayland session lets no program click or scroll for another." })
		helpers.assert_eq(refused.tags, { "gestures.pointer_actions" })
		local world = run("middle_click", { holding = true })
		helpers.assert_eq(world.done, false)
		helpers.assert_eq(world.commands, {})
		helpers.assert_eq(world.logs,
			{ "warn: middle_click was refused: another action holds a mouse button down." })
	end)

	helpers.it("rejects an action outside the catalogue", function()
		local ok, err = pcall(run, "triple_click", {})
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("unknown action", 1, true) ~= nil, tostring(err))
	end)
end)
