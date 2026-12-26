--- tests/unit/core/ui/editors/test_user_workflows_window.lua

--- ==============================================================================
--- MODULE: User Workflows Window (Linux)
--- DESCRIPTION:
--- What the workflow editor's window gives its page: the actions this computer
--- runs, the tray's rows, the file dialogs, the value of an action, and the
--- close. A message of a window already replaced changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Window = require("tests.unit.core.ui.editors.user_workflows_window")

local ROWS = { { value = "debug_menu/open_logs", label = "Open logs", type = "command" } }

--- Runs a case in a window whose page is ready.
local function with_ready_window(run, modules)
	modules = modules or {}
	modules["menu.ui.command"] = { rows = function() return ROWS end }
	Window.with_window(function(bridge, window)
		helpers.assert_true(bridge.open(window.state))
		helpers.assert_eq(window.post('{"action":"ready"}'), nil)
		run(bridge, window)
	end, modules)
end

helpers.describe("workflow editor window: its page (Linux)", function()
	helpers.it("answers to the bridge its page posts to", function()
		Window.with_window(function(bridge)
			helpers.assert_eq(bridge.bridge_name, require("core.ui.ui.webkit_host").APP_BRIDGES.user_workflows)
		end)
	end)

	helpers.it("shows the actions that run here, with their labels and the value each takes", function()
		with_ready_window(function(_, window)
			helpers.assert_eq(window.shown, { "user_workflows" })
			helpers.assert_eq(window.scripts[1].app, "user_workflows")
			local first = window.received("initData")[1]
			helpers.assert_eq(first.actions, { { id = "select_all", label = "<sg_actions.select_all>" },
				{ id = "open_url", label = "<sg_actions.open_url>", parameter = "address" } })
			helpers.assert_eq(window.asked_daemon, nil)
			helpers.assert_eq(first.menu_items, ROWS)
			helpers.assert_eq(first.strings["workflows.editor.save"], "<workflows.editor.save>")
		end)
	end)

	helpers.it("reads the workflows again when the page loads again", function()
		with_ready_window(function(_, window)
			window.world.files[Window.FILE] = Window.document("elsewhere")
			window.post('{"action":"ready"}')
			helpers.assert_eq(window.received("initData")[2].doc.workflows[1].id, "elsewhere")
		end)
	end)

	helpers.it("keeps one host between two messages, and takes a new one for a page loaded again", function()
		Window.with_window(function(bridge, window)
			local built, owner = 0, window.owner
			window.workflows.owner = function()
				built = built + 1
				return owner
			end
			bridge.open(window.state)
			for _, action in ipairs({ "ready", "stop", "stop" }) do window.post('{"action":"' .. action .. '"}') end
			helpers.assert_eq(built, 1)
			window.post('{"action":"ready"}')
			helpers.assert_eq(built, 2)
		end, { ["menu.ui.command"] = { rows = function() return ROWS end } })
	end)

	helpers.it("logs a payload it cannot encode, and pushes nothing", function()
		with_ready_window(function(_, window)
			local pushes = #window.scripts
			window.state.gestures.get_action_names = function() return { "select_all" } end
			window.state.i18n.get = function() return function() end end
			window.post('{"action":"ready"}')
			helpers.assert_eq(#window.scripts, pushes)
			helpers.assert_true(window.has_logged(
				"error bridge.hsWorkflows Could not encode the initData workflow-editor payload."))
		end)
	end)

	helpers.it("hides the window when the page asks to close", function()
		with_ready_window(function(_, window)
			window.post('{"action":"close"}')
			helpers.assert_eq(window.hidden, { "user_workflows" })
		end)
	end)
end)

helpers.describe("workflow editor window: a page already replaced (Linux)", function()
	local SAVE = '{"action":"save","doc":' .. Window.document("late") .. "}"

	helpers.it("saves nothing for a page of another epoch", function()
		with_ready_window(function(_, window)
			window.post(SAVE, window.epoch + 1)
			helpers.assert_eq(window.asked_epoch_of, "user_workflows")
			helpers.assert_eq(window.world.files[Window.FILE], nil)
			helpers.assert_true(window.has_logged("info bridge.hsWorkflows A message of a closed workflow editor page was ignored."))
			window.post(SAVE)
			helpers.assert_eq(window.world.files[Window.FILE] ~= nil, true, "the open page still saves")
		end)
	end)

	helpers.it("saves nothing when the open page cannot be told", function()
		with_ready_window(function(_, window)
			local epoch = window.epoch
			window.state.webview_manager.current_epoch = function() error("no window table") end
			window.post(SAVE, epoch)
			window.post('{"action":"ready"}', "no window table")
			helpers.assert_eq(window.world.files[Window.FILE], nil)
			helpers.assert_eq(#window.received("initData"), 1)
		end)
	end)

	for name, context in pairs({ ["no context"] = false, ["a context without an epoch"] = { app_name = "user_workflows" } }) do
		helpers.it("handles a message routed with " .. name, function()
			with_ready_window(function(bridge, window)
				bridge.on_message(Json.decode_lossless(SAVE), window.state, context or nil)
				helpers.assert_true(window.world.files[Window.FILE] ~= nil)
			end)
		end)
	end

	helpers.it("handles a message under a manager that keeps no epoch", function()
		with_ready_window(function(_, window)
			window.state.webview_manager.current_epoch = nil
			window.post(SAVE, 1)
			helpers.assert_true(window.world.files[Window.FILE] ~= nil)
		end)
	end)
end)

helpers.describe("workflow editor window: files (Linux)", function()
	--- The dialog command the case opened.
	local function opened(window)
		helpers.assert_eq(#window.commands, 1)
		return window.commands[1]
	end
	local home = require("settings.engine.paths").home()

	helpers.it("exports to the file the user names", function()
		with_ready_window(function(_, window)
			window.picked = "/out/mine.json"
			window.post('{"action":"export","doc":' .. Window.document("mine") .. "}")
			local command = opened(window)
			for _, part in ipairs({ " --save ", "<workflows.editor.export>", "--file-filter='*.json'",
				"--filename='" .. home .. "/workflows.json'" }) do helpers.assert_contains(command, part) end
			helpers.assert_eq(command:find("--directory", 1, true), nil)
			helpers.assert_contains(window.disk["/out/mine.json"], '"id":"mine"')
			helpers.assert_eq(window.received("onSaved"), {})
		end)
	end)

	helpers.it("tells the page when the export could not be written", function()
		with_ready_window(function(_, window)
			window.picked, window.disk_full = "/out/mine.json", true
			window.post('{"action":"export","doc":' .. Window.document("mine") .. "}")
			helpers.assert_eq(window.received("onSaved")[1].ok, false)
		end)
	end)

	helpers.it("imports the JSON file the user picks", function()
		with_ready_window(function(_, window)
			window.picked = "/in/theirs.json"
			window.disk["/in/theirs.json"] = Window.document("theirs")
			window.post('{"action":"import"}')
			local command = opened(window)
			for _, part in ipairs({ "<workflows.editor.import>", "--file-filter='*.json'", "--filename='" .. home .. "/'" }) do
				helpers.assert_contains(command, part)
			end
			helpers.assert_eq(command:find("--save", 1, true), nil)
			helpers.assert_eq(window.received("onImported")[1].workflows[1].id, "theirs")
		end)
	end)

	helpers.it("refuses a file it could not read whole", function()
		with_ready_window(function(_, window)
			window.picked, window.unreadable = "/in/theirs.json", "/in/theirs.json"
			window.disk["/in/theirs.json"] = Window.document("partial")
			window.post('{"action":"import"}')
			helpers.assert_eq(window.received("onImported")[1].ok, false)
		end)
	end)

	helpers.it("picks a PNG for an image, in a dialog named after it", function()
		with_ready_window(function(_, window)
			window.picked = "/in/Send.png"
			window.disk["/in/Send.png"] = "\137PNG\r\n\26\nrest"
			window.post('{"action":"pick_image"}')
			local command = opened(window)
			helpers.assert_contains(command, "--file-filter='*.png'")
			helpers.assert_eq(command:find("--save", 1, true), nil)
			helpers.assert_contains(command, "<workflows.editor.add_image>")
			helpers.assert_eq(window.received("onImagePicked")[1].name, "Send")
		end)
	end)
end)

helpers.describe("workflow editor window: canceled file dialogs (Linux)", function()
	for action, reply in pairs({ import = "onImported", pick_image = "onImagePicked" }) do
		helpers.it("changes nothing when the user cancels the dialog of " .. action, function()
			with_ready_window(function(_, window)
				window.post('{"action":"' .. action .. '"}')
				helpers.assert_eq(#window.commands, 1)
				helpers.assert_eq(window.received(reply), {})
				helpers.assert_true(window.has_logged(
					"info bridge.hsWorkflows No workflow file chosen: path selection was canceled or refused."))
			end)
		end)
	end

	helpers.it("logs no cancellation for a file that was chosen", function()
		with_ready_window(function(_, window)
			window.picked = "/in/absent.json"
			window.post('{"action":"import"}')
			helpers.assert_eq(window.has_logged("No workflow file chosen"), false)
		end)
	end)
end)

helpers.describe("workflow editor window: the value of an action (Linux)", function()
	helpers.it("asks with the binding's prompt and hands the value to the page", function()
		local show_error, asked = function() end, nil
		with_ready_window(function(_, window)
			window.post('{"action":"pick_parameter","target":"open_url","value":"https://old.invalid"}')
			helpers.assert_true(asked[1] == window.state.gestures)
			helpers.assert_eq({ asked[2], asked[3] }, { "open_url", "https://old.invalid" })
			helpers.assert_true(asked[4] == show_error)
			helpers.assert_eq(window.received("onParameterPicked"), {})
			asked[5]("https://new.invalid")
			helpers.assert_eq(window.received("onParameterPicked"), { { target = "open_url", value = "https://new.invalid" } })
		end, {
			["shortcuts.ui.user_action_editor"] = { ask_step = function(...) asked = { ... } end },
			["menu.ui.builder.dialogs"] = { show_error = show_error },
		})
	end)
end)

helpers.describe("workflow editor window: the daemon's own services (Linux)", function()
	helpers.it("uses the daemon's modules when nothing is handed to it", function()
		local probe = {}
		local shell = { quote = function(value) return value end, exec_checked = function() return true, "/in/theirs.json" end }
		local modules = {
			["core.ui.ui.webview_manager"] = {
				current_epoch = function() return 1 end, hide = function() return true end,
				show = function() probe.shown = true return true end,
				eval_js = function(_, script) probe.script = script return true end,
			},
			["gestures.engine.manager"] = {
				get_action_names = function() return { "from_the_daemon" } end, is_runnable = function() return true end,
				get_action_parameter_spec = function() return nil end,
			},
			["core.process.adapters.shell_runner"] = shell,
			["core.fs.adapters.file_system"] = { read_with_status = function() return Window.document("theirs"), "ok" end },
			["core.ui.ui.modal"] = { run = function(run) return run() end },
			["menu.ui.command"] = { rows = function() return ROWS end },
		}
		Window.with_window(function(bridge, window)
			helpers.assert_true(bridge.open())
			helpers.assert_eq(probe.shown, true)
			for _, state in ipairs({ "a text", { gestures = "a text" } }) do
				probe.script = nil
				bridge.on_message({ action = "ready" }, state, { epoch = 1 })
				helpers.assert_contains(probe.script, '"id":"from_the_daemon"')
			end
			bridge.on_message({ action = "import" }, nil, { epoch = 1 })
			helpers.assert_contains(probe.script, "window.onImported({\"ok\":true")
			helpers.assert_eq(window.asked_daemon, true)
		end, modules)
	end)
end)
