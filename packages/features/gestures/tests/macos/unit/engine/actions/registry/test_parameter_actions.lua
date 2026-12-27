--- tests/unit/gestures/engine/actions/registry/test_parameter_actions.lua

--- ==============================================================================
--- MODULE: Actions that carry a value of the user
--- DESCRIPTION:
--- Typing a text, pressing a key, wrapping the selection, opening an
--- application, a file, a command, a shortcut, a workflow or a tray row. The
--- owner receives the binding's own value and the asking parent; a missing
--- value, a refused input or a missing owner does nothing and is reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local Registry = require("tests.support.gestures.registry_fixture")
local eq = helpers.assert_eq

local PARENTS = { [Registry.GESTURE] = "gestures", [Registry.KEYBOARD] = "shortcut_bindings" }
local COMMAND = '{"version":1,"command":"make","mode":"hidden","output":"copy"}'
local SHORTCUT = '{"version":1,"id":"01234567-89AB-CDEF-0123-456789ABCDEF","name":"Tidy","input":"none","output":"type"}'

-- Action -> its owner, the function it runs, a stored value, what the owner
-- receives first, and whether the parent and the longest text follow.
local VALUES = {
	run_command = { "gestures.engine.user_actions", "run_command", COMMAND,
		{ command = "make", mode = "hidden", output = "copy" }, parent = true, limit = true },
	open_path = { "gestures.engine.user_actions", "open_path", "/tmp/notes", { path = "/tmp/notes" }, parent = true },
	run_apple_shortcut = { "gestures.engine.apple_shortcut_action", "run", SHORTCUT,
		{ id = "01234567-89AB-CDEF-0123-456789ABCDEF", name = "Tidy", input = "none", output = "type" },
		parent = true, limit = true },
	run_workflow = { "shortcuts.engine.workflows", "run", "tidy_up", { id = "tidy_up" } },
	open_app = { "gestures.engine.system_actions", "open_app", "Notes", "Notes", parent = true },
}

--- @param stored table Action -> the value both bindings hold.
local function open_with(open, stored, options)
	local params = {}
	for action, value in pairs(stored) do
		for binding in pairs(PARENTS) do params[binding .. "__" .. action] = value end
	end
	options = options or {}
	options.state = { action_params = params }
	return open(options)
end

helpers.describe("actions run with a value of the user", function()
	Registry.it("give their owner the binding's value and the asking parent", function(open)
		for action, case in pairs(VALUES) do
			local world = open_with(open, { [action] = case[3] })
			local owner = Registry.install_owner(case[1], { case[2] })
			local limit = case.limit and world.actions.send_vocabulary().text_max_code_points or nil
			for binding, parent in pairs(PARENTS) do
				eq(world.run(action, binding), owner.answers[case[2]], action .. " gives its owner's answer")
				eq(#owner.calls, 1)
				local call = table.remove(owner.calls)
				eq(call[1], case[4], action)
				eq(call[2], case.parent and parent or nil, action .. " parent")
				eq(call[3], limit, action .. " longest text")
			end
			world.expect_quiet()
		end
	end)

	Registry.it("run nothing without a value, and name the action and the binding", function(open)
		for action, case in pairs(VALUES) do
			local world = open_with(open, {})
			local owner = Registry.install_owner(case[1], { case[2] })
			eq(world.run(action), false, action)
			eq(#owner.calls, 0, action)
			world.expect_line("warn", action, "'" .. Registry.GESTURE .. "'")
		end
	end)

	Registry.it("report the application owner that cannot open anything", function(open)
		local world = open_with(open, { open_app = "Notes" })
		Registry.expect_refusals(world, "open_app", "gestures.engine.system_actions", { answer = false })
	end)

	Registry.it("run a program through the registry's own launcher", function(open)
		local world, seen, answer = open(), {}, {}
		world.actions.run_program = function(binding) seen[#seen + 1] = binding; return answer end
		eq(world.run("run_program", "tap_4"), answer)
		eq(seen, { "tap_4" })
	end)
end)

helpers.describe("wrapping the selection", function()
	local TEXT = "shortcuts.engine.actions.text"

	Registry.it("wraps with the binding's pair under the asking parent", function(open)
		local world = open_with(open, { wrap_selection = "<|>" })
		local answer, seen = {}, {}
		package.loaded[TEXT].wrap_copied_selection = function(...) seen[#seen + 1] = { ... }; return answer end
		for binding, parent in pairs(PARENTS) do
			eq(world.run("wrap_selection", binding), answer)
			eq(table.remove(seen), { "<", ">", parent })
		end
	end)

	Registry.it("does nothing without a pair, or without the text owner", function(open)
		local world = open_with(open, { wrap_selection = "xyz" })
		eq(world.run("wrap_selection"), false)
		world.expect_line("warn", "wrap_selection", Registry.GESTURE, "'xyz'")
		world = open_with(open, { wrap_selection = "<|>" })
		package.loaded[TEXT] = { wrap_pair_list = function() return {} end }
		eq(world.run("wrap_selection"), false)
		world.expect_line("error", "wrap_copied_selection")
		-- The pairs are read through the owner, which then fails to load again.
		package.loaded[TEXT] = { wrap_pair_list = function()
			Registry.set_loader(TEXT, Registry.BROKEN[1].loader)
			return {}
		end }
		eq(world.run("wrap_selection"), false)
		world.expect_line("error", "wrap_copied_selection", "damaged")
	end)
end)

helpers.describe("typing and pressing the user's input", function()
	local INPUTS = {
		{ "send_text", "Bonjour", typed = { "Bonjour" } },
		{ "send_key", "Enter", keys = { ":return" } },
		{ "send_key", "É", typed = { "É" } },
		{ "send_shortcut", "primary+super+shift+a", keys = { "cmd+shift:a" } },
		{ "send_shortcut", "alt+F4", keys = { "alt:f4" } },
	}

	Registry.it("sends exactly what the binding holds", function(open)
		for _, case in ipairs(INPUTS) do
			local world = open_with(open, { [case[1]] = case[2] })
			eq(world.run(case[1]), true, case[2])
			eq({ world.take_keys(), world.calls.typed }, { case.keys or {}, case.typed or {} }, case[2])
			world.expect_quiet()
			world.calls.typed[1] = nil
			eq(world.actions.send_input_value(case[1], case[2]), true, "the same from a workflow step")
			eq({ world.take_keys(), world.calls.typed }, { case.keys or {}, case.typed or {} })
		end
	end)

	Registry.it("sends nothing without a valid value, and names the binding", function(open)
		for _, action in ipairs({ "send_text", "send_key", "send_shortcut" }) do
			local world = open_with(open, {})
			eq(world.run(action), false, action)
			world.expect_line("warn", action, "'" .. Registry.GESTURE .. "'")
			eq({ world.take_keys(), world.calls.typed }, { {}, {} })
		end
	end)

	Registry.it("says when the system refuses the input, without quoting the text", function(open)
		for _, refusal in ipairs({ function() return false end, function() error("tap lost", 0) end }) do
			for _, case in ipairs(INPUTS) do
				local world = open_with(open, { [case[1]] = case[2] }, { key_post_mode = "false" })
				package.loaded["platform.input.synthetic_input"].emit_key_strokes = refusal
				eq(world.run(case[1]), false, case[2])
				eq(#world.log.error, 1, case[2] .. " refused once")
				if case.typed then
					helpers.assert_contains(world.log.error[1], #case.typed[1] .. " byte")
					eq(world.log.error[1]:find(case.typed[1], 1, true), nil, "the user's text stays out of the log")
				end
			end
		end
	end)

	Registry.it("types a workflow's text, and nothing for no text", function(open)
		local world = open()
		eq(world.actions.type_text("a long text"), true)
		eq(world.calls.typed, { "a long text" })
		for _, value in ipairs({ "", 42, false }) do eq(world.actions.type_text(value), false) end
		eq(world.actions.type_text(nil), false)
		eq(#world.calls.typed, 1)
	end)
end)

helpers.describe("running a tray row", function()
	--- The tray's parts, each recognizable.
	local function open_tray(open, reference)
		local world = open_with(open, { menu_command = reference })
		local tray = { published = { "the tray" }, answer = {}, seen = {} }
		tray.manifest = {
			resolve_menu_ref = function(value) return value == "debug_menu/open_logs" and { "row" } or nil end,
			row_ref = function() end,
		}
		package.loaded["menu.engine.manifest_menu"] = tray.manifest
		package.loaded["menu.ui.init"] = { published_tree = function() return tray.published end }
		package.loaded["menu.engine.item_ref"] = {
			execute = function(ref, ports) tray.seen[#tray.seen + 1] = ref; tray.ports = ports; return tray.answer end,
			picker_tree = function(tree, tag_of, resolve)
				return { tree or "no tray", tag_of == tray.manifest.row_ref, resolve == tray.manifest.resolve_menu_ref }
			end,
			flatten = function(tree) return { rows_of = tree } end,
		}
		return world, tray
	end

	Registry.it("runs the row the binding names", function(open)
		local world, tray = open_tray(open, "debug_menu/open_logs")
		eq(world.run("menu_command"), tray.answer)
		eq(tray.seen, { "debug_menu/open_logs" })
		world.expect_quiet()
	end)

	Registry.it("runs nothing without a row, and names the binding", function(open)
		local world, tray = open_tray(open, "debug_menu/unknown")
		eq(world.run("menu_command"), false)
		eq(tray.seen, {})
		world.expect_line("warn", "menu_command", "'" .. Registry.GESTURE .. "'")
	end)

	Registry.it("reads the published tray and reports a refusal to the user", function(open)
		local world, tray = open_tray(open)
		eq(world.actions.run_menu_command("any/row"), tray.answer)
		local ports = tray.ports
		eq({ ports.resolve == tray.manifest.resolve_menu_ref, ports.tag_of == tray.manifest.row_ref }, { true, true })
		eq(ports.tree(), tray.published)
		eq(ports.translate("menu.key"), "menu.key")
		eq({ ports.logger == world.logger, ports.log }, { true, "gestures.actions" })
		local notices = {}
		package.loaded["core.ui.engine.notifications"].notify = function(text, title, level)
			notices[#notices + 1] = { text, title or "no title", level }
			return true
		end
		eq(ports.notify("the row is gray"), true)
		eq(notices, { { "the row is gray", "no title", "warning" } })
	end)

	Registry.it("lists the tray's rows, or none before the tray exists", function(open)
		local world, tray = open_tray(open)
		eq(world.actions.menu_item_rows(), { rows_of = { tray.published, true, true } })
		world.actions.run_menu_command("any/row")
		package.loaded["menu.ui.init"] = {}
		eq(tray.ports.tree(), nil)
		eq(world.actions.menu_item_rows().rows_of[1], "no tray")
	end)
end)
