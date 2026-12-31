--- tests/unit/menu/ui/shortcuts/test_keep_awake_library_window.lua

--- ==============================================================================
--- MODULE: Anti-Sleep Library Window (macOS) — Add Flow
--- DESCRIPTION:
--- Drives menu/ui/keep_awake_library.lua through its bridge as the page does:
--- ready, a text target added with « Ajouter », a button drawn with a fake
--- region capture. Every payload is read back from the JavaScript the window
--- evaluates, decoded as the page decodes it: the starters' empty lists were
--- sent as {} and the page's redraw failed on them, so nothing ever appeared
--- (maintainer report, 2026-12-01).
--- ==============================================================================

-- The application folder names, from the generated app_dirs table.
local XDG_FOLDER = require("core.fs._generated.app_dirs").linux.folder_name
local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local PNG = "\137PNG\r\n\26\n" .. "fake button"
local CONFIG = "/Users/test/.config/" .. XDG_FOLDER

local STUBBED = {
	"menu.ui.keep_awake_library",
	"core.logger.engine.logger",
	"core.ui.ui.builder",
	"core.ui.adapters.webview_channel",
	"core.ui.adapters.file_panel",
	"core.fs.adapters.file_system",
	"core.i18n.engine.i18n",
	"shortcuts.engine.actions.auto_click",
	"shortcuts.engine.actions.ocr_capture",
	"platform.system.screen_text_ports",
}

--- Reads a shared JSON file of the repository.
local function read_shared(relative)
	local handle = assert(io.open(helpers.shared(relative), "rb"))
	local text = handle:read("*a")
	handle:close()
	return assert(Json.decode(text))
end

--- Opens the window over an in-memory configuration folder.
--- @return table world { send(body), last(fn_name), files, evaluated }
local function open_window()
	local files, evaluated = {}, {}
	local world = { files = files, evaluated = evaluated, capture_count = 0 }
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["core.fs.adapters.file_system"] = {
		read_with_status = function(path)
			if files[path] == nil then return nil, "absent" end
			return files[path], "ok"
		end,
		write = function(path, bytes) files[path] = bytes; return true end,
		remove_exact = function(path) files[path] = nil end,
	}
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
	package.loaded["core.ui.adapters.file_panel"] = {
		choose_file = function() return nil end,
		save_file = function() return nil end,
	}
	package.loaded["core.ui.adapters.webview_channel"] = {
		new = function()
			return { setCallback = function(self, callback) world.callback = callback; return self end }
		end,
		resizable_style = function() return 11 end,
	}
	local view = {
		evaluateJavaScript = function(_, js) evaluated[#evaluated + 1] = js end,
		delete = function() end,
	}
	package.loaded["core.ui.ui.builder"] = {
		get_app_geometry = function() return { width = 720, height = 640 } end,
		get_app_frame = function() return { x = 0, y = 0, w = 720, h = 640 } end,
		force_focus = function() return true end,
		show_webview = function(opts)
			if opts.on_webview_created(view) ~= true then return nil end
			return view
		end,
	}
	local Library = require("shortcuts.engine.keep_awake.library")
	local library = Library.new({
		os_name = "macos", separator = "/", read_shared = read_shared,
		config_dir = function() return CONFIG end,
		exists = function(path) return files[path] ~= nil end,
		read = function(path) return files[path] end,
		ensure_dirs = function() return true end,
		write_atomic = function(path, text) files[path] = text; return true end,
		encode = Json.encode, decode = Json.decode,
		text = function(key) return key end,
		log = function() end,
		unavailable_reason = function() return nil end,
		problems = function() return {} end,
		clicks = function() return 0 end,
	})
	package.loaded["shortcuts.engine.actions.auto_click"] = {
		library = function() return library end,
		vision = function() error("the region capture needs no vision worker") end,
	}
	-- The fake region capture: screencapture -i wrote a PNG the user drew.
	package.loaded["shortcuts.engine.actions.ocr_capture"] = {
		select_region = function(callback)
			world.capture_count = world.capture_count + 1
			local path = "/tmp/capture-" .. world.capture_count .. ".png"
			files[path] = PNG
			callback(path)
		end,
	}
	package.loaded["platform.system.screen_text_ports"] = { pointer_screen_scale = function() return 2 end }
	local Window = require("menu.ui.keep_awake_library")
	world.opened = Window.open()

	--- Posts one page message through the bridge.
	function world.send(body) world.callback({ body = body }) end

	--- The last payload a page function received, decoded as the page does.
	function world.last(function_name)
		local prefix = "if(window." .. function_name .. ") window." .. function_name .. "("
		for index = #evaluated, 1, -1 do
			local js = evaluated[index]
			if js:sub(1, #prefix) == prefix then
				return assert(Json.decode_lossless(js:sub(#prefix + 1, -2)), function_name .. " payload is JSON")
			end
		end
		return nil
	end
	return world
end

--- Asserts every list of the decoded document is a JSON array.
local function assert_lists_are_arrays(doc, label)
	helpers.assert_true(Json.is_array(doc.presets), label .. ": presets is an array")
	for _, preset in ipairs(doc.presets) do
		helpers.assert_true(Json.is_array(preset.images), label .. ": " .. preset.id .. ".images is an array")
		helpers.assert_true(Json.is_array(preset.texts), label .. ": " .. preset.id .. ".texts is an array")
		for _, os_name in ipairs({ "macos", "windows", "linux" }) do
			helpers.assert_true(Json.is_array(preset.allowed_apps[os_name]),
				label .. ": " .. preset.id .. ".allowed_apps." .. os_name .. " is an array")
		end
	end
end

--- The decoded preset of a document by id.
local function preset_of(doc, id)
	for _, preset in ipairs(doc.presets) do
		if preset.id == id then return preset end
	end
	return nil
end

helpers.describe("anti-sleep library window (macOS): « Ajouter » adds the target", function()
	helpers.it("the first data sends every list of the starters as an array", function()
		helpers.with_stub_scope(STUBBED, function()
			local world = open_window()
			helpers.assert_true(world.opened, "the window opens")
			world.send({ action = "ready" })
			local init = world.last("initData")
			helpers.assert_not_nil(init, "the page gets its first data")
			helpers.assert_eq(init.os, "macos", "the page edits the macOS apps")
			assert_lists_are_arrays(init.doc, "initData")
		end)
	end)

	helpers.it("a text target added to the simple preset is saved and shown", function()
		helpers.with_stub_scope(STUBBED, function()
			local world = open_window()
			world.send({ action = "ready" })
			world.send({ action = "edit", op = "put_target", args = { "simple", "texts",
				{ id = "text_1", variants = { "Allow once" }, max_distance = 1, enabled = true } } })
			local answer = world.last("onDoc")
			helpers.assert_eq(answer.ok, true, "the store saves the text target")
			assert_lists_are_arrays(answer.doc, "onDoc")
			local simple = preset_of(answer.doc, "simple")
			helpers.assert_eq(#simple.texts, 1, "the page receives the new text target")
			helpers.assert_true(Json.is_array(simple.texts[1].variants), "its variants are a list")
			helpers.assert_eq(simple.texts[1].variants[1], "Allow once", "with its caption")
			helpers.assert_not_nil(world.files[CONFIG .. "/auto_click/presets.json"], "the document is written")
		end)
	end)

	helpers.it("a drawn button is kept as a library PNG and shown with its capture scale", function()
		helpers.with_stub_scope(STUBBED, function()
			local world = open_window()
			world.send({ action = "ready" })
			world.send({ action = "add_image", preset = "simple", source = "capture" })
			local image = world.last("onImage")
			helpers.assert_eq(image.ok, true, "the button is added")
			helpers.assert_eq(image.id, "button", "under its fresh id")
			helpers.assert_eq(world.files[CONFIG .. "/auto_click/images/button.png"], PNG, "the PNG is in the library")
			helpers.assert_nil(world.files["/tmp/capture-1.png"], "the capture file is removed")
			local answer = world.last("onDoc")
			assert_lists_are_arrays(answer.doc, "onDoc")
			local simple = preset_of(answer.doc, "simple")
			helpers.assert_eq(#simple.images, 1, "the page receives the new image target")
			helpers.assert_eq(simple.images[1].capture_scale, 2, "with the Retina capture scale")
			helpers.assert_not_nil(answer.thumbnails["button.png"], "and its thumbnail")
		end)
	end)
end)
