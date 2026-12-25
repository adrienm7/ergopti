--- tests/unit/settings/paths_editor/test_zombie_window_mutation.lua

--- ==============================================================================
--- MODULE: Paths Editor Closed While Being Built
--- DESCRIPTION:
--- A close that runs while the native window is still being constructed leaves
--- settings/ui/menu/paths.lua with no window to act for: no message from the
--- page may then write the folders. Also pins what is asked of a window or a
--- dialog that is already gone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.settings.paths_editor_ports")

local with_editor = Ports.with_editor
local messages = Ports.messages
local opened = Ports.opened
local send = Ports.send
local step = Ports.step

local SAVE = { action = "save", configDir = "/x/" }

--- Opens an editor whose window is closed again from inside its construction.
local function close_during_construction(editor, world)
	world.show = function(options)
		local view = world.new_view()
		options.on_webview_created(view)
		editor.close_editor()
		return view
	end
	helpers.assert_eq(editor.init("/base/", world.reload), true)
	local opened_editor = editor.open_editor()
	world.show, world.lines = nil, {}
	return opened_editor
end

helpers.describe("paths editor closed during construction", function()
	helpers.it("answers that no editor opened, whether or not the close committed", function()
		for _, refusal in ipairs({ "none", "bridge", "delete" }) do
			with_editor(nil, function(editor, world)
				if refusal == "bridge" then world.release_result = {} end
				if refusal == "delete" then world.delete_result = false end
				helpers.assert_eq(close_during_construction(editor, world), false, refusal)
			end)
		end
	end)

	helpers.it("saves nothing when the bridge of the closed window could not be released", function()
		with_editor(nil, function(editor, world)
			world.release_result = {}
			close_during_construction(editor, world)
			send(world, SAVE)
			helpers.assert_eq(world.saves, {})
			helpers.assert_eq(messages(world, "debug"), {}, "no message is taken for a gone window")
		end)
	end)

	helpers.it("saves nothing when the closed window could not be deleted", function()
		with_editor(nil, function(editor, world)
			world.delete_result = false
			close_during_construction(editor, world)
			send(world, SAVE)
			helpers.assert_eq(world.saves, {})
			helpers.assert_eq(messages(world, "debug"), {})
		end)
	end)

	helpers.it("takes no message from the next window before it exists", function()
		with_editor(nil, function(editor, world)
			close_during_construction(editor, world)
			world.show = function(options)
				local view = world.new_view()
				options.on_webview_created(view)
				send(world, SAVE)
				return view
			end
			helpers.assert_eq(editor.open_editor(), true)
			helpers.assert_eq(world.saves, {})
			helpers.assert_not_nil(editor.editor_window(), "a new window is built, none is focused")
		end)
	end)
end)

helpers.describe("paths editor work for a gone window", function()
	helpers.it("schedules no browse result once the window closed", function()
		with_editor(nil, function(editor, world)
			opened(editor, world)
			send(world, { action = "browse" })
			world.on_log = function(level) if level == "success" then editor.close_editor() end end
			step(world)
			helpers.assert_eq(world.deferred, {})
			helpers.assert_eq(messages(world, "error"), {})
		end)
	end)

	helpers.it("asks for no translation when there is no dialog to show", function()
		for _, dialog in ipairs({ "cannot load", "has no alert" }) do
			with_editor(nil, function(editor, world)
				opened(editor, world)
				local preload = package.preload["core.ui.engine.dialog_util"]
				package.preload["core.ui.engine.dialog_util"] = function()
					if dialog == "cannot load" then error("dialog broke") end
					return {}
				end
				package.loaded["core.ui.engine.dialog_util"] = nil
				local asked = {}
				world.i18n_get = function(key) asked[#asked + 1] = key end
				world.set_result = { false, "disk full" }
				local ok, failure = pcall(send, world, SAVE)
				package.preload["core.ui.engine.dialog_util"] = preload
				assert(ok, failure)
				helpers.assert_eq(asked, {}, dialog)
				helpers.assert_eq(messages(world, "error"), { "Paths editor save failed: disk full." })
			end)
		end
	end)
end)
