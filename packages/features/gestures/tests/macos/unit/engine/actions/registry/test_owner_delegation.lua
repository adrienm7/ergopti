--- tests/unit/gestures/engine/actions/registry/test_owner_delegation.lua

--- ==============================================================================
--- MODULE: Which owner each action runs, for which parent, and its refusals
--- DESCRIPTION:
--- Actions the registry only forwards: the text, mouse, application, system,
--- session and speech owners. Each must run its own function once, under the
--- feature that dispatched it, give back that function's answer, and say so
--- when the owner cannot serve it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Registry = require("tests.support.gestures.registry_fixture")
local eq = helpers.assert_eq

local PARENTS = { [Registry.GESTURE] = "gestures", [Registry.KEYBOARD] = "shortcut_bindings" }

-- Owner module -> action -> the function it runs with the parent first.
local OWNED = {
	["shortcuts.engine.actions.text"] = {
		select_line = "select_line", select_word = "select_word", paste_plain = "paste_as_plain_text",
		uppercase_selection = "toggle_uppercase", titlecase_selection = "toggle_titlecase",
		selection_uppercase = "selection_uppercase", selection_lowercase = "selection_lowercase",
		selection_titlecase = "selection_titlecase", surround_parens = "surround_with_parens",
	},
	["shortcuts.engine.actions.system_mouse"] = {
		open_emoji_picker = "open_emoji_picker", display_mirror_toggle = "toggle_display_mirror",
	},
	["shortcuts.engine.actions.system"] = { screen_capture_instant = "capture_frontmost_window" },
	["shortcuts.engine.actions.apps"] = {
		open_downloads = "open_downloads", open_file_manager = "open_finder",
		open_system_settings = "open_settings", copy_selected_path = "copy_or_open_path",
	},
	["shortcuts.engine.actions.system_pixel"] = { pick_color = "copy_pixel_color" },
	["gestures.engine.system_actions"] = {
		minimize_all = "minimize_all", quit_frontmost_app = "quit_frontmost_app",
		clear_clipboard = "clear_clipboard", center_mouse = "center_mouse",
		mic_mute_toggle = "mic_mute_toggle", sleep_displays = "sleep_displays",
		toggle_dark_mode = "toggle_dark_mode", eject_all_disks = "eject_all_disks",
		make_executable_selection = "make_executable_selection", open_terminal_here = "open_terminal_here",
		new_text_file_here = "new_text_file_here",
	},
	["gestures.engine.session_actions"] = {
		sleep_computer = "sleep_computer", open_task_manager = "open_task_manager", wifi_toggle = "wifi_toggle",
	},
	["gestures.engine.speech_actions"] = {
		speak_selection = "speak_selection", hidden_files_toggle = "hidden_files_toggle", dictation = "dictation",
	},
}

-- The same, for the actions the user confirms first.
local CONFIRMED = {
	["gestures.engine.system_actions"] = { "force_quit_frontmost", "empty_trash", "remove_quarantine_selection" },
	["gestures.engine.session_actions"] = { "log_out", "restart_computer", "shut_down" },
}

--- Runs an action under both parents and checks the one call each time.
--- @param world table
--- @param owner table Recorder.
--- @param action string
--- @param method string
--- @param arguments function fn(parent) -> the expected arguments.
local function expect_delegation(world, owner, action, method, arguments)
	for binding, parent in pairs(PARENTS) do
		eq(world.run(action, binding), owner.answers[method], action .. " gives its owner's answer")
		eq(#owner.calls, 1, action .. " runs once")
		local call = table.remove(owner.calls)
		local expected = arguments(parent)
		eq(call.method, method, action)
		for index = 1, math.max(call.n, expected.n or #expected) do
			eq(call[index], expected[index], action .. " argument " .. index)
		end
	end
end

local function only_parent(parent) return { parent } end

helpers.describe("actions of a parent-scoped owner", function()
	for module_name, actions in pairs(OWNED) do
		Registry.it("run their own function of " .. module_name, function(open)
			local world = open()
			local methods = {}
			for _, method in pairs(actions) do methods[#methods + 1] = method end
			local owner = Registry.install_owner(module_name, methods)
			for action, method in pairs(actions) do
				expect_delegation(world, owner, action, method, only_parent)
			end
			world.expect_quiet()
		end)

		Registry.it("refuse and say so without " .. module_name, function(open)
			local world = open()
			for action, method in pairs(actions) do
				Registry.expect_refusals(world, action, module_name,
					{ answer = false, words = { module_name .. "." .. method } })
			end
		end)
	end

	Registry.it("receive the application the user confirmed for", function(open)
		local world = open()
		local asked = 0
		package.loaded["gestures.engine.action_confirm"] = {
			ask = function(_, run) asked = asked + 1; run("the front application") end,
		}
		for module_name, actions in pairs(CONFIRMED) do
			local owner = Registry.install_owner(module_name, actions)
			for _, action in ipairs(actions) do
				expect_delegation(world, owner, action, action, function(parent)
					return { parent, "the front application" }
				end)
			end
		end
		eq(asked, 12, "each of the six asks at every run")
	end)
end)

helpers.describe("pointer actions of the shortcut layer", function()
	local MOUSE = "shortcuts.engine.actions.system_mouse"
	local ARGUMENTS = {
		teleport_mouse = only_parent,
		lock_screen = only_parent,
		spotlight_mouse = function(parent) return { nil, parent, n = 2 } end,
	}

	Registry.it("run under the asking parent, and answer nothing done without their owner", function(open)
		local world = open()
		for action, arguments in pairs(ARGUMENTS) do
			local owner = Registry.install_owner(MOUSE, { action })
			expect_delegation(world, owner, action, action, arguments)
			Registry.expect_refusals(world, action, MOUSE,
				{ answer = false, silent = true, skip = "is not a module" })
		end
	end)

	Registry.it("switch CapsLock when the system owner can", function(open)
		local world = open()
		local owner = Registry.install_owner("shortcuts.engine.actions.system", { "toggle_capslock" })
		world.run("toggle_capslock")
		eq(#owner.calls, 1)
		Registry.expect_refusals(world, "toggle_capslock", "shortcuts.engine.actions.system",
			{ silent = true, skip = "is not a module" })
	end)

	Registry.it("click and scroll through the pointer owner, which can tell the hotstrings", function(open)
		local world = open()
		local owner = Registry.install_owner("gestures.engine.pointer_actions", { "run" })
		local expander = Registry.install_owner("hotstrings.engine.expander", { "note_click" })
		for _, action in ipairs({ "left_click", "middle_click", "right_click", "double_click",
			"scroll_up", "scroll_down", "scroll_left", "scroll_right" }) do
			eq(world.run(action), owner.answers.run, action)
			local call = table.remove(owner.calls)
			eq({ call.n, call[1] }, { 2, action })
			call[2].note_click()
			eq(#expander.calls, 1, "the click moves the caret the hotstrings follow")
			expander.calls[1] = nil
		end
	end)
end)

helpers.describe("held clicks and the dictionary", function()
	Registry.it("pass the parent and the binding that holds the click", function(open)
		local world = open()
		local click = package.loaded["gestures.engine.actions_click"]
		for _, side in ipairs({ "left", "right" }) do
			local method, seen, answer = "toggle_" .. side .. "_click", {}, {}
			click[method] = function(...) seen[#seen + 1] = { ... }; return answer end
			for binding, parent in pairs(PARENTS) do
				eq(world.run(side .. "_click_toggle", binding), answer)
				eq(table.remove(seen), { parent, binding })
			end
			eq(world.actions[method]("tap_4"), answer)
			eq(seen, { { "gestures", "tap_4" } })
		end
	end)

	Registry.it("tell whether the right click is held", function(open)
		local world = open()
		eq(world.actions.is_right_click_held(), true, "the click owner's own answer")
	end)

	Registry.it("look the word up under the asking parent", function(open)
		for binding, parent in pairs(PARENTS) do
			local world = open()
			eq(world.run("lookup", binding), true)
			eq(world.calls.after[1].parent, parent)
		end
	end)
end)

helpers.describe("application and window switches", function()
	local SWITCHES = {
		app_previous = { "previous_app", "all_screens", "previous application" },
		app_previous_screen = { "previous_app", "this_screen", "previous application" },
		cmd_shift_tab = { "least_recent_app", nil, "least recent application" },
		win_app_prev = { "app_window", -1, "application window" },
		win_app_next = { "app_window", 1, "application window" },
	}

	Registry.it("run outside the callback, on the screen or in the direction named", function(open)
		local world = open()
		local owner = Registry.install_owner("gestures.engine.app_switch",
			{ "previous_app", "least_recent_app", "app_window" })
		for action, expected in pairs(SWITCHES) do
			for binding, parent in pairs(PARENTS) do
				eq(world.run(action, binding), true, action)
				eq(#owner.calls, 0, "listing the windows must not hold the callback")
				local entry = table.remove(world.calls.after)
				eq({ entry.label, entry.parent, entry.delay }, { expected[3], parent, 0 })
				eq(entry.callback(), owner.answers[expected[1]])
				local call = table.remove(owner.calls)
				eq({ call.method, call[1] }, { expected[1], expected[2] })
			end
		end
	end)

	Registry.it("answer nothing done when they cannot be scheduled", function(open)
		local world = open({ prepare_mode = "nil" })
		for action in pairs(SWITCHES) do eq(world.run(action), false, action) end
	end)
end)
