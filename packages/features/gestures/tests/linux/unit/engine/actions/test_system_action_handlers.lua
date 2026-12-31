--- tests/unit/gestures/engine/actions/test_system_action_handlers.lua

--- ==============================================================================
--- MODULE: System Action Handlers (Linux)
--- DESCRIPTION:
--- Calls the handlers of gestures/engine/system_actions.lua over recording
--- ports: which owner each action is handed to, what the screen picker, the
--- clipboard and the notification actions run, and what they say and log when
--- they cannot.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.system_actions_probe")
local SystemCommands = require("core.process.engine.system_commands")
local run_with_stubs = require("tests.support.gestures.stub_tools").run

local with_actions, ports = Fixture.with_actions, Fixture.ports

helpers.describe("system actions handed to their owners (system-handlers)", function()
	helpers.it("runs the anti-sleep, note and spotlight owners, returning their answer", function()
		local calls = {}
		local modules = {
			["shortcuts.engine.keep_awake"] = { toggle = function() return "toggled" end },
			["shortcuts.engine.take_note"] = { open = function(run) calls.note = run; return "noted" end },
			["core.ui.ui.webview_manager"] = { open_app = function(name) return "open " .. name end },
			["gestures.engine.pointer_spotlight"] = { spotlight_mouse = function() calls.spot = true end },
		}
		with_actions({ modules = modules }, function(Actions)
			local seen = ports()
			helpers.assert_eq(Actions.HANDLERS.activity_simulation(seen.deps), "toggled")
			helpers.assert_eq(Actions.HANDLERS.take_note(seen.deps), "noted")
			helpers.assert_true(calls.note == seen.deps.run_background)
			helpers.assert_eq(Actions.HANDLERS.hotstring_palette(seen.deps), "open hotstring_palette")
			helpers.assert_eq(Actions.HANDLERS.emoji_picker(seen.deps), "open emoji_picker")
			Actions.HANDLERS.spotlight_mouse(seen.deps)
			helpers.assert_eq(calls.spot, true)
		end)
	end)

	helpers.it("moves the pointer and the windows through their adapters", function()
		local calls = {}
		local modules = {
			["gestures.adapters.pointer_warp"] = {
				center_mouse = function(deps) calls.center = deps end,
				teleport_mouse = function(request) calls.teleport = request end,
			},
			["gestures.adapters.window_placement"] = { run = function(action, context)
				calls.placed, calls.context = action, context
				return "placed " .. action
			end },
		}
		with_actions({ modules = modules }, function(Actions)
			local seen = ports()
			Actions.HANDLERS.center_mouse(seen.deps)
			helpers.assert_true(calls.center == seen.deps)
			Actions.HANDLERS.teleport_mouse(seen.deps)
			helpers.assert_true(calls.teleport.run_background == seen.deps.run_background)
			helpers.assert_eq(type(calls.teleport.notify), "function")
			helpers.assert_eq(Actions.HANDLERS.center_window(seen.deps), "placed center_window")
			helpers.assert_eq(calls.context.settle_ms,
				require("core.timing.engine.timings").ms("gestures", "window_unmaximize_settle_ms"))
			helpers.assert_true(calls.context.after == require("core.events.timer_scheduler").after)
			helpers.assert_true(calls.context.screens == package.loaded["gestures.adapters.pointer_warp"])
			for zone in pairs(require("shortcuts.engine.actions.window_zones").ZONES) do
				helpers.assert_eq(Actions.HANDLERS[zone](seen.deps), "placed " .. zone)
				helpers.assert_eq(calls.placed, zone)
			end
		end)
	end)

	helpers.it("gives the voice and switch handlers its notices, timings and probe", function()
		local received
		local modules = { ["gestures.engine.desktop_state_actions"] = { HANDLERS = {
			speak_selection = function(deps) received = deps; return "spoken" end,
		} } }
		with_actions({ modules = modules }, function(Actions, seen_log)
			helpers.assert_eq(Actions.HANDLERS.speak_selection({}), "spoken")
			helpers.assert_true(received.timings == require("core.timing.engine.timings"))
			helpers.assert_eq(received.has_command("xdotool"), true)
			received.notify("system_actions.no_folder")
			helpers.assert_eq(seen_log.notices, { { body = Fixture.text("system_actions.no_folder"), level = "info" } })
		end)
	end)
end)

helpers.describe("system actions screen picker (system-handlers)", function()
	local function pick(installed, wayland)
		local seen
		with_actions({ installed = installed, wayland = wayland }, function(Actions, log)
			seen = ports()
			Actions.HANDLERS.pick_color(seen.deps)
			seen.lines = log.lines
		end)
		return seen
	end

	helpers.it("runs the session's installed pickers in order", function()
		local seen = pick({ xcolor = true, gpick = true, hyprpicker = true }, "")
		local command = seen.commands[1]
		helpers.assert_eq(#seen.commands, 1)
		helpers.assert_contains(command, "{ " .. SystemCommands.path("xcolor") .. " --selection clipboard || { ")
		helpers.assert_contains(command, SystemCommands.path("gpick") .. ' --single --output --no-newline) && [ -n "$')
		helpers.assert_contains(command, '| ' .. SystemCommands.path("xclip") .. " -selection clipboard; }; }")
		helpers.assert_eq(#seen.lines, 1)
		helpers.assert_true(seen.lines[1]:match("^info Picking a screen %a+ %(x11 session%)%.$") ~= nil)
		seen = pick({ xcolor = true, hyprpicker = true }, "wayland-0")
		helpers.assert_eq(seen.commands, { "{ " .. SystemCommands.path("hyprpicker") .. " --autocopy --format=hex; }" })
		helpers.assert_eq(#seen.lines, 1)
		helpers.assert_true(seen.lines[1]:match("^info Picking a screen %a+ %(wayland session%)%.$") ~= nil)
	end)

	helpers.it("names what to install when the session has no picker", function()
		local seen = pick({ hyprpicker = true }, false)
		helpers.assert_eq(seen.commands, {})
		helpers.assert_eq(#seen.lines, 1)
		local head = "error pick_color: none of xcolor, gpick is installed for this x11 session — no "
		helpers.assert_eq(seen.lines[1]:sub(1, #head), head)
	end)
end)

helpers.describe("system actions clipboard, notifications and applications (system-handlers)", function()
	helpers.it("says whether the clipboard was cleared", function()
		for _, case in ipairs({ { works = true, line = "info Clipboard cleared." },
			{ works = false, line = "error The clipboard could not be cleared (no clipboard tool for this session?)." } }) do
			with_actions({}, function(Actions, log)
				local written
				Actions.HANDLERS.clear_clipboard({ clipboard = { write = function(text)
					written = text
					return case.works
				end } })
				helpers.assert_eq(written, "")
				helpers.assert_eq(log.lines, { case.line })
			end)
		end
	end)

	helpers.it("clears through whichever client is installed, once", function()
		for _, client in ipairs({ "dunstctl", "makoctl", "swaync-client" }) do
			with_actions({ installed = { [client] = true } }, function(Actions, log)
				local seen = ports()
				Actions.HANDLERS.clear_notifications(seen.deps)
				helpers.assert_eq(#seen.commands, 1)
				local calls = run_with_stubs(seen.commands[1],
					{ dunstctl = "exit 1", makoctl = "exit 1", ["swaync-client"] = "exit 1" })
				helpers.assert_eq(calls, "dunstctl close-all\nmakoctl dismiss --all\nswaync-client --close-all\n")
				helpers.assert_eq(log.lines, { "info Clearing the notifications." })
			end)
		end
		with_actions({ installed = { dunstctl = true, makoctl = true, ["swaync-client"] = true } }, function(Actions)
			local seen = ports()
			Actions.HANDLERS.clear_notifications(seen.deps)
			helpers.assert_eq(#seen.commands, 1)
		end)
		with_actions({ installed = {} }, function(Actions, log)
			local seen = ports()
			Actions.HANDLERS.clear_notifications(seen.deps)
			helpers.assert_eq(seen.commands, {})
			helpers.assert_eq(log.lines, { "error clear_notifications: none of dunstctl, makoctl, swaync-client is "
				.. "installed; this desktop's notifications cannot be cleared by a command." })
		end)
	end)

	helpers.it("logs the application it opens, or what to install", function()
		with_actions({ installed = { smile = true } }, function(Actions, log)
			local seen = ports()
			Actions.HANDLERS.open_emoji_picker(seen.deps)
			helpers.assert_eq(log.lines, { "info Running open_emoji_picker." })
			helpers.assert_eq(log.module, "gestures.engine.system_actions", "the log names its module")
			helpers.assert_eq(#seen.commands, 1)
		end)
		with_actions({ installed = {} }, function(Actions, log)
			local seen = ports()
			Actions.HANDLERS.open_emoji_picker(seen.deps)
			helpers.assert_eq(seen.commands, {})
			helpers.assert_eq(log.lines,
				{ "error open_emoji_picker: none of plasma-emojier, ibus, smile is installed — nothing opened." })
		end)
	end)

	helpers.it("logs a notice it cannot show", function()
		for _, notifier in ipairs({ { send = "not a function" }, false }) do
			local modules = { ["platform.focus.application_notifier"] = notifier or nil }
			with_actions({ modules = modules, no_notifier = not notifier, installed = {} }, function(Actions, log)
				Actions.HANDLERS.speak_selection({ clipboard = { read_primary = function() return false end } })
				helpers.assert_eq(log.lines[#log.lines], "warn No notifier to show 'system_actions.speak_no_selection'.")
			end)
		end
	end)
end)

helpers.describe("system actions commands (system-handlers)", function()
	helpers.it("refuses an action it has no command for, naming it", function()
		with_actions({}, function(Actions)
			local ok, err = pcall(function() return (Actions.command_for("nothing_here", "label", false)) end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "system_actions: no command for 'nothing_here'")
			helpers.assert_contains(tostring(err), "test_system_action_handlers.lua")
		end)
	end)

	helpers.it("asks a question naming the action, with its two buttons", function()
		with_actions({}, function(Actions)
			local quote = require("core.process.adapters.shell_runner").quote
			local Titles = require("core.ui._generated.window_titles")
			local message = Fixture.text("dialog.confirm_action.message"):gsub("{1}", function() return "Empty 100%" end)
			local expected = require("core.ui.ui.native_dialog").command()
				.. " --question --no-markup --default-cancel --title="
				.. quote(Titles.compose(Fixture.text("dialog.confirm_action.title")))
				.. " --text=" .. quote(message)
				.. " --ok-label=" .. quote(Fixture.text("dialog.confirm_action.confirm"))
				.. " --cancel-label=" .. quote(Fixture.text("button.cancel")) .. " && { true; }"
			helpers.assert_eq(Actions.confirmed_command("Empty 100%", "true"), expected)
		end)
	end)

	helpers.it("groups a confirmed command behind what it read first", function()
		with_actions({}, function(Actions)
			local plain = Actions.command_for("empty_trash", "Trash", true)
			helpers.assert_eq(plain, Actions.confirmed_command("Trash", SystemCommands.fill(Actions.COMMANDS.empty_trash)))
			local targeted = Actions.command_for("minimize_window", "Minimize", true)
			local read = "{ " .. SystemCommands.fill(Actions.TARGETS.minimize_window) .. " && "
			helpers.assert_eq(targeted, read
				.. Actions.confirmed_command("Minimize", SystemCommands.fill(Actions.COMMANDS.minimize_window)) .. "; }")
		end)
	end)
end)
