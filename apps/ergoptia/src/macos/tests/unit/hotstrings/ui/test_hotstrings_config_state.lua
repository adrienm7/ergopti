--- tests/unit/hotstrings/ui/test_hotstrings_config_state.lua

--- ==============================================================================
--- MODULE: Hotstring Settings Window State Tests
--- DESCRIPTION:
--- What the delay and colour window is sent: the built-in and language
--- categories, the personal files and the installed extensions, each with its
--- effective, default and overridden values.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.logger.engine.logger", "core.fs.engine.paths", "core.i18n.engine.i18n",
	"core.fs.engine.dir", "core.fs.adapters.file_system", "core.text.engine.toml.reader",
	"hotstrings.engine.catalogue.config", "hotstrings.engine.expander", "core.ui.ui.builder",
	"hotstrings.engine.catalogue.personal_hotstrings", "settings.engine.preferences.personal_file_controls",
	"hotstrings.engine.catalogue.personal_metadata", "hotstrings.ui.menu.language_rows",
	"hotstrings.ui.hotstrings_config_window" }





-- ===============================
-- ===============================
-- ======= 1/ Harness ============
-- ===============================
-- ===============================

--- A configuration store whose answers the test fills in.
local function config_double(world)
	local function at(map, name, section) return map[name .. (section and ("/" .. section) or "")] end
	return {
		get_global_default_delay_ms = function() return world.default_delay end,
		resolve = function(name, section) return at(world.effective, name, section) or {} end,
		get_toml_defaults = function(name, section) return at(world.defaults, name, section) or {} end,
		get_user_override = function(name, section) return at(world.overrides, name, section) end,
		get_sections = function(name) return world.sections[name] or {} end,
		resolve_ext = function(ext, path, section)
			world.ext_resolved[#world.ext_resolved + 1] = { ext, path, section or "" }
			return at(world.effective, "ext." .. ext, section) or {}
		end,
	}
end

local function install(world)
	local quiet = function() end
	package.loaded["core.logger.engine.logger"] = { debug = quiet, info = quiet, done = quiet, warn = quiet,
		start = quiet, success = quiet, trace = quiet,
		error = function(_, message, ...) world.errors[#world.errors + 1] = string.format(message, ...) end,
		callback = function(_, _, fn, ...) return pcall(fn, ...) end }
	package.loaded["core.fs.engine.paths"] = { shared = function(path) return "/virtual/" .. path end }
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
	package.loaded["core.fs.engine.dir"] = { entries = function(path) return world.dirs[path] or {} end }
	package.loaded["core.fs.adapters.file_system"] = { read_with_status = function(path)
		local answer = world.manifests[path]
		if answer == "raise" then error("manifest raised") end
		if answer then return answer[1], answer[2], answer[3] end
		return nil, "absent"
	end }
	package.loaded["core.text.engine.toml.reader"] = { parse = function(path)
		local parsed = world.files[path]
		if parsed == "raise" then error("private") end
		if parsed == "uncommitted" then return { sections_order = {} }, false end
		return parsed, true
	end }
	package.loaded["hotstrings.engine.catalogue.config"] = config_double(world)
	package.loaded["hotstrings.engine.expander"] = { source_priority = function(category)
		world.asked[category] = true
		return world.priorities[category]
	end }
	package.loaded["hotstrings.ui.menu.language_rows"] = { disabled_entries_view = function() return { "off" } end }
	package.loaded["hotstrings.engine.catalogue.personal_hotstrings"] = {
		adoptions = function() return world.adoptions end }
	package.loaded["settings.engine.preferences.personal_file_controls"] = {
		capture = function(owner) return world.bindings[owner] end }
	package.loaded["hotstrings.engine.catalogue.personal_metadata"] = { readonly_fields = function(content, section, legacy)
		return { content = content, section = section or "", legacy = legacy.color }
	end }
	package.loaded["core.ui.ui.builder"] = {
		get_app_geometry = function() return { width = 1, height = 1 } end,
		get_centered_frame = function() return {} end,
		show_webview = function(options)
			world.options = options
			local view = {}
			function view.delete() end
			function view.evaluateJavaScript(self) return self end
			return view
		end }
end

--- Opens the real window over `world` and returns what its page is sent.
local function with_state(setup, run)
	helpers.with_fresh_modules(MODULES, function()
		local world = { default_delay = 750, errors = {}, dirs = {}, manifests = {}, files = {},
			effective = {}, defaults = {}, overrides = {}, sections = {}, priorities = {}, asked = {},
			adoptions = {}, bindings = {}, ext_resolved = {} }
		install(world)
		local saved_hs = _G.hs
		_G.hs = { json = { encode = function(state) world.state = state; return "{}" end },
			fs = { attributes = function(path)
				if world.unreadable == path then error("denied") end
				return { mode = world.dirs[path] and "directory" or "file" }
			end },
			webview = { usercontent = { new = function() return { setCallback = function() end } end } } }
		local ok, err = xpcall(function()
			world.window = require("hotstrings.ui.hotstrings_config_window")
			if setup then setup(world) end
			function world.render()
				world.window.close()
				world.window.open()
				world.options.on_navigation("didFinishNavigation")
				return world.state
			end
			--- The category entry of one name, nil when the page is not sent it.
			function world.category(name)
				for _, entry in ipairs(world.state.categories) do
					if entry.name == name then return entry end
				end
			end
			function world.names(group)
				local out = {}
				for _, entry in ipairs(world.state.categories) do
					if entry.group == group then out[#out + 1] = entry.name end
				end
				return out
			end
			run(world)
		end, debug.traceback)
		_G.hs = saved_hs
		if not ok then error(err, 0) end
	end)
end

local BUILTIN = { "magickey", "autocorrection", "rolls", "sfbsreduction", "distancesreduction", "personal" }
local TITLES = { "hs_config.cat_magickey", "hs_config.cat_autocorrection", "hs_config.cat_rolls",
	"hs_config.cat_sfbs", "hs_config.cat_distances", "hs_config.cat_personal" }





-- ===============================
-- ===============================
-- ======= 2/ Built-ins ==========
-- ===============================
-- ===============================

helpers.describe("hotstring settings window: built-in categories", function()
	helpers.it("lists them in menu order with their labels, the colours and the global delay", function()
		with_state(nil, function(world)
			local state = world.render()
			helpers.assert_eq(world.names("common"), BUILTIN)
			for index, title in ipairs(TITLES) do helpers.assert_eq(state.categories[index].title, title) end
			helpers.assert_eq(state.groups, { { key = "common", label = "hs_config.group_common" } })
			helpers.assert_eq(state.global_default_delay_ms, 750)
			helpers.assert_eq(state.disabled_entries, { "off" })
			helpers.assert_true(#state.presets > 0)
			for _, preset in ipairs(state.presets) do
				helpers.assert_true(preset.hex:sub(1, 1) == "#" and preset.label ~= nil)
			end
		end)
	end)

	helpers.it("adds each loaded language's categories with the language's name", function()
		with_state(function(world)
			world.window.setup({ language_packs = function()
				return { { id = "french", locale = "fr", categories = { "autocorrection", "slang" } },
					{ id = "xx", locale = "zz", categories = { "rolls" } } }
			end })
			world.window.setup({ language_packs = "not a function" })
		end, function(world)
			world.render()
			local french = world.category("french_autocorrection")
			helpers.assert_eq(french.title, "hs_config.cat_autocorrection — Français")
			helpers.assert_eq(world.category("french_slang").title, "slang — Français")
			helpers.assert_eq(world.category("xx_rolls").title, "hs_config.cat_rolls — zz")
			helpers.assert_eq(#world.names("common"), 9)
		end)
	end)

	helpers.it("fails loudly when the shared default delay is missing", function()
		with_state(nil, function(world)
			world.default_delay = "750"
			world.window.open()
			local ok, err = pcall(world.options.on_navigation, "didFinishNavigation")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "expected a number")
			helpers.assert_eq(world.state, nil)
		end)
	end)

	helpers.it("sends effective, default and overridden values, in milliseconds", function()
		with_state(function(world)
			world.effective.rolls = { delay = 0.2506, color = "#111111", show_tooltip = false }
			world.defaults.rolls = { delay = 0.1004, color = "#222222", priority = 20 }
			world.overrides.rolls = { delay = 0.25, color = "#111111", show_tooltip = false, priority = 60 }
			world.priorities.rolls = 10
			world.sections.rolls = { { name = "s1", description = "One" }, { name = "s2", description = "Two" } }
			world.effective["rolls/s1"] = { delay = 0.0016, color = "#333333", show_tooltip = true }
			world.defaults["rolls/s1"] = { delay = 2, color = "#444444", priority = 30 }
			world.overrides["rolls/s1"] = { delay = 1, color = "#333333", show_tooltip = true, priority = 70 }
		end, function(world)
			world.render()
			local entry = world.category("rolls")
			local sections = entry.sections
			entry.sections = nil
			helpers.assert_eq(entry, { name = "rolls", group = "common", title = "hs_config.cat_rolls",
				delay_ms = 251, delay_default_ms = 100, delay_overridden = true, color = "#111111",
				color_default = "#222222", color_overridden = true, show_tooltip = false,
				show_tooltip_overridden = true, priority = 60, priority_default = 20,
				priority_overridden = true })
			helpers.assert_eq(sections[1], { name = "s1", title = "One", delay_ms = 2,
				delay_default_ms = 2000, delay_overridden = true, color = "#333333", color_default = "#444444",
				color_overridden = true, show_tooltip = true, show_tooltip_overridden = true, priority = 70,
				priority_default = 30, priority_overridden = true })
			helpers.assert_eq(sections[2], { name = "s2", title = "Two", delay_ms = 0, delay_default_ms = 0,
				delay_overridden = false, show_tooltip = false, show_tooltip_overridden = false,
				color_overridden = false, priority = 10, priority_default = 10, priority_overridden = false })
		end)
	end)
end)

helpers.describe("hotstring settings window: built-in categories (2)", function()
	helpers.it("shows an unset value as zero, previewed, and with the source's priority", function()
		with_state(function(world)
			world.priorities.magickey = 10
			world.sections.magickey = { { name = "s", description = "S" } }
		end, function(world)
			world.render()
			local entry = world.category("magickey")
			helpers.assert_eq({ entry.delay_ms, entry.delay_default_ms, entry.priority, entry.priority_default },
				{ 0, 0, 10, 10 })
			helpers.assert_eq({ entry.delay_overridden, entry.color_overridden, entry.show_tooltip,
				entry.show_tooltip_overridden, entry.priority_overridden }, { false, false, true, false, false })
			helpers.assert_eq(entry.sections[1].show_tooltip, true)
		end)
		with_state(function(world)
			world.defaults.magickey = { priority = 40 }
			world.sections.magickey = { { name = "s", description = "S" } }
			world.defaults["magickey/s"] = { priority = 45 }
		end, function(world)
			world.render()
			local entry = world.category("magickey")
			helpers.assert_eq({ entry.priority, entry.priority_default }, { 40, 40 })
			helpers.assert_eq({ entry.sections[1].priority, entry.sections[1].priority_default }, { 45, 45 })
		end)
	end)

	helpers.it("leaves the priority empty when the engine cannot tell", function()
		for _, keymap in ipairs({ {}, { source_priority = function() error("x") end } }) do
			with_state(function()
				package.loaded["hotstrings.engine.expander"] = keymap
			end, function(world)
				world.render()
				helpers.assert_eq(world.category("rolls").priority, nil)
				helpers.assert_eq(world.category("rolls").delay_ms, 0)
			end)
		end
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Personal ===========
-- ===============================
-- ===============================

local Files = require("hotstrings.engine.catalogue.personal_files")

--- One adopted personal file the reader parses as `parsed`.
local function adopt(world, name, label, parsed)
	local id = Files.describe({ name }).id
	local path = "/p/" .. name
	world.adoptions[#world.adoptions + 1] = { owner = id, path = path,
		source = { label = label, components = { "dir", name } } }
	world.files[path] = parsed
	return id
end

helpers.describe("hotstring settings window: personal files", function()
	helpers.it("lists each readable file with its own metadata and unavailable fields", function()
		local ids = {}
		with_state(function(world)
			ids.a = adopt(world, "a.toml", "Work", { sections_order = { "x", "-", "y" },
				sections = { x = { description = "Ex" } },
				meta = { delay = 0.4, color = "#010101", show_tooltip = false, priority = 55,
					sections = { x = { delay = 0.2, color = "#020202", show_tooltip = true, priority = 65 } } } })
			ids.b = adopt(world, "b.toml", "", {})
			adopt(world, "c.toml", "C", "uncommitted")
			adopt(world, "d.toml", "D", "raise")
			world.effective[ids.a] = { delay = 0.3, color = "#999999" }
			world.effective[ids.a .. "/x"] = { delay = 0.1 }
			world.bindings[ids.a] = { record = { content = "bytes" } }
			world.overrides[ids.a] = { color = "#legacy" }
			world.priorities[ids.a] = 50
			world.priorities.personal = 48
		end, function(world)
			local state = world.render()
			helpers.assert_eq(state.groups[2], { key = "personal", label = "hs_config.group_personal" })
			helpers.assert_eq(world.names("personal"), { ids.a, ids.b })
			local entry = world.category(ids.a)
			helpers.assert_eq(entry.title, "Work")
			helpers.assert_eq({ entry.delay_ms, entry.delay_default_ms, entry.color, entry.color_default },
				{ 300, 400, "#999999", "#010101" })
			helpers.assert_eq({ entry.delay_overridden, entry.color_overridden }, { false, false })
			helpers.assert_eq({ entry.priority, entry.priority_default, entry.readonly }, { 55, 55, false })
			helpers.assert_eq(entry.readonly_metadata, { content = "bytes", section = "", legacy = "#legacy" })
			helpers.assert_eq(entry.readonly_metadata_reason, "menu.hotstrings.personal_metadata_unavailable")
			local x, y = entry.sections[1], entry.sections[2]
			helpers.assert_eq({ x.name, x.title, y.name, y.title, #entry.sections }, { "x", "Ex", "y", "y", 2 })
			helpers.assert_eq({ x.delay_ms, x.delay_default_ms, x.color_default, x.priority, x.priority_default },
				{ 100, 200, "#020202", 65, 65 })
			helpers.assert_eq({ x.delay_overridden, x.color_overridden, x.priority_overridden }, { false, false, false })
			helpers.assert_eq(x.readonly_metadata, { content = "bytes", section = "x", legacy = "#legacy" })
			helpers.assert_eq(x.readonly_metadata_reason, "menu.hotstrings.personal_metadata_unavailable")
			helpers.assert_eq({ y.priority, y.delay_default_ms }, { 50, 0 })
			helpers.assert_eq(world.asked[ids.a], true, "a file's own priority tier")
			local other = world.category(ids.b)
			helpers.assert_eq(other.title, "b.toml — menu.hotstrings.personal_source_unavailable",
				"the file name when it has no label")
			helpers.assert_eq(other.readonly, true)
			helpers.assert_eq(other.readonly_metadata, nil)
		end)
	end)

	helpers.it("says a file without a binding cannot be edited", function()
		local id
		with_state(function(world)
			id = adopt(world, "a.toml", "Work", {})
		end, function(world)
			world.render()
			helpers.assert_eq(world.category(id).title,
				"Work — menu.hotstrings.personal_source_unavailable")
		end)
	end)

	helpers.it("has no personal group when no file can be read", function()
		with_state(function(world) adopt(world, "c.toml", "C", "uncommitted") end, function(world)
			local state = world.render()
			helpers.assert_eq(#state.groups, 1)
			helpers.assert_eq(#state.categories, 6)
			helpers.assert_contains(world.errors[1], "/p/c.toml")
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 4/ Extensions =========
-- ===============================
-- ===============================

local function extension_world(world)
	world.dirs["/ext"] = { "zed", ".hidden", "alpha", "note.txt", "bare", "denied" }
	world.unreadable = "/ext/denied"
	for _, name in ipairs({ "zed", "alpha", "bare", ".hidden" }) do world.dirs["/ext/" .. name] = {} end
	world.dirs["/ext/alpha/hotstrings"] = { "b.toml", "a.toml", "_private.toml", "readme.txt",
		"a.backup-20250101-000000.toml", "bad.toml", "a.toml.bak" }
	world.dirs["/ext/zed/hotstrings"] = { "z.toml" }
	world.dirs["/ext/.hidden/hotstrings"] = { "h.toml" }
	world.manifests["/ext/alpha/manifest.toml"] = {
		'[extension]\r\nnickname = "no"\r\nname = "Alpha Pack"\r\nname = "Second"\r\n', "ok" }
	local base = "/ext/alpha/hotstrings/"
	world.files[base .. "a.toml"] = { sections_order = { "s" }, sections = {},
		meta = { delay = 0.6, color = "#0a0a0a", priority = 33, show_tooltip = false,
			sections = { s = { delay = 0.7, color = "#0b0b0b", show_tooltip = true, priority = 34 } } } }
	world.files[base .. "b.toml"] = { sections_order = { "t" } }
	world.files[base .. "bad.toml"] = "uncommitted"
	world.files["/ext/zed/hotstrings/z.toml"] = {}
	-- Everything the listing must skip parses, so wrongly reading it would show.
	for _, name in ipairs({ "_private.toml", "readme.txt", "a.backup-20250101-000000.toml", "a.toml.bak" }) do
		world.files[base .. name] = {}
	end
	for _, folder in ipairs({ ".hidden", "note.txt", "denied" }) do
		world.dirs["/ext/" .. folder .. "/hotstrings"] = { "h.toml" }
		world.files["/ext/" .. folder .. "/hotstrings/h.toml"] = {}
	end
	world.window.setup({ extensions_dir = "/ext" })
	world.window.setup({ extensions_dir = "" })
	world.window.setup({ extensions_dir = 4 })
end

helpers.describe("hotstring settings window: extensions", function()
	helpers.it("lists each extension's readable files under its own group", function()
		with_state(extension_world, function(world)
			world.effective["ext.alpha"] = { delay = 0.8 }
			world.effective["ext.alpha/s"] = { delay = 0.9 }
			world.overrides["ext.alpha"] = { delay = 0.8 }
			world.overrides["ext.alpha/s"] = { color = "#123456" }
			world.priorities["ext.alpha"] = 30
			local state = world.render()
			helpers.assert_eq(state.groups[2], { key = "ext:alpha", label = "Alpha Pack" })
			helpers.assert_eq(state.groups[3], { key = "ext:zed", label = "zed" })
			helpers.assert_eq(#state.groups, 3)
			helpers.assert_eq(world.names("ext:alpha"), { "ext:alpha:a", "ext:alpha:b" })
			local a = world.category("ext:alpha:a")
			helpers.assert_eq({ a.title, a.ext_id, a.ext_path }, { "a", "alpha", "/ext/alpha/hotstrings/a.toml" })
			helpers.assert_eq({ a.delay_ms, a.delay_default_ms, a.color_default, a.priority, a.delay_overridden },
				{ 800, 600, "#0a0a0a", 33, true })
			local s = a.sections[1]
			helpers.assert_eq({ s.delay_ms, s.delay_default_ms, s.color_default, s.priority, s.color_overridden },
				{ 900, 700, "#0b0b0b", 34, true })
			local b = world.category("ext:alpha:b")
			helpers.assert_eq({ b.priority, b.delay_default_ms, b.sections[1].priority }, { 30, 0, 30 })
			helpers.assert_eq(world.ext_resolved[1], { "alpha", "/ext/alpha/hotstrings/a.toml", "" })
			helpers.assert_eq(world.ext_resolved[2], { "alpha", "/ext/alpha/hotstrings/a.toml", "s" })
			helpers.assert_contains(table.concat(world.errors, "\n"), "Extension TOML omitted")
		end)
	end)

	helpers.it("names an extension by its folder when its manifest cannot be read", function()
		for _, answer in ipairs({ "raise", { nil, "error", "io" }, { nil, "ok" }, { "title = 1", "ok" } }) do
			with_state(extension_world, function(world)
				world.manifests["/ext/alpha/manifest.toml"] = answer
				helpers.assert_eq(world.render().groups[2].label, "alpha")
				local logged = table.concat(world.errors, "\n"):find("manifest", 1, true) ~= nil
				helpers.assert_eq(logged, answer == "raise" or answer[1] == nil)
				if answer == "raise" or answer[3] then
					helpers.assert_contains(table.concat(world.errors, "\n"),
						answer == "raise" and "manifest raised" or answer[3])
				end
			end)
		end
	end)

	helpers.it("has no extension group without a folder or a readable file", function()
		with_state(nil, function(world)
			world.dirs[""] = { "x" }
			helpers.assert_eq(#world.render().groups, 1)
		end)
		with_state(extension_world, function(world)
			world.files = {}
			helpers.assert_eq(#world.render().groups, 1)
		end)
	end)
end)
