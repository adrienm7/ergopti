--- hotstrings/ui/menu/hotstrings.lua

--- ==============================================================================
--- MODULE: Linux Menu Hotstrings Submenu
--- DESCRIPTION:
--- Builds the tray's Hotstrings submenu from the shared manifest: the
--- categories and their sections, the languages, the personal files and
--- folders, the extensions, the magic key, repeat key, preview and delay
--- settings, and the programmable hotstrings.
--- ==============================================================================

local M = {}

local SaveFailure = require("settings.engine.publication.save_failure")
local LabelValue = require("core.i18n.engine.label_value")
local Logger = require("core.logger.engine.shim")
local Extensions = require("hotstrings.engine.extensions")
local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")
local PersonalFileMenu = require("menu.engine.personal_files")
local RowEntries = require("menu.engine.rows.row_entries")
local Languages = require("hotstrings.engine.languages")
local LocaleTable = require("_generated.locale_table")
local LocaleVariants = require("_generated.locale_variants")
local MagicKey = require("hotstrings.engine.magic_key")
local MagicFrame = require("menu.engine.frames.magic_frame")
local PersonalInfoSource = require("menu.engine.frames.personal_info_source")
local PreviewSettings = require("hotstrings.engine.preview_settings")
local RepeatKey = require("hotstrings.engine.repeat_key")
local ProgrammableHotstrings = require("hotstrings.ui.menu.programmatic_hotstrings")
local ProgrammableMenuPolicy = require("menu.engine.programmable_hotstrings")
local COMMAND = require("settings._generated.keys").COMMAND
local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")
if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end

local prompt_text_async = require("menu.ui.builder.dialogs").prompt_text_async
local show_error = require("menu.ui.builder.dialogs").show_error
local ask_yes_no = require("menu.ui.builder.dialogs").ask_yes_no
local plain_markup = require("menu.ui.builder.dialogs").plain_markup

local LOG = "hotstrings.ui.menu.hotstrings"

--- Flag and native name of a locale code, from the generated locale table.
--- @param code string
--- @return string
local function language_label(code)
	return Languages.label(code, LocaleTable)
end

--- Keeps the catalogue order and drops leading, repeated and trailing
--- separators, so a section drawn elsewhere (an extension's) never leaves an
--- empty band between two rules.
--- @param entries table Ordered entries.
--- @param is_separator function Whether one entry is a separator.
--- @return table
local function collapse_separators(entries, is_separator)
	local result = {}
	for _, entry in ipairs(entries) do
		if not is_separator(entry) or #result > 0 and not is_separator(result[#result]) then
			result[#result + 1] = entry
		end
	end
	if #result > 0 and is_separator(result[#result]) then result[#result] = nil end
	return result
end

-- Delays are stored in seconds and typed in milliseconds: seconds is what the
-- cascade and the TOMLs speak, milliseconds is what a person means by "wait a
-- bit longer". The conversion happens only at this boundary.
local MS_PER_SEC = 1000

-- The category id of the user's own hotstrings — the stem of personal.toml, and
-- the same name the editor bridge writes under. Named here so the default-section
-- picker reads the sections of that pack rather than guessing at a spelling.
local PERSONAL_CATEGORY = "personal"

--- Delegates the personal-information editor source admission to the shared module.
--- @return function|nil current
--- @return function|nil template
local function personal_info_editor_source()
	return PersonalInfoSource.read(ManifestMenu)
end

--- Whether any hotstring can expand: a category gate open, or the dynamic
--- hotstrings (dates, @-tags) on. The state the Hotstrings switch and its
--- parent row show on this driver, where the master is that set of gates
--- rather than a flag of its own. It used to be « every category on », so the
--- wizard's recommendation, which opens one category, showed the switch
--- unchecked while ★ expanded, and a click switched every category on.
--- @param ctx table Menu context: config, dyn_hotstrings.
--- @return boolean
local function _hotstrings_on(ctx)
	local config = ctx.config
	if type(config.any_enabled) == "function" and config.any_enabled() then return true end
	local dyn = ctx.dyn_hotstrings
	return type(dyn) == "table" and type(dyn.is_enabled) == "function" and dyn.is_enabled() == true
end

--- Restores or clears the Hotstrings scope at once. Neither asks: the scope
--- owner's verified backups are the way back (the maintainer retired the
--- clear's question on 2026-09-30).
---
--- The one transaction that writes the manifest's recommended values after
--- verified backups. Deleting the explicit choices instead yields the neutral
--- state, where every catalogue is off: the opposite of the restore's label.
--- @param ctx table Menu context: paused, is_paused, dyn_hotstrings, tooltip_preview, on_menu_changed.
--- @param mode string "recommended" or "clear".
--- @return boolean committed
local function _apply_hotstrings_scope(ctx, mode)
	-- Runs while paused: a pause stops typing, not configuration (EDD-1).
	local committed = require("hotstrings.engine.catalogue.scope").apply(mode,
		{ dynamic = ctx.dyn_hotstrings, preview = ctx.tooltip_preview })
	-- The scope rewrites the hotstrings section, the dictionary leaves included: the layer follows.
	if committed == true then
		require("dictionary.engine.dictionary_layer").on_config_changed("hotstrings scope")
		require("hotstrings.engine.dynamic.typography.typography_settings").refresh("hotstrings scope")
	end
	if committed == true and type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
	return committed
end

--- Renders the rows of the hotstrings submenu that the manifest describes.
---
--- Defined BEFORE its caller: a `local function` is not hoisted
--- (project-lua-closure-before-local-nil-global).
---
--- THE GROUP CLASSIFICATION COMES FROM THE MANIFEST, and it spells the group ids
--- with underscores (`distances_reduction`) while the shared hotstring index
--- spells them without (`distancesreduction`). macOS reconciles the two by
--- comparing both forms; this does the same rather than inventing a third
--- answer. One vocabulary would be better and neither driver owns that decision.
--- @param ctx table Menu context; ctx.webview opens the settings window.
--- @param config table The hotstrings config module.
--- @return table Menu rows, empty when the renderer could not be bound.
--- Admits the whole canonical quick-delay caption map without native fallback.
--- @param root table The current published menu manifest.
--- @return table|nil Captions; unknown fields or malformed data refuse the frame.
local function parameter_delay_captions(root)
	local captions = type(root) == "table" and rawget(root, "hotstrings_delay_captions") or nil
	local keys = { default = true, magic_key = true, autocorrection = true,
		ai_acceptance = true, autocompletion = true }
	if type(captions) ~= "table" or getmetatable(captions) ~= nil then return nil end
	local count = 0
	for key, value in next, captions do
		if keys[key] ~= true or type(value) ~= "string" or value == "" then return nil end
		count = count + 1
	end
	if count ~= 5 then return nil end
	return captions
end




-- The frame snapshot and its currency check are one body shared by both drivers.
local function magic_frame_snapshot(renderer, key, expected)
	return MagicFrame.snapshot(renderer, key, expected)
end

local function magic_frame_current(renderer, snapshot)
	return MagicFrame.current(renderer, snapshot)
end

local function _manifest_hotstring_rows(ctx, config)
	if not ManifestMenu then
		Logger.warn(LOG, "Manifest renderer unavailable — the hotstrings submenu loses its declared rows.")
		return {}
	end

	local root    = ManifestMenu.get_root() or {}
	local captions = parameter_delay_captions(root)
	local boundaries = ManifestMenu.template_rows("hotstrings_parameter_boundary", {}, {}, {})
	local classes = type(root.hotstring_groups) == "table" and root.hotstring_groups or {}
	local groups  = type(config.get_groups) == "function" and (config.get_groups() or {}) or {}

	--- The group ids of one manifest class, in both spellings.
	--- @param class string "standard", "dynamic" or "ergopti".
	--- @return table Set of accepted ids.
	local function members_of(class)
		local set = {}
		for _, id in ipairs(classes[class] or {}) do
			set[id] = true
			local flattened = id:gsub("_", "")
			if flattened ~= id then set[flattened] = true end
		end
		return set
	end

	-- Each unnamed entry is reported once per tray build.
	local unnamed_reported = {}

	--- What a category or section without a name in its file is called: a
	--- translated « no name » with an error naming the id for the log, never
	--- the id itself, which reads as a defect in the menu (AGENTS.md: no silent
	--- fallback).
	--- @param kind string "category" or "section".
	--- @param id string Its id.
	--- @return string
	local function unnamed(kind, id)
		local key = kind .. ":" .. tostring(id)
		if not unnamed_reported[key] then
			unnamed_reported[key] = true
			Logger.error(LOG, "Hotstring %s '%s' has no description in its file; the tray names it as unnamed.",
				kind, tostring(id))
		end
		return i18n_safe("menu.hotstrings.unnamed_entry")
	end

	--- The name to show for a category, in the user's language.
	---
	--- The packs carry a description in 21 locales and the menu used to print the
	--- file stem, in every language: "distancesreduction" rather than "Réduction
	--- des distances". English is the fallback because it is the reference locale
	--- the others are checked against, and the stem is the last resort.
	--- @param id string Category id.
	--- @param category table|nil Category metadata from the loader.
	--- @return string
	local function category_label(id, category)
		if PersonalFiles.components(id) and category and PersonalFiles.is_descriptor(category.personal_source) then
			local descriptor = category.personal_source
			return descriptor.label ~= "" and descriptor.label or descriptor.components[#descriptor.components]
		end
		local description = category and category.description or nil
		-- A pack whose [_meta] description is a plain string, not a locale table —
		-- which is what the editor writes for personal.toml — used to fall straight
		-- through to the file stem, so the user's own hotstrings appeared as
		-- "personal (12)" while the other two drivers show "Hotstrings personnels".
		-- The category.* keys exist in all 21 locales for exactly this.
		if type(description) ~= "table" then
			local translated = i18n_safe("category." .. id)
			if translated ~= "category." .. id then return translated end
			if type(description) == "string" and description ~= "" then return description end
			return unnamed("category", id)
		end
		local locale = "en"
		local ok_i18n, i18n_mod = pcall(require, "core.i18n.engine.i18n")
		if ok_i18n and type(i18n_mod.get_locale) == "function" then
			local current = i18n_mod.get_locale()
			if type(current) == "string" and current ~= "" then locale = current end
		end
		local text = description[locale] or description.en
		if type(text) == "string" and text ~= "" then return text end
		return unnamed("category", id)
	end

	--- The display name of a section: its catalogue description in the user's
	--- language, as the macOS and Windows menus show it. Never the section id:
	--- the Arch tester read « text_expansion (530) » under « ★ key and text
	--- expansion », the row having used the id as its label.
	--- @param name string Section id.
	--- @param section table|nil The loader's section record.
	--- @return string
	local function section_label(name, section)
		local description = section and section.description or nil
		if type(description) == "table" then
			local locale = require("core.i18n.engine.i18n").get_locale()
			description = description[locale] or description.en
		end
		if type(description) == "string" and description ~= "" then return description end
		return unnamed("section", name)
	end

	--- The display name of an installed extension.
	---
	--- The loader stapled the extension's manifest name onto every category it
	--- produced, so the name is read back from any one of its packs rather than by
	--- rescanning the disk from the menu — a menu build must not do file I/O, and
	--- the tray rebuilds this on every toggle.
	--- @param extension_id string The id parsed out of a namespaced category key.
	--- @return string
	local function extension_label(extension_id)
		for _, name in ipairs(groups) do
			local id = Extensions.parse_category_key(name)
			if id == extension_id then
				local category = type(config.get_category) == "function" and config.get_category(name) or nil
				local extension = category and category.extension or nil
				if type(extension) == "table" and type(extension.name) == "string" and extension.name ~= "" then
					return extension.name
				end
			end
		end
		return extension_id
	end

	--- How many hotstrings a category is firing right now.
	---
	--- Asked of the config module, which owns the gate and section state; the
	--- fallback is only for a harness that supplies a partial config table, and it
	--- is the honest one — the total the file holds, which is what this row showed
	--- unconditionally before.
	--- @param id string
	--- @param category table|nil
	--- @return integer
	local function active_count(id, category)
		if type(config.active_count) == "function" then return config.active_count(id) end
		return (category and category.count) or 0
	end

	--- Whether every listed category's gate is open and every one of its sections
	--- is ticked: the state an « all sections » checkbox shows. A list with no
	--- category is not « all on », since there is nothing the checkbox could have
	--- switched on.
	--- @param ids table Array of category ids.
	--- @return boolean
	local function sections_all_on(ids)
		-- The same per-section question the section rows below ask: what the user
		-- ticked, not what the closed gate makes effective.
		local section_on = config.is_section_checked or config.is_section_enabled
		if #ids == 0 or type(config.is_group_enabled) ~= "function" or type(section_on) ~= "function" then
			return false
		end
		for _, id in ipairs(ids) do
			if not config.is_group_enabled(id) then return false end
			local category = type(config.get_category) == "function" and config.get_category(id) or nil
			for name in pairs(category and category.sections or {}) do
				if not section_on(id, name) then return false end
			end
		end
		return true
	end

	--- One checkbox for every section of `ids`, where a « tout activer » / « tout
	--- désactiver » pair used to be: two rows and two keys for one control, whose
	--- state the user could only guess. Ticked when all of them are on; a click
	--- switches them all to the other side in one write, each gate with them
	--- (config.set_categories_sections does it).
	--- @param ids table Array of category ids.
	--- @return table Provider row.
	local function all_sections_row(ids)
		local all_on = sections_all_on(ids)
		local action = function()
			local called, committed = false, false
			if type(config.set_categories_sections) == "function" then
				called, committed = pcall(config.set_categories_sections, ids, not all_on)
			end
			if called and committed == true then return true end
			Logger.error(LOG, "The aggregate hotstrings switch did not acknowledge durable publication.")
			SaveFailure.present(i18n_safe, function(message) show_error(message, i18n_safe("common.error_title")) end)
			return false
		end
		return ManifestMenu.check_row("hotstring_scope_checkbox", require("settings._generated.keys").COMMAND.HOTSTRING_SCOPE_ALL_SECTIONS,
			{ hotstring_scope_all_sections = action },
			{ hotstring_scope_all_on = function() return all_on end })
	end

	--- One category, as a submenu rather than a single toggle.
	---
	--- This is where roughly four fifths of the rows the other two drivers show
	--- come from, and Linux had none of them: a category was one line reading its
	--- own file stem with a tick, and its sections, its counts and its file were
	--- unreachable. Everything below comes from the loader's catalogue, which is
	--- the same parse the engine already did.
	--- @param id string Category id.
	--- @return table
	local function category_submenu(id)
		local category = (type(config.get_category) == "function") and config.get_category(id) or nil
		local on = config.is_group_enabled and config.is_group_enabled(id)
		local count = category and category.count or 0
		local personal = PersonalFiles.components(id) ~= nil
		local binding = personal and type(config.personal_file_scope_binding) == "function"
			and config.personal_file_scope_binding(id) or nil
		local function current_source()
			return not personal or type(binding) == "table" and type(binding.current) == "function"
				and binding.current() == true
		end

		local sub = {}

		local discovered = {}
		for _, name in ipairs(category and category.sections_order or {}) do
			local section = (category.sections or {})[name]
			if name == "-" or section and not section.extension then discovered[#discovered + 1] = name end
		end
		local sections = collapse_separators(discovered, function(name) return name == "-" end)
		if #sections > 0 then

			for _, name in ipairs(sections) do
				if name == "-" then
					if type(boundaries) ~= "table" or getmetatable(boundaries) ~= nil or #boundaries ~= 1
						or type(boundaries[1]) ~= "table" or getmetatable(boundaries[1]) ~= nil
						or boundaries[1].separator ~= true then
						Logger.error(LOG, "Declared hotstring section boundary unavailable.")
						return {}
					end
					for index in next, boundaries do if index ~= 1 then return {} end end
					for key in next, boundaries[1] do if key ~= "separator" then return {} end end
					sub[#sub + 1] = boundaries[1]
				else
					local section = (category.sections or {})[name]
					-- A section an extension binds is drawn in that extension's submenu.
					if section and section.extension then goto continue_section end
					-- CHECKED, not ENABLED. The two are different questions and answering
					-- both with the effective state made a switched-off category uncheck
					-- every section it holds — so the information "here is what comes back
					-- when you switch it on" disappeared, and it looked as though the
					-- per-section choices had been reset. They never were; only the screen
					-- said so.
					local section_checked = config.is_section_checked
						and config.is_section_checked(id, name)
						or (config.is_section_enabled and config.is_section_enabled(id, name))
					sub[#sub + 1] = RowEntries.switch({
						-- The count is the point of the row: a section with three entries
						-- and one with nine hundred are the same line without it.
						label    = string.format("%s (%d)", section_label(name, section), section and section.count or 0),
						checked  = section_checked and true or false,
						-- Grayed rather than hidden while the category is off: a row that
						-- disappears reads as a bug, and the user still needs to see what
						-- they will get back when they switch the category on.
						disabled = not on,
						action = function()
							local called, committed = pcall(function()
								if not current_source() then return false end
								if type(config.toggle_section) ~= "function" then return false end
								return config.toggle_section(id, name)
							end)
							if called and committed == true then
								require("menu.ui.builder.feature_notice").feature(section_label(name, section), config.is_section_checked and config.is_section_checked(id, name)
									or (config.is_section_enabled and config.is_section_enabled(id, name)) or false)
								return true
							end
							Logger.error(LOG, "Hotstring section toggle refused for '%s.%s' (%s).", id, name,
								called and "owner-not-committed" or "owner-error")
							SaveFailure.present(i18n_safe, function(message) show_error(message, i18n_safe("common.error_title")) end)
							return false
						end,
					}, name)
				end
				::continue_section::
			end
		end
		local function commit_scope(enabled)
			local called, committed = pcall(function()
				if not current_source() then return false end
				return config.set_category_scope_enabled({ id }, enabled)
			end)
			if called and committed == true then
				require("menu.ui.builder.feature_notice").feature(category_label(id, category), enabled)
				return true
			end
			Logger.error(LOG, "Hotstring category scope refused for '%s' (%s).", id,
				called and "owner-not-committed" or "owner-error")
			SaveFailure.present(i18n_safe, function(message) show_error(message, i18n_safe("common.error_title")) end)
			return false
		end
		local render_ctx = { commands = {
			[require("settings._generated.keys").COMMAND.HOTSTRING_CATEGORY_ENABLE_ALL] = function()
				return commit_scope(true)
			end,
			[require("settings._generated.keys").COMMAND.HOTSTRING_CATEGORY_DISABLE_ALL] = function()
				return commit_scope(false)
			end,
		} }
		local rendered = ManifestMenu.build("hotstring_category_menu", "Hotstrings", nil, nil,
			render_ctx, {
				["hotstring_category_file"] = function()
					if not category or not category.path then return {} end
					local source = category.path
					local row = ManifestMenu.command_row("hotstring_file_commands", require("settings._generated.keys").COMMAND.HOTSTRING_FILE_OPEN,
						{ hotstring_file_open = function() return ctx.on_open_file(source) end },
						{ hotstring_file_ready = function() return type(ctx.on_open_file) == "function" end })
					return row and { row } or {}
				end,
				["hotstring_category_sections"] = function() return sub end,
			})
		if personal then
			local controls = type(config.personal_metadata_controls) == "function" and config.personal_metadata_controls(id) or nil
			local rows = PersonalFileMenu.build({ manifest = ManifestMenu, current = current_source,
				enabled = function() return type(config.is_group_enabled) == "function" and config.is_group_enabled(id) == true end,
				available = function(field) return controls ~= nil and controls.file[field] ~= true end,
				enable = function(enabled)
					-- No `and … or`: a missing `enable_group` must never become `disable_group`.
					local lifecycle
					if enabled then lifecycle = config.enable_group else lifecycle = config.disable_group end
					if type(lifecycle) ~= "function" then
						Logger.error(LOG, "Personal file switch refused for '%s': the catalogue lacks its method.", id)
						return false
					end
					local committed = lifecycle(id) == true
					if committed then require("menu.ui.builder.feature_notice").feature(category_label(id, category), enabled) end
					return committed
				end,
				tooltip_enabled = function() return type(config.resolve) == "function" and config.resolve(id, nil).show_tooltip == true end,
				tooltip = function(value) return config.set_personal_metadata(id, nil, "show_tooltip", value) == true end,
				edit = function() return ctx.webview ~= nil and type(ctx.webview.show) == "function"
					and ctx.webview.show(require("settings._generated.keys").COMMAND.HOTSTRINGS_CONFIG_WINDOW) == true end,
				metadata_reason = function() return i18n_safe("menu.hotstrings.personal_metadata_unavailable") end,
				changed = function() if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end end,
			})
			for index = #rows, 1, -1 do table.insert(rendered, 1, rows[index]) end
		end
		if personal then
			PersonalFileMenu.apply_category_admission(rendered, {
				manifest = ManifestMenu, translate = i18n_safe, current = current_source,
			})
		end

		return RowEntries.mark({
			-- The ACTIVE count, not the file's total. A user reads this figure as
			-- "what is firing right now" and checks a disable by watching it fall;
			-- it never moved, so a fully disabled Autocorrection went on advertising
			-- every entry it would have had.
			label   = string.format("%s (%d)", category_label(id, category), active_count(id, category))
				.. (personal and not current_source() and (" — " .. i18n_safe("menu.hotstrings.personal_source_unavailable")) or ""),
			-- Never « checked (0) »: the gate stays the submenu's first row. The
			-- rule of menu.engine.labels family_checked, written inline because the
			-- composed tray root admits a closed import table.
			checked = on == true and active_count(id, category) > 0,
			submenu = rendered,
		}, id)
	end

	--- Kept as the name the callers below already use.
	--- @param name string Category id.
	--- @return table
	local function group_row(name)
		return category_submenu(name)
	end

	--- Appends every loaded group belonging to `class`.
	--- @param items table
	--- @param class string
	local function append_class(items, class)
		local want  = members_of(class)
		local added = 0
		for _, name in ipairs(groups) do
			if want[name] then
				items[#items + 1] = group_row(name)
				added = added + 1
			end
		end
		if added == 0 then
			if type(ManifestMenu.status_rows) ~= "function" then return end
			local status = ManifestMenu.status_rows("hotstrings_menu", "hotstring_categories_standard", "no_groups")
			for _, row in ipairs(type(status) == "table" and status or {}) do
				items[#items + 1] = row
			end
		end
	end

	-- "Personal" is defined by exclusion: whatever the user loaded that the
	-- manifest does not classify. Listing it any other way would need a second
	-- classification to keep in step with the first.
	local classified = {}
	for _, class in ipairs({ "standard", "dynamic", "ergopti" }) do
		for id in pairs(members_of(class)) do classified[id] = true end
	end
	-- Language-pack groups are classified by the shared index, not the manifest's
	-- group classes: they render under their language's own submenu.
	local language_packs = type(config.language_packs) == "function" and config.language_packs() or {}
	for id in pairs(Languages.groups(language_packs)) do classified[id] = true end

	--- One row per language: its native name, one « all sections » checkbox for
	--- all of its categories, then each category's submenu.
	--- @return table
	local function language_rows()
		local rows = {}
		for _, pack in ipairs(language_packs) do
			local ids = {}
			for _, stem in ipairs(pack.categories) do ids[#ids + 1] = Languages.group_id(pack.id, stem) end
			local switch, categories = all_sections_row(ids), {}
			local total = 0
			for _, id in ipairs(ids) do
				local category = type(config.get_category) == "function" and config.get_category(id) or nil
				if category then
					categories[#categories + 1] = group_row(id)
					total = total + active_count(id, category)
				end
			end
			local items = switch and ManifestMenu.template_rows("hotstring_language_frame", {}, {}, {
				hotstring_language_switch = function() return { switch } end,
				hotstring_language_categories = function() return categories end,
			})
			if items then
				local parents = ManifestMenu.template_rows("hotstring_language_parent_lua", {}, {
					hotstring_language_name = function() return language_label(pack.locale) end,
					hotstring_language_count = function() return string.format("%d", total) end,
				}, { hotstring_language_children = items })
				for _, row in ipairs(parents or {}) do rows[#rows + 1] = RowEntries.mark(row, pack.id) end
			end
		end
		return rows
	end

	--- Renders a delay for a menu label: "750 ms", or the infinity sign for 0.
	---
	--- Zero does not mean "fire instantly" — it means the trigger never expires,
	--- so the category stays armed however long the user pauses. Printing "0 ms"
	--- would read as the exact opposite of what it does.
	--- @param seconds number
	--- @return string
	local function delay_display(seconds)
		local ms = math.floor(seconds * MS_PER_SEC + 0.5)
		if ms == 0 then return i18n_safe("menu.hotstrings.infinite") end
		return ms .. " ms"
	end

	--- Asks for a delay in milliseconds and hands it on in seconds. Asynchronous:
	--- the daemon keeps reading the keyboard, so the emulation and the hotstrings
	--- type in the dialog like in any window.
	--- @param title string Already-translated dialog title.
	--- @param current_sec number
	--- @param key string Declaration of the shared value schema.
	--- @param default number|table|nil Seconds a blank answer resets to (PCK-13),
	---   or ValueCheck.INHERIT, given back for an override's blank answer.
	--- @param on_value function Receives the seconds or the INHERIT marker and
	---   returns the commit's outcome; never called when the dialog is canceled
	---   or the answer refused (the answer's continuation then returns nil).
	--- @return boolean opened
	local function prompt_delay(title, current_sec, key, default, on_value)
		return prompt_text_async(
			title,
			i18n_safe("menu.hotstrings.delay_prompt"),
			tostring(math.floor(current_sec * MS_PER_SEC + 0.5)), function(raw)
				if raw == nil then return end
				-- Refused rather than clamped, by the shared value schema: a negative or
				-- fractional millisecond is a typo, and the refusal names the accepted range.
				local ValueCheck = require("settings.engine.value_check")
				local typed = ValueCheck.parse_entry(ValueCheck.declaration(key), raw, default)
				if not typed.ok then
					Logger.warn(LOG, "Typed delay '%s' for %s refused (%s).", tostring(raw), key, typed.reason)
					show_error(ValueCheck.refusal_text(key, typed, i18n_safe), i18n_safe("dialog.value_check.title"))
					return
				end
				return on_value(typed.inherit and ValueCheck.INHERIT or typed.value)
			end) == true
	end

	--- Contains the existing durable delay owner's receipt before repainting.
	--- @param setter function|nil
	--- @return boolean committed
	local function commit_delay(setter, ...)
		local ok, committed = false, false
		if type(setter) == "function" then ok, committed = pcall(setter, ...) end
		if not ok or committed ~= true then
			Logger.error(LOG, "The hotstring delay owner refused publication.")
			SaveFailure.present(i18n_safe, function(message) show_error(message, i18n_safe("common.error_title")) end)
			return false
		end
		if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		return true
	end

	--- The row for the base expansion delay (`hotstrings.expansion_delay`) — the
	--- one every category inherits when neither it nor its sections declare one,
	--- and that the delay overrides are offsets of.
	--- @return table
	local function global_delay_row()
		local current = config.get_base_delay and config.get_base_delay() or nil
		if type(current) ~= "number" then
			Logger.error(LOG, "hotstrings_config exposes no base delay — the row cannot show a value.")
			return {
				label    = LabelValue.compose(i18n_safe, i18n_safe(captions.default), i18n_safe("menu.hotstrings.missing_value")),
				disabled = true,
			}
		end

		local overridden = config.has_base_delay_override and config.has_base_delay_override() or false
		local title = i18n_safe(captions.default)
		return {
			-- menu.settings.default_indicator carries its own leading space.
			label = LabelValue.compose(i18n_safe, title, delay_display(current))
				.. (overridden and "" or i18n_safe("menu.settings.default_indicator")),
			action = function()
				local key = require("settings.engine.value_check").KEY.HOTSTRINGS_EXPANSION_DELAY
				return prompt_delay(title, current, key, require("menu.engine.manifest_reader").default_for(key),
					function(chosen) return commit_delay(config.set_base_delay, chosen) end)
			end,
		}
	end

	--- The row for one category's default delay.
	---
	--- Reads the EFFECTIVE value through resolve() so the number matches what the
	--- settings window shows and what the engine actually applies, and writes
	--- through set_override() so both UIs share one store.
	---
	--- A category with no hotstring TOML of its own (the AI suggestion's
	--- llm_prediction) passes its default: without an override, the row shows that
	--- default rather than the inherited expansion delay, as on Windows.
	--- @param category string
	--- @param label_key string
	--- @param default_sec number|nil The category's own default in seconds.
	--- @return table
	local function category_delay_row(category, label_key, default_sec)
		local title = i18n_safe(label_key)
		local ok, resolved = pcall(config.resolve, category, nil)
		local current = ok and type(resolved) == "table" and tonumber(resolved.delay) or nil
		if current ~= nil and default_sec ~= nil and resolved.has_override ~= true then current = default_sec end
		if type(current) ~= "number" then
			Logger.error(LOG, "No resolvable delay for category '%s' — its row shows no value.", tostring(category))
			return {
				label    = LabelValue.compose(i18n_safe, title, i18n_safe("menu.hotstrings.missing_value")),
				disabled = true,
			}
		end

		local overridden = resolved.has_override == true
		return {
			label = LabelValue.compose(i18n_safe, title, delay_display(current))
				.. (overridden and "" or i18n_safe("menu.settings.default_indicator")),
			action = function()
				local ValueCheck = require("settings.engine.value_check")
				return prompt_delay(title, current, ValueCheck.KEY.HOTSTRINGS_CONFIG_ANY_DELAY, ValueCheck.INHERIT,
					function(chosen)
						-- A blank answer removes the category's own delay, so the inherited
						-- delay applies again (maintainer decision of 2026-11-22).
						if rawequal(chosen, ValueCheck.INHERIT) then
							return commit_delay(config.clear_override, category, nil, "delay")
						end
						return commit_delay(config.set_override, category, nil, "delay", chosen)
					end)
			end,
		}
	end

	local ok_term, Terminators = pcall(require, "layouts.engine.layers.terminators")
	if not ok_term then Terminators = nil end

	local params_handlers = {
		["word_expanders"] = function()
			if not boundaries then return {} end
			if not Terminators then
				Logger.error(LOG, "layouts.engine.layers.terminators unavailable — the word-delimiter submenu is skipped.")
				return {}
			end

			-- The delimiters are configuration: they run while paused (EDD-1).
			local function word_expanders_ready() return true end

			--- Captures enough catalogue state to undo a persistence failure.
			--- @return table
			local function snapshot()
				local saved = { enabled = {}, consume = {}, custom = {} }
				for _, def in ipairs(Terminators.get_terminator_defs() or {}) do
					if def.key then
						saved.enabled[def.key] = Terminators.is_terminator_enabled(def.key)
						if def.custom then
							saved.custom[#saved.custom + 1] = {
								key = def.key,
								char = type(def.chars) == "table" and def.chars[1] or nil,
								label = def.label,
								consume = def.consume == true,
							}
						else
							saved.consume[def.key] = Terminators.is_terminator_consume(def.key)
						end
					end
				end
				return saved
			end

			--- Restores a snapshot after the durable write was refused.
			--- @param saved table
			local function restore(saved)
				local custom_keys = {}
				for _, def in ipairs(Terminators.get_terminator_defs() or {}) do
					if def.key and def.custom then custom_keys[#custom_keys + 1] = def.key end
				end
				for _, key in ipairs(custom_keys) do Terminators.remove_custom_terminator(key) end
				for _, def in ipairs(saved.custom) do
					Terminators.add_custom_terminator(def.key, def.char, def.label, def.consume)
				end
				Terminators.set_terminators_enabled(saved.enabled)
				Terminators.set_terminators_consume(saved.consume)
			end

			--- Persists a mutation, rebuilding the menu only after durable success.
			--- @param saved table State from before the mutation.
			--- @return boolean
			local function commit(saved)
				local persisted = false
				if type(ctx.on_persist_terminators) == "function" then
					local called, result = pcall(ctx.on_persist_terminators)
					persisted = called and result == true
				end
				if not persisted then
					restore(saved)
					Logger.error(LOG, "Word-delimiter change was rolled back because persistence failed.")
					return false
				end
				if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
				return true
			end

			--- The CATALOGUE delimiter keys — the user's own are excluded.
			---
			--- This used to include custom ones, and its comment said so as if it
			--- were a decision. Both reference drivers skip them deliberately: a
			--- delimiter the user added by hand must not be wiped by a bulk action
			--- aimed at the shipped set.
			--- @return table Array of key strings.
			local function all_keys()
				local keys = {}
				for _, def in ipairs(Terminators.get_terminator_defs() or {}) do
					if def.key and not def.custom then keys[#keys + 1] = def.key end
				end
				return keys
			end

			--- Sets every catalogue delimiter at once.
			--- @param on boolean
			--- @return function
			local function set_all(on)
				return function()
					if not word_expanders_ready() then return false end
					local saved = snapshot()
					local changes = {}
					for _, key in ipairs(all_keys()) do
						changes[key] = on
					end
					if Terminators.set_terminators_enabled(changes) ~= true then return false end
					return commit(saved)
				end
			end

			local sub = {}

			local function reset_terminators()
				if not word_expanders_ready() then return false end
				local saved = snapshot()
				local changes, consumption = {}, {}
				for _, def in ipairs(Terminators.get_terminator_defs() or {}) do
					if def.key and not def.custom then
						changes[def.key] = def.default_enabled ~= false
						consumption[def.key] = def.consume == true
					end
				end
				if Terminators.set_terminators_enabled(changes) ~= true then return false end
				-- The consumed choice of every built-in goes back to the catalogue too.
				if Terminators.set_terminators_consume(consumption) ~= true then return false end
				return commit(saved)
			end

			-- Whether an expansion swallows each built-in delimiter: a click on its
			-- catalogue row switches it on or off, so this half has its own rows.
			local consume_rows = {}
			for _, def in ipairs(Terminators.get_terminator_defs() or {}) do
				if def.key and not def.custom and def.type ~= "separator" then
					local key = def.key
					-- The locale layer shows the magic key « ★ (ù) ».
					local label = i18n_safe(def.label_key)
					consume_rows[#consume_rows + 1] = {
						label   = label,
						checked = Terminators.is_terminator_consume(key) and true or false,
						action  = function()
							if not word_expanders_ready() then return false end
							local saved = snapshot()
							local next_consume = not Terminators.is_terminator_consume(key)
							if Terminators.set_terminators_consume({ [key] = next_consume }) ~= true or not commit(saved) then
								return false
							end
							require("menu.ui.builder.feature_notice").feature(string.format(i18n_safe("notify.word_expander_prefix"),
								label .. " " .. i18n_safe("menu.hotstrings.consumed_suffix")), next_consume)
							return true
						end,
					}
				end
			end

			for _, def in ipairs(Terminators.get_terminator_defs() or {}) do
				if def.type == "separator" then
					for _, boundary in ipairs(boundaries) do sub[#sub + 1] = boundary end
				elseif def.key then
					local key = def.key
					-- A built-in slot carries a locale key, never display text, so the
					-- row follows the active language; only a custom slot carries the
					-- literal label its user typed.
					local text = def.custom and def.label or i18n_safe(def.label_key)
					-- The live magic key: the locale layer shows a built-in label's ★
					-- as « ★ (ù) » (core/i18n set_display_provider).
					local label = text
					-- A consumed delimiter is swallowed by the expansion; an unconsumed
					-- one is typed after it. The difference is visible only in the
					-- output, so the row has to say which it is — a space that vanishes
					-- and a space that stays look like a bug either way round.
					local first_char = type(def.chars) == "table" and def.chars[1] or nil
					if first_char and Terminators.terminator_is_consumed
						and Terminators.terminator_is_consumed(first_char) then
						label = label .. " " .. i18n_safe("menu.hotstrings.consumed_suffix")
					end
					sub[#sub + 1] = RowEntries.switch({
						label   = label,
						checked = Terminators.is_terminator_enabled(key) and true or false,
						action      = function()
							local saved = snapshot()
							if Terminators.set_terminator_enabled(key,
								not Terminators.is_terminator_enabled(key)) and commit(saved) then
								require("menu.ui.builder.feature_notice").feature(string.format(i18n_safe("notify.word_expander_prefix"), label),
									Terminators.is_terminator_enabled(key))
							end
						end,
					}, key)
					if def.custom then
						local delete_row = ManifestMenu.command_row("word_expander_custom_menu", require("settings._generated.keys").COMMAND.WORD_EXPANDER_DELETE, {
							[require("settings._generated.keys").COMMAND.WORD_EXPANDER_DELETE] = function()
								local saved = snapshot()
								if Terminators.remove_custom_terminator(key) ~= true then return false end
								return commit(saved) == true
							end,
						}, { ["word_expanders_ready"] = word_expanders_ready })
						if delete_row then sub[#sub + 1] = RowEntries.mark(delete_row, key) end
					end
				end
			end

			local catalogue_rows = sub
			sub = {}
			--- Validates and stores a delimiter typed in its dialog.
			--- @param char string|nil The answer; nil when the dialog was canceled.
			--- @return boolean committed
			local function add_delimiter(char)
				if not word_expanders_ready() then return false end
				if char == nil then return false end

				-- Codepoints, not bytes: "…" is three bytes and one character, so
				-- a byte-length check would refuse most of what a user would pick.
				local codepoints = 0
				for _ in char:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
					codepoints = codepoints + 1
				end
				if codepoints ~= 1 then
					show_error(i18n_safe("dialog.magic_key.error_length"))
					return false
				end

				local consume = ask_yes_no(
					i18n_safe("dialog.hotstrings.consume_title"),
					i18n_safe("dialog.hotstrings.consume_body"),
					i18n_safe("dialog.hotstrings.consume_yes"),
					i18n_safe("dialog.hotstrings.consume_no"))
				-- nil is "nobody could be asked", which must not be stored as a No.
				if not word_expanders_ready() then return false end
				if consume == nil then return false end

				local saved = snapshot()
				if Terminators.add_custom_terminator("custom_" .. char, char, char, consume) ~= true then
					local _, reason = Terminators.validate_custom_terminator("custom_" .. char, char, char, consume)
					if reason == "character_collision" or reason == "key_collision" then
						local message = string.format(i18n_safe("editor.hotstrings.err_id_exists"), char)
						show_error(require("core.ui.ui.native_dialog").plain_markup(message), i18n_safe("dialog.hotstrings.invalid_title"))
					elseif reason == "invalid_character" then
						show_error(i18n_safe("dialog.hotstrings.invalid_body"), i18n_safe("dialog.hotstrings.invalid_title"))
					else
						SaveFailure.present(i18n_safe, function(message) show_error(message, i18n_safe("common.error_title")) end)
					end
					return false
				end
				return commit(saved) == true
			end
			local add_row = ManifestMenu.command_row("word_expander_custom_menu", require("settings._generated.keys").COMMAND.WORD_EXPANDER_ADD, {
				[require("settings._generated.keys").COMMAND.WORD_EXPANDER_ADD] = function()
					-- Asynchronous: the daemon keeps reading the keyboard, so the
					-- emulation types the delimiter in the dialog like in any window.
					return prompt_text_async(
						i18n_safe("dialog.hotstrings.new_delimiter_title"),
						i18n_safe("dialog.hotstrings.new_delimiter_prompt"),
						"", add_delimiter) == true
				end,
			}, { ["word_expanders_ready"] = word_expanders_ready })
			if add_row then sub[#sub + 1] = add_row end

			local exp_ctx = {
				commands = {
					[require("settings._generated.keys").COMMAND.WORD_EXPANDERS_ENABLE_ALL] = set_all(true),
					[require("settings._generated.keys").COMMAND.WORD_EXPANDERS_DISABLE_ALL] = set_all(false),
					[require("settings._generated.keys").COMMAND.WORD_EXPANDERS_RESTORE] = reset_terminators,
				},
				state_getters = { ["word_expanders_ready"] = word_expanders_ready },
			}
			local entries = ManifestMenu.template_rows("hotstrings_word_expander_frame", {}, {}, {
				["parameter_catalogue_entries"] = function() return catalogue_rows end,
				["parameter_consume_children"] = consume_rows,
				["parameter_custom_entries"] = function() return sub end,
			})
			if not entries then return {} end
			local rendered_expanders = ManifestMenu.build("word_expanders_menu", "HotstringsParams", nil, nil,
				exp_ctx, { ["word_expander_entries"] = function() return entries end })
			local children = ManifestMenu.native_child_rows(rendered_expanders)
			if not children then return {} end
			return ManifestMenu.template_rows("hotstrings_word_expander_parent", {},
				{ ["parameter_parent_ready"] = function() return true end },
				{ ["parameter_word_expander_children"] = children }) or {}
		end,
		["magic_key_config"] = function()
			local source = magic_frame_snapshot(ManifestMenu)
			if not source then return {} end
			local current = MagicKey.get()
			local customised = MagicKey.is_customised()
			local change = function()
					-- The prompt names the default as every UI shows the magic key.
					-- Asynchronous: the daemon keeps reading the keyboard, so the
					-- emulation types in the dialog like in any window.
					prompt_text_async(
						i18n_safe("dialog.magic_key.title"),
						require("platform.input.keycodes.key_names").fill("dialog.magic_key.prompt",
							MagicKey.display(MagicKey.default()), i18n_safe),
						current, function(chosen)
							-- nil is a canceled dialog, which must change nothing. An empty
							-- string is a user who cleared the box and pressed OK, and that is
							-- refused by validate() with its own message rather than silently
							-- treated as a cancel.
							if chosen == nil then return end
							local ok, reason = MagicKey.set(chosen)
							if not ok then
								show_error(i18n_safe(reason or "dialog.magic_key.error_empty"))
								return
							end
							if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
						end)
				end
			local reset = function()
						if not MagicKey.reset() then
							show_error(i18n_safe("dialog.magic_key.error_persist"))
							return
						end
						if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
					end
			local rows = ManifestMenu.template_rows("hotstrings_magic_trigger_frame", { magic_key_change = change, magic_key_reset = reset },
				{ magic_key_value = function() return MagicKey.display(current) end }, { magic_key_reset_if_custom = function()
					if not customised then return {} end
					local reset_source = magic_frame_snapshot(ManifestMenu, "hotstrings_magic_trigger_reset", 1)
					if not reset_source then return nil end
					local reset_rows = ManifestMenu.template_rows("hotstrings_magic_trigger_reset", { magic_key_reset = reset }, {}, {})
					if not reset_rows or not magic_frame_current(ManifestMenu, reset_source) then return nil end
					return reset_rows
				end })
			if not rows or not magic_frame_current(ManifestMenu, source) then return {} end
			return rows
		end,
		["delays_colors"] = function()
			-- A submenu, not the single row this used to be. The old row opened the
			-- settings window and stopped there, justified by a comment saying "this
			-- driver has no per-category delays to prompt for" — which was false when
			-- it was written: hotstrings_config.resolve() walks the same five-rung
			-- cascade as macOS, set_override() persists to the same file, and
			-- ergopti_hotstrings.lua consumes the resolved delay on every keystroke.
			-- The values were all there; only the prompts were missing.
			if not captions then return {} end

			local settings_row = ManifestMenu.command_row("hotstrings_delays_menu", require("settings._generated.keys").COMMAND.HOTSTRINGS_CONFIG_WINDOW, {
				hotstrings_config_window = function()
					if type(ctx.webview) ~= "table" or type(ctx.webview.show) ~= "function" then
						Logger.error(LOG, "No webview manager in the menu context — cannot open the hotstrings settings.")
						return
					end
					-- The directory name under common/ui/. "hotstrings_config" has a
					-- bridge but no page, so this row opened a window reading
					-- "Error: app 'hotstrings_config' not found" — the settings window
					-- this whole submenu points at had never once opened on Linux.
					ctx.webview.show(require("settings._generated.keys").COMMAND.HOTSTRINGS_CONFIG_WINDOW)
				end,
			}, { hotstrings_config_ready = function() return true end })
			local sub = ManifestMenu.template_rows("hotstrings_delays_frame", {}, {}, {
				["parameter_delay_config"] = function() return settings_row and { settings_row } or {} end,
				["parameter_delay_default"] = function() return { global_delay_row() } end,
				["parameter_delay_magic_key"] = function() return { category_delay_row("magickey", captions.magic_key) } end,
				["parameter_delay_autocorrection"] = function() return { category_delay_row("autocorrection", captions.autocorrection) } end,
				-- The AI suggestion's lifetime, the row Windows and macOS have too.
				["parameter_delay_ai_acceptance"] = function()
					local TooltipConfig = require("core.ui.ui.tooltip.config")
					return { category_delay_row(TooltipConfig.llm_delay_category(), captions.ai_acceptance,
						TooltipConfig.llm_timeout_default()) }
				end,
			})
			if not sub then return {} end
			return ManifestMenu.template_rows("hotstrings_delays_parent", {},
				{ ["parameter_parent_ready"] = function() return true end }, { ["parameter_delays_children"] = sub }) or {}
		end,
	}

	local personal_choices_admitted = true
	-- « Je tape aussi en » and « Ne plus jamais corriger » (common/hotstrings/engine/language_menu.lua):
	-- the languages apply at once through the matcher; a disabled entry reloads the catalogue.
	local LanguageSettings = require("hotstrings.engine.catalogue.language_settings")

	--- One list of applications: the shared submenu, the application in front addable.
	--- @param title_key string Locale key of the empty caption and of the prompt.
	--- @param counted_key string Locale key of the caption counting the applications.
	--- @param get function () -> list
	--- @param set function (list) -> boolean committed
	--- @return table rows One row holding the submenu.
	local function application_list(title_key, counted_key, get, set)
		local AppRows = require("apps.ui.menu.exclusion_rows")
		return { {
			label = AppRows.caption(#get(), { none = title_key, counted = counted_key }),
			items = AppRows.rows({
				get = get,
				set = function(list)
					local committed = set(list)
					if not committed then
						SaveFailure.present(i18n_safe, function(message) show_error(message, i18n_safe("common.error_title")) end)
					end
					return committed
				end,
				current = LanguageSettings.current_app,
				prompt = function(title, text, initial, hidden, choices, on_answer)
					return require("core.ui.ui.text_prompt").ask_async(title,
						plain_markup(text), initial, hidden, choices, on_answer)
				end,
				title = i18n_safe(title_key),
				changed = function()
					if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
				end,
			}),
		} }
	end
	local LanguageMenu = require("hotstrings.engine.language_menu")
	local function language_changed(committed)
		if not committed then
			SaveFailure.present(i18n_safe, function(message) show_error(message, i18n_safe("common.error_title")) end)
		end
		-- A language list changed: the dictionary layer may load another dictionary.
		if committed then require("dictionary.engine.dictionary_layer").on_config_changed("language menu") end
		if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		return committed
	end
	local function language_name(code) return Languages.name(code, LocaleTable) end
	-- « Typographie à la frappe »: the ports of its shared rows.
	local function typography_ports()
		local TypographySettings = require("hotstrings.engine.dynamic.typography.typography_settings")
		return {
			t = i18n_safe, settings = TypographySettings.current(), languages = TypographySettings.languages(),
			label = function(code) return Languages.label(code, LocaleTable, LocaleVariants) end,
			name = function(code) return Languages.name(code, LocaleTable, LocaleVariants) end,
			set = function(name, value) return language_changed(TypographySettings.set(name, value)) end,
		}
	end
	local providers = {
		["hotstring_typography_language"] = function()
			return require("hotstrings.engine.dynamic.typography.rows").language_rows(typography_ports())
		end,
		["hotstring_typed_languages"] = function()
			local app = LanguageSettings.current_app()
			return LanguageMenu.typed_languages_rows({
				t = i18n_safe, settings = LanguageSettings.current(), platform = "linux",
				label = function(code) return Languages.label(code, LocaleTable) end, name = language_name,
				app = app, app_name = app,
				set_languages = function(list) return language_changed(LanguageSettings.set_languages(list)) end,
				set_app_languages = function(list) return language_changed(LanguageSettings.set_app_languages(app, list)) end,
			})
		end,
		-- « Langues du dictionnaire » and « Désactiver dans <application> » of the
		-- dictionary group: the shared rows (common/dictionary/engine/menu_rows.lua),
		-- written through the dictionary settings owner, which the layer then follows.
		["hotstring_dictionary_languages"] = function()
			local DictionarySettings = require("dictionary.engine.dictionary_settings")
			local settings = DictionarySettings.current()
			local front = LanguageSettings.current_app()
			local function dictionary_changed(name, list)
				return language_changed(DictionarySettings.set(name, list))
			end
			return require("dictionary.engine.menu_rows").rows({
				t = i18n_safe,
				available = require("dictionary.engine").available_languages(
					require("core.fs.engine.paths").shared("dictionary/data"),
					require("core.fs.adapters.file_system").read),
				languages = settings.languages, locales = require("core.i18n.engine.i18n").system_locales(),
				label = function(code) return Languages.label(code, LocaleTable) end, name = language_name,
				app = require("layouts.engine.emulation.game_keys").app_key("linux", front), app_name = front,
				disabled_apps = settings.disabled_apps,
				waiting = require("dictionary.engine.word_owner").waiting(),
				set_languages = function(list) return dictionary_changed("languages", list) end,
				set_disabled_apps = function(list) return dictionary_changed(require("settings._generated.keys").LEAF.DISABLED_APPS, list) end,
			})
		end,
		-- « Applications sans hotstrings » (hotstrings.disabled_apps) and « Applications
		-- limitées aux hotstrings personnels » (hotstrings.personal_only_apps).
		["hotstring_disabled_apps"] = function()
			return application_list("menu.hotstrings.disabled_apps", "menu.metrics.disabled_in_label",
				LanguageSettings.disabled_apps, LanguageSettings.set_disabled_apps)
		end,
		["hotstring_personal_only_apps"] = function()
			return application_list("menu.hotstrings.personal_only_apps", "menu.hotstrings.personal_only_in_label",
				LanguageSettings.personal_only_apps, LanguageSettings.set_personal_only_apps)
		end,
		["hotstring_disabled_entries"] = function()
			return LanguageMenu.disabled_entries_rows({
				t = i18n_safe, settings = LanguageSettings.current(), last = LanguageSettings.last_entry(),
				set_disabled = function(key, disabled)
					local committed = LanguageSettings.set_entry_disabled(key, disabled)
					-- The loader skips a disabled entry, so the catalogue is read again.
					if committed and config.reload then config.reload() end
					return language_changed(committed)
				end,
			})
		end,
		["hotstring_categories_standard"] = function()
			local rows = {}
			append_class(rows, "standard")
			return rows
		end,
		["hotstring_categories_dynamic"] = function()
			local rows = {}
			-- Its own handler, not append_class. This driver's group list comes from
			-- TOML file stems and there is no dynamic-hotstrings TOML — the rules are
			-- registered in code — so append_class matched nothing and the row
			-- resolved to a grayed "(aucun groupe chargé)" while the engine was
			-- running and expanding dates and @-tags. A user could not see the
			-- category, count it, or switch it off.
			local dyn = ctx.dyn_hotstrings
			if type(dyn) ~= "table" or type(dyn.is_enabled) ~= "function" then
				Logger.error(LOG, "No dynamic-hotstrings manager in the menu context — its category is not shown.")
				return rows
			end

			local on = dyn.is_enabled()
			-- active_count, not get_rules_count: the latter counts the RULES the
			-- dynamic engine registered and knows nothing about the prefix
			-- expansions, which are mappings held by the ordinary matcher. The
			-- category would have advertised 3 while offering 13, and would not have
			-- moved when a family was switched off.
			local count = type(dyn.active_count) == "function" and dyn.active_count() or 0
			if on and type(dyn.user_code_is_enabled) == "function" and dyn.user_code_is_enabled() then
				count = count + dyn.user_code_count()
			end

			local sub = {}
			local current, template = personal_info_editor_source()
			if current then
				local editor = template("personal_info_editor_frame", {
					personal_info_editor_open = function()
						if not current() then return false end
						if type(ctx.webview) ~= "table" or type(ctx.webview.show) ~= "function" then
							Logger.error(LOG, "Personal-info editor cannot open: webview manager is unavailable.")
							return
						end
						ctx.webview.show("personal_info_editor")
					end,
				}, {}, {})
				local valid = current() and type(editor) == "table" and getmetatable(editor) == nil
				if valid then for index in next, editor do if index ~= 1 then valid = false end end end
				local row = valid and rawget(editor, 1) or nil
				valid = type(row) == "table" and getmetatable(row) == nil
					and type(rawget(row, "label")) == "string" and rawget(row, "label") ~= ""
					and type(rawget(row, "action")) == "function" and rawget(row, "disabled") == nil
				if valid then for key in next, row do if key ~= "label" and key ~= "action" then valid = false end end end
				if valid then sub[1] = row end
			end

			-- One row per rule family, as Windows and macOS offer. The plan recorded
			-- this as blocked by the shared engine "registering the date rules as a
			-- batch with no identifier". That was wrong: add_rule has always carried
			-- a section, and match_buffer has always taken a predicate to filter on
			-- it. This driver simply passed nil for it.
			local families = type(dyn.rule_families) == "function" and dyn.rule_families() or {}
			families = collapse_separators(families, function(family) return family.separator == true end)
			if #families > 0 then
				-- The existing shared boundary is the only admitted inert entry.
				if type(boundaries) ~= "table" or getmetatable(boundaries) ~= nil or #boundaries ~= 1
					or type(boundaries[1]) ~= "table" or getmetatable(boundaries[1]) ~= nil
					or boundaries[1].separator ~= true then
					Logger.error(LOG, "Declared dynamic hotstring section boundary unavailable.")
					return rows
				end
				for index in next, boundaries do if index ~= 1 then return rows end end
				for key in next, boundaries[1] do if key ~= "separator" then return rows end end
				sub[#sub + 1] = boundaries[1]

				for _, family in ipairs(families) do
					if family.separator then
						sub[#sub + 1] = boundaries[1]
					else
						local section, enabled, family_id = family.section, family.enabled, family.id
						-- The count, on the families that have one. A prefix family with
						-- 0 behind it is a switch that can do nothing until the user
						-- fills in that field of personal_info.toml, and the count is
						-- the only thing on the row that says so.
						local family_label = family.count
							and string.format("%s (%d)", family.label, family.count)
							or family.label
						sub[#sub + 1] = {
							-- Resolved by the manager, which owns both the locale key
							-- and the engine that answers what "{date}" is today.
							label    = family_label,
							checked  = enabled,
							-- Grayed while the category itself is off, like a section
							-- row: the tick still says what comes back when it is
							-- switched on.
							disabled = not on,
							action       = function()
								local current_family
								local called, committed = pcall(function()
									local current = ctx.dyn_hotstrings
									if current ~= dyn or type(current.is_enabled) ~= "function"
										or type(current.rule_families) ~= "function"
										or type(current.is_rule_enabled) ~= "function"
										or type(current.set_rule_enabled) ~= "function" then return false end
									local declared = 0
									for _, entry in ipairs(ManifestMenu.get_dynamic_hotstring_families()) do
										if entry.id == family_id and (entry.linux_section or entry.section) == section then
											declared = declared + 1
										end
									end
									if declared ~= 1 then return false end
									for _, entry in ipairs(current.rule_families()) do
										if entry.id == family_id and entry.section == section then
											if current_family ~= nil then return false end
											current_family = entry
										end
									end
									if type(current_family) ~= "table" or type(current_family.enabled) ~= "boolean"
										or current.is_enabled() ~= true then return false end
									local live_enabled = current.is_rule_enabled(nil, section)
									if type(live_enabled) ~= "boolean" or live_enabled ~= current_family.enabled
										or ctx.dyn_hotstrings ~= current then return false end
									return current.set_rule_enabled(section, not live_enabled)
								end)
								if not called or committed ~= true then
									Logger.error(LOG, "Dynamic hotstring family refused (%s).", called and "owner-not-committed" or "owner-error")
									SaveFailure.present(i18n_safe, function(message) show_error(message, i18n_safe("common.error_title")) end)
									return false
								end
								-- A prefix family is matched by the ORDINARY engine, which
								-- knows nothing about dynamic families — so its switch has
								-- to add or remove mappings rather than filter them, and
								-- that means a reload. The date families need none of this;
								-- their guard is read at match time.
								-- The preference receipt above does not acknowledge this
								-- separate catalogue reload or invent its compensation.
								if current_family.count and config and type(config.reload) == "function" then
									config.reload()
								end
								if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
								return true
							end,
						}
					end
				end
			end

			local programmable = ProgrammableMenuPolicy.build_entry_rows(ManifestMenu,
				function() return ProgrammableHotstrings.build(ctx) end)
			for _, row in ipairs(programmable) do sub[#sub + 1] = row end

			local function commit_scope(enabled)
				local called, committed = pcall(function() return dyn.set_scope_enabled(enabled, config) end)
				if not called or committed ~= true then
					Logger.error(LOG, "Dynamic hotstring scope refused (%s).", called and "owner-not-committed" or "owner-error")
					SaveFailure.present(i18n_safe, function(message) show_error(message, i18n_safe("common.error_title")) end)
					return false
				end
				if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
				return true
			end
			local rendered = ManifestMenu.build("hotstring_category_menu", "Hotstrings", nil, nil,
				{ commands = {
					hotstring_category_enable_all = function() return commit_scope(true) end,
					hotstring_category_disable_all = function() return commit_scope(false) end,
				} }, {
					hotstring_category_file = function() return {} end,
					hotstring_category_sections = function() return sub end,
				})

			rows[#rows + 1] = {
				-- category.dynamic_hotstrings, which is the key the CATEGORY carries in
				-- all 21 locales. menu.hotstrings.dynamic is the manifest's SECTION
				-- description key and has no translation of its own, so it would have
				-- rendered as the raw string.
				label   = string.format("%s (%d)", i18n_safe("category.dynamic_hotstrings"), count),
				-- Never « checked (0) », as every other category: its switch on with
				-- every family off drew « Hotstrings dynamiques (0) » ticked. The rule
				-- of menu.engine.labels family_checked (dynamic-family-check).
				checked = on == true and count > 0,
				submenu = rendered,
			}
			return rows
		end,
		["hotstring_languages"] = language_rows,
		["hotstring_personal"] = function()
			local default_parent, group_rows, unavailable_rows = {}, {}, {}
			local preferences_present, close_on_add, close_action = false, false, nil
			-- The editor is configuration: it opens while paused (EDD-1).
			local function editor_ready()
				return type(ctx.webview) == "table" and type(ctx.webview.show) == "function"
			end
			local editor_row = ManifestMenu.command_row("personal_hotstring_commands", require("settings._generated.keys").COMMAND.PERSONAL_HOTSTRING_OPEN_EDITOR,
				{ personal_hotstring_open_editor = function() return ctx.webview.show("hotstring_editor") end },
				{ personal_hotstring_editor_ready = editor_ready })
			local import_row = ManifestMenu.command_row("personal_hotstring_commands", require("settings._generated.keys").COMMAND.PERSONAL_HOTSTRING_IMPORT,
				{ personal_hotstring_import = function()
					return require("hotstrings.ui.hotstring_editor.bridge").open_import(ctx.webview)
				end },
				{ personal_hotstring_editor_ready = editor_ready })

			local ok_editor, Editor = pcall(require, "hotstrings.ui.hotstring_editor.bridge")
			if ok_editor and type(Editor.get_pref) == "function" then
				local function save_editor_pref(key, value)
					local saved = Editor.set_pref(key, value)
					if saved ~= true then
						Logger.error(LOG, "Hotstring editor preference could not be saved.")
						show_error(i18n_safe("dialog.personal_info.save_failed_title"), i18n_safe("common.error_title"))
						return false
					end
					if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
					return true
				end
				-- Which section a new entry lands in. Built from the personal pack's
				-- own section order so the list is what the user actually has, and
				-- "none" is offered because leaving it unset is a real choice.
				local current = Editor.get_pref("default_section")
				local personal = type(config.get_category) == "function"
					and config.get_category(PERSONAL_CATEGORY) or nil
				local none_action = function()
						return save_editor_pref("default_section", "")
					end
				local choices = {}

				for _, name in ipairs(personal and personal.sections_order or {}) do
					local selected = (current == name)
					local choice = ManifestMenu.check_row("hotstring_personal_default_choice", require("settings._generated.keys").COMMAND.PERSONAL_DEFAULT_SECTION, {
						[require("settings._generated.keys").COMMAND.PERSONAL_DEFAULT_SECTION] = function()
							return save_editor_pref("default_section", name)
						end,
					}, {
						personal_default_section_label = function() return name end,
						personal_default_section_selected = function() return selected end,
					})
					if type(choice) ~= "table" then
						personal_choices_admitted = false
						return {}
					end
					choices[#choices + 1] = choice
				end
				local sub = ManifestMenu.template_rows("hotstring_personal_default_frame", {
					[require("settings._generated.keys").COMMAND.PERSONAL_DEFAULT_NONE] = none_action,
				}, {
					["personal_default_unset"] = function() return current == nil or current == "" end,
					["personal_default_boundary"] = function() return false end,
				}, { ["personal_default_choices"] = function() return choices end })
				if type(sub) ~= "table" then return {} end
				local projected_default = ManifestMenu.template_rows("hotstring_personal_default_parent", {},
					{ personal_default_label = function()
						return (current ~= nil and current ~= "") and current or i18n_safe("common.none")
					end }, { personal_default_caption = function() return sub end })
				if type(projected_default) ~= "table" then return {} end
				default_parent = projected_default

				preferences_present = true
				close_on_add = Editor.get_pref("auto_close") == true
				close_action = function()
						return save_editor_pref("auto_close", not close_on_add)
					end

			else
				Logger.error(LOG, "The hotstring editor bridge is unavailable — its preferences cannot be shown.")
			end


			local added, represented = 0, {}
			for _, name in ipairs(groups) do
				-- Extension packs are unclassified too, but they are not personal
				-- files: they belong to the extension that shipped them and get their
				-- own section below. Without this test they appeared here, under a
				-- heading that told the user they had written them.
				if not classified[name] and not Extensions.parse_category_key(name) then
					group_rows[#group_rows + 1] = group_row(name)
					represented[name] = true
					added = added + 1
				end
			end
			-- Empty or unavailable sources still own a file row; mappings are not
			-- a discovery inventory and must not hide their source controls.
			if type(config.personal_file_sources) == "function" then
				for _, source in ipairs(config.personal_file_sources()) do
					local descriptor = source.descriptor
					if PersonalFiles.is_descriptor(descriptor) and not represented[descriptor.id] then
						local row = group_row(descriptor.id)
						row.label = descriptor.label .. " (0)"
						if type(config.personal_file_scope_binding) ~= "function"
							or config.personal_file_scope_binding(descriptor.id) == nil then
							row.label = row.label .. " — " .. i18n_safe("menu.hotstrings.personal_source_unavailable")
						end
						group_rows[#group_rows + 1], represented[descriptor.id] = row, true
						added = added + 1
					end
				end
			end
			if type(config.personal_unavailable_directories) == "function" then
				for _, blocked in ipairs(config.personal_unavailable_directories()) do
					unavailable_rows[#unavailable_rows + 1] = { label = blocked.label,
						submenu = PersonalFileMenu.directory_unavailable(ManifestMenu) }
					added = added + 1
				end
			end
			local controls = ManifestMenu.template_rows("hotstring_personal_controls_frame", {
				[require("settings._generated.keys").COMMAND.PERSONAL_CLOSE_ON_ADD] = close_action,
			}, {
				["personal_open_present"] = function() return false end,
				["personal_controls_head_boundary"] = function() return false end,
				["personal_controls_tail_boundary"] = function() return true end,
				["personal_preferences_present"] = function() return preferences_present end,
				["personal_controls_ready"] = function() return true end,
				[require("settings._generated.keys").COMMAND.PERSONAL_CLOSE_ON_ADD] = function() return close_on_add end,
			}, {
				["personal_editor"] = function()
					local rows = {}
					for _, row in ipairs({ editor_row or false, import_row or false }) do if row then rows[#rows + 1] = row end end
					return rows
				end,
				["personal_default_parent"] = function() return default_parent end,
			})
			if type(controls) ~= "table" then return {} end
			local rows = ManifestMenu.template_rows("hotstring_personal_content_frame", {}, {
				["personal_main_boundary"] = function() return false end,
				["personal_tree_boundary"] = function() return false end,
				["personal_custom_boundary"] = function() return false end,
				["personal_empty"] = function() return added == 0 end,
			}, {
				["personal_controls"] = function() return controls end,
				["personal_main_sections"] = function() return group_rows end,
				["personal_unavailable_directories"] = function() return unavailable_rows end,
				["personal_tree"] = function() return {} end,
				["personal_custom_sections"] = function() return {} end,
			})
			if type(rows) ~= "table" then return {} end
			if added == 0 then rows[#rows].action = function() end end

			return rows
		end,
		["hotstring_extensions"] = function()
			local rows = {}
			-- One « Hotstrings <extension> » submenu per installed extension, holding
			-- its packs and the bundled categories it binds whole (Ergopti's SFB
			-- reduction and rolls, which keep their historical ids). Grouped by
			-- extension rather than listed flat because an extension is the unit the
			-- user installed and the unit they will want to turn off; its individual
			-- packs are an implementation detail of how its author organized them.
			local by_extension, order, names = {}, {}, {}
			for _, name in ipairs(groups) do
				local extension_id = Extensions.parse_category_key(name)
				local label = nil
				if not extension_id then
					local category = type(config.get_category) == "function" and config.get_category(name) or nil
					local extension = category and category.extension or nil
					if type(extension) == "table" and type(extension.id) == "string" then
						extension_id = extension.id
						label = extension.name
					end
				end
				if extension_id then
					if not by_extension[extension_id] then
						by_extension[extension_id] = {}
						order[#order + 1] = extension_id
					end
					local list = by_extension[extension_id]
					list[#list + 1] = name
					names[extension_id] = names[extension_id] or label
				end
			end

			-- The sections an extension binds inside a bundled category (Ergopti's
			-- repeat corrections in the magic key): a row each in its submenu.
			local bound_sections = {}
			for _, name in ipairs(groups) do
				local category = type(config.get_category) == "function" and config.get_category(name) or nil
				for _, section in ipairs(category and category.sections_order or {}) do
					local record = (category.sections or {})[section]
					local extension = record and record.extension or nil
					if type(extension) == "table" and type(extension.id) == "string" then
						if not by_extension[extension.id] then
							by_extension[extension.id] = {}
							order[#order + 1] = extension.id
						end
						names[extension.id] = names[extension.id] or extension.name
						local list = bound_sections[extension.id] or {}
						bound_sections[extension.id] = list
						list[#list + 1] = { category = name, section = section, count = record.count or 0,
							description = record.description }
					end
				end
			end

			-- The bound categories in the menu manifest's order, the one Windows
			-- walks too, rather than in load order; the packs follow as loaded.
			for extension_id, list in pairs(by_extension) do
				by_extension[extension_id] = Extensions.menu_order(list, classes)
			end

			if #order == 0 then
				if type(ManifestMenu.status_rows) ~= "function" then return {} end
				local status = ManifestMenu.status_rows("hotstrings_menu", "hotstring_extensions", "none_installed")
				return type(status) == "table" and status or {}
			end

			for _, extension_id in ipairs(order) do
				local packs = by_extension[extension_id]
				local pack_rows, bound_rows = {}, {}
				local function commit_gates(enabled)
					-- A pause does not refuse it: a pause stops typing, not configuration (EDD-1).
					local bindings = {}
					for _, leaf in ipairs(bound_sections[extension_id] or {}) do
						bindings[#bindings + 1] = { group = leaf.category, section = leaf.section }
					end
					local called, committed = pcall(function()
						if type(config.set_extension_sections_enabled) ~= "function" then return false end
						return config.set_extension_sections_enabled(packs, bindings, enabled)
					end)
					if called and committed == true then
						if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
						return true
					end
					Logger.error(LOG, "Extension hotstring gate selection refused (%s).",
						called and "owner-not-committed" or "owner-error")
					SaveFailure.present(i18n_safe, function(message) show_error(message, i18n_safe("common.error_title")) end)
					return false
				end

				-- Turning the extension off means turning off every pack it brought.
				-- Offered first because it is the action the extension as a unit
				-- affords; the per-pack rows below are for the user who wants half.
				local bulk = ManifestMenu.template_rows("hotstring_extension_bulk_controls", {
					[require("settings._generated.keys").COMMAND.EXTENSION_ENABLE_ALL] = function() return commit_gates(true) end,
					[require("settings._generated.keys").COMMAND.EXTENSION_DISABLE_ALL] = function() return commit_gates(false) end,
				}, {}, {})

				for _, name in ipairs(packs) do
					pack_rows[#pack_rows + 1] = group_row(name)
				end
				for _, bound in ipairs(bound_sections[extension_id] or {}) do
					local category_on = config.is_group_enabled and config.is_group_enabled(bound.category)
					local checked = config.is_section_checked
						and config.is_section_checked(bound.category, bound.section)
						or (config.is_section_enabled and config.is_section_enabled(bound.category, bound.section))
					local description = section_label(bound.section, bound)
					bound_rows[#bound_rows + 1] = {
						label    = string.format("%s (%d)", description, bound.count),
						checked  = checked and true or false,
						-- Grayed while its category is off, like a section row there.
						disabled = not category_on,
						action   = category_on and function()
							-- A pause does not refuse it: a pause stops typing, not configuration (EDD-1).
							if config.is_group_enabled(bound.category) ~= true then return false end
							local called, committed = pcall(function()
								if type(config.toggle_section) ~= "function" then return false end
								return config.toggle_section(bound.category, bound.section)
							end)
							if called and committed == true then
								require("menu.ui.builder.feature_notice").feature(description, config.is_section_checked
									and config.is_section_checked(bound.category, bound.section) or false)
								return true
							end
							Logger.error(LOG, "Extension hotstring section toggle refused for '%s.%s' (%s).", bound.category, bound.section,
								called and "owner-not-committed" or "owner-error")
							SaveFailure.present(i18n_safe, function(message) show_error(message, i18n_safe("common.error_title")) end)
							return false
						end or nil,
					}
				end

				local sub = type(bulk) == "table" and ManifestMenu.template_rows("hotstring_extension_content_frame", {}, {}, {
					["extension_bulk_head"] = function() return bulk end,
					["extension_pack_rows"] = function() return pack_rows end,
					["extension_bound_boundary"] = function()
						if bound_sections[extension_id] and #packs > 0 then
							return ManifestMenu.template_rows("hotstrings_parameter_boundary", {}, {}, {})
						end
						return {}
					end,
					["extension_bound_tail"] = function() return bound_rows end,
				}) or nil
				local name = names[extension_id] or extension_label(extension_id)
				if sub then rows[#rows + 1] = {
					label = string.format(i18n_safe("menu.extensions.hotstrings_of"), name),
					items = sub,
				} end
			end
			return rows
		end,
	}

	-- word_expanders left params_handlers: its manifest row is `type = "list"`
	-- now, so the shared renderer materializes every row of the submenu from the
	-- data the provider returns rather than this driver assembling the menu.
	local params_providers = {
		["word_expanders"] = params_handlers["word_expanders"],
		["magic_key_config"] = params_handlers["magic_key_config"],
		["delays_colors"] = params_handlers["delays_colors"],
		-- The four toggles the manifest has declared for this driver all along and
		-- that nothing could reach: core/ui/ui/tooltip/preview.lua honored them on the hot
		-- path while its set_enabled() had no caller, so they were fixed at their
		-- load-time value. PreviewSettings owns them now; this menu is the way in.
		--
		-- Provider DATA since 2026-08-07: `{label, checked, action}` rows the
		-- renderer materializes, rather than a menu tree this driver assembled.
		["preview_bubbles"] = function()
			local function toggle_preview(name)
				local saved, noticed = PreviewSettings.toggle_with_notice(name)
				if saved == true then return true end
				Logger.error(LOG, "Preview setting could not be saved.")
				if noticed ~= true then show_error(i18n_safe("dialog.personal_info.save_failed_title"), i18n_safe("common.error_title")) end
				return false
			end
			local choices = {}
			local row = ManifestMenu.check_row("preview_magic_control", require("settings._generated.keys").LEAF.PREVIEW_STAR_ENABLED, {
				[require("settings._generated.keys").LEAF.PREVIEW_STAR_ENABLED] = function()
					if not toggle_preview("star") then return false end
					require("menu.ui.builder.feature_notice").feature(i18n_safe("menu.hotstrings.notify_bubble_star"), PreviewSettings.get("star") == true)
					if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
					return true
				end,
			}, {
				[require("settings._generated.keys").KEY.HOTSTRINGS_PREVIEW_STAR_ENABLED] = function() return PreviewSettings.get("star") == true end,
				-- Preserve configuration access while the Linux engine is paused.
				["preview_magic_ready"] = function() return true end,
			})
			if row then choices[#choices + 1] = row end
			local magic_rows = choices
			choices = {}
			local presence_commands, presence_getters = {}, { preview_presence_ready = function() return true end }
			local bubble_notice_keys = {
				autocorrect = "menu.hotstrings.notify_bubble_autocorrect",
				ai = "menu.hotstrings.notify_bubble_ai",
			}
			for key, name in pairs({ [COMMAND.PREVIEW_AUTOCORRECT_ENABLED] = "autocorrect", [COMMAND.PREVIEW_AI_ENABLED] = "ai" }) do
				presence_commands[key] = function()
					if not toggle_preview(name) then return false end
					require("menu.ui.builder.feature_notice").feature(i18n_safe(bubble_notice_keys[name]), PreviewSettings.get(name) == true)
					if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
					return true
				end
				presence_getters["hotstrings." .. key] = function() return PreviewSettings.get(name) == true end
			end
			for _, declaration in ipairs(ManifestMenu.get_array("preview_presence_controls")) do
				local row = ManifestMenu.check_row("preview_presence_controls", declaration.id, presence_commands, presence_getters)
				if row then choices[#choices + 1] = row end
			end
			local presence_rows = choices
			choices = {}
			local row = ManifestMenu.check_row("preview_colored_control", require("settings._generated.keys").LEAF.PREVIEW_COLORED_TOOLTIPS, {
				[require("settings._generated.keys").LEAF.PREVIEW_COLORED_TOOLTIPS] = function()
					if not toggle_preview("colored") then return false end
					require("menu.ui.builder.feature_notice").feature(i18n_safe("menu.hotstrings.notify_bubble_colored"), PreviewSettings.get("colored") == true)
					if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
					return true
				end,
			}, {
				[require("settings._generated.keys").KEY.HOTSTRINGS_PREVIEW_COLORED_TOOLTIPS] = function() return PreviewSettings.get("colored") == true end,
				-- Configuring a preview remains allowed while the Linux engine is paused.
				["preview_colored_ready"] = function() return true end,
			})
			if row then choices[#choices + 1] = row end
			-- The category symbols, a style switch beside the colors (2026-11-19).
			local glyph_rows = {}
			local glyph_row = ManifestMenu.check_row("preview_glyphs_control", require("settings._generated.keys").LEAF.PREVIEW_CATEGORY_GLYPHS, {
				[require("settings._generated.keys").LEAF.PREVIEW_CATEGORY_GLYPHS] = function()
					if not toggle_preview("glyphs") then return false end
					require("menu.ui.builder.feature_notice").feature(i18n_safe("menu.hotstrings.notify_bubble_glyphs"), PreviewSettings.get("glyphs") == true)
					if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
					return true
				end,
			}, {
				[require("settings._generated.keys").KEY.HOTSTRINGS_PREVIEW_CATEGORY_GLYPHS] = function() return PreviewSettings.get("glyphs") == true end,
				-- Configuring a preview remains allowed while the Linux engine is paused.
				["preview_glyphs_ready"] = function() return true end,
			})
			if glyph_row then glyph_rows[#glyph_rows + 1] = glyph_row end
			-- Whether Orca is told the previews (2026-11-21), its own section.
			local announce_rows = {}
			local announce_row = ManifestMenu.check_row("preview_announcements_control", require("settings._generated.keys").LEAF.PREVIEW_ANNOUNCEMENTS, {
				[require("settings._generated.keys").LEAF.PREVIEW_ANNOUNCEMENTS] = function()
					if not toggle_preview("announce") then return false end
					require("menu.ui.builder.feature_notice").feature(i18n_safe("menu.hotstrings.notify_bubble_announcements"), PreviewSettings.get("announce") == true)
					if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
					return true
				end,
			}, {
				[require("settings._generated.keys").KEY.HOTSTRINGS_PREVIEW_ANNOUNCEMENTS] = function() return PreviewSettings.get("announce") == true end,
				-- Configuring a preview remains allowed while the Linux engine is paused.
				["preview_announce_ready"] = function() return true end,
			})
			if announce_row then announce_rows[#announce_rows + 1] = announce_row end

			-- Wayland gives no application a position outside its own window, so
			-- the bubbles cannot be placed at the caret there: say so, with why.
			local placement_rows = {}
			if require("core.ui.engine.display_server").is_wayland() then
				placement_rows = ManifestMenu.status_rows("hotstrings_params_group", "preview_bubbles", "wayland") or {}
			end

			local children = ManifestMenu.template_rows("hotstrings_preview_frame", {}, {}, {
				["parameter_preview_magic"] = function() return magic_rows end,
				["parameter_preview_presence"] = function() return presence_rows end,
				["parameter_preview_placement"] = function() return placement_rows end,
				["parameter_preview_colored"] = function() return choices end,
				["parameter_preview_glyphs"] = function() return glyph_rows end,
				["parameter_preview_announcements"] = function() return announce_rows end,
			})
			if not children then return {} end
			return ManifestMenu.template_rows("hotstrings_preview_parent", {},
				{ ["parameter_parent_ready"] = function() return true end }, { ["parameter_preview_children"] = children }) or {}
		end,
	}
	params_handlers["word_expanders"] = nil
	params_handlers["magic_key_config"] = nil
	params_handlers["delays_colors"] = nil

	local group_builders = {
		-- « Dictionnaire »: its switches and its choices, drawn where the manifest
		-- hangs their rows, then the languages list.
		["hotstrings_dictionary"] = function(c)
			local DictionarySettings = require("dictionary.engine.dictionary_settings")
			local dictionary_ctx = {}
			for key, value in pairs(c) do dictionary_ctx[key] = value end
			require("dictionary.engine.menu_rows").own_parts(dictionary_ctx, c)
			require("dictionary.engine.menu_rows").build(dictionary_ctx, {
				t = i18n_safe, paths = DictionarySettings.PATH,
				value = function(name) return DictionarySettings.current()[name] end,
				set = function(name, value)
					local committed = DictionarySettings.set(name, value)
					if committed and type(value) == "boolean" then
						local entry = require("menu.engine.manifest_reader").find_entry_by_path(DictionarySettings.PATH[name])
						require("menu.ui.builder.feature_notice").feature(i18n_safe(entry.description_key), value)
					end
					-- Reports a refused write and has the layer follow a committed one.
					return language_changed(committed)
				end,
			})
			return ManifestMenu.build("hotstrings_dictionary_group", "Hotstrings", nil, nil, dictionary_ctx, providers)
		end,
		["hotstrings_typography"] = function(c)
			local typography_ctx = {}
			for key, value in pairs(c) do typography_ctx[key] = value end
			typography_ctx.feature_rows = require("hotstrings.engine.dynamic.typography.rows").feature_rows(typography_ports())
			return ManifestMenu.build("hotstrings_typography_group", "Hotstrings", nil, nil, typography_ctx, providers)
		end,
		["hotstrings_params"] = function(c)
			-- `repeat_key` is a `check` row: the renderer draws it from the
			-- declaration and this driver supplies only the toggle and the state
			-- behind the tick. Registered on the context the group is rendered
			-- with, because that is where the check branch looks.
			local params_ctx = {}
			for key, value in pairs(c) do params_ctx[key] = value end
			params_ctx.commands = {}
			for key, value in pairs(c.commands or {}) do params_ctx.commands[key] = value end
			params_ctx.commands[require("settings._generated.keys").COMMAND.REPEAT_KEY] = function()
				local committed, noticed = RepeatKey.toggle_with_notice()
				if committed ~= true then
					Logger.error(LOG, "Repeat setting could not be saved.")
					if noticed ~= true then show_error(i18n_safe("dialog.personal_info.save_failed_title"), i18n_safe("common.error_title")) end
					return false
				end
				if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
				return true
			end
			params_ctx.state_getters = {}
			for key, value in pairs(c.state_getters or {}) do params_ctx.state_getters[key] = value end
			params_ctx.state_getters["hotstrings_repeat_enabled"] = function()
				return RepeatKey.is_enabled()
			end
			-- When the engine forgets the current word: the `idle_reset` choice
			-- (presets plus a free entry) and the click, arrow, shortcut and
			-- tap-hold checkboxes, and the Backspace undo beside them (the same
			-- settings owner). The renderer draws the rows; these are their
			-- owners and states.
			-- Required here, not with the module imports: the menu manifest gate pins
			-- this file's top-level bindings.
			local WordReset = require("hotstrings.engine.word_reset")
			local function word_reset_changed(committed)
				if committed and type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
				return committed
			end
			params_ctx.commands[require("settings._generated.keys").COMMAND.IDLE_RESET] = function(seconds)
				return word_reset_changed(WordReset.set_idle_seconds(seconds))
			end
			--- Commits a typed idle delay once its asynchronous prompt answers.
			--- @param answer string|nil The answer; nil when canceled.
			--- @return boolean committed
			local function commit_idle_answer(answer)
				if answer == nil then return false end
				-- The shared value schema owns the accepted range and its refusal text.
				local ValueCheck = require("settings.engine.value_check")
				local key = ValueCheck.KEY.HOTSTRINGS_IDLE_RESET_SECONDS
				-- A blank answer resets it to its default (maintainer decision PCK-13).
				local typed = ValueCheck.parse_entry(ValueCheck.declaration(key), answer,
					require("menu.engine.manifest_reader").default_for(key))
				if not typed.ok then
					Logger.warn(LOG, "Invalid idle delay '%s' — ignored (%s).", tostring(answer), typed.reason)
					show_error(ValueCheck.refusal_text(key, typed, i18n_safe), i18n_safe("dialog.value_check.title"))
					return false
				end
				local seconds = typed.value
				return word_reset_changed(WordReset.set_idle_seconds(seconds))
			end
			-- Asynchronous, as every tray prompt: the emulation types in the dialog.
			params_ctx.commands["idle_reset_custom"] = function()
				return prompt_text_async(i18n_safe("menu.hotstrings.idle_reset_title"),
					i18n_safe("menu.hotstrings.idle_reset_prompt"),
					string.format("%g", WordReset.idle_seconds()), commit_idle_answer) == true
			end
			params_ctx.commands[COMMAND.CASCADE_MAX_ARROWS] = function(arrows)
				return word_reset_changed(WordReset.set_cascade_max_arrows(arrows))
			end
			params_ctx.commands[COMMAND.REMINDER_MODE] = function(mode)
				return word_reset_changed(WordReset.set_reminder_mode(mode))
			end
			params_ctx.state_getters[require("settings._generated.keys").KEY.HOTSTRINGS_REMINDER_MODE] = WordReset.reminder_mode
			params_ctx.commands[require("settings._generated.keys").COMMAND.CLICK_RESETS_WORD] = function()
				return word_reset_changed(WordReset.toggle_click_resets_word())
			end
			params_ctx.commands[require("settings._generated.keys").COMMAND.ARROW_RESETS_WORD] = function()
				return word_reset_changed(WordReset.toggle_arrow_resets_word())
			end
			params_ctx.commands[require("settings._generated.keys").COMMAND.SHORTCUT_RESETS_WORD] = function()
				return word_reset_changed(WordReset.toggle_shortcut_resets_word())
			end
			params_ctx.commands[require("settings._generated.keys").COMMAND.TAP_HOLD_RESETS_WORD] = function()
				return word_reset_changed(WordReset.toggle_tap_hold_resets_word())
			end
			params_ctx.commands[COMMAND.MAGIC_KEY_SPACE] = function()
				return word_reset_changed(WordReset.toggle_magic_key_space_enabled())
			end
			params_ctx.state_getters["hotstrings_magic_key_space_enabled"] = WordReset.magic_key_space_enabled
			-- The result written after a typed sum (hotstrings.typed_sums_enabled).
			params_ctx.commands[COMMAND.TYPED_SUMS] = function()
				return word_reset_changed(WordReset.toggle_typed_sums_enabled())
			end
			params_ctx.state_getters["hotstrings_typed_sums_enabled"] = WordReset.typed_sums_enabled
			-- The Backspace undo of an expansion: its checkbox and its window, a
			-- `backspace_restore_window` choice (presets plus a free entry) answered
			-- like the idle reset's, the shared value schema owning the range.
			params_ctx.commands[require("settings._generated.keys").COMMAND.BACKSPACE_RESTORE] = function()
				return word_reset_changed(WordReset.toggle_backspace_restore_enabled())
			end
			params_ctx.commands[require("settings._generated.keys").COMMAND.BACKSPACE_RESTORE_WINDOW] = function(window_ms)
				return word_reset_changed(WordReset.set_backspace_restore_window_ms(window_ms))
			end
			--- Commits a typed Backspace undo window once its prompt answers.
			--- @param answer string|nil The answer; nil when canceled.
			--- @return boolean committed
			local function commit_backspace_window_answer(answer)
				if answer == nil then return false end
				local ValueCheck = require("settings.engine.value_check")
				local key = ValueCheck.KEY.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS
				-- A blank answer resets it to its default (maintainer decision PCK-13).
				local typed = ValueCheck.parse_entry(ValueCheck.declaration(key), answer,
					require("menu.engine.manifest_reader").default_for(key))
				if not typed.ok then
					Logger.warn(LOG, "Invalid Backspace undo window '%s' — ignored (%s).", tostring(answer), typed.reason)
					show_error(ValueCheck.refusal_text(key, typed, i18n_safe), i18n_safe("dialog.value_check.title"))
					return false
				end
				return word_reset_changed(WordReset.set_backspace_restore_window_ms(typed.value))
			end
			params_ctx.commands["backspace_restore_window_custom"] = function()
				return prompt_text_async(i18n_safe("menu.hotstrings.backspace_restore_window_title"),
					i18n_safe("menu.hotstrings.backspace_restore_window_prompt"),
					string.format("%d", WordReset.backspace_restore_window_ms()), commit_backspace_window_answer) == true
			end
			params_ctx.state_getters["hotstrings_backspace_restore_enabled"] = function()
				return WordReset.backspace_restore_enabled()
			end
			params_ctx.state_getters[require("settings._generated.keys").KEY.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS] = function()
				return WordReset.backspace_restore_window_ms()
			end
			params_ctx.state_getters[require("settings._generated.keys").KEY.HOTSTRINGS_IDLE_RESET_SECONDS] = function()
				return WordReset.idle_seconds()
			end
			params_ctx.state_getters[require("settings._generated.keys").KEY.HOTSTRINGS_CASCADE_MAX_ARROWS] = function()
				return WordReset.cascade_max_arrows()
			end
			params_ctx.state_getters["hotstrings_click_resets_word"] = function()
				return WordReset.click_resets_word()
			end
			params_ctx.state_getters["hotstrings_arrow_resets_word"] = function()
				return WordReset.arrow_resets_word()
			end
			params_ctx.state_getters["hotstrings_shortcut_resets_word"] = function()
				return WordReset.shortcut_resets_word()
			end
			params_ctx.state_getters["hotstrings_tap_hold_resets_word"] = function()
				return WordReset.tap_hold_resets_word()
			end
			return ManifestMenu.build("hotstrings_params_group", "HotstringsParams",
				params_handlers, nil, params_ctx, params_providers)
		end,
	}

	-- No whole-tree « all sections » row: it switched on the packs of every
	-- language at once. Each submenu owns the bulk rows of its own content.
	local hs_ctx = {}
	for key, value in pairs(ctx) do hs_ctx[key] = value end
	local function hotstrings_on() return _hotstrings_on(ctx) end

	--- Restores or clears the Hotstrings scope at once.
	--- @param mode string "recommended" or "clear".
	--- @return boolean committed
	local function apply_hotstrings_scope(mode)
		return _apply_hotstrings_scope(ctx, mode)
	end

	hs_ctx.commands = {
		[require("settings._generated.keys").COMMAND.SCOPE_RESTORE] = function() return apply_hotstrings_scope("recommended") end,
		[require("settings._generated.keys").COMMAND.SCOPE_CLEAR] = function() return apply_hotstrings_scope("clear") end,
		-- The category switch, the submenu's first row. Every driver registers it:
		-- no tray can switch a category from the row that opens its submenu.
		[require("settings._generated.keys").COMMAND.HOTSTRINGS_TOGGLE]      = function()
			-- The batched writers, not a loop of toggle_group: each toggle_group
			-- ends in a full load_all(), which re-parses every pack — magickey.toml
			-- alone is 305 KB — once per category, inside a menu callback.
			local changed
			local enabling = not hotstrings_on()
			if hotstrings_on() then
				-- Off stops every expansion: each gate closes, keeping its section
				-- choices, and the dynamic hotstrings stop with them.
				changed = config.disable_all()
				local dyn = ctx.dyn_hotstrings
				if changed ~= false and type(dyn) == "table" and type(dyn.is_enabled) == "function"
					and dyn.is_enabled() and dyn.set_enabled(false) ~= true then
					changed = false
				end
			else
				changed = config.enable_all()
			end
			if changed ~= false then require("menu.ui.builder.feature_notice").feature(i18n_safe("notify.hotstrings"), enabling) end
			if changed ~= false and type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		end,
		-- Reloading the catalogue from disk: this driver's own affordance, because
		-- it is the only one whose hotstrings can change under it without a
		-- restart. Declared with that reason rather than appended unannounced.
		[require("settings._generated.keys").COMMAND.HOTSTRINGS_RELOAD]      = function()
			if config.reload then config.reload() end
		end,
		-- The quick search over the hotstrings: a search window, so it opens while
		-- paused, as the editor does (EDD-1).
		[require("settings._generated.keys").COMMAND.HOTSTRING_PALETTE_OPEN] = function()
			return require("hotstrings.ui.hotstring_palette").open()
		end,
		[require("settings._generated.keys").COMMAND.LEARNED_WORDS_OPEN]     = function()
			return require("dictionary.engine.learned_words_window").open()
		end,
		[require("settings._generated.keys").COMMAND.GIF_SEARCH_OPEN]        = function()
			return require("keyboard.engine.gifs.window").open()
		end,
		-- « Leave my text alone »: the daemon's listener redraws the menu.
		[require("settings._generated.keys").COMMAND.LEAVE_TEXT_ALONE]       = function()
			require("hotstrings.engine.matcher.quiet_typing").toggle()
			return true
		end,
	}
	hs_ctx.state_getters = {}
	for key, value in pairs(ctx.state_getters or {}) do hs_ctx.state_getters[key] = value end
	hs_ctx.state_getters["hotstrings_enabled"] = hotstrings_on
	hs_ctx.state_getters["leave_text_alone_on"] = function() return require("hotstrings.engine.matcher.quiet_typing").is_on() end

	local rows = ManifestMenu.build("hotstrings_menu", "Hotstrings", nil, group_builders, hs_ctx, providers)
	if not personal_choices_admitted then return nil end
	return rows
end

--- Builds the hotstrings submenu: the manifest's rows, then this driver's own.
--- @param ctx table Menu context.
--- @return table One menu entry with its submenu.
local function _build_hotstrings(ctx)
	local receive = ManifestMenu and ManifestMenu.group_receiver("top_level", "hotstrings")
	if not receive then return nil end
	local config = ctx.config

	if type(config) ~= "table" then
		local status_rows = ManifestMenu and ManifestMenu.template_rows("linux_hotstrings_absent_rows", {}, {}, {})
		if not status_rows then return {} end
		local children = ManifestMenu.render_rows(status_rows, "linux_hotstrings_absent_rows")
		return receive(children, { hotstrings_enabled = function() return nil end,
			hotstrings_parent_total = function() return 0 end, hotstrings_parent_count_present = function() return false end })
	end

	local items = _manifest_hotstring_rows(ctx, config)

	-- The gate row and the reload row are BOTH the manifest's now, and both are
	-- built by the shared renderer from their declaration — see the `commands`
	-- and `state_getters` registered in _manifest_hotstring_rows.
	--
	-- The gate sits inside the submenu, as on every driver: appindicator binds
	-- item.fn only when the row has NO submenu (`if item.menu … elseif item.fn …`),
	-- and AppKit and Win32 never send a click for such a row either.

	-- The grand total, which macOS and Windows both put on this entry and Linux
	-- did not. On a driver that re-scans its catalogue from disk it is the fastest
	-- confirmation that a reload found the packs at all.
	--
	-- Summed from the ACTIVE counts, not the files' totals: a grand total computed
	-- the naive way would contradict the per-category numbers directly beneath it
	-- the moment anything was switched off.
	local grand_total = 0
	if type(config.get_groups) == "function" and type(config.active_count) == "function" then
		for _, name in ipairs(config.get_groups() or {}) do
			grand_total = grand_total + (config.active_count(name) or 0)
		end
	end


	-- The parent carries the same tick as the switch that opens the submenu, for
	-- a user scanning the top level. It cannot be clicked: no tray binds a click
	-- on a row that opens a submenu, which is why the switch is a row inside.
	return receive(items, { hotstrings_enabled = function() return _hotstrings_on(ctx) end,
		hotstrings_parent_total = function() return grand_total end, hotstrings_parent_count_present = function() return true end })
end

M.build = _build_hotstrings

return M
