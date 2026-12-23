--- tests/unit/shortcuts/test_workflows_linux.lua

--- ==============================================================================
--- MODULE: User Workflows (Linux)
--- DESCRIPTION:
--- Runs the Linux workflow owner against recording OS services: the
--- run_workflow action of the gesture executor reaches the stored workflow,
--- keys go through the uinput send_shortcut handler, a shell step runs under
--- env with its variables as argv and an imported one waits for approval, the pointer steps refuse under Wayland,
--- Escape and the script pause stop a run, and the binding editor offers the
--- workflows by name or says there are none.
---
--- ROOT CAUSE ENCODED:
--- The run_workflow action had no Linux owner: nothing read workflows.json,
--- ran a step, or stopped a run on Escape.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local CONFIG = {}

--- Fresh owner over recording services.
--- @param session string|nil XDG_SESSION_TYPE.
--- @param gestures table|nil The gesture executor, a recording one by default.
--- @return table Workflows, table world
local function fixture(session, gestures)
	package.loaded["shortcuts.engine.workflows"] = nil
	local Workflows = require("shortcuts.engine.workflows")
	local world = { runs = {}, sent = {}, typed = {}, notices = {}, timers = {}, files = CONFIG, menu = {} }
	Workflows.init({
		shell = { run_async = function(program, args, options, callback)
			world.runs[#world.runs + 1] = { program = program, args = args, options = options }
			callback({ ok = true, stdout = "hello\n" })
			return { cancel = function() world.cancelled = true end }
		end },
		timer = {
			after = function(sec, fn)
				local timer = { sec = sec, fn = fn, live = true }
				world.timers[#world.timers + 1] = timer
				return timer
			end,
			cancel = function(timer) timer.live = false end,
		},
		file_system = {
			read_with_status = function(path)
				if world.files[path] == nil then return nil, "absent" end
				return world.files[path], "ok"
			end,
			write = function(path, text) world.files[path] = text; return true end,
		},
		settings_paths = {
			config = function(name) return "/tmp/ergopti-workflows-test/" .. name end,
			cache = function(name) return "/tmp/ergopti-cache/" .. name end,
		},
		shortcuts = {
			send_vocabulary = function() return require("shortcuts.engine.manager").send_vocabulary() end,
			action_handlers = function()
				return { send_shortcut = function(_, combo) world.sent[#world.sent + 1] = combo; return true end }
			end,
			insert_text = function(text) world.typed[#world.typed + 1] = text; return true end,
		},
		gestures = function() return gestures or { is_runnable = function() return true end,
			get_action_parameter_spec = function() return nil end, execute_action = function() return true end,
			region_screenshot_command = function(path) return "draw > " .. path end } end,
		menu_command = function() return { run = function(reference)
			world.menu[#world.menu + 1] = reference
			return reference ~= "debug_menu/open_logs"
		end } end,
		clipboard = { read_checked = function() return true, "clip" end, write = function() return true end },
		notifier = { send = function(text) world.notices[#world.notices + 1] = text; return true end },
		window_info = { getFocused = function() return { appId = "org.mozilla.firefox" } end },
		i18n = { get = function(key) return key end },
		session_type = function() return session or "x11" end,
		rename = function(from, to) world.files[to] = world.files[from]; world.files[from] = nil; return true end,
		vision = function() return {
			capture_window = function(window, done)
				world.captured = window
				done({ width = 40, height = 40, pixels = {}, scale = 1, frame = { x = 100, y = 50, width = 40, height = 40 } })
			end,
			match = function(_, templates, _, done)
				world.template = templates[1]
				done({ { id = templates[1].id, x = 10, y = 10, width = 4, height = 4, score = 1, scale = 1 } }, {})
			end,
			recognize_file = function(path, options, done)
				world.read = { path = path, layout = options.layout }
				done({ { text = "Hello", line = 1 }, { text = "there", line = 1 } })
			end,
			find_text = function() return {} end,
		} end,
		focus = { query = function() return "0x2a" end },
		locale = function() return "en" end,
		now_ms = function() return 0 end,
	})
	return Workflows, world
end

--- Stores one workflow in the fake config folder.
--- @param steps table
--- @param images table|nil name -> base64 PNG.
local function store(steps, images)
	for key in pairs(CONFIG) do CONFIG[key] = nil end
	CONFIG["/tmp/ergopti-workflows-test/workflows.json"] = Json.encode({ schema_version = 1, workflows = Json.array({
		{ id = "wf_1", name = "Mine", origin = "local", steps = Json.array(steps), images = images } }) })
end

-- A 3 x 5 RGB PNG (tests/unit/platform/system/vision/test_png_codec.lua).
local PNG = "iVBORw0KGgoAAAANSUhEUgAAAAMAAAAFCAIAAAAPE8H1AAAAPUlEQVR4nAEyAM3/AKVNyhglMLsdbQETLN7D951YtqMCLEZB9fb26Wt2A7cQLc0r3gZuzQRK1S3evDdRDhkiXhWcM6E9PQAAAABJRU5ErkJggg=="

helpers.describe("workflows on Linux (workflows-linux)", function()
	helpers.it("keys, text and the shell step reach the Linux services (workflows-linux)", function()
		store({ { kind = "send_keys", combo = "ctrl+a" }, { kind = "set_variable", name = "n", value = "x y" },
			{ kind = "shell", command = "echo \"$ERGOPTI_VAR_n\"", into = "out" }, { kind = "type_text", text = "{{out}}!" } })
		local Workflows, world = fixture()
		helpers.assert_eq(Workflows.run({ id = "wf_1" }), true)
		helpers.assert_eq(world.sent[1], "ctrl+a")
		-- Absolute programs and no login shell: a profile or PATH entry of the
		-- user's must not change what the step runs (maintainer decision 2026-12-20).
		helpers.assert_eq(world.runs[1].program, "/usr/bin/env")
		helpers.assert_eq(table.concat(world.runs[1].args, "|"), "ERGOPTI_VAR_n=x y|/bin/sh|-c|echo \"$ERGOPTI_VAR_n\"")
		helpers.assert_eq(world.typed[1], "hello!")
		helpers.assert_eq(CONFIG["/tmp/ergopti-workflows-test/workflow_approvals.json"], nil, "no prompt, no approval")
		Workflows.stop()
	end)

	helpers.it("an embedded image is clicked where the front window shows it (workflows-linux)", function()
		store({ { kind = "click_target", target = { type = "image", image = "send" } } }, { send = PNG })
		local Workflows, world = fixture()
		Workflows.run({ id = "wf_1" })
		helpers.assert_eq(world.captured, "0x2a")
		helpers.assert_eq(world.template.image.width, 3, "the PNG is decoded to the matcher's gray")
		local click = world.runs[#world.runs]
		helpers.assert_eq(click.program, "xdotool")
		helpers.assert_eq(table.concat(click.args, " "), "mousemove 112 62 click --repeat 1 1")
		helpers.assert_eq(#world.notices, 0, tostring(world.notices[1]))
		Workflows.stop()
	end)

	helpers.it("a region OCR reads the drawn region's file (workflows-linux)", function()
		store({ { kind = "ocr", mode = "region", into = "seen" }, { kind = "type_text", text = "{{seen}}" } })
		local Workflows, world = fixture()
		Workflows.run({ id = "wf_1" })
		helpers.assert_eq(world.runs[1].program, "mkdir")
		helpers.assert_eq(world.runs[2].program, "/bin/sh")
		helpers.assert_true(world.runs[2].args[2]:find("/tmp/ergopti-cache/workflows/region_1.png", 1, true) ~= nil)
		helpers.assert_eq(world.read.path, "/tmp/ergopti-cache/workflows/region_1.png")
		helpers.assert_eq(world.read.layout, "block")
		helpers.assert_eq(world.typed[1], "Hello there")
		Workflows.stop()
	end)

	helpers.it("an imported shell step runs nothing until approved (workflows-linux)", function()
		store({ { kind = "shell", command = "true" } })
		CONFIG["/tmp/ergopti-workflows-test/workflows.json"] = CONFIG["/tmp/ergopti-workflows-test/workflows.json"]
			:gsub('"origin":"local"', '"origin":"import"')
		local Workflows, world = fixture()
		Workflows.run({ id = "wf_1" })
		helpers.assert_eq(#world.runs, 0)
		helpers.assert_true(world.notices[1]:find("workflows.notice.failed", 1, true) ~= nil, tostring(world.notices[1]))
		Workflows.stop()
	end)

	helpers.it("the pointer steps refuse under Wayland, with a notice (workflows-linux)", function()
		store({ { kind = "mouse_click", x = 1, y = 2 } })
		local Workflows, world = fixture("wayland")
		Workflows.run({ id = "wf_1" })
		helpers.assert_eq(#world.runs, 0)
		helpers.assert_eq(#world.notices, 1)
		Workflows.stop()
		store({ { kind = "mouse_click", x = 1, y = 2, button = "right", count = 2 } })
		Workflows, world = fixture("x11")
		Workflows.run({ id = "wf_1" })
		helpers.assert_eq(table.concat(world.runs[1].args, " "), "mousemove 1 2 click --repeat 2 3")
		Workflows.stop()
	end)

	helpers.it("Escape and the pause stop a running wait (workflows-linux)", function()
		store({ { kind = "wait", duration_ms = 5000 }, { kind = "notify", text = "never" } })
		local Workflows, world = fixture()
		Workflows.run({ id = "wf_1" })
		helpers.assert_eq(Workflows.on_escape(), true)
		helpers.assert_eq(Workflows.on_escape(), false)
		for _, timer in ipairs(world.timers) do helpers.assert_eq(timer.live, false) end
		Workflows.run({ id = "wf_1" })
		helpers.assert_eq(Workflows.abort_all(), 1)
		Workflows.stop()
	end)

	helpers.it("the app-in-front condition reads the focused window (workflows-linux)", function()
		store({ { kind = "if", condition = { type = "app_front", app = "Firefox" },
			["then"] = Json.array({ { kind = "notify", text = "front" } }) } })
		local Workflows, world = fixture()
		Workflows.run({ id = "wf_1" })
		helpers.assert_eq(world.notices[1], "front")
		Workflows.stop()
	end)

	helpers.it("a menu command step runs its tray row and a refusal stops the run (workflows-linux)", function()
		store({ { kind = "menu_command", item = "hotstrings_menu/hotstrings_toggle", switch = "off" },
			{ kind = "menu_command", item = "configuration_menu/reading_spacing", value = "wide" },
			{ kind = "menu_command", item = "debug_menu/open_logs" }, { kind = "type_text", text = "never" } })
		local Workflows, world = fixture()
		Workflows.run({ id = "wf_1" })
		helpers.assert_eq(table.concat(world.menu, " "),
			"hotstrings_menu/hotstrings_toggle:off configuration_menu/reading_spacing=wide debug_menu/open_logs",
			"each step hands its row, with its mode or value, to the menu command runner")
		helpers.assert_eq(#world.typed, 0, "the refused row stops the run")
		helpers.assert_true(world.notices[#world.notices]:find("workflows.notice.failed", 1, true) ~= nil,
			"the run's failure is told: " .. tostring(world.notices[#world.notices]))
		Workflows.stop()
	end)

	--- The real gesture executor, with recording commands and program owner.
	--- @param body function fn(Gestures, record)
	local function with_executor(body)
		local record = { commands = {}, programs = {}, values = {} }
		local names = { "gestures.engine.manager", "gestures.engine.background_commands", "gestures.engine.program_owner" }
		local saved = {}
		for _, name in ipairs(names) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
		package.loaded["gestures.engine.background_commands"] = {
			run = function(command) record.commands[#record.commands + 1] = command; return true end,
		}
		package.loaded["gestures.engine.program_owner"] = { new = function(capture)
			return {
				run = function(binding)
					local scalar, admitted = capture(binding)
					record.programs[#record.programs + 1] = { scalar = scalar, admitted = admitted }
					return scalar ~= nil and admitted() == true
				end,
				stop = function() return true end,
				set_paused = function() return true end,
			}
		end }
		local path = os.tmpname()
		local ok, err = pcall(function()
			local file = assert(io.open(path, "wb")); file:write("[gestures]\n"); file:close()
			local Gestures = require("gestures.engine.manager")
			Gestures.init({ persist = true, config_path = path, enabled = false,
				is_paused = function() return record.paused == true end, action_handlers = {
				send_shortcut = function(binding, value) record.values[#record.values + 1] = { binding, value }; return true end,
			} })
			body(Gestures, record)
		end)
		os.remove(path)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		if not ok then error(err, 0) end
	end

	helpers.it("an action step gives its value to the real executor, once (workflow-parameters)", function()
		with_executor(function(Gestures, record)
			store({ { kind = "run_action", action = "send_shortcut", parameter = "ctrl+b" } })
			local Workflows, world = fixture(nil, Gestures)
			Workflows.run({ id = "wf_1" })
			helpers.assert_eq(record.values, { { "workflow_step", "ctrl+b" } })
			helpers.assert_eq(world.notices, {})
			helpers.assert_eq(Gestures.get_action_parameter("workflow_step", "send_shortcut"), "", "nothing outlives the step")
			Workflows.stop()
		end)
	end)

	helpers.it("an action step without a valid value runs nothing (workflow-parameters)", function()
		with_executor(function(Gestures, record)
			for _, step in ipairs({
				{ kind = "run_action", action = "send_shortcut" },
				{ kind = "run_action", action = "send_shortcut", parameter = "no such key" },
				{ kind = "run_action", action = "lock_screen", parameter = "x" },
				{ kind = "run_action", action = "run_apple_shortcut", parameter = "x" },
			}) do
				store({ step, { kind = "type_text", text = "never" } })
				local Workflows, world = fixture(nil, Gestures)
				Workflows.run({ id = "wf_1" })
				helpers.assert_eq(#record.values + #record.commands + #world.typed, 0, step.action)
				helpers.assert_true(world.notices[1]:find("workflows.notice.failed", 1, true) ~= nil, step.action)
				Workflows.stop()
			end
		end)
	end)

	helpers.it("a program step starts under the same guards as a bound program (workflow-parameters)", function()
		with_executor(function(Gestures, record)
			local program = '{"version":1,"executable":"/bin/true","arguments":["a b"]}'
			store({ { kind = "run_action", action = "run_program", parameter = program } })
			local Workflows = fixture(nil, Gestures)
			Workflows.run({ id = "wf_1" })
			helpers.assert_eq(record.programs[1].scalar, program)
			helpers.assert_eq(record.programs[1].admitted(), true, "the program lives on after its step")
			record.paused = true
			helpers.assert_eq(record.programs[1].admitted(), false, "a pause ends it")
			Workflows.stop()
		end)
	end)

	helpers.it("log out, restart and shut down ask first inside a workflow (workflow-parameters)", function()
		with_executor(function(Gestures, record)
			for index, action in ipairs({ "log_out", "restart_computer", "shut_down" }) do
				store({ { kind = "run_action", action = action } })
				local Workflows = fixture(nil, Gestures)
				Workflows.run({ id = "wf_1" })
				local command = record.commands[index]
				helpers.assert_true(command ~= nil and command:find("^.- %-%-question .- && {") ~= nil, action .. ": " .. tostring(command))
				Workflows.stop()
			end
		end)
	end)

	helpers.it("a second init with other services is refused (workflows-linux)", function()
		store({})
		local Workflows = fixture()
		helpers.assert_eq(pcall(Workflows.init, {}), false)
		Workflows.stop()
	end)

	helpers.it("the binding editor offers the workflows by name, or says there are none (workflows-linux)", function()
		local Editor = require("shortcuts.ui.user_action_editor")
		helpers.assert_eq(Editor.KINDS.workflow, true)
		local offered
		local value = Editor.ask_workflow("T", "P", nil, {
			workflows = { choices = function() return { { value = "wf_1", label = "Mine" } } end },
			pick = function(_, _, choices) offered = choices; return choices[1].value end,
		})
		helpers.assert_eq(value, "wf_1")
		helpers.assert_eq(offered[1].label, "Mine")
		local told
		helpers.assert_eq(Editor.ask_workflow("T", "P", nil, {
			workflows = { choices = function() return {} end }, notify = function(text) told = text end,
		}), nil)
		helpers.assert_eq(told ~= nil, true)
	end)
end)
