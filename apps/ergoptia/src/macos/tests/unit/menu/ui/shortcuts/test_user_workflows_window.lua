--- tests/unit/menu/ui/shortcuts/test_user_workflows_window.lua

--- ==============================================================================
--- MODULE: User Workflows Window (macOS) — Window and Page Bridge
--- DESCRIPTION:
--- Drives shortcuts/ui/menu/user_workflows.lua as the menu row and the page do:
--- one window, its first data, the value prompt of a step, the export and
--- import panels, the images of a screen step and the close. The real shared
--- editor host runs over the owner contract's in-memory configuration folder;
--- only the window, the panels and the file system are doubles.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local OwnerContract = require("tests.lua.workflows.workflow_owner_contract")

local STUBBED = {
	"shortcuts.ui.menu.user_workflows",
	"core.logger.engine.logger",
	"core.ui.ui.builder",
	"core.ui.adapters.webview_channel",
	"core.ui.adapters.file_panel",
	"core.fs.adapters.file_system",
	"core.i18n.engine.i18n",
	"gestures.engine",
	"gestures.engine.actions",
	"shortcuts.ui.step_value_prompt",
	"shortcuts.engine.workflows",
	"shortcuts.engine.workflows.editor_host",
}

--- Reads a shared JSON file of the repository.
local function read_shared(relative)
	local handle = assert(io.open(helpers.shared(relative), "rb"))
	local text = handle:read("*a")
	handle:close()
	return assert(Json.decode(text))
end

--- A logger that keeps the refusals and information lines.
local function recording_logger(logged)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "error", "info" }) do
		logger[level] = function(tag, message, ...)
			logged[#logged + 1] = level .. ": " .. string.format(message, ...) .. " [" .. tag .. "]"
		end
	end
	return logger
end

--- The window builder double: it creates a view the way the real one does.
local function builder_double(world)
	return {
		get_app_geometry = function(app_id)
			world.geometry_asked = app_id
			return world.geometry
		end,
		get_app_frame = function(geometry) return { x = 1, y = 2, w = geometry.width, h = geometry.height } end,
		force_focus = function(view, level, options)
			world.focused[#world.focused + 1] = { view = view, level = level, options = options }
			return true
		end,
		show_webview = function(options)
			world.options = options
			if world.show then return world.show(options) end
			local view = world.new_view()
			if options.on_webview_created(view) ~= true then return nil end
			return view
		end,
	}
end

--- Installs the doubles of the page channel, the file panels and the files.
--- @param world table The world the test drives.
local function install_native_ports(world)
	package.loaded["core.ui.adapters.webview_channel"] = {
		new = function(name)
			if world.refusal then return nil, world.refusal end
			local channel = { name = name, sets = {} }
			channel.setCallback = function(self, callback)
				self.sets[#self.sets + 1] = callback or "cleared"
				self.callback = callback
				return self
			end
			world.channels[#world.channels + 1] = channel
			return channel
		end,
		resizable_style = function() return 11 end,
	}
	package.loaded["core.ui.adapters.file_panel"] = {
		save_file = function(title, name)
			world.panels[#world.panels + 1] = { "save", title, name }
			return world.picked.save
		end,
		choose_file = function(title, kind)
			world.panels[#world.panels + 1] = { "open", title, kind }
			return world.picked[kind]
		end,
	}
	package.loaded["core.fs.adapters.file_system"] = {
		read_with_status = function(path)
			if world.unreadable then return world.files[path], "error" end
			if world.files[path] == nil then return nil, "absent" end
			return world.files[path], "ok"
		end,
		write = function(path, text)
			if world.write_answer ~= nil then return world.write_answer end
			world.files[path] = text
			return true
		end,
	}
end

--- Installs every double and returns the world the test drives.
local function install()
	local world = {
		logged = {}, files = {}, views = {}, focused = {}, channels = {}, asked = {}, panels = {},
		aborted = 0, watched = 0, geometry = { width = 980, height = 720 },
		menu_rows = { { value = "debug_menu/open_logs", label = "Open logs", type = "command" } },
		picked = { save = "/out/export.json" },
	}
	world.owner, world.owner_world = OwnerContract.harness(
		read_shared("shortcuts/data/workflows/steps.json"),
		read_shared("shortcuts/data/actions/send_keys.json"), world.files)
	world.new_view = function()
		local view = { scripts = {}, deleted = 0 }
		view.evaluateJavaScript = function(_, script) view.scripts[#view.scripts + 1] = script end
		view.delete = function() view.deleted = view.deleted + 1 end
		world.views[#world.views + 1] = view
		return view
	end
	package.loaded["core.logger.engine.logger"] = recording_logger(world.logged)
	package.loaded["core.ui.ui.builder"] = builder_double(world)
	install_native_ports(world)
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end }
	package.loaded["gestures.engine"] = { name = "gesture engine" }
	package.loaded["gestures.engine.actions"] = {
		get_sg_names = function() return { "#Editing", "select_all", "open_url", "#Web" } end,
		get_action_parameter_spec = function(id) return id == "open_url" and "url" or nil end,
		menu_item_rows = function() return world.menu_rows end,
	}
	package.loaded["shortcuts.ui.step_value_prompt"] = {
		ask = function(gestures, id, value, done)
			world.asked[#world.asked + 1] = { gestures = gestures, id = id, value = value, done = done }
		end,
	}
	package.loaded["shortcuts.engine.workflows"] = {
		owner = function() return world.owner end,
		abort_all = function() world.aborted = world.aborted + 1 end,
	}
	-- The real shared host, kept at hand: a case speaks to it as the page does
	-- once its message is read, whatever form the native bridge hands it in.
	local EditorHost = require("shortcuts.engine.workflows.editor_host")
	package.loaded["shortcuts.engine.workflows.editor_host"] = setmetatable({
		new = function(ports)
			world.host = EditorHost.new(ports)
			return world.host
		end,
	}, { __index = EditorHost })
	world.window = require("shortcuts.ui.menu.user_workflows")
	return world
end

--- One case over fresh modules.
local function case(name, body)
	helpers.it(name, function()
		helpers.with_fresh_modules(STUBBED, function() body(install()) end)
	end)
end

--- Hands the open window's host one page message.
local function send(world, body)
	world.host.on_message(body)
end

--- Posts one page message on a channel, both as an object and as its JSON text.
local function post(callback, body)
	callback({ body = body })
	callback({ body = Json.encode(body) })
end

--- The payloads a view received for one page function, decoded as the page does.
local function received(view, function_name)
	local prefix = "if(window." .. function_name .. ") window." .. function_name .. "("
	local payloads = {}
	for _, script in ipairs(view.scripts) do
		if script:sub(1, #prefix) == prefix and script:sub(-1) == ")" then
			payloads[#payloads + 1] = assert(Json.decode(script:sub(#prefix + 1, -2)))
		end
	end
	return payloads
end

--- Whether a line was logged at a level with this text.
local function logged(world, level, text)
	for _, line in ipairs(world.logged) do
		if line:find(level .. ": ", 1, true) == 1 and line:find(text, 1, true) then return true end
	end
	return false
end

--- A document holding one notification step.
local function document()
	return Json.decode_lossless(OwnerContract.file_of({ { kind = "notify", text = "hi" } }))
end

helpers.describe("the macOS user workflows window", function()
	case("opens one window on the shared page", function(world)
		helpers.assert_nil(world.window.window())
		helpers.assert_eq(world.window.open(), true)
		local options = world.options
		helpers.assert_true(world.window.window() == world.views[1], "the open window is answered")
		helpers.assert_eq(world.channels[1].name, "hsWorkflows")
		helpers.assert_true(options.usercontent == world.channels[1])
		helpers.assert_eq(world.geometry_asked, "user_workflows")
		helpers.assert_eq(options.app_id, "user_workflows")
		helpers.assert_eq(options.frame, { x = 1, y = 2, w = 980, h = 720 })
		helpers.assert_eq(options.style_masks, 11)
		helpers.assert_eq(options.delete_on_close, true)
		helpers.assert_eq(options.on_navigation(), true)
		helpers.assert_eq(options.is_current(), true)
		helpers.assert_true(options.assets_dir:match("/_shared/ui/user_workflows/$") ~= nil, options.assets_dir)
		local page = io.open(options.assets_dir .. "index.html", "rb")
		helpers.assert_true(page ~= nil, "the window's page is in its asset folder")
		page:close()
		helpers.assert_true(logged(world, "info", "Workflow editor opened."))
	end)

	case("sends the actions of the registry without its headings", function(world)
		world.window.open()
		send(world, { action = "ready" })
		local data = received(world.views[1], "initData")[1]
		helpers.assert_eq(#data.actions, 2)
		helpers.assert_eq(data.actions[1], { id = "select_all", label = "<sg_actions.select_all>" })
		helpers.assert_eq(data.actions[2], { id = "open_url", label = "<sg_actions.open_url>", parameter = "url" })
		helpers.assert_eq(data.menu_items, world.menu_rows)
		helpers.assert_eq(data.strings["workflows.editor.save"], "<workflows.editor.save>")
	end)

	case("focuses the open window instead of opening a second one", function(world)
		world.window.open()
		helpers.assert_eq(world.window.open(), true)
		helpers.assert_eq(#world.views, 1)
		helpers.assert_eq(#world.channels, 1)
		helpers.assert_eq(#world.focused, 1)
		local focus = world.focused[1]
		helpers.assert_true(focus.view == world.views[1])
		helpers.assert_eq(focus.level, false)
		helpers.assert_eq(focus.options.is_current(), true)
		send(world, { action = "close" })
		helpers.assert_eq(focus.options.is_current(), false, "a pending focus is dropped after the close")
	end)

	case("binds a new workflow asked from the picker, on a first or a later open", function(world)
		local bound = {}
		world.window.open({ on_created = function(id) bound[#bound + 1] = id end })
		send(world, { action = "save", doc = document() })
		helpers.assert_eq(bound, { "wf_1" })
		world.window.open({ on_created = function(id) bound[#bound + 1] = "second " .. id end })
		local doc = Json.decode_lossless('{"schema_version":1,"workflows":['
			.. '{"id":"wf_1","name":"Mine","origin":"local","steps":[]},'
			.. '{"id":"wf_2","name":"New","origin":"local","steps":[]}]}')
		send(world, { action = "save", doc = doc })
		helpers.assert_eq(bound, { "wf_1", "second wf_2" })
	end)

	case("takes no creation watch from an open that asks for none", function(world)
		helpers.assert_eq(world.window.open("not options"), true)
		helpers.assert_eq(world.window.open(), true)
		send(world, { action = "save", doc = document() })
		helpers.assert_eq(received(world.views[1], "onSaved")[1].ok, true)
	end)
end)

helpers.describe("the macOS user workflows window refusals", function()
	case("opens nothing and says why when the page channel is refused", function(world)
		world.refusal = "channel limit"
		helpers.assert_eq(world.window.open(), false)
		helpers.assert_nil(world.window.window())
		helpers.assert_nil(world.options)
		helpers.assert_true(logged(world, "error", "channel could not be created: channel limit. [ui.menu.user_workflows]"))
	end)

	case("opens nothing when the window has no geometry", function(world)
		world.geometry = nil
		helpers.assert_eq(world.window.open(), false)
		helpers.assert_nil(world.options)
		helpers.assert_nil(world.window.window())
	end)

	case("reports a window the system does not create", function(world)
		local current_before
		world.show = function(options)
			current_before = options.is_current()
			return nil
		end
		helpers.assert_eq(world.window.open({ on_created = function() end }), false)
		helpers.assert_eq(current_before, false, "no window is current before one exists")
		helpers.assert_true(logged(world, "error", "window could not be created."))
		helpers.assert_eq(world.channels[1].sets[#world.channels[1].sets], "cleared")
		helpers.assert_nil(world.window.window())
	end)

	case("deletes a created view the builder then refuses", function(world)
		world.show = function(options) options.on_webview_created(world.new_view()) end
		helpers.assert_eq(world.window.open(), false)
		helpers.assert_eq(world.views[1].deleted, 1)
		helpers.assert_nil(world.window.window())
	end)

	case("refuses a view that is not the one it was handed", function(world)
		world.show = function(options)
			options.on_webview_created(world.new_view())
			return world.new_view()
		end
		helpers.assert_eq(world.window.open(), false)
		helpers.assert_true(logged(world, "error", "window could not be created."))
		helpers.assert_eq(world.views[1].deleted, 1)
	end)

	case("keeps the first view when the builder offers a second one", function(world)
		local second
		world.show = function(options)
			local view = world.new_view()
			options.on_webview_created(view)
			second = options.on_webview_created(world.new_view())
			return view
		end
		helpers.assert_eq(world.window.open(), true)
		helpers.assert_eq(second, false)
		helpers.assert_true(world.window.window() == world.views[1])
		send(world, { action = "ready" })
		helpers.assert_eq(#received(world.views[1], "initData"), 1)
	end)
end)

helpers.describe("the macOS user workflows window lifetime", function()
	case("answers the page messages of the open window only", function(world)
		world.window.open()
		local callback = world.channels[1].callback
		callback(nil)
		callback({ body = 7 })
		helpers.assert_eq(#world.views[1].scripts, 0)
		post(callback, { action = "ready" })
		helpers.assert_true(#received(world.views[1], "initData") >= 1, "the open window is answered")
		local answered = #world.views[1].scripts
		send(world, { action = "close" })
		post(callback, { action = "ready" })
		helpers.assert_eq(#world.views[1].scripts, answered, "a closed window answers nothing")
		world.window.open()
		post(callback, { action = "ready" })
		helpers.assert_eq(#world.views[2].scripts, 0, "a former window does not speak for the new one")
	end)

	case("releases the window and its channel on the page's close", function(world)
		world.window.open()
		send(world, { action = "close" })
		helpers.assert_eq(world.views[1].deleted, 1)
		helpers.assert_eq(world.channels[1].sets[#world.channels[1].sets], "cleared")
		helpers.assert_nil(world.window.window())
		helpers.assert_eq(world.window.open(), true)
		helpers.assert_eq(#world.views, 2)
	end)

	case("closes even when the system refuses the release", function(world)
		world.window.open()
		world.views[1].delete = function() error("native delete refused") end
		world.channels[1].setCallback = function() error("native callback refused") end
		send(world, { action = "close" })
		helpers.assert_nil(world.window.window())
	end)

	case("forgets a window the user closes, and only that one", function(world)
		world.window.open()
		local first = world.options
		first.on_close()
		helpers.assert_eq(world.aborted, 1)
		helpers.assert_nil(world.window.window())
		world.window.open()
		first.on_close()
		helpers.assert_eq(world.aborted, 1, "a late close of the former window stops nothing")
		helpers.assert_true(world.window.window() == world.views[2])
	end)
end)

helpers.describe("the macOS user workflows window bridge", function()
	case("asks a step value with the prompt of a binding", function(world)
		world.window.open()
		send(world, { action = "pick_parameter", target = "open_url", value = "old" })
		local ask = world.asked[1]
		helpers.assert_true(ask.gestures == package.loaded["gestures.engine"])
		helpers.assert_eq(ask.id, "open_url")
		helpers.assert_eq(ask.value, "old")
		ask.done("new")
		helpers.assert_eq(received(world.views[1], "onParameterPicked"), { { target = "open_url", value = "new" } })
	end)

	case("never writes into a window that is no longer the open one", function(world)
		world.window.open()
		send(world, { action = "pick_parameter", target = "open_url", value = "" })
		send(world, { action = "close" })
		world.window.open()
		world.asked[1].done("late")
		helpers.assert_eq(#world.views[1].scripts, 0)
		helpers.assert_eq(#world.views[2].scripts, 0)
	end)

	case("says so when a payload cannot be encoded", function(world)
		local cycle = {}
		cycle[1] = cycle
		world.menu_rows = cycle
		world.window.open()
		send(world, { action = "ready" })
		helpers.assert_eq(#world.views[1].scripts, 0)
		helpers.assert_true(logged(world, "error", "Could not encode the initData workflow-editor payload."))
	end)

	case("exports to the file the save panel names", function(world)
		world.window.open()
		send(world, { action = "export", doc = document() })
		helpers.assert_eq(world.panels, { { "save", "<workflows.editor.export>", "workflows.json" } })
		helpers.assert_eq(Json.decode(world.files["/out/export.json"]).workflows[1].id, "wf_1")
		helpers.assert_eq(#received(world.views[1], "onSaved"), 0)
		world.write_answer = "yes"
		send(world, { action = "export", doc = document() })
		helpers.assert_eq(received(world.views[1], "onSaved")[1].ok, false, "only a confirmed write succeeded")
	end)

	case("imports the file the open panel names, and only a readable one", function(world)
		world.picked.workflows = "/in/import.json"
		world.files["/in/import.json"] = OwnerContract.file_of({ { kind = "notify", text = "hi" } })
		world.window.open()
		send(world, { action = "import" })
		helpers.assert_eq(world.panels, { { "open", "<workflows.editor.import>", "workflows" } })
		helpers.assert_eq(received(world.views[1], "onImported")[1].workflows[1].origin, "import")
		world.unreadable = true
		send(world, { action = "import" })
		helpers.assert_eq(received(world.views[1], "onImported")[2].ok, false,
			"a file whose read failed is not imported")
	end)

	case("reads the image of a screen step from a PNG panel", function(world)
		world.picked.png = "/in/shot.png"
		world.files["/in/shot.png"] = "\137PNG\r\n\26\n\0\0\0\13IHDR"
		world.window.open()
		send(world, { action = "pick_image" })
		helpers.assert_eq(world.panels, { { "open", "<workflows.editor.add_image>", "png" } })
		helpers.assert_eq(received(world.views[1], "onImagePicked")[1].name, "shot")
	end)
end)
