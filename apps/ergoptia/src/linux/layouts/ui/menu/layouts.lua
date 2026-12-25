--- layouts/ui/menu/layouts.lua

--- ==============================================================================
--- MODULE: Linux Menu Keyboard Layout Submenu
--- DESCRIPTION:
--- Builds the tray's layouts and emulation submenu: the emulated layout and its
--- layers and rows, the desktop's input sources with the pause layout rows and
--- the layout manager, then the number-row policy and the other options that
--- work on any layout, with the notices a layout switch shows.
--- ==============================================================================

local M = {}

local NumberRowPolicy = require("layouts.engine.layout.number_row_policy")
local Logger = require("core.logger.engine.shim")
local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")
if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end

local show_error = require("menu.ui.builder.dialogs").show_error
local prompt_text_async = require("menu.ui.builder.dialogs").prompt_text_async

local LOG = "layouts.ui.menu.layouts"

--- Builds the layout selection submenu.
---
--- The rows were two names written out here — "qwerty" and "azerty" — while the
--- decoder already owned the list. `input_reader.get_layouts()` is the very table
--- it resolves keycodes through, so a menu that enumerates it by hand goes stale
--- the day a third one is added, and says nothing about which the driver can
--- actually decode.
--- Asks for a game's chat keys and writes them: empty gives it the default
--- keys again, a token naming no key is refused with why. Asynchronous: the
--- daemon keeps reading the keyboard, so the emulation types in the dialog.
--- @param app string The game's WM class or app_id.
--- @param chat_settings table game_chat.lua's resolve result.
--- @param changed function (committed) Called after a write.
--- @param ports table|nil Test seam: { ask = prompt_text_async(title, prompt, initial,
---   on_answer), show_error, write }; on_answer returns the outcome (nil when cancelled).
--- @return boolean opened
local function edit_chat_keys(app, chat_settings, changed, ports)
	ports = ports or {}
	local GameChat = require("layouts.engine.emulation.game_chat")
	local ask = ports.ask or prompt_text_async
	local fail = ports.show_error or show_error
	local write = ports.write or require("layouts.engine.registry.emulation_preferences").set_game_chat_keys
	local own, is_own = GameChat.keys_for(chat_settings, "linux", app)
	local prompt = i18n_safe("menu.layout.game_chat_prompt"):gsub("{1}", function() return app end)
		:gsub("{2}", function() return GameChat.format(chat_settings.default_keys) end)
	local title = i18n_safe("menu.layout.game_chat_app_keys"):gsub("{1}", function() return GameChat.format(own) end)
	return ask(title, prompt, is_own and GameChat.format(own) or "", function(answer)
		if type(answer) ~= "string" then return nil end
		local codes = nil
		if answer:match("%S") then
			local bad
			codes, bad = GameChat.parse(answer)
			if codes == nil then
				fail((i18n_safe("menu.layout.game_chat_invalid"):gsub("{1}", function() return bad end)))
				return false
			end
		end
		local committed = write(app, codes) == true
		changed(committed)
		return committed
	end) == true
end

--- The front game's chat detection port of the shared game_keys_rows: its
--- reference, why its looks stopped, capture and remove.
--- @param app string The game's WM class or app_id.
--- @param vision_settings table game_chat_vision.lua resolve's result.
--- @param changed function (committed) The menu's change handler.
--- @return table port
local function vision_port(app, vision_settings, changed)
	local Vision = require("layouts.engine.emulation.game_chat_vision")
	local Focus = require("layouts.engine.game_keys_focus")
	local function vision_changed(committed)
		if committed and Focus.is_initialised() then Focus.vision_changed() end
		changed(committed)
	end
	local refused = Focus.is_initialised() and Focus.vision_refused(app) or nil
	return {
		has_ref = Vision.ref_for(vision_settings, "linux", app) ~= nil,
		refused_key = refused and Vision.reason_key(refused) or nil,
		can_capture = true,
		capture = function() require("hotstrings.engine.expander.game_chat_capture").run(app, vision_changed) end,
		remove = function()
			vision_changed(require("layouts.engine.registry.emulation_preferences").set_game_chat_vision(app, nil))
		end,
	}
end

local function _build_layouts(ctx)
	local receive = ManifestMenu and ManifestMenu.group_receiver("top_level", "keyboard_layout")
	if not receive then return nil end
	local current = ctx.layout or "qwerty"
	local on_change = ctx.on_layout_change

	-- Layout selection controls character interpretation here; the manifest
	-- restricts the layout emulation switch to Windows with its reason.
	local render_ctx = {}
	for key, value in pairs(ctx) do render_ctx[key] = value end
	-- « Install or remove layouts… » opens the shared layout manager window.
	-- Creating a layout is Ergopti Studio's, the tray root's row right above.
	render_ctx.commands = {}
	for key, value in pairs(ctx.commands or {}) do render_ctx.commands[key] = value end
	render_ctx.commands[require("settings.engine.keys").COMMAND.LAYOUT_MANAGER] = function()
		if type(ctx.webview) ~= "table" or type(ctx.webview.show) ~= "function" then
			Logger.error(LOG, "No webview manager in the menu context — the layout manager cannot open.")
			return false
		end
		return ctx.webview.show(require("settings.engine.keys").COMMAND.LAYOUT_MANAGER)
	end

	local providers = {
		["base_layouts"] = function()
			local ok_reader, reader = pcall(require, "hotstrings.engine.input_reader")
			if not ok_reader or type(reader.get_layouts) ~= "function" then
				Logger.error(LOG, "The input reader exposes no layout table — no layout can be offered.")
				return {}
			end
			local known = reader.get_layouts()
			if type(known) ~= "table" then
				Logger.error(LOG, "The layout table is not a table — no layout can be offered.")
				return {}
			end

			-- Ordered: `pairs` would reshuffle the list on every menu build.
			local names = require("core.text.engine.table_util").sorted_keys(known)

			local rows = {}
			for _, name in ipairs(names) do
				local chosen = name
				rows[#rows + 1] = {
					label   = name,
					-- The tray draws its own mark. The glued "✓" this used to carry
					-- puts one platform's convention inside a string, and the row was
					-- not even a check item.
					checked = current == name,
					radio   = true,
					action  = function()
						if type(on_change) ~= "function" then
							Logger.error(LOG, "ctx.on_layout_change is absent — '%s' cannot be selected.", chosen)
							return
						end
						on_change(chosen)
					end,
				}
			end
			return rows
		end,
	}

	-- The layout emulation (layouts/engine/registry/emulation.lua): the layout it
	-- types over the session's XKB layout, its two layers and its four rows. A
	-- change is stored, then the emulation reloads it at once.
	local function emulation_changed(committed)
		if not committed then show_error(i18n_safe("menu.layout.emulation_not_saved")) end
		local reloaded = require("layouts.engine.registry.emulation").reload_if_started()
		if committed and reloaded == false then show_error(i18n_safe("menu.layout.emulation_failed")) end
		if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
	end
	local EmulationRows = require("layouts.engine.emulation.menu")
	-- One write for the radio rows and the picker window: stored, then applied live.
	local function choose_emulation(choice)
		local committed = require("layouts.engine.registry.emulation_preferences").choose(choice)
		emulation_changed(committed)
		return committed
	end
	-- One read of config.toml per build: the choice rows and the six switch
	-- rows each read and decoded it, seven times per tray rebuild.
	local emulation_settings, layout_config = nil, nil
	local function current_layout_config()
		layout_config = layout_config or (require("layouts.engine.registry.emulation_preferences").snapshot())
		return layout_config
	end
	local function current_emulation_settings()
		emulation_settings = emulation_settings or require("layouts.engine.registry.emulation_preferences").settings(current_layout_config())
		return emulation_settings
	end
	providers["layout_emulation"] = function()
		local Registry = require("layouts.engine.registry.registry")
		return EmulationRows.choice_rows({
			t = i18n_safe,
			settings = current_emulation_settings(),
			status = require("layouts.engine.registry.emulation").status(),
			snapshot = Registry.snapshot(),
			fold = require("core.text.engine.fold_collation").load(require("core.fs.adapters.file_system").read,
				require("core.fs.engine.paths").shared),
			choose = choose_emulation,
			-- The layouts saved from the layout editor, read at each opening of the
			-- picker; one is emulated through the composer's slot, then chosen.
			saved = require("layouts.engine.emulation.saved_port").new(Registry, choose_emulation),
			-- « Others… »: every layout, searchable, in the shared picker window.
			open_picker = require("layouts.ui.emulation_picker").open,
			others_rows = function(open)
				return ManifestMenu.template_rows("layout_emulation_others_commands",
					{ [require("settings.engine.keys").COMMAND.LAYOUT_EMULATION_OTHERS] = open }, {}, {})
			end,
		})
	end
	local function switch_rows(path, label_key)
		local Preferences = require("layouts.engine.registry.emulation_preferences")
		return EmulationRows.switch_row({
			t = i18n_safe, label_key = label_key,
			checked = require("layouts.engine.emulation.settings").switch_value(current_emulation_settings(), path),
			toggle = function(value) emulation_changed(Preferences.set_switch(path, value)) end,
		})
	end
	providers["layout_features_base"] = function()
		return { switch_rows(require("settings.engine.keys").KEY.LAYOUT_ERGOPTI_BASE, "layout.ergoptibase") }
	end
	providers["layout_features_altgr"] = function()
		return { switch_rows(require("settings.engine.keys").KEY.LAYOUT_ERGOPTI_ALT_GR, "layout.ergoptialtgr") }
	end
	-- « Shortcuts of »: whose shortcuts the emulated layout sends, typing nothing else.
	local ConfigKeys = require("settings.engine.keys")
	render_ctx.state_getters = {}
	for key, value in pairs(ctx.state_getters or {}) do render_ctx.state_getters[key] = value end
	render_ctx.state_getters[ConfigKeys.KEY.LAYOUT_SHORTCUT_LAYOUT] = function()
		return current_emulation_settings().shortcut_layout
	end
	render_ctx.commands[ConfigKeys.COMMAND.SHORTCUT_LAYOUT] = function(choice)
		local committed = require("layouts.engine.registry.emulation_preferences").set_shortcut_layout(choice)
		emulation_changed(committed)
		return committed
	end
	render_ctx.feature_rows = {}
	for path, row in pairs(ctx.feature_rows or {}) do render_ctx.feature_rows[path] = row end
	for _, row in ipairs({ "number_row", "top_row", "home_row", "bottom_row" }) do
		local path = "layout.emulate_" .. row
		render_ctx.feature_rows[path] = function() return switch_rows(path, "menu.layout.emulate_" .. row) end
	end
	-- The scope's restore and clear: the layout rows of config.toml (number-row
	-- ordering and edges), loaded by the session before they settle.
	local function apply_layout_scope(mode)
		-- Runs while paused: a pause stops typing, not configuration (EDD-1).
		local settled, committed = false, nil
		require("layouts.engine.keyboard_layout_scope").request(mode, function(ok, detail)
			settled, committed = true, ok
			if not ok then
				Logger.error(LOG, "Keyboard layout scope '%s' was not applied: %s.", mode, tostring(detail))
				show_error(i18n_safe("layouts.linux_rows_not_applied"))
			end
			-- The participant has already had the emulation type what was restored.
			if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		end)
		-- The session may answer later: a dispatched request is accepted now and
		-- its refusal is told when it settles.
		return not settled or committed == true
	end
	render_ctx.commands[require("settings.engine.keys").COMMAND.SCOPE_RESTORE] = function()
		return apply_layout_scope("recommended")
	end
	render_ctx.commands[require("settings.engine.keys").COMMAND.SCOPE_CLEAR] = function() return apply_layout_scope("clear") end

	-- Native-only status never acquires a preference or forced-input writer.
	render_ctx.commands[require("settings.engine.keys").COMMAND.NUMBER_ROW_MODE] = function() return false end
	render_ctx.commands[require("settings.engine.keys").COMMAND.NUMBER_ROW_EDGES] = function() return false end
	providers["number_row_policy"] = function()
		local NumberRowLive = require("layouts.engine.emulation.number_row_live")
		local available, reason = NumberRowLive.available()
		-- An emulation typing the number row applies the ordering itself; one with
		-- its base layer or its number row off leaves the row to the system layout.
		local emulating = require("layouts.engine.registry.emulation").status().number_row == true
		available = available or emulating
		local stored = NumberRowLive.stored()
		-- The choice is stored first; a refusal after that is told, except the two the
		-- greyed row already explains.
		local function applied(ok, code)
			if emulating then require("layouts.engine.registry.emulation").reload_if_started() end
			if not ok and code ~= "session_unsupported" and code ~= "no_source_layout" then
				show_error(i18n_safe("layouts.linux_rows_not_applied"))
			end
			if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		end
		return NumberRowPolicy.native_rows(ManifestMenu, render_ctx.commands, {
			available = available,
			reason_key = reason == "no_source_layout" and "platform_reason.number_row_live_no_layout"
				or "platform_reason.number_row_live_session",
			get_order = function() return stored.order end,
			get_edges = function() return stored.edges end,
			set_order = function(value) return NumberRowLive.set("order", value, applied) end,
			set_edges = function(value) return NumberRowLive.set("edges", value, applied) end,
		})
	end
	-- « Touches de jeu »: the global choice and the focused application's own,
	-- greyed with why where this session cannot honour one
	-- (layouts/engine/game_keys_focus.lua decides the switch on a focus change).
	providers["layout_game_keys"] = function()
		local Preferences = require("layouts.engine.registry.emulation_preferences")
		local Focus = require("layouts.engine.game_keys_focus")
		local GameKeys = require("layouts.engine.emulation.game_keys")
		local settings = Preferences.game_keys(current_layout_config())
		local GameChat = require("layouts.engine.emulation.game_chat")
		local chat_settings = Preferences.game_chat(current_layout_config())
		local app = Focus.is_initialised() and Focus.current_app() or nil
		local own, overridden = GameKeys.choice_for(settings, "linux", app)
		local function changed(committed)
			if not committed then show_error(i18n_safe("menu.layout.emulation_not_saved")) end
			-- The focused application takes its new keys at once.
			if committed and Focus.is_initialised() then Focus.on_focus(Focus.current_app()) end
			if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		end
		return EmulationRows.game_keys_rows({
			t = i18n_safe,
			settings = settings,
			app = app,
			app_choice = overridden and own or nil,
			route = function(choice, game)
				if not Focus.is_initialised() then
					return GameKeys.route("linux", require("layouts.engine.registry.emulation").status().active
						and GameKeys.MODE_EMULATION or GameKeys.MODE_SYSTEM, choice, {})
				end
				local caps, mode = Focus.caps(app, settings)
				caps.game = game
				return GameKeys.route("linux", mode, choice, caps)
			end,
			choose = function(choice) changed(Preferences.set_game_keys(nil, choice)) end,
			choose_app = function(choice) changed(Preferences.set_game_keys(app, choice)) end,
			-- Game mode and chat mode: the front game's chat keys, edited in a prompt.
			chat = {
				keys = (GameChat.keys_for(chat_settings, "linux", app)),
				edit = function() edit_chat_keys(app, chat_settings, changed) end,
				resync_label = Focus.resync_label(),
				reason_key = Focus.no_qwerty_reason(),
				vision = overridden and app ~= nil
					and vision_port(app, Preferences.game_chat_vision(current_layout_config()), changed) or nil,
			},
		})
	end
	-- Layout on pause / resume: the shared frames macOS draws, listing the
	-- desktop's own layouts (layouts/ui/menu/pause_layout_rows.lua).
	providers["layout_switching"] = function()
		if type(ctx.pause_layout) ~= "table" then
			Logger.error(LOG, "No pause layout switch in the menu context — its rows cannot be built.")
			return {}
		end
		return require("layouts.ui.menu.pause_layout_rows").rows({
			t = i18n_safe,
			show_error = show_error,
			on_changed = function()
				if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
			end,
			preferences = require("layouts.engine.emulation.pause_layout_preferences"),
			switch = ctx.pause_layout,
		})
	end
	-- How far GTK 3 applications compose the installed layouts' sequences.
	providers["compose_input_method"] = function()
		return require("menu.ui.compose_input_method_row").rows({ t = i18n_safe })
	end
	-- Input sources: the desktop's layouts, the active one ticked; choosing one
	-- switches the desktop (layouts/ui/menu/active_layout_rows.lua), as macOS does.
	providers["active_layouts"] = function()
		if type(ctx.pause_layout) ~= "table" then
			Logger.error(LOG, "No layout switch in the menu context — the input sources cannot be listed.")
			return {}
		end
		return require("layouts.ui.menu.active_layout_rows").rows({
			t = i18n_safe,
			show_error = show_error,
			on_changed = function()
				if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
			end,
			switch = ctx.pause_layout,
		})
	end
	-- « Raccourcis sur les lettres accentuées », the Windows letter pickers:
	-- one submenu per letter, « Par défaut (disposition) » then the 26 letters
	-- that override the layout.
	local group_builders = {}
	group_builders["accented_letters"] = function()
		local Accented = require("shortcuts.engine.accented_shortcuts")
		local settings = Accented.settings()
		if not settings then
			Logger.error(LOG, "The accented shortcuts cannot be read — their submenu is empty.")
			return nil
		end
		local function choose(id, letter)
			if not Accented.set(id, letter) then
				require("settings.engine.publication.save_failure").present(i18n_safe, function(message)
					show_error(message, i18n_safe("common.error_title"))
				end)
			end
			if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
		end
		local Emulated = require("layouts.engine.registry.emulation")
		local items = {}
		for _, id in ipairs(Accented.IDS) do
			local entry = settings[id]
			-- What the chords send now: the picked letter, else the emulated layout's.
			local layout_letter = Emulated.accented_layout_letter(id)
			local effective = entry.letter or layout_letter
			local default_label = layout_letter
				and (i18n_safe("menu.shortcuts.accented_layout_default_letter"):gsub("{1}", function()
					return layout_letter:upper()
				end))
				or i18n_safe("menu.shortcuts.accented_layout_default")
			local default_row = { { label = default_label, checked = entry.letter == nil,
				action = function() choose(id, nil) end } }
			local choices = {}
			for code = string.byte("a"), string.byte("z") do
				local letter = string.char(code)
				choices[#choices + 1] = { label = letter:upper(), checked = entry.letter == letter,
					action = function() choose(id, letter) end }
			end
			local letters = ManifestMenu.template_rows("accented_letter_picker_frame", {}, {}, {
				["accented_letter_default"] = function() return default_row end,
				["accented_letter_choices"] = function() return choices end,
			}) or {}
			-- « É → raccourcis de C », not the Windows title « Tous les raccourcis
			-- sur la touche É correspondent à ceux de C »: KDE Plasma cut that
			-- sentence before the letter, five rows read alike and a menu
			-- cannot scroll sideways (Arch field report, 2026-11-25). The whole
			-- sentence stays the row's tooltip.
			local key = require("core.text.engine.unicode_case").upper(Accented.LETTERS[id])
			local shown = effective and effective:upper() or key
			local caption = i18n_safe("shortcuts.accented_row"):gsub("{([12])}", function(slot)
				return slot == "1" and key or shown
			end)
			items[#items + 1] = { label = caption, checked = entry.letter ~= nil, items = letters,
				tooltip = i18n_safe("shortcuts." .. id:gsub("_", "")) .. shown }
		end
		return { items = items }
	end
	-- « Rangées émulées »: the four layout.emulate_<row> switches of the
	-- manifest's layout_emulated_rows_group, as Windows builds them. The
	-- renderer hands back finished tray rows while `items` takes row data, so
	-- they convert back first: passed as is, every row lacked a label and the
	-- submenu opened onto nothing.
	group_builders["layout_emulated_rows"] = function()
		local rendered = ManifestMenu.build("layout_emulated_rows_group", "Layout", nil, nil, render_ctx, providers)
		local child_rows = ManifestMenu.native_child_rows(rendered)
		if child_rows == nil then
			Logger.error(LOG, "The emulated rows could not be converted — their submenu is left out.")
			return nil
		end
		return { items = child_rows }
	end
	local rows = ManifestMenu
		and ManifestMenu.build("layout_menu", "Layout", nil, group_builders, render_ctx, providers)
		or {}
	return receive(rows, { layout_enabled = function() return nil end })
end

M.build = _build_layouts
M.edit_chat_keys = edit_chat_keys

return M
