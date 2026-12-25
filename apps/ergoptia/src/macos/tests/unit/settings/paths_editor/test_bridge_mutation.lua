--- tests/unit/settings/paths_editor/test_bridge_mutation.lua

--- ==============================================================================
--- MODULE: Paths Editor Bridge Guards
--- DESCRIPTION:
--- Bridge messages and JavaScript delivery of settings/ui/menu/paths.lua over
--- recording ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.settings.paths_editor_ports")

local with_editor = Ports.with_editor
local messages = Ports.messages
local opened = Ports.opened
local send = Ports.send
local step = Ports.step





-- ==================================
-- ==================================
-- ======= 1/ Bridge Messages =======
-- ==================================
-- ==================================

local function register_data_delivery()
	helpers.it("ignores messages before the window commits or after it closes", function()
		with_editor(nil, function(editor, world)
			world.show = function(options)
				local view = world.new_view()
				options.on_webview_created(view)
				send(world, { action = "save", configDir = "/early/" })
				return view
			end
			opened(editor, world)
			helpers.assert_eq(world.saves, {})
			local stale = world.bridge
			editor.close_editor()
			world.show = nil
			editor.open_editor()
			stale({ body = { action = "save", configDir = "/stale/" } })
			helpers.assert_eq(world.saves, {})
			world.bridge(nil)
			world.bridge({ body = "save" })
			helpers.assert_eq(messages(world, "debug"), {})
		end)
	end)

	helpers.it("injects the folders and translated strings on ready", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			send(world, { action = "ready" })
			helpers.assert_eq(world.scripts[1].code, "window.initData(<json>)")
			helpers.assert_true(world.scripts[1].view == world.views[1])
			local strings = {}
			for _, key in ipairs({ "menu.paths.window_title", "paths_editor.heading", "paths_editor.subtitle",
				"paths_editor.label_config_dir", "paths_editor.label_logs_dir", "paths_editor.hint_logs_dir",
				"paths_editor.tag_default", "paths_editor.default_label", "paths_editor.tag_modified",
				"paths_editor.btn_browse", "paths_editor.btn_reset", "paths_editor.btn_cancel",
				"paths_editor.btn_save" }) do
				strings[key] = "t:" .. key
			end
			helpers.assert_eq(world.payload, { configDir = "/cfg/", defaultConfigDir = "/def/cfg/",
				logsDir = "/logs/", defaultLogsDir = "/def/logs/", strings = strings })
			helpers.assert_eq(messages(world, "debug"),
				{ "Paths editor bridge message received.", "Injecting initData into webview…" })
		end)
	end)

	helpers.it("reports each delivery failure once per window", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			world.config_raises = true
			send(world, { action = "ready" })
			send(world, { action = "ready" })
			world.config_raises = false
			world.encode = function() error("encoder broke") end
			send(world, { action = "ready" })
			world.encode = function() return nil end
			send(world, { action = "ready" })
			world.encode = nil
			world.evaluate = function() return nil end
			send(world, { action = "ready" })
			world.evaluate = function() error("native refused") end
			send(world, { action = "ready" })
			local function line(category)
				return "Paths editor delivery " .. category .. "; repeats suppressed for this window."
			end
			helpers.assert_eq(messages(world, "error"), { line("initialization raised"), line("encoding failed"),
				line("submission refused"), line("submission raised") })
			editor.close_editor()
			editor.open_editor()
			world.lines, world.evaluate, world.config_raises = {}, nil, true
			send(world, { action = "ready" })
			helpers.assert_eq(messages(world, "error"), { line("initialization raised") }, "a new window reports anew")
		end)
	end)
end

local function register_delivery_failures()
	helpers.it("reports one asynchronous execution failure", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			send(world, { action = "ready" })
			send(world, { action = "ready" })
			world.scripts[1].done(nil, nil)
			world.scripts[1].done(nil, "script-failed")
			helpers.assert_eq(messages(world, "error"), {})
			world.scripts[2].done(nil, "script-failed")
			helpers.assert_eq(messages(world, "error"),
				{ "Paths editor delivery execution failed; repeats suppressed for this window." })
		end)
	end)

	helpers.it("drops the failure of a refused or superseded delivery", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			world.evaluate = function() return nil end
			send(world, { action = "ready" })
			world.scripts[1].done(nil, "script-failed")
			helpers.assert_eq(#messages(world, "error"), 1)
			world.evaluate = nil
			send(world, { action = "ready" })
			editor.close_editor()
			world.scripts[2].done(nil, "script-failed")
			helpers.assert_eq(#messages(world, "error"), 1)
		end)
	end)

	helpers.it("sends nothing when the window closes while encoding", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			world.encode = function() editor.close_editor(); return "{}" end
			send(world, { action = "ready" })
			helpers.assert_eq(world.scripts, {})
		end)
	end)

	helpers.it("ignores a message whose window closes while it is logged", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			world.on_log = function(level) if level == "debug" then editor.close_editor() end end
			send(world, { action = "save", configDir = "/x/" })
			helpers.assert_eq(world.saves, {})
		end)
	end)
end

local function register_navigation()
	helpers.it("injects data after navigation finishes", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			local navigate = world.shown[1].on_navigation
			helpers.assert_eq(navigate("didStartProvisionalNavigation"), true)
			helpers.assert_eq(world.deferred, {})
			helpers.assert_eq(navigate("didFinishNavigation"), true)
			helpers.assert_eq(world.deferred[1].delay, 0.05)
			helpers.assert_eq(world.deferred[1].label, "menu_paths.navigation")
			helpers.assert_eq(messages(world, "debug"), { "Navigation finished — injecting initData." })
			step(world)
			helpers.assert_eq(world.scripts[1].code, "window.initData(<json>)")
			editor.close_editor()
			helpers.assert_eq(navigate("didFinishNavigation"), true)
			helpers.assert_eq(world.deferred, {})
		end)
	end)

	helpers.it("keeps a navigation that finished during construction", function()
		with_editor(nil, function(editor, world)
			world.show = function(options)
				local view = world.new_view()
				options.on_webview_created(view)
				options.on_navigation("didFinishNavigation")
				return view
			end
			opened(editor, world)
			step(world)
			helpers.assert_eq(#world.scripts, 1)
		end)
	end)

	helpers.it("reports a refused or raising schedule, and a raising continuation", function()
		for _, mode in ipairs({ "false", "truthy", "raise" }) do
			with_editor(nil, function(editor, world)
				opened(editor, world)
				if mode == "false" then world.defer_result = false
				elseif mode == "truthy" then world.defer_result = 1
				else world.defer_raises = true end
				send(world, { action = "browse" })
				helpers.assert_eq(messages(world, "error"),
					{ "Paths editor delivery scheduling refused; repeats suppressed for this window." })
			end)
		end
		with_editor(nil, function(editor, world)
			opened(editor, world)
			send(world, { action = "browse" })
			world.on_log = function(level) if level == "start" then error("continuation broke") end end
			step(world)
			helpers.assert_eq(messages(world, "error"),
				{ "Paths editor delivery callback raised; repeats suppressed for this window." })
		end)
	end)
end

local function register_browse()
	helpers.it("browses the requested folder and returns the quoted result", function()
		for _, case in ipairs({
			{ target = "logs", start = "/logs/", expected = "logs" },
			{ target = "config", start = "/cfg/", expected = "config" },
			{ target = "anything", start = "/cfg/", expected = "config" },
		}) do
			with_editor(nil, function(editor, world)
				opened(editor, world)
				world.picker = { true, '/it"s/' }
				send(world, { action = "browse", target = case.target })
				helpers.assert_eq(world.deferred[1].delay, 0)
				helpers.assert_eq(world.deferred[1].label, "menu_paths.browse")
				helpers.assert_eq(world.pickers, {}, "the dialog never opens on the bridge stack")
				step(world)
				helpers.assert_eq(world.stats, { case.start })
				helpers.assert_eq(messages(world, "start"), { "Opening native folder picker…" })
				helpers.assert_eq(messages(world, "success"), { "Folder picker completed." })
				helpers.assert_eq(world.deferred[1].delay, 0.1)
				helpers.assert_eq(world.deferred[1].label, "menu_paths.browse_result")
				step(world)
				helpers.assert_eq(world.scripts[1].code,
					'window.applyBrowseResult("/it\\"s/", "' .. case.expected .. '")')
			end)
		end
	end)

	helpers.it("says a cancelled picker returned nothing", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			world.picker = { true, "" }
			send(world, { action = "browse" })
			step(world)
			helpers.assert_eq(messages(world, "warn"), { "browse: picker returned nothing — user cancelled." })
			helpers.assert_eq(world.deferred, {})
			helpers.assert_eq(world.scripts, {})
		end)
	end)
end

local function register_browse_ordering()
	helpers.it("refuses a picked path that is not valid text", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			world.picker = { true, "/bad\255/" }
			send(world, { action = "browse" })
			step(world)
			helpers.assert_eq(messages(world, "error"),
				{ "Paths editor delivery encoding failed; repeats suppressed for this window." })
			helpers.assert_eq(world.deferred, {})
		end)
	end)

	helpers.it("answers only the latest browse", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			send(world, { action = "browse" })
			send(world, { action = "browse", target = "logs" })
			step(world)
			helpers.assert_eq(world.pickers, {})
			step(world)
			helpers.assert_eq(#world.pickers, 1)
		end)
	end)

	helpers.it("does not open or deliver the picker after the editor closed", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			send(world, { action = "browse" })
			world.on_log = function(level) if level == "start" then editor.close_editor() end end
			step(world)
			helpers.assert_eq(world.pickers, {})
			helpers.assert_eq(messages(world, "warn"), { "Folder picker not opened: the paths editor closed first." })
		end)
		with_editor(nil, function(editor, world)
			opened(editor, world)
			send(world, { action = "browse" })
			world.on_pick = function() editor.close_editor() end
			step(world)
			helpers.assert_eq(messages(world, "warn"),
				{ "Folder picker result dropped: the paths editor closed meanwhile." })
			helpers.assert_eq(messages(world, "success"), {})
			helpers.assert_eq(world.deferred, {})
		end)
	end)
end

local function register_save()
	helpers.it("saves both folders, closes and reloads", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			send(world, { action = "save", configDir = "/new/", logsDir = "" })
			helpers.assert_eq(world.saves, { { "paths", "/new/", "" } })
			helpers.assert_eq(editor.editor_window(), nil)
			helpers.assert_eq(world.reloads, 1)
			helpers.assert_eq(messages(world, "info"), { "Applying new config directory and reloading…" })
			helpers.assert_eq(messages(world, "error"), {})
		end)
	end)

	helpers.it("keeps the stored logs folder when none is sent", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			send(world, { action = "save", configDir = "/new/" })
			helpers.assert_eq(world.saves, { { "config", "/new/" } })
		end)
	end)

	helpers.it("closes without reloading when nothing changed", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			world.set_result = { false }
			send(world, { action = "save", configDir = "/cfg/" })
			helpers.assert_eq(editor.editor_window(), nil)
			helpers.assert_eq(world.reloads, 0)
			helpers.assert_eq(messages(world, "debug")[2], "Paths editor: directory unchanged, skipping reload.")
		end)
	end)

	helpers.it("logs a failing or refusing reload", function()
		for _, mode in ipairs({ "false", "raise" }) do
			with_editor(nil, function(editor, world)
				local reload = function()
					if mode == "raise" then error("reload broke") end
					return false
				end
				editor.init("/base/", reload)
				editor.open_editor()
				world.lines = {}
				send(world, { action = "save", configDir = "/new/" })
				local errors = messages(world, "error")
				helpers.assert_true(errors[1]:find("^Paths editor reload callback failed: ") ~= nil, errors[1])
				helpers.assert_true(errors[1]:find(mode == "raise" and "reload broke" or "false", 1, true) ~= nil,
					errors[1])
				helpers.assert_eq(errors[1]:sub(-1), ".")
			end)
		end
	end)
end

local function register_save_failures()
	helpers.it("shows a failed save and keeps the window", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			world.set_result = { false, "read only" }
			send(world, { action = "save", configDir = "/new/" })
			helpers.assert_eq(messages(world, "error"), { "Paths editor save failed: read only." })
			helpers.assert_eq(world.alerts, { table.pack("t:paths_editor.save_failed_title",
				"t:paths_editor.save_failed", "t:onboarding.btn.ok") })
			helpers.assert_true(editor.editor_window() == world.views[1])
			helpers.assert_eq(world.reloads, 0)
		end)
	end)

	helpers.it("survives a missing alert port", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			world.set_result = { false, "read only" }
			package.loaded["core.ui.engine.dialog_util"] = {}
			send(world, { action = "save", configDir = "/new/" })
			helpers.assert_eq(#messages(world, "error"), 1)
			helpers.assert_eq(world.alerts, {})
		end)
	end)

	helpers.it("refuses malformed folder fields", function()
		for _, body in ipairs({ { action = "save" }, { action = "save", configDir = 3 },
			{ action = "save", configDir = "/x/", logsDir = false } }) do
			with_editor(nil, function(editor, world)
				opened(editor, world)
				send(world, body)
				helpers.assert_eq(world.saves, {})
				helpers.assert_eq(messages(world, "error"), { "Paths editor save failed: invalid folder fields." })
				helpers.assert_eq(#world.alerts, 1)
			end)
		end
	end)

	helpers.it("closes on cancel and ignores unknown actions", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			send(world, { action = "unknown" })
			helpers.assert_true(editor.editor_window() == world.views[1])
			send(world, { action = "cancel" })
			helpers.assert_eq(editor.editor_window(), nil)
			helpers.assert_eq(world.saves, {})
		end)
	end)
end

helpers.describe("paths editor bridge", function()
	register_data_delivery()
	register_delivery_failures()
	register_navigation()
	register_browse()
	register_browse_ordering()
	register_save()
	register_save_failures()
end)
