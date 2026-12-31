--- tests/unit/hotstrings/engine/catalogue/test_user_extension_folder.lua

--- ==============================================================================
--- MODULE: A User's Own Extension (Linux)
--- DESCRIPTION:
--- An extension in the `extensions` folder of the settings brings its hotstrings
--- and its menu, as the documentation says: found by the driver's own roots, off
--- until its file is turned on, then typed by the real engine.
--- ==============================================================================

local helpers = require("tests.helpers")
local ConfigWorld = require("tests.support.hotstrings.config_a_world")
local MenuWorld = require("tests.unit.menu.shortcuts.shortcuts_menu_world")
local UserExtension = require("tests.lua.hotstrings.user_extension")

local CONFIG, LOADER = "hotstrings.engine.catalogue.config", "hotstrings.engine.loader"
local SETTINGS_PATHS = "settings.engine.paths"
local PHRASES = "ext:" .. UserExtension.FOLDER .. ":demo-phrases"
local SYMBOLS = "ext:" .. UserExtension.FOLDER .. ":demo-symbols"

--- The roots the driver scans when the settings live in this folder.
local function roots_of(settings)
	local Settings = require(SETTINGS_PATHS)
	local real = Settings.get_config_dir
	Settings.get_config_dir = function() return settings end
	local ok, roots = pcall(require("core.fs.engine.paths").extension_roots)
	Settings.get_config_dir = real
	assert(ok, roots)
	-- A run from the sources also finds the example itself; a package has none.
	local mine = {}
	for _, root in ipairs(roots) do
		if type(root) == "string" and root:sub(1, #settings) == settings then mine[#mine + 1] = root end
	end
	assert(#mine == 1, "the settings' folder of extensions is one of the driver's roots")
	return mine
end

--- What the engine writes for the last character of a text.
local function typed(engine, text)
	engine:reset()
	local result
	for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do result = engine:on_char(char) end
	return result and result.replacement
end

helpers.describe("an extension a user adds (Linux)", function()
	helpers.it("writes its hotstrings once its file is turned on (user-extension-folder)", function()
		UserExtension.with(function(settings)
			local roots = roots_of(settings)
			ConfigWorld.run(function(w)
				package.loaded[LOADER], package.loaded[CONFIG] = nil, nil
				w.config = require(CONFIG)
				w.roots = roots
				local engine = helpers.load_module("hotstrings.engine.engine").new()
				helpers.assert_true(w.config.init(engine, w.hot, w.on_change))
				helpers.assert_eq(select(2, w.config.load_all(nil, true)), true)
				helpers.assert_nil(typed(engine, "helo★"), "an extension starts turned off")
				-- The first row of the extension's submenu turns on every file it holds.
				helpers.assert_true(w.config.set_extension_sections_enabled({ PHRASES, SYMBOLS }, {}, true))
				helpers.assert_eq(typed(engine, "helo★"), "Hello, world!")
				helpers.assert_eq(typed(engine, "-->★"), "→")
			end)
		end)
	end)

	helpers.it("shows its own submenu, whose rows answer (user-extension-folder)", function()
		UserExtension.with(function(settings)
			local done = {}
			local roots = roots_of(settings)
			MenuWorld.open({
				setup = function(_, modules)
					modules["core.fs.engine.paths"].extension_roots = function() return roots end
				end,
				modules = {
					["core.ui.ui.async_dialog"] = { message = function(...) done[#done + 1] = { "message", ... } end },
					["apps.adapters.desktop_opener"] = { open = function(address) done[#done + 1] = { "open", address } end },
				},
			}, function(w)
				local row = assert(w.find(UserExtension.NAME .. " (2)"), "the submenu bears the manifest's name")
				helpers.assert_eq(w.titles(row.menu), "Say hello\n-\nOpen the website")
				w.click("Say hello", row.menu)
				w.click("Open the website", row.menu)
				helpers.assert_eq(done, {
					{ "message", "info", UserExtension.NAME, "Hello from " .. UserExtension.NAME .. "!" },
					{ "open", "https://ergopti.fr" },
				})
			end)
		end)
	end)
end)
