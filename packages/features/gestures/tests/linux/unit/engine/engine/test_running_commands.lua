--- tests/unit/gestures/engine/engine/test_running_commands.lua

--- ==============================================================================
--- MODULE: Actions That Run a Stored Value or a Command of Their Own
--- DESCRIPTION:
--- A parameterized action receives exactly the value its binding stores, and a
--- binding with no usable value is told in the log and runs nothing. A handler
--- the daemon owns, an application, a page or a search run once, with the
--- value quoted for the shell.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local BINDING = "tap_3"

local VALUES = {
	run_command = '{"version":1,"command":"echo hi","mode":"hidden","output":"none"}',
	run_workflow = "morning",
	open_path = "/tmp/report.pdf",
	open_url = "https://example.com/page",
	open_app = "org.example.Editor",
	search_web = "https://search.example/?q=%s",
}

--- Runs a case with every collaborator of the parameterized actions recorded.
--- @param options table World options.
--- @param body function(world, calls)
local function with_actions(options, body)
	local calls = {}
	local function record(name, result)
		return function(...)
			calls[#calls + 1] = { name = name, args = { ... } }
			return result
		end
	end
	options.modules = options.modules or {}
	options.modules["gestures.engine.user_actions"] = {
		run_command = record("command", true), open_path = record("path", true),
		set_paused = function() return true end, stop = function() return true end,
		when_settled = function(callback) callback(); return true end,
	}
	options.late = options.late or {}
	local late = options.late
	late["shortcuts.engine.manager"] = late["shortcuts.engine.manager"]
		or { send_vocabulary = function() return { text_max_code_points = 77 } end }
	late["shortcuts.engine.workflows"] = { run = record("workflow", "ran") }
	late["shortcuts.engine.chatgpt"] = { open = record("chatgpt", true) }
	late["shortcuts.engine.actions.ocr_capture"] = { run = record("ocr", true) }
	late["shortcuts.engine.open_selection"] = late["shortcuts.engine.open_selection"]
		or { copy_selected_path = record("copy", true) }
	late["menu.ui.command"] = { run = record("menu", true) }
	late["menu.engine.manifest_menu"] = { resolve_menu_ref = function(ref) return ref == "about.open" and {} or nil end }
	late["clipboard.adapters.clipboard"] = late["clipboard.adapters.clipboard"]
		or { read_primary = function() return true, "two words  \n" end }
	World.run(options, function(world) body(world, calls) end)
end

--- Stores the sample value of an action on the test binding.
local function store(world, action)
	helpers.assert_true(world.M.set_action_parameter(BINDING, action, VALUES[action]),
		"the fixture value of " .. action .. " must be valid")
end

helpers.describe("running: the user's own commands, paths and workflows", function()
	helpers.it("runs the stored command once, under the send-input bound", function()
		with_actions({}, function(world, calls)
			store(world, "run_command")
			world.M.execute_action("run_command", BINDING)
			helpers.assert_eq(#calls, 1)
			helpers.assert_eq(calls[1].name, "command")
			helpers.assert_eq(calls[1].args[1].command, "echo hi")
			helpers.assert_eq(calls[1].args[2], 77)
			World.assert_quiet(world)
		end)
	end)

	helpers.it("runs the stored workflow and opens the stored path", function()
		with_actions({}, function(world, calls)
			store(world, "run_workflow")
			world.M.execute_action("run_workflow", BINDING)
			helpers.assert_eq(calls[1].name, "workflow")
			helpers.assert_eq(calls[1].args[1].id, "morning")
			store(world, "open_path")
			world.M.execute_action("open_path", BINDING)
			helpers.assert_eq(calls[2].name, "path")
			helpers.assert_eq(calls[2].args[1].path, "/tmp/report.pdf")
		end)
	end)

	for _, case in ipairs({
		{ "run_command", "run_command ignored for binding 'tap_3': no valid command is stored." },
		{ "run_workflow", "run_workflow ignored for binding 'tap_3': no valid workflow is stored." },
		{ "open_path", "open_path ignored for binding 'tap_3': no valid path is stored." },
		{ "open_app", "open_app ignored for binding 'tap_3': no valid application is stored." },
		{ "menu_command", "menu_command ignored for binding 'tap_3': no valid menu item is stored." },
	}) do
		helpers.it("says why " .. case[1] .. " does nothing without a stored value", function()
			with_actions({}, function(world, calls)
				world.M.execute_action(case[1], BINDING)
				helpers.assert_eq(#calls, 0)
				helpers.assert_eq(#world.executed, 0)
				helpers.assert_eq(World.count(world, "warn", case[2]), 1)
			end)
		end)
	end

	helpers.it("runs the menu row the binding names", function()
		with_actions({}, function(world, calls)
			helpers.assert_true(world.M.set_action_parameter(BINDING, "menu_command", "about.open"))
			world.M.execute_action("menu_command", BINDING)
			helpers.assert_eq(calls[1].name, "menu")
			helpers.assert_eq(calls[1].args[1], "about.open")
		end)
	end)

	helpers.it("delegates ChatGPT, OCR and the selected path", function()
		with_actions({}, function(world, calls)
			world.M.execute_action("open_chatgpt", BINDING)
			world.M.execute_action("ocr_screenshot", BINDING)
			world.M.execute_action("copy_selected_path", BINDING)
			helpers.assert_eq({ calls[1].name, calls[2].name, calls[3].name }, { "chatgpt", "ocr", "copy" })
			local read = calls[3].args[1]
			helpers.assert_eq(read(), "two words", "the selection is handed without trailing blanks")
		end)
	end)

	helpers.it("answers an empty selection when the clipboard cannot be read", function()
		for _, read in ipairs({ function() return false, "x" end, function() return true, 12 end,
			function() error("no display") end }) do
			with_actions({ late = { ["clipboard.adapters.clipboard"] = { read_primary = read } } },
				function(world, calls)
					world.M.execute_action("copy_selected_path", BINDING)
					helpers.assert_eq(calls[1].args[1](), "")
				end)
		end
	end)
end)

helpers.describe("running: pages, applications and searches", function()
	helpers.it("opens the stored page and application in the background", function()
		with_actions({}, function(world)
			store(world, "open_url")
			world.M.execute_action("open_url", BINDING)
			helpers.assert_eq(world.executed[1], "/usr/bin/xdg-open 'https://example.com/page' 2>/dev/null &")
			store(world, "open_app")
			world.M.execute_action("open_app", BINDING)
			helpers.assert_eq(world.executed[2], "/usr/bin/gtk-launch -- 'org.example.Editor' 2>/dev/null &")
			helpers.assert_eq(World.count(world, "info", "Opening the application 'org.example.Editor'."), 1)
			helpers.assert_eq(World.count(world, "error", ""), 0, "a shell answering 0 started it")
		end)
	end)

	helpers.it("opens nothing for an unbound page", function()
		with_actions({}, function(world)
			world.M.execute_action("open_url", BINDING)
			world.M.execute_action("search_web", BINDING)
			helpers.assert_eq(#world.executed, 0)
		end)
	end)

	helpers.it("searches the selection, percent-encoded in the stored template", function()
		with_actions({}, function(world)
			store(world, "search_web")
			world.M.execute_action("search_web", BINDING)
			helpers.assert_eq(world.executed[1],
				"/usr/bin/xdg-open 'https://search.example/?q=two%20words' 2>/dev/null &")
		end)
	end)

	helpers.it("warns when there is nothing to search for", function()
		with_actions({ late = { ["clipboard.adapters.clipboard"] = { read_primary = function() return true, " \n" end } } },
			function(world)
				store(world, "search_web")
				world.M.execute_action("search_web", BINDING)
				helpers.assert_eq(#world.executed, 0)
				helpers.assert_eq(World.count(world, "warn", "no primary selection to search for"), 1)
			end)
	end)

	helpers.it("logs a shell that refuses to start the command", function()
		for _, result in ipairs({ 1, 256, false }) do
			with_actions({}, function(world)
				store(world, "open_url")
				world.execute_result = result
				world.M.execute_action("open_url", BINDING)
				helpers.assert_eq(World.count(world, "error", "The shell refused to start a background action command ("
					.. tostring(result) .. ")."), 1)
			end)
		end
		with_actions({}, function(world)
			store(world, "open_url")
			world.execute_result = true
			world.M.execute_action("open_url", BINDING)
			helpers.assert_eq(World.count(world, "error", "The shell refused"), 0, "Lua 5.4 answers true")
		end)
	end)
end)

helpers.describe("running: actions the daemon owns", function()
	helpers.it("hands a parameterized handler the value of its binding", function()
		local got = {}
		with_actions({ init = { action_handlers = {
			open_url = function(binding, value) got[#got + 1] = { binding, value } end } } }, function(world)
			store(world, "open_url")
			world.M.execute_action("open_url", BINDING)
			helpers.assert_eq(got, { { BINDING, VALUES.open_url } })
			helpers.assert_eq(#world.executed, 0, "the daemon's handler replaces the built-in opener")
		end)
	end)

	helpers.it("does not call a handler whose parameter is missing", function()
		local ran = 0
		with_actions({ init = { action_handlers = { open_url = function() ran = ran + 1 end } } }, function(world)
			world.M.execute_action("open_url", BINDING)
			helpers.assert_eq(ran, 0)
			helpers.assert_eq(World.count(world, "warn",
				"'open_url' ignored for binding 'tap_3': its parameter is missing or invalid."), 1)
		end)
	end)

	helpers.it("runs a plain handler and logs one that raises", function()
		local got = {}
		with_actions({ init = { action_handlers = {
			script_reload = function(binding, value) got[#got + 1] = { binding, value } end,
			script_quit = function() error("no daemon", 0) end } } }, function(world)
			world.M.execute_action("script_reload", BINDING)
			helpers.assert_eq(got, { { BINDING } })
			World.assert_quiet(world)
			helpers.assert_true(world.M.execute_action("script_quit", BINDING))
			helpers.assert_eq(World.count(world, "error", "Action 'script_quit' failed: no daemon."), 1)
		end)
	end)

	helpers.it("warns about an action nothing here answers", function()
		World.run({}, function(world)
			helpers.assert_true(world.M.execute_action("no_such_action"))
			helpers.assert_eq(World.count(world, "warn", "Unknown action: no_such_action"), 1)
		end)
	end)

	helpers.it("runs nothing for an absent, empty or none action", function()
		World.run({}, function(world)
			for _, name in ipairs({ "", "none" }) do
				helpers.assert_eq(world.M.execute_action(name, BINDING), false, "name '" .. name .. "'")
			end
			helpers.assert_eq(world.M.execute_action(nil, BINDING), false)
			helpers.assert_eq(world.M.execute_action(12, BINDING), false)
			helpers.assert_eq(#world.executed + #world.background + #world.pressed, 0)
			helpers.assert_eq(World.count(world, "warn", "") + World.count(world, "error", ""), 0)
		end)
	end)
end)
