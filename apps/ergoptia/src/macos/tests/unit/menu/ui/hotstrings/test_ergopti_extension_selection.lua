--- tests/unit/menu/ui/hotstrings/test_ergopti_extension_selection.lua

--- ==============================================================================
--- MODULE: Shipped Ergopti Native Feature Menu (macOS)
--- DESCRIPTION:
--- Joins real shipped discovery, TOML registration, the menu callback, canonical
--- persistence and the actual keyDown callback; only native OS APIs are stubbed.
--- ==============================================================================

local helpers = require("tests.helpers")
local CaptionFixture = require("tests.support.hotstrings.parent_caption_fixture")
require("tests.lua.ergopti_extension_selection_contract").run(helpers)

--- Provides the real files beneath a shipped scanner root.
--- @return table Scanner filesystem collaborators.
local function scanner_io()
	local lfs = require("lfs")
	local function list(path, mode)
		local out = {}
		for name in lfs.dir(path) do
			local full = path .. "/" .. name
			if name ~= "." and name ~= ".." and lfs.attributes(full, "mode") == mode then out[#out + 1] = full end
		end
		table.sort(out)
		return out
	end
	return {
		list_dirs = function(path) return list(path, "directory") end,
		list_files = function(path) return list(path, "file") end,
		read_file = function(path)
			local file = io.open(path, "r")
			if not file then return nil end
			local content = file:read("*a"); file:close(); return content
		end,
	}
end

--- A physical J press delivered to the production keyDown event tap.
--- @return table
local function physical_j()
	local event = { text = "j" }
	function event:getProperty() return 0 end
	function event:getKeyCode() return 38 end
	function event:getFlags() return {} end
	function event:getCharacters() return self.text end
	function event:setUnicodeString(text) self.text, self.remapped = text, true end
	return event
end

--- The expander's window helpers, on a desktop without a window to ignore.
--- @return table
local function window_free_utils()
	return setmetatable({
		is_ignored_window = function() return false, 0 end,
		window_mode_admits = function() return false end,
		is_secure_field = function() return false end,
		start_ignored_win_tracking = function() return 1 end,
	}, { __index = function() return function() return true end end })
end

helpers.describe("Shipped Ergopti menu without a physical replacement", function()
	helpers.it("(ergopti-extension-selection) persists the actual repeat gate, reloads it and rolls back refusals", function()
		helpers.with_stub_scope({ "hotstrings.engine.expander", "hotstrings.engine.expander.init", "hotstrings.engine.expander.state",
			"hotstrings.engine.expander.utils", "hotstrings.engine.expander.expander", "ai.engine.bridge",
			"hotstrings.engine.catalogue.extension_packs", "settings.engine.preferences.preferences", "core.i18n.engine.i18n", "core.fs.adapters.storage", "core.fs.adapters.file_system" }, function()
			package.loaded["hotstrings.engine.expander.utils"] = window_free_utils()
			local native = require("tests.stubs.hs").eventtap
			local eventtap, taps = {}, {}
			for key, value in pairs(native) do eventtap[key] = value end
			eventtap.new = function(types, callback)
				local tap = { callback = callback, enabled = false }
				function tap:start() self.enabled = true; return self end
				function tap:stop() self.enabled = false; return self end
				function tap:isEnabled() return self.enabled end
				taps[#taps + 1] = tap
				return tap
			end
			local Keymap = helpers.load_with_stubs("hotstrings.engine.expander", { eventtap = eventtap })
			package.loaded["core.i18n.engine.i18n"] = setmetatable({ build_language_menu_items = function() return {} end },
				{ __index = require("core.i18n.engine.i18n") })
			local FixtureFiles = require("tests.support.file_system_write_stub")
			package.loaded["core.fs.adapters.file_system"] = setmetatable({
				read = function(path) return FixtureFiles.read_with_status(path) end,
			}, { __index = FixtureFiles })
			package.loaded["hotstrings.engine.catalogue.config"] = {
				get_user_override = function() return nil end,
				resolve = function() return { delay = 0.5, has_override = false } end,
			}
			local Packs = require("hotstrings.engine.catalogue.extension_packs")
			Packs._reset()
			local found = Packs.discover({ { pack = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("layouts.registry") .. "/ergopti" } }, scanner_io())
			helpers.assert_eq(#found, 1, "the shipped pack needs no installed-layout record")
			local common = helpers.shared("hotstrings/data/catalogue/magickey.toml")
			local path, sources = Packs.route("magickey", common)
			helpers.assert_true(Keymap.load_toml("magickey", path, sources))
			local suffix_path = Packs.route("french_distancesreduction", nil)
			helpers.assert_true(Keymap.load_toml("french_distancesreduction", suffix_path))
			CaptionFixture.install(require("core.i18n.engine.i18n"))
			package.loaded["menu.ui.builder.builder"] = nil
			local Registry = require("hotstrings.engine.expander.registry")
			local Hotstrings = require("hotstrings.ui.menu.hotstrings")
			local Preferences = require("settings.engine.preferences.preferences")
			local neutral = Preferences.project_hotstring_preferences({}, Registry.list_groups(), Keymap.get_sections)
			-- 2026-11-22: the magic key is only the configured character, so the
			-- Ergopti extension ships no replace section any more.
			helpers.assert_nil(neutral.section_states.magickey.replace, "no replace section is offered")
			for _, section in ipairs(Keymap.get_sections("magickey")) do
				helpers.assert_true(section.name ~= "replace", "the shipped magic key catalogue has no replace section")
			end
			helpers.assert_eq(neutral.section_states.magickey.repeat_corrections, false,
				"fresh canonical absence keeps the repeat section opt-in")
			local prefs_file = os.tmpname()
			os.remove(prefs_file)
			local refuse, saves = false, 0
			local ctx = { hotfiles = { "magickey", "french_distancesreduction" }, extension_packs = found, keymap = Keymap,
				-- The Hotstrings master on: an off category greys every row of its
				-- submenu (category-off rule), the extension's included.
				state = { hotstrings = { magickey = true, french_distancesreduction = true }, keymap = true,
					delays = {} }, paused = false,
				config = { log_level = 2 }, base_dir = helpers.driver_root(),
				get_group_name = function(name) return name end,
				build_language_menu_items = function() return {} end,
				applyTriggerChar = function(text) return text end,
				updateMenu = function() end,
			}
			ctx.save_prefs = function()
				saves = saves + 1
				if refuse then return false end
				return Preferences.save(prefs_file, ctx.state, ctx.hotfiles, { keymap = Keymap })
			end
			-- The extension's magic key row: the repeat section, beside the suffixes.
			local function row()
				local suffix = Keymap.get_sections("french_distancesreduction")[1]
				local locale = require("core.i18n.engine.i18n").get_locale()
				local suffix_title = suffix.description[locale] or suffix.description.en
				local by_extension = Hotstrings.bound_sections(ctx)
				for _, candidate in ipairs(Hotstrings.build_bound_section_rows(ctx, by_extension.ergopti)) do
					if type(candidate.label) == "string" and candidate.label ~= ""
						and not candidate.label:find(suffix_title, 1, true) then return candidate end
				end
			end
			local ok, err = pcall(function()
				local initial = row()
				helpers.assert_type(initial, "table", "the repeat section draws an actual extension row")
				local tree = require("menu.ui.builder.builder").generate(ctx, { hotstrings = Hotstrings },
					setmetatable({}, { __index = function() return function() end end }))
				local extension_title = string.format(require("core.i18n.engine.i18n").get("menu.extensions.hotstrings_of"), "Ergopti+")
				local function find(rows, title)
					for _, candidate in ipairs(rows or {}) do
						if candidate.title == title then return candidate end
						local nested = find(candidate.menu, title)
						if nested then return nested end
					end
				end
				local extension
				local function find_extension(rows)
					for _, candidate in ipairs(rows or {}) do
						if type(candidate.title) == "string" and candidate.title:sub(1, #extension_title) == extension_title then
							extension = candidate
						end
						find_extension(candidate.menu)
					end
				end
				find_extension(tree)
				helpers.assert_type(extension, "table", "the actual native renderer shows the shipped extension")
				helpers.assert_type(find(extension.menu, initial.label), "table", "the localized repeat row is inside Ergopti")
				local suffix = Keymap.get_sections("french_distancesreduction")[1]
				local locale = require("core.i18n.engine.i18n").get_locale()
				local suffix_title = suffix.description[locale] or suffix.description.en
				helpers.assert_type(find(extension.menu, suffix_title .. " (24)"), "table",
					"all suffixes are visible in the extension's actual category subtree")
				helpers.assert_true(type(initial.action) == "function")
				-- A pause stops typing, not configuration (EDD-1): the extension's
				-- rows commit without consulting the pause owner (edd1-paused-writes).
				ctx.is_paused = function() error("the extension rows do not read the pause") end
				helpers.assert_true(initial.action())
				helpers.assert_eq(Registry.is_section_enabled("magickey", "repeat_corrections"), true)
				local saved = Preferences.load(prefs_file)
				helpers.assert_eq(saved.section_states.magickey.repeat_corrections, true, "the repeat section is persisted")
				-- No section remaps a physical key into the magic key (2026-11-22).
				local event = physical_j(); taps[1].callback(event)
				helpers.assert_eq(event.text, "j", "no physical key becomes the magic key")
				helpers.assert_nil(event.remapped)
				refuse = true
				helpers.assert_eq(initial.action(), false)
				helpers.assert_eq(Registry.is_section_enabled("magickey", "repeat_corrections"), true, "save refusal rolls back native and cache")
				refuse = false
				helpers.assert_true(Registry.disable_section("magickey", "repeat_corrections"))
				helpers.assert_true(Registry.apply_hotstring_preferences(saved))
				helpers.assert_eq(Registry.is_section_enabled("magickey", "repeat_corrections"), true, "canonical boot projection restores the repeat section")
				helpers.assert_true(initial.action())
				helpers.assert_true(Registry.enable_section("magickey", "text_expansion_symbols"))
				local bound = Hotstrings.bound_sections(ctx)
				helpers.assert_true(Hotstrings.build_extension_bulk_actions(ctx, {}, bound.ergopti)[1].action())
				helpers.assert_eq(Registry.is_section_enabled("magickey", "repeat_corrections"), true)
				helpers.assert_true(Hotstrings.build_extension_bulk_actions(ctx, {}, bound.ergopti)[1].action())
				helpers.assert_eq(Registry.is_section_enabled("magickey", "repeat_corrections"), false)
				helpers.assert_eq(Registry.is_section_enabled("magickey", "text_expansion_symbols"), true,
					"extension bulk disable preserves the unrelated common symbol choice")
				helpers.assert_eq(Registry.is_group_enabled("magickey"), true)
				local before = saves
				helpers.assert_true(Registry.disable_group("magickey"))
				helpers.assert_eq(initial.action(), false, "a retained callback loses admission when its category closes")
				helpers.assert_eq(saves, before)
			end)
			os.remove(prefs_file)
			Packs._reset()
			if not ok then error(err, 0) end
		end)
	end)

	-- A category read by one owner and unknown to another is offered for deletion:
	-- the switch of a language pack was lost that way on Windows.
	helpers.it("knows every language pack switched on at the next start", function()
		-- The AI and hotstring owners keep the state of the first keymap they served.
		local owners = { "settings.engine.preferences.preferences", "settings.engine.migration.outdated",
			"core.fs.adapters.storage", "core.fs.adapters.file_system" }
		for name in pairs(package.loaded) do
			if name:match("^ai%.") or name:match("^hotstrings%.") then owners[#owners + 1] = name end
		end
		helpers.with_stub_scope(owners, function()
			package.loaded["hotstrings.engine.expander.utils"] = window_free_utils()
			local Keymap = helpers.load_with_stubs("hotstrings.engine.expander", {})
			local FixtureFiles = require("tests.support.file_system_write_stub")
			package.loaded["core.fs.adapters.file_system"] = setmetatable({
				read = function(path) return FixtureFiles.read_with_status(path) end,
			}, { __index = FixtureFiles })
			local Languages = require("hotstrings.engine.languages")
			local Boot = require("hotstrings.engine.common_hotstrings_boot")
			local Packs = require("hotstrings.engine.catalogue.extension_packs")
			Packs._reset()
			Packs.discover({ { pack = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("layouts.registry") .. "/ergopti" } }, scanner_io())
			local index = scanner_io().read_file(helpers.shared("hotstrings/data/catalogue/_index.toml"))
			local groups, paths, build_sections, carried, choices = {}, {}, {}, {}, {}
			local function load_group(id, path, sections)
				helpers.assert_true(Boot.load(Keymap, id, path, sections, groups, paths).committed, id .. " loads")
				carried[id], choices[id] = true, true
			end
			for _, pack in ipairs(Languages.packs(require("core.text.engine.toml_codec").decode(index))) do
				for _, stem in ipairs(pack.categories) do
					local id = Languages.group_id(pack.id, stem)
					local own = helpers.shared("hotstrings/data/catalogue/" .. pack.id .. "/" .. stem .. ".toml")
					local path, sections = Packs.route(id, own)
					load_group(id, path, sections)
					build_sections[id] = path == own and sections == nil
				end
				-- And the category a layout extension alone carries.
				for _, route in ipairs(Packs.unbundled_routes(carried)) do
					if route.path and route.category:sub(1, #pack.id + 1) == pack.id .. "_" then
						load_group(route.category, route.path, route.section_sources)
					end
				end
			end
			helpers.assert_true(choices.french_distancesreduction, "the extension's own category is among them")
			local path = os.tmpname()
			local ok, err = pcall(function()
				local file = assert(io.open(path, "wb"))
				assert(file:write("[hotstrings.groups]\nremoved_category = true\n")); assert(file:close())
				local Preferences = require("settings.engine.preferences.preferences")
				helpers.assert_true(Preferences.save(path, { hotstrings = choices, keymap = true, delays = {} }, groups, { keymap = Keymap }))
				local Catalogue = require("hotstrings.engine.matcher.choice_catalogue")
				helpers.assert_true(Catalogue.publish(Catalogue.loaded(Keymap.get_sections, build_sections, function() return false end)))
				local state = Preferences.load(path)
				for _, id in ipairs(groups) do helpers.assert_eq(state.hotstrings[id], true, id .. " is still on") end
				local offered = {}
				for _, key in ipairs(require("settings.ui.menu.unused_keys_cleanup").find(path).keys) do
					offered[#offered + 1] = table.concat(key.path, ".")
				end
				helpers.assert_eq(offered, { "hotstrings.groups.removed_category" }, "only what no owner knows is offered")
			end)
			os.remove(path)
			Packs._reset()
			if not ok then error(err, 0) end
		end)
	end)
end)
