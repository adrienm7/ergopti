--- tests/unit/shortcuts/test_auto_click_library_ports.lua

--- ==============================================================================
--- MODULE: Anti-Sleep Library Ports (Linux)
--- DESCRIPTION:
--- The presets document and the menu rows of shortcuts/engine/actions/auto_click.lua
--- over a private configuration folder: where the document is written and with
--- which rights, what a failed write answers, the red status rows, and the
--- library images a scan reads or leaves out.
--- ==============================================================================

local helpers = require("tests.helpers")
local ConfigPaths = require("settings.engine.paths")

local MODULE = "shortcuts.engine.actions.auto_click"
local OCR = "platform.system.vision.tesseract_ocr"
local LOGGER = "core.logger.engine.shim"

--- Runs `body` with a private module over a private configuration folder.
local function with_library(body)
	local state = { lines = {}, tesseract = true, env = { XDG_SESSION_TYPE = "x11" } }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(_, message, ...)
			state.lines[#state.lines + 1] = level .. " " .. string.format(message, ...)
		end
	end
	local saved_logger, saved_ocr = package.loaded[LOGGER], package.loaded[OCR]
	package.loaded[LOGGER] = logger
	package.loaded[OCR] = { available = function() return state.tesseract end }
	local dir = os.tmpname()
	os.remove(dir)
	os.execute("mkdir -p '" .. dir .. "'")
	local original_dir, real_getenv = ConfigPaths.get_config_dir, os.getenv
	ConfigPaths.get_config_dir = function() return dir end
	os.getenv = function(name)
		if name == "XDG_SESSION_TYPE" or name == "WAYLAND_DISPLAY" then return state.env[name] end
		return real_getenv(name)
	end
	local SystemCommands = require("core.process.engine.system_commands")
	SystemCommands._set_available(function(name, question)
		if question == "has" and name == "xdotool" then return true end
	end)
	local ok, err = pcall(function() body(helpers.fresh_module(MODULE), state, dir) end)
	SystemCommands._set_available(nil)
	os.getenv, ConfigPaths.get_config_dir = real_getenv, original_dir
	package.loaded[LOGGER], package.loaded[OCR] = saved_logger, saved_ocr
	os.execute("rm -rf '" .. dir .. "'")
	if not ok then error(err, 0) end
end

local function exists(path) return require("luv").fs_stat(path) ~= nil end

local function text(key) return require("core.i18n.engine.i18n").get(key) end

--- The reasons the red rows give, each a grayed row after the click counter.
local function reasons(rows)
	local found = {}
	for index = 2, #rows do
		helpers.assert_eq(rows[index].disabled, true)
		found[#found + 1] = rows[index].label:match("^%S+ (.*)$")
	end
	return found
end

local function reason_text(reason) return text("keepawake.reason." .. reason) end

helpers.describe("auto-clicker presets document (Linux)", function()
	helpers.it("is written whole in a private folder beside the images", function()
		with_library(function(AutoClick, state, dir)
			local changes = 0
			AutoClick.on_change(function() changes = changes + 1 end)
			helpers.assert_eq(AutoClick.edit("set_active", "vscode"), true)
			helpers.assert_eq(changes, 1)
			local folder = dir .. "/auto_click"
			helpers.assert_eq(require("luv").fs_stat(folder).mode % 512, 448, "only the user reads it")
			helpers.assert_true(exists(folder .. "/images"))
			helpers.assert_true(exists(folder .. "/presets.json"))
			helpers.assert_eq(exists(folder .. "/presets.json.partial"), false)
			helpers.assert_eq(state.lines, { "info Preset edit set_active saved." })
		end)
	end)

	helpers.it("answers the failure when the document cannot replace the old one", function()
		with_library(function(AutoClick, state, dir)
			os.execute("mkdir -p '" .. dir .. "/auto_click/presets.json/kept'")
			local ok, reason = AutoClick.edit("set_active", "vscode")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "presets_write_failed")
			helpers.assert_eq(state.lines[#state.lines], "error The presets document could not be written.")
		end)
	end)

	helpers.it("answers the failure when the temporary file cannot be written", function()
		with_library(function(AutoClick, _, dir)
			os.execute("mkdir -p '" .. dir .. "/auto_click/presets.json.partial'")
			local ok, reason = AutoClick.edit("set_active", "vscode")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "presets_write_failed")
		end)
	end)

	helpers.it("logs a refused edit", function()
		with_library(function(AutoClick, state)
			AutoClick.edit("set_active", "nope")
			helpers.assert_eq(state.lines, { "warn Preset edit set_active refused: reason=preset_unknown." })
		end)
	end)

	helpers.it("names the starter presets in the user's language", function()
		with_library(function(AutoClick)
			local rows = AutoClick.preset_rows()
			local presets = AutoClick.document().presets
			helpers.assert_eq(rows[1].label, text(presets[1].name_key))
			helpers.assert_eq(rows[2].label, text(presets[2].name_key))
		end)
	end)
end)

helpers.describe("auto-clicker status rows (Linux)", function()
	helpers.it("has no red row when the click and the OCR can run", function()
		with_library(function(AutoClick)
			local rows = AutoClick.status_rows()
			helpers.assert_eq(rows[1].label, (text("menu.keep_awake.click_count"):gsub("{1}", "0")))
			helpers.assert_eq(reasons(rows), {})
		end)
	end)

	helpers.it("names a missing OCR engine", function()
		with_library(function(AutoClick, state)
			state.tesseract = false
			helpers.assert_eq(reasons(AutoClick.status_rows()), { reason_text("ocr_engine_missing") })
		end)
	end)

	helpers.it("names why the click cannot run, and not the OCR behind it", function()
		with_library(function(AutoClick, state)
			state.tesseract = false
			state.env = { XDG_SESSION_TYPE = "wayland" }
			helpers.assert_eq(reasons(AutoClick.status_rows()), { reason_text("auto_click_wayland") })
		end)
	end)
end)

helpers.describe("auto-clicker library images (Linux)", function()
	local TEMPLATES = { { id = "a", path = "/lib/a.png", threshold = 0.9 } }

	helpers.it("bounds each decoded image by the workflows' pixel limit", function()
		with_library(function(AutoClick)
			local limit
			AutoClick.load_templates(TEMPLATES, function() return "PNG" end, function(_, max_pixels)
				limit = max_pixels
				return { width = 1 }
			end)
			local path = require("core.fs.engine.paths").shared("shortcuts/data/workflows/steps.json")
			local file = assert(io.open(path, "rb"))
			local steps = require("core.text.engine.json").decode(file:read("*a"))
			file:close()
			helpers.assert_eq(limit, steps.limits.template_pixels_max)
		end)
	end)

	helpers.it("names an unused image once, and again if it breaks after working", function()
		with_library(function(AutoClick, state)
			local bytes, loaded = nil, nil
			local function scan()
				return AutoClick.load_templates(TEMPLATES, function() return bytes end,
					function(data)
						if data == "BIG" then return nil, "template_too_large" end
						return { width = 1 }
					end)
			end
			scan()
			scan()
			bytes = "PNG"
			helpers.assert_eq(#scan(), 1)
			bytes = "BIG"
			loaded = scan()
			scan()
			helpers.assert_eq(#loaded, 0)
			helpers.assert_eq(state.lines, {
				"warn The library image a is not used: reason=template_unreadable.",
				"warn The library image a is not used: reason=template_too_large.",
			})
		end)
	end)

	helpers.it("decodes and names again after a reset", function()
		with_library(function(AutoClick, state)
			local decodes = 0
			local function decode()
				decodes = decodes + 1
				return { width = 1 }
			end
			local function read(path) if path == "/lib/a.png" then return "PNG" end end
			local templates = { TEMPLATES[1], { id = "gone", path = "/lib/gone.png", threshold = 0.9 } }
			AutoClick.load_templates(templates, read, decode)
			AutoClick._reset()
			AutoClick.load_templates(templates, read, decode)
			helpers.assert_eq(decodes, 2)
			helpers.assert_eq(#state.lines, 2)
		end)
	end)

	helpers.it("hands every consumer the same vision service", function()
		local name = "platform.system.vision.session"
		local saved, service = package.loaded[name], {}
		package.loaded[name] = { service = function() return service end }
		local ok, err = pcall(function()
			with_library(function(AutoClick) helpers.assert_true(AutoClick.vision() == service) end)
		end)
		package.loaded[name] = saved
		if not ok then error(err, 0) end
	end)
end)
