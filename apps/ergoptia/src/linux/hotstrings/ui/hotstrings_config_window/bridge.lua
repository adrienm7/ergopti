--- hotstrings/ui/hotstrings_config_window/bridge.lua

--- ==============================================================================
--- BRIDGE HANDLER: Hotstrings Config Window
--- Handles JS→Lua messages from _shared/ui/hotstrings_config_window/.
--- Bridge name: "hotstrings_config_bridge"
--- Persists add/delete operations via the shared toml_codec.writer.
--- ==============================================================================

local M = {}
local TableUtil = require("core.text.engine.table_util")
M.bridge_name = "hotstrings_config_bridge"

local Logger = require("core.logger.engine.shim")
local Extensions = require("hotstrings.engine.extensions")
local LOG = "bridge.hotstrings_config"

-- The page's directory under _shared/ui/, which is both where its HTML is read
-- from and the key eval_js finds a live webview by.
local APP_NAME = "hotstrings_config_window"

-- The category id holding the user's own hotstrings, which the window puts in a
-- group of its own rather than among the shipped packs.
local PERSONAL_CATEGORY = "personal"
local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")
local _rendered_personal

--- Checks the trusted native page epoch, which is recreated in each route context.
--- @param context table|nil Native route context.
--- @param manager table Actual webview owner.
--- @return boolean current
local function window_current(context, manager)
	return type(context) == "table" and context.app_name == APP_NAME
		and type(context.epoch) == "number" and context.epoch % 1 == 0
		and type(manager.current_epoch) == "function" and manager.current_epoch(APP_NAME) == context.epoch
end

-- The colour palette the window offers, generated from
-- _shared/core/ui/data/native_theme.toml like the macOS window's (same colours, same
-- order). A palette typed here again would be the second source rule 5.2 forbids.
local COLOR_PRESETS = require("core.ui.engine.native_theme_data").hotstring_palette

--- Translates a key, falling back to the key itself.
---
--- pcall'd for the same reason the menu's i18n_safe is: this window must still
--- draw when the shared locale tree is unreachable, which is a real partial
--- install rather than a hypothetical.
--- @param key string
--- @return string
local function i18n_label(key)
	local ok, i18n = pcall(require, "core.i18n.engine.i18n")
	if not ok or type(i18n.get) ~= "function" then return key end
	local value = i18n.get(key)
	return (type(value) == "string" and value ~= "") and value or key
end

-- Delays cross this bridge in milliseconds and are stored in seconds. The window
-- shows milliseconds because that is the unit a person means by "a bit longer";
-- the cascade, the category TOMLs and the engine all speak seconds. The
-- conversion belongs here, at the one boundary the two units meet.
local MS_PER_SEC = 1000

-- Lazy-loaded writer for hotstring TOML persistence.
local _writer = nil
local function _get_writer()
	if _writer then return _writer end
	local ok, mod = pcall(require, "core.text.engine.toml_codec.writer")
	if ok and type(mod) == "table" and type(mod.write) == "function" then _writer = mod end
	return _writer
end

-- Lazy-loaded reader for merging into the existing on-disk set before writing.
local _reader = nil
local function _get_reader()
	if _reader then return _reader end
	local ok, mod = pcall(require, "core.text.engine.toml.reader")
	if ok and type(mod) == "table" and type(mod.parse) == "function" then _reader = mod end
	return _reader
end

--- Reads the group's TOML, applies `mutate` to its entry list, then writes the
--- whole merged set back so a single-entry add/delete never clobbers the other
--- hotstrings already stored in that group file.
--- @param config_dir string Absolute hotstrings config directory.
--- @param group      string Target group (the TOML file's basename).
--- @param mutate     function Receives the section's entry list; edits it in place.
--- @return boolean, string|nil True on success, or false and an error string.
local function _persist_group(config_dir, group, mutate)
	local reader = _get_reader()
	local writer = _get_writer()
	if not reader or not writer then return false, "toml_codec unavailable" end

	local path = config_dir .. "/" .. group .. ".toml"

	-- Read the current set so we merge into it; a missing file parses to an
	-- empty structure, which is exactly a first-time add.
	local ok_read, existing = pcall(reader.parse, path)
	if not ok_read or type(existing) ~= "table" then
		existing = { meta = {}, sections_order = {}, sections = {} }
	end
	existing.meta           = type(existing.meta) == "table" and existing.meta or {}
	existing.sections_order = type(existing.sections_order) == "table" and existing.sections_order or {}
	existing.sections       = type(existing.sections) == "table" and existing.sections or {}
	if existing.meta.description == nil or existing.meta.description == "" then
		existing.meta.description = group
	end

	-- Ensure the target section exists and is tracked in the write order.
	local section = existing.sections[group]
	if type(section) ~= "table" then
		section = { description = group, entries = {} }
		existing.sections[group] = section
		existing.sections_order[#existing.sections_order + 1] = group
	end
	if type(section.entries) ~= "table" then section.entries = {} end

	mutate(section.entries)

	return writer.write(path, existing)
end

--- Converts seconds to the milliseconds the window shows.
--- @param seconds number|nil
--- @return integer|nil
local function to_ms(seconds)
	if type(seconds) ~= "number" then return nil end
	return math.floor(seconds * MS_PER_SEC + 0.5)
end

--- The localised display name of a category, or its file stem.
--- @param id string
--- @param category table|nil
--- @return string
local function category_title(id, category)
	local description = category and category.description or nil
	if type(description) ~= "table" then return id end
	local locale = "en"
	local ok_i18n, i18n = pcall(require, "core.i18n.engine.i18n")
	if ok_i18n and type(i18n.get_locale) == "function" then
		local current = i18n.get_locale()
		if type(current) == "string" and current ~= "" then locale = current end
	end
	return description[locale] or description.en or id
end

--- Builds one category entry in the shape the page destructures.
--- @param config table The hotstrings config module.
--- @param id string
--- @param category table Loader metadata.
--- @param group string "common" | "personal" | "ext:<id>"
--- @return table
local function build_category_entry(config, id, category, group, bindings)
	--- @param section string|nil
	--- @return table
	local function fields_for(section)
		local effective = config.resolve(id, section) or {}
		local declared  = config.get_toml_defaults(id, section) or {}
		local override  = config.get_user_override(id, section) or {}

		-- show_tooltip defaults to shown; the cascade already applied that, so a
		-- nil here means the resolver could not answer at all.
		local shown = effective.show_tooltip
		if shown == nil then shown = true end

		return {
			delay_ms                = to_ms(effective.delay),
			delay_default_ms        = to_ms(declared.delay),
			delay_overridden        = override.delay ~= nil,
			color                   = effective.color,
			color_default           = declared.color,
			color_overridden        = override.color ~= nil,
			show_tooltip            = shown,
			show_tooltip_overridden = override.show_tooltip ~= nil,
			priority                = override.priority or declared.priority,
			priority_default        = declared.priority,
			priority_overridden     = override.priority ~= nil,
		}
	end

	local entry = fields_for(nil)
	entry.name     = id
	entry.group    = group
	entry.title    = category_title(id, category)
	if PersonalFiles.components(id) then
		local source = category.personal_source
		entry.title = source and (source.label ~= "" and source.label or source.components[#source.components]) or entry.title
		local binding = type(config.personal_file_scope_binding) == "function" and config.personal_file_scope_binding(id)
		entry.readonly = not binding or binding.current() ~= true
		if not entry.readonly and bindings then bindings[id] = binding end
		if entry.readonly then entry.title = entry.title .. " — " .. i18n_label("menu.hotstrings.personal_source_unavailable") end
		if not entry.readonly and type(config.personal_metadata_controls) == "function" then
			local controls = config.personal_metadata_controls(id)
			if controls then
				entry.readonly_metadata = controls.file
				entry.readonly_metadata_sections = controls.sections
				entry.readonly_metadata_reason = i18n_label("menu.hotstrings.personal_metadata_unavailable")
			end
		end
	end
	entry.sections = {}

	for _, name in ipairs(category and category.sections_order or {}) do
		local section = fields_for(name)
		section.name  = name
		section.title = name
		if entry.readonly_metadata_sections then
			section.readonly_metadata = entry.readonly_metadata_sections[name]
			section.readonly_metadata_reason = entry.readonly_metadata_reason
		end
		entry.sections[#entry.sections + 1] = section
	end
	entry.readonly_metadata_sections = nil

	return entry
end

--- Builds the payload the settings page renders from.
---
--- Every key here is one `_shared/ui/hotstrings_config_window/script.js` reads.
--- It used to return `{ groups = {{ name, enabled }}, mapping_count,
--- parse_errors, config_dir }` — four keys, not one of which the page destructures.
--- `render()` walks `state.categories` and `state.presets`, and the group selector
--- wants `{ key, label }`, so the window drew an empty page with a selector full of
--- blank entries even on the one call site that reached it with a bridge attached.
--- @param state table Daemon state.
--- @return table
local function _build_initial_payload(state, bindings)
	local config = state and state.config
	-- The page wants { label, hex }; the constant holds the i18n key so the label
	-- is resolved in the user's language at build time rather than baked in.
	local presets = {}
	for _, preset in ipairs(COLOR_PRESETS) do
		presets[#presets + 1] = { label = i18n_label(preset.i18n), hex = preset.hex }
	end

	local out = {
		categories              = {},
		groups                  = {},
		presets                 = presets,
		global_default_delay_ms = 0,
		disabled_entries        = require("hotstrings.engine.language_menu").disabled_entries_view(i18n_label,
			require("hotstrings.engine.catalogue.language_settings").current()),
	}

	if type(config) ~= "table" or type(config.resolve) ~= "function" then
		Logger.error(LOG, "No hotstrings config module — the settings window has nothing to show.")
		return out
	end

	if type(config.get_global_default_delay_ms) == "function" then
		out.global_default_delay_ms = config.get_global_default_delay_ms()
	end

	-- One group per family, and only when it has members: the selector shows every
	-- key it is given, so an empty "Extensions" entry is a dead option.
	local seen_group = {}
	--- @param key string
	--- @param label_key string
	local function ensure_group(key, label_key)
		if seen_group[key] then return end
		seen_group[key] = true
		out.groups[#out.groups + 1] = { key = key, label = i18n_label(label_key) }
	end

	local order = type(config.get_category_order) == "function" and config.get_category_order() or nil
	if type(order) ~= "table" or #order == 0 then
		order = TableUtil.sorted_keys(config.get_categories() or {})
	end

	local categories = config.get_categories() or {}
	for _, id in ipairs(order) do
		local category = categories[id]
		if category then
			local extension_id = Extensions.parse_category_key(id)
			local group, label_key
			if extension_id then
				group, label_key = "ext:" .. extension_id, "hs_config.group_extensions"
			elseif id == PERSONAL_CATEGORY or PersonalFiles.components(id) then
				group, label_key = "personal", "hs_config.group_personal"
			else
				group, label_key = "common", "hs_config.group_common"
			end
			ensure_group(group, label_key)
			out.categories[#out.categories + 1] = build_category_entry(config, id, category, group, bindings)
		end
	end

	return out
end

--- Pushes the payload into the page by calling its own entry point.
---
--- The page has no reader for a bridge response: `makeHostBridge` is
--- fire-and-forget, and only two of the fourteen shared pages define
--- `window.__hostBridgeResponse` at all — this is not one of them. So a returned
--- payload reached nobody. macOS pushes `setData(...)`; so does this now.
--- @param state table Daemon state.
--- @param context table|nil Trusted native page owner.
--- @return boolean
local function push_state(state, context)
	local ok_json, json_mod = pcall(require, "core.text.engine.json")
	if not ok_json or type(json_mod.encode) ~= "function" then
		Logger.error(LOG, "Cannot push setData(): the shared json module is unavailable.")
		return false
	end
	local candidate = { state = state, config = state and state.config, epoch = context and context.epoch, bindings = {} }
	local ok_payload, encoded = pcall(function()
		return json_mod.encode(_build_initial_payload(state, candidate.bindings))
	end)
	if not ok_payload or type(encoded) ~= "string" then
		Logger.error(LOG, "Cannot push setData(): payload encoding failed (%s).", tostring(encoded))
		return false
	end

	local ok_mgr, Manager = pcall(require, "core.ui.ui.webview_manager")
	if not ok_mgr or type(Manager.eval_js) ~= "function" then
		Logger.error(LOG, "Cannot push setData(): webview_manager.eval_js is unavailable.")
		return false
	end
	local routed = window_current(context, Manager)
	local acknowledged = Manager.eval_js(APP_NAME, "if(window.setData)setData(" .. encoded .. ")")
	if acknowledged == true and routed and window_current(context, Manager) then _rendered_personal = candidate end
	return acknowledged
end

--- Applies one override through the config module, if this driver has one.
---
--- Guarded rather than assumed: the harness supplies a config table with only
--- the functions a given case needs, and a bridge that called an absent one
--- would fail the test for the wrong reason.
--- @param state table Daemon state.
--- @param category string
--- @param section string|nil
--- @param field string
--- @param value any
--- @param context table|nil Trusted native page owner.
local function set_override(state, category, section, field, value, context)
	if not state.config or type(state.config.set_override) ~= "function" then
		Logger.warn(LOG, "set_override unavailable — '%s' for '%s' was not applied.",
			tostring(field), tostring(category))
		return
	end
	local rendered, manager
	if PersonalFiles.components(category) then
		rendered = _rendered_personal
		manager = require("core.ui.ui.webview_manager")
		if not rendered or rendered.state ~= state or rendered.config ~= state.config
			or not window_current(context, manager) or rendered.epoch ~= context.epoch then return false end
		local binding = rendered.bindings[category]
		if not binding or binding.current() ~= true or not window_current(context, manager)
			or _rendered_personal ~= rendered then return false end
	end
	local committed, receipt = state.config.set_override(category, section, field, value)
	if rendered and committed == true and _rendered_personal == rendered and window_current(context, manager) then
		-- Acknowledged edits within one page intent may continue to their next
		-- field. An external catalogue replacement never refreshes this owner.
		local previous = rendered.bindings[category]
		if type(receipt) == "table" and type(receipt.source) == "table" and receipt.source.id == category
			and receipt.path == previous.path and type(receipt.current) == "function" and receipt.current() == true
			and _rendered_personal == rendered and window_current(context, manager) then
			rendered.bindings[category] = receipt
		else rendered.bindings[category] = nil end
	end
	return committed
end

--- Handles an incoming JS message.
--- @param payload any  String or table from host_bridge.js.
--- @param state  table Daemon state { engine, keystats, config, llm, layout }.
--- @param context table|nil Trusted routing capabilities owned by this window.
--- @return any|nil  Response to send back to JS.
function M.on_message(payload, state, context)
	if type(payload) == "string" then
		if payload == "ready" then
			Logger.info(LOG, "Hotstrings config UI ready.")
			return push_state(state, context)
		end
		if payload == "refresh" then
			return push_state(state, context)
		end
		return nil
	end

	if type(payload) ~= "table" then return nil end

	local action = payload.action
	-- « Mots jamais corrigés »: the tray menu's write path, then the catalogue
	-- read again (its loader skips a disabled entry) and a fresh page.
	if action == "enable_entry" then
		local LanguageSettings = require("hotstrings.engine.catalogue.language_settings")
		local key = payload.key
		if type(key) ~= "string" or not LanguageSettings.current().disabled_set[key] then
			Logger.warn(LOG, "Entry to turn back on not in the list: %s.", tostring(key))
		elseif LanguageSettings.set_entry_disabled(key, false) == true then
			local config = state and state.config
			if type(config) == "table" and type(config.reload) == "function" then config.reload() end
		else
			Logger.error(LOG, "Entry %s was not turned back on.", key)
		end
		return push_state(state, context)
	end
	local section_action = action == "set_delay" or action == "clear_delay" or action == "set_color"
		or action == "clear_color" or action == "set_tooltip" or action == "clear_tooltip"
		or action == "set_priority" or action == "clear_priority"
	if section_action and payload.section ~= nil and type(payload.section) ~= "string" then
		Logger.warn(LOG, "Refusing an invalid hotstring section identifier.")
		return push_state(state, context)
	end

	-- The shared settings window speaks eleven actions; this bridge answered four
	-- of them, so every delay, colour and preview control in it was inert on this
	-- driver. They are not new controls — the window already draws them, and a
	-- user clicking one got silence.
	--
	-- The empty string is the window's spelling of "the category itself", not a
	-- section named "": it sends section: '' for a category-level edit, and
	-- passing that through would create an override under a section nothing has.
	--- @param payload table
	--- @return string|nil
	local function section_of(payload)
		local section = payload.section
		if type(section) ~= "string" or section == "" then return nil end
		return section
	end

	-- The window sends `ms`, `hex` and `show_tooltip` — never `value`. This bridge
	-- read `payload.value` for all three until 2026-08-05, so every control did
	-- the OPPOSITE of what it looked like: typing 500 into a delay field passed
	-- tonumber(nil) and CLEARED that category's delay, picking a colour cleared
	-- the colour, and ticking "show the preview" wrote show_tooltip = false
	-- because `nil and true or false` is false. Nothing reported it, because the
	-- bridge answers with a refreshed payload either way.
	if action == "set_delay" and payload.category then
		-- Milliseconds on the wire, seconds in the store: the cascade, the TOMLs
		-- and the engine all speak seconds, and the conversion belongs at this
		-- boundary rather than in the resolver.
		-- The shared value schema bounds it: whole milliseconds within the
		-- declared range, the same rule as the page and the menu prompt.
		local ValueCheck = require("settings.engine.value_check")
		local ms = payload.ms
		local admitted, reason = ValueCheck.check_whole_scaled(ValueCheck.KEY.HOTSTRINGS_CONFIG_ANY_DELAY, ms, 1 / MS_PER_SEC)
		if not admitted then
			Logger.warn(LOG, "Refusing delay %s for '%s' (%s).", tostring(payload.ms), tostring(payload.category),
				tostring(reason))
			return push_state(state, context)
		end
		set_override(state, payload.category, section_of(payload), "delay", ms / MS_PER_SEC, context)
		return push_state(state, context)
	end

	if action == "clear_delay" and payload.category then
		set_override(state, payload.category, section_of(payload), "delay", nil, context)
		return push_state(state, context)
	end

	if action == "set_color" and payload.category then
		-- Guarded like both references: an empty select is the page's "no choice",
		-- and writing it as an override would pin the category to nothing.
		local hex = payload.hex
		if type(hex) ~= "string" or not require("hotstrings.engine.catalogue.personal_metadata").valid("color", hex) then
			Logger.warn(LOG, "Refusing colour %s for '%s' — not a colour string.",
				tostring(hex), tostring(payload.category))
			return push_state(state, context)
		end
		set_override(state, payload.category, section_of(payload), "color", hex, context)
		return push_state(state, context)
	end

	if action == "clear_color" and payload.category then
		set_override(state, payload.category, section_of(payload), "color", nil, context)
		return push_state(state, context)
	end

	if action == "set_tooltip" and payload.category then
		-- Coerced rather than passed through: the window sends a JSON boolean,
		-- and a string "false" is truthy in Lua — which would turn the preview on
		-- for a user who had just turned it off.
		local value = payload.show_tooltip
		if value == "true" then value = true elseif value == "false" then value = false end
		if type(value) ~= "boolean" then
			Logger.warn(LOG, "Refusing a non-boolean tooltip setting.")
			return push_state(state, context)
		end
		set_override(state, payload.category, section_of(payload), "show_tooltip", value == true, context)
		return push_state(state, context)
	end

	if action == "clear_tooltip" and payload.category then
		set_override(state, payload.category, section_of(payload), "show_tooltip", nil, context)
		return push_state(state, context)
	end

	-- Collision priority. The window validates 0-100 before sending, and this
	-- re-validates rather than trusting it: the page is the least trusted input the
	-- daemon has, and a priority outside the tier range silently reorders every
	-- source against every other.
	if action == "set_priority" and payload.category then
		local ValueCheck = require("settings.engine.value_check")
		local value = payload.priority
		local checked = ValueCheck.check_value(ValueCheck.declaration(ValueCheck.KEY.HOTSTRINGS_CONFIG_ANY_PRIORITY), value)
		if not checked.ok then
			Logger.warn(LOG, "Refusing priority %s for '%s' (%s, %s-%s).", tostring(payload.priority),
				tostring(payload.category), checked.reason, tostring(checked.min), tostring(checked.max))
			return push_state(state, context)
		end
		set_override(state, payload.category, section_of(payload), "priority", value, context)
		return push_state(state, context)
	end

	if action == "clear_priority" and payload.category then
		set_override(state, payload.category, section_of(payload), "priority", nil, context)
		return push_state(state, context)
	end

	if action == "set_all_grey" then
		-- Every category's own colour set to the neutral shade, and every per-section
		-- colour override wiped so the neutral actually cascades down. Clearing the
		-- sections is the half that matters: leaving them would repaint the headings
		-- and leave the rows underneath in their old colours, which looks like the
		-- button half-worked.
		--
		-- Delays are deliberately untouched — the button is about colour, and a user
		-- who wants their timing back has no way to ask for it here.
		local config = state and state.config
		if type(config) == "table" and type(config.get_categories) == "function"
			and type(config.get_neutral_color) == "function" and type(config.set_override) == "function" then
			-- No `or "#……"` here. The colour comes from the shared defaults, which
			-- the config module loads fail-fast; substituting a literal would repaint
			-- the user's categories a shade nothing else in the product uses.
			local manager = require("core.ui.ui.webview_manager")
			local setter = config.set_override
			local function owned()
				return state.config == config and config.set_override == setter
					and (context == nil or window_current(context, manager))
			end
			local function paint(id, section, value)
				if not owned() then return false end
				local called, accepted = pcall(set_override, state, id, section, "color", value, context)
				return called and accepted == true and owned()
			end
			local function refused()
				Logger.error(LOG, "All-grey stopped because a colour could not be saved; earlier changes may remain.")
				if owned() then
					push_state(state, context)
					if owned() and type(state.notify_error) == "function" then
						pcall(state.notify_error, "healthcheck.status.failed")
					end
				end
				return { grey = false }
			end
			local neutral = config.get_neutral_color()
			if not owned() or not require("hotstrings.engine.catalogue.personal_metadata").valid("color", neutral) then return refused() end
			local categories = config.get_categories()
			if not owned() or type(categories) ~= "table" then return refused() end
			for id, category in pairs(categories) do
				if not paint(id, nil, neutral) then return refused() end
				for _, section in ipairs(type(category) == "table" and category.sections_order or {}) do
					if not paint(id, section, nil) then return refused() end
				end
			end
		else
			Logger.error(LOG, "'set_all_grey' needs get_categories and get_neutral_color — nothing changed.")
		end
		return push_state(state, context)
	end

	if action == "reset_all" then
		-- Overrides only. This used to call config.reset_defaults() first, and on
		-- this driver that is `return M.enable_all()` — so a user who had switched
		-- off, say, autocorrection and rolls, and then clicked reset to undo a
		-- colour experiment, silently got every disabled pack switched back on and
		-- thousands of expansions firing again. Neither reference driver touches
		-- enablement here: macOS clears overrides category by category and section
		-- by section, and that is the whole contract of this button.
		if state.config and type(state.config.get_categories) == "function"
			and type(state.config.clear_override) == "function" then
			local categories = state.config.get_categories()
			if type(categories) ~= "table" then return { reset = false } end
			-- Personal metadata has no atomic multi-field reset. Refuse the whole
			-- operation before changing other categories instead of reporting a partial reset.
			for id in pairs(categories) do
				if PersonalFiles.components(id) then
					Logger.error(LOG, "Reset all refused: personal-file metadata cannot be reset atomically.")
					local manager = require("core.ui.ui.webview_manager")
					if type(state.notify_error) == "function" and (context == nil or window_current(context, manager)) then
						pcall(state.notify_error, "hs_config.reset_all_personal_unavailable")
					end
					return { reset = false }
				end
			end
			local config, clear = state.config, state.config.clear_override
			local manager = require("core.ui.ui.webview_manager")
			local function reset_one(id, section)
				if state.config ~= config or config.clear_override ~= clear
					or context ~= nil and not window_current(context, manager) then return false end
				local ok, cleared = pcall(clear, id, section)
				return ok and cleared == true
			end
			local function refused()
				Logger.error(LOG, "Reset all stopped because an override could not be cleared; earlier changes may remain.")
				if context == nil or window_current(context, manager) then
					push_state(state, context)
					if type(state.notify_error) == "function" and (context == nil or window_current(context, manager)) then
						pcall(state.notify_error, "healthcheck.status.failed")
					end
				end
				return { reset = false }
			end
			for id, category in pairs(categories) do
				if not reset_one(id, nil) then return refused() end
				-- Sections too: a per-section delay left behind after "reset
				-- everything" is a setting the user cannot see and did not keep.
				for _, section in ipairs(type(category) == "table" and category.sections_order or {}) do
					if not reset_one(id, section) then return refused() end
				end
			end
		end
		return push_state(state, context)
	end

	if action == "close" then
		local close = type(context) == "table" and context.close_owned_window or nil
		if type(close) ~= "function" then
			Logger.error(LOG, "Hotstrings settings close refused — no owned window capability.")
			return { closed = false }
		end
		local ok, closed = pcall(close)
		if not ok or closed ~= true then
			Logger.error(LOG, "Hotstrings settings window did not close: %s.", tostring(closed))
			return { closed = false }
		end
		Logger.info(LOG, "Hotstrings settings window closed.")
		return { closed = true }
	end

	Logger.debug(LOG, "Unknown action: %s", tostring(action))
	return nil
end

return M
