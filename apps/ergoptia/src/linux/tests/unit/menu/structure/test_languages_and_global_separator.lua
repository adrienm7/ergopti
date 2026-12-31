--- tests/unit/menu/structure/test_languages_and_global_separator.lua

--- ==============================================================================
--- MODULE: Hotstring Language Header And Global Actions Separator (Linux)
--- DESCRIPTION:
--- Two layout fixes to menus the three drivers render from the shared manifest.
---
--- The language packs were one bare « Français (n) » row among the neutral
--- categories, which users read as one more category and overlooked. They now
--- sit under a « Hotstrings par langue » header, behind a separator, and each
--- row starts with its locale's flag from the shared locale table.
---
--- The Configuration submenu draws the two rows that rewrite the configuration,
--- then a separator, then the two that open a window: the folders editor, which
--- this driver shows like the other two, and the setup wizard.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A hotstrings config double that declares the French language pack.
--- @return table
local function fake_config()
	return {
		get_groups = function() return { "rolls" } end,
		is_group_enabled = function() return true end,
		toggle_group = function() end,
		enable_all = function() end,
		disable_all = function() end,
		is_section_enabled = function() return true end,
		get_category = function() return nil end,
		get_categories = function() return {} end,
		language_packs = function()
			return { { id = "french", locale = "fr", categories = { "autocorrection" } } }
		end,
		resolve = function() return { delay = 0.75, color = "#1e88e5", has_override = false } end,
		get_base_delay = function() return 0.75 end,
		has_base_delay_override = function() return false end,
	}
end

--- Whether a built row is a separator.
--- @param row table|nil
--- @return boolean
local function is_separator(row)
	return type(row) == "table" and (row.separator == true or row.title == "-")
end

--- The submenu holding a row whose title contains `needle`.
--- @param items table
--- @param needle string
--- @return table|nil rows, number|nil index
local function submenu_with(items, needle)
	for _, item in ipairs(items or {}) do
		if type(item.menu) == "table" then
			for index, row in ipairs(item.menu) do
				if type(row.title) == "string" and row.title:find(needle, 1, true) then
					return item.menu, index
				end
			end
		end
	end
	return nil, nil
end

helpers.describe("tray layout (linux): language header and global separator", function()
	helpers.it("hotstring languages: header, separator and flag before the language row", function()
		local mb = helpers.load_module("menu.ui.builder.builder")
		local i18n = require("core.i18n.engine.i18n")
		local rows, at = submenu_with(mb.build({ config = fake_config(), _version = "9.9.9" }), "Français")
		helpers.assert_true(rows ~= nil, "the French language pack row must be drawn")
		helpers.assert_eq(rows[at].title:sub(1, #"🇫🇷 Français"), "🇫🇷 Français",
			"the language row starts with the locale's flag, from the shared locale table")
		local header = rows[at - 1] and rows[at - 1].title or ""
		helpers.assert_true(header:find(i18n.get("menu.hotstrings.header_languages"), 1, true) ~= nil,
			"a « Hotstrings par langue » header must precede the language rows, got '" .. header .. "'")
		helpers.assert_true(is_separator(rows[at - 2]), "and a separator must precede that header")
	end)

	-- The Linux language selector drew no flag while Windows and macOS do
	-- (linux-menu-icons): each row carries its locale's generated PNG flag.
	helpers.it("language selector: every locale row carries its flag image", function()
		local group = helpers.load_module("settings.ui.menu.language").build({})
		helpers.assert_true(type(group) == "table" and type(group.submenu) == "table", "the language submenu is built")
		local locales = require("core.i18n.engine.i18n").list_locales()
		local flagged = 0
		for _, row in ipairs(group.submenu) do
			local code = type(row.title) == "string" and row.title:match("%((%a+)%)$")
			if code then
				helpers.assert_true(type(row.image) == "string"
					and row.image:sub(-#("/flags/" .. code .. ".png")) == "/flags/" .. code .. ".png",
					row.title .. " carries its flag, got " .. tostring(row.image))
				local handle = io.open(row.image, "rb")
				helpers.assert_true(handle ~= nil, "the flag of " .. code .. " ships at " .. row.image)
				local magic = handle:read(8)
				handle:close()
				helpers.assert_eq(magic, "\137PNG\r\n\26\n", "the flag of " .. code .. " is a PNG")
				flagged = flagged + 1
			end
		end
		helpers.assert_eq(flagged, #locales, "one flagged row per shipped locale")
	end)

	helpers.it("configuration: each group under its title, restore and clear, the files, the proxy, accessibility", function()
		local mb = helpers.load_module("menu.ui.builder.builder")
		local i18n = require("core.i18n.engine.i18n")
		local shown = {}
		local items = mb.build({
			_version = "9.9.9",
			on_quit = function() end,
			webview = { show = function(name) shown[#shown + 1] = name end },
		})
		local rows
		for _, item in ipairs(items) do
			if item.title == i18n.get("menu.configuration.title") then rows = item.menu end
		end
		helpers.assert_true(type(rows) == "table", "the tray must carry the Configuration submenu")
		local drawn = {}
		for index, row in ipairs(rows) do drawn[index] = is_separator(row) and "-" or row.title end
		-- « — Title — » headers over every group (maintainer, 2026-11-24)
		local function title(key) return i18n.decorate_section(i18n.get(key)) end
		helpers.assert_eq(table.concat(drawn, " | "), table.concat({
			title("menu.configuration.header_reset"),
			i18n.get("common.restore_recommended"),
			i18n.get("common.clear_to_system"),
			"-",
			title("menu.configuration.header_files"),
			i18n.get("menu.global.clean_unused_keys"),
			i18n.get("menu.global.config_folder"),
			i18n.get("menu.global.setup_wizard"),
			"-",
			title("menu.configuration.header_backup"),
			i18n.get("menu.configuration.backup_save"),
			i18n.get("menu.configuration.backup_restore"),
			i18n.get("menu.configuration.backup_copy"),
			"-",
			title("menu.configuration.header_network"),
			i18n.get("menu.debug.proxy_override"),
			i18n.get("menu.configuration.network_connections"),
			"-",
			title("menu.configuration.header_accessibility"),
			(i18n.get("common.label_value"):gsub("{1}", i18n.get("menu.configuration.reading_font_windows_only"))
				:gsub("{2}", i18n.get("menu.configuration.reading_font.default"))),
			(i18n.get("common.label_value"):gsub("{1}", i18n.get("menu.configuration.reading_spacing"))
				:gsub("{2}", i18n.get("menu.configuration.reading_spacing.default"))),
			"-",
			title("menu.configuration.header_quit"),
			i18n.get("menu.configuration.confirm_quit"),
			-- No « Anti-veille »: it moved to the Shortcuts menu on 2026-12-20.
		}, " | "), "Uninstall moved to the Version / Updates submenu; the download proxy moved here from Debug")
		-- The folders editor, as on the other two drivers, not the file manager.
		local folder = rows[7]
		local fn = folder.fn or folder.action
		helpers.assert_eq(type(fn), "function", "the folders row must act")
		fn()
		helpers.assert_eq(table.concat(shown, ","), "paths_editor",
			"the folders row must open the folders editor")
		-- The list of contacted hosts, in the browser (network-connections-row).
		local Shell = require("core.process.adapters.shell_runner")
		local has_command, run, command = Shell.has_command, Shell.run, nil
		Shell.has_command = function(name) return name == "xdg-open" end
		Shell.run = function(value) command = value; return true end
		local ok, err = pcall(function()
			for _, row in ipairs(rows) do
				if row.title == i18n.get("menu.configuration.network_connections") then (row.fn or row.action)() end
			end
		end)
		Shell.has_command, Shell.run = has_command, run
		if not ok then error(err, 0) end
		helpers.assert_true(command ~= nil and command:find("/docs/network-connections.md", 1, true) ~= nil,
			"the network row must open the document: " .. tostring(command))
	end)
end)


--- Replays structural admission through the actual complete tray and native window callbacks.
--- @param body function Independent source and finished-row assertions.
local function configuration_parent_fixture(body)
	-- These real modules capture one another. A preceding registered fixture may
	-- reload locale alone; retain a fresh coherent native chain for this case.
	local names = { "core.i18n.engine.core", "core.i18n.engine.locale", "core.i18n.engine.i18n", "menu.engine.manifest_menu", "menu.ui.builder.builder" }
	local previous, original_i18n_safe = {}, rawget(_G, "i18n_safe")
	for module, value in pairs(package.loaded) do previous[module] = value end
	for _, module in ipairs(names) do rawset(package.loaded, module, nil) end
	local completed, failure = xpcall(function()
	-- Complete the genuine discovery/read phase before a requested test locale;
	-- the Language child must not lazily initialize it back to the saved locale.
	require("core.i18n.engine.i18n").init()
	local native = helpers.load_module("menu.ui.builder.builder")
	local renderer, locale = require("menu.engine.manifest_menu"), require("core.i18n.engine.locale")
	local language = locale.current_locale()
	local callbacks = {}
	local context = { on_toggle_pause = function() end, on_quit = function() end,
		on_show_setup_wizard = function() callbacks[#callbacks + 1] = "setup_wizard"; return false end,
		webview = { show = function(name) callbacks[#callbacks + 1] = name; return false end },
		config = { get_groups = function() return {} end, get_categories = function() return {} end,
			language_packs = function() return {} end, resolve = function() return { delay = 0.75, color = "#1e88e5", has_override = false } end,
			get_base_delay = function() return 0.75 end, has_base_delay_override = function() return false end } }
	local function build(paused) context.paused = paused; return native.build(context) end
	local ok, detail = xpcall(function() body(renderer, build, callbacks, locale) end, debug.traceback)
	locale.set_locale(language)
	if not ok then error(detail, 0) end
	end, debug.traceback)
	for module in pairs(package.loaded) do if previous[module] == nil then rawset(package.loaded, module, nil) end end
	for module, value in pairs(previous) do rawset(package.loaded, module, value) end
	rawset(_G, "i18n_safe", original_i18n_safe)
	helpers.assert_true(rawequal(rawget(_G, "i18n_safe"), original_i18n_safe))
	for _, module in ipairs(names) do helpers.assert_true(rawequal(rawget(package.loaded, module), previous[module]), module) end
	if not completed then error(failure, 0) end
end

local configuration_parent_file = assert(io.open(require("core.fs.engine.paths").shared("tests/corpus/menus/configuration_parent.json"), "rb"))
local configuration_parent_raw = configuration_parent_file:read("*a")
configuration_parent_file:close()
require("tests.lua.settings.configuration_parent_contract").register(helpers, configuration_parent_fixture,
	assert(require("core.text.engine.json").decode(configuration_parent_raw)), "linux")





-- =========================================
-- =========================================
-- ======= 3/ Locale callback redraw =======
-- =========================================
-- =========================================

--- Reads a named capture from the actual production closure without replacing it.
--- @param callback function Loaded production function.
--- @param wanted string Original capture identity.
--- @return any value Actual captured owner or data.
local function language_callback_capture(callback, wanted)
	for index = 1, 80 do
		local name, value = debug.getupvalue(callback, index)
		if name == nil then break end
		if name == wanted then return value end
	end
	error("Actual language callback capture is missing: " .. wanted)
end

--- Replays the actual locale producer with genuine runtime and storage owners.
--- The owned runtime gate gives a real refusal without changing durable settings;
--- actual native IO refusal is separately qualified through the GTK receiving probe.
--- @param body function Original callback and checked-state assertions.
local function language_callback_fixture(body)
	local previous, original_safe = {}, rawget(_G, "i18n_safe")
	for name, value in pairs(package.loaded) do previous[name] = value end
	for _, name in ipairs({ "core.i18n.engine.core", "core.i18n.engine.locale", "core.i18n.engine.i18n", "menu.engine.manifest_menu", "menu.ui.builder.builder" }) do
		rawset(package.loaded, name, nil)
	end
	local native, scope_held = nil, false
	local owner = { pending = function() return false end }
	local completed, failure = xpcall(function()
		native = require("core.i18n.engine.i18n")
		native.init()
		local builder, renderer = require("menu.ui.builder.builder"), require("menu.engine.manifest_menu")
		local producer = language_callback_capture(builder.build, "_build_language")
		-- The root binds the producer from its own module (settings/ui/menu/language.lua).
		local production_source = debug.getinfo(producer, "S").source
		helpers.assert_true(rawequal(producer, require("settings.ui.menu.language").build),
			"the actual loaded MenuBuilder must bind the language module's producer")
		-- The defining file is the one require resolves for the module name, so
		-- the module can move without this assertion naming its path.
		local module_file = assert(package.searchpath("settings.ui.menu.language", package.path)):gsub("^%./", "")
		helpers.assert_true(production_source:sub(-#module_file) == module_file,
			"the producer must be defined in " .. module_file .. ", got " .. production_source)
		local file = assert(io.open(require("core.fs.engine.paths").shared("tests/corpus/menus/language_parent.json"), "rb"))
		local raw = assert(file:read("*a"))
		assert(file:close())
		local corpus = assert(require("core.text.engine.json").decode(raw))
		helpers.assert_eq(#corpus.locales, 21, "the existing independent original corpus remains complete")
		local context, observed = {}, { redraws = 0 }
		local function publish()
			local declared = assert(producer(context), "the actual language producer refused")
			local rows = renderer.render_rows({ declared }, "top_level")
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(#rows[1].menu, #corpus.locales)
			for index, expected in ipairs(corpus.locales) do
				local row = rows[1].menu[index]
				helpers.assert_eq(row.title, expected.linux, "original ordered caption " .. expected.code)
				helpers.assert_eq(row.checked, expected.code == native.get_locale(), "actual checked state " .. expected.code)
				helpers.assert_eq(debug.getinfo(row.fn, "S").source, production_source,
					"each locale action must be the actual original production callback")
				helpers.assert_eq(language_callback_capture(row.fn, "cap"), expected.code)
			end
			observed.rows = rows[1].menu
			return observed.rows
		end
		context.on_menu_changed = function()
			observed.redraws = observed.redraws + 1
			publish()
		end
		local function claim()
			assert(not scope_held, "the fixture must own exactly one runtime token")
			local acquired = native.scope_acquire(owner)
			scope_held = acquired == true
			helpers.assert_true(scope_held, "the genuine locale runtime owner must acquire the actual gate")
		end
		body(native, publish, observed, claim)
	end, function(value) return value end)
	local cleanup_errors = {}
	local function clean(label, callback)
		local okay, detail = pcall(callback)
		if not okay then cleanup_errors[#cleanup_errors + 1] = label .. ": " .. tostring(detail) end
	end
	if scope_held then clean("exact locale token", function() assert(native.scope_release(owner) == true) end) end
	clean("module cache", function()
		for name in pairs(package.loaded) do if previous[name] == nil then rawset(package.loaded, name, nil) end end
		for name, value in pairs(previous) do rawset(package.loaded, name, value) end
	end)
	clean("original locale helper", function() rawset(_G, "i18n_safe", original_safe) end)
	for _, detail in ipairs(cleanup_errors) do io.stderr:write("LANGUAGE FIXTURE CLEANUP: " .. detail .. "\n") end
	if not completed then error(failure, 0) end
	if #cleanup_errors > 0 then error(table.concat(cleanup_errors, "; "), 0) end
end

helpers.describe("Linux locale callback authoritative redraw", function()
	helpers.it("redraws the unchanged original21 image when the genuine runtime owner refuses", function()
		language_callback_fixture(function(native, publish, observed, claim)
			local before = native.get_locale()
			local rows, refused = publish(), nil
			for _, row in ipairs(rows) do
				if language_callback_capture(row.fn, "cap") ~= before then refused = row; break end
			end
			assert(refused, "an actual inactive original locale is required")
			claim()
			helpers.assert_eq(refused.fn(), false, "the actual setter refusal must remain a false result")
			helpers.assert_eq(native.get_locale(), before)
			helpers.assert_eq(observed.redraws, 1, "a refused native activation still requests its authoritative image")
			helpers.assert_true(observed.rows ~= rows, "the actual producer supplies a new current row image")
			publish()
		end)
	end)

	helpers.it("preserves the legitimate unchanged-locale ACK and redraws its actual checked image", function()
		language_callback_fixture(function(native, publish, observed)
			local before, selected = native.get_locale(), nil
			for _, row in ipairs(publish()) do
				if language_callback_capture(row.fn, "cap") == before then selected = row; break end
			end
			assert(selected, "the actual original selected locale is required")
			helpers.assert_eq(selected.fn(), true, "the unchanged-locale setter ACK must remain true")
			helpers.assert_eq(observed.redraws, 1)
			helpers.assert_eq(native.get_locale(), before)
			publish()
		end)
	end)
end)
