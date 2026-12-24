--- _shared/layouts/engine/emulation/menu.lua

--- ==============================================================================
--- MODULE: Layout Emulation Menu Rows (Shared)
--- DESCRIPTION:
--- The row data macOS and Linux draw for the layout emulation in the Keyboard
--- layout menu: the « Layout to emulate » submenu (none, the layouts chosen
--- last, « Others… »), the choices of the picker window « Others… » opens (the
--- built-in Ergopti variants, the layouts the user saved from the layout
--- editor, the registry layouts), the switch rows of its layers and rows, and
--- the « Touches de jeu » choices. A saved layout this driver cannot emulate
--- is listed greyed with why, never left out.
--- Pure data: the drivers' renderers materialise the rows and own the writes.
--- ==============================================================================

local FoldCollation = require("core.text.engine.fold_collation")
local LabelValue = require("core.i18n.engine.label_value")
local Recents = require("layouts.engine.emulation.recents")

local M = {}

-- The built-in choices, in menu order, with the onboarding's labels.
M.BUILTIN = {
	{ value = "none", label_key = "onboarding.layout.emulated_none" },
	{ value = "ergopti", label_key = "onboarding.layout.emulated_ergopti" },
	{ value = "ergopti_plus", label_key = "onboarding.layout.emulated_ergopti_plus" },
}

-- The picker id of a saved layout source: this prefix and its file name, which
-- no registry id can spell (registry ids hold no colon).
M.SAVED_PREFIX = "saved:"

-- Why a saved layout source is greyed in the picker (source_store.lua saved).
M.SAVED_REASONS = {
	not_compiled = "emulation_picker.reason.not_compiled",
	refused = "emulation_picker.reason.refused",
	unreadable = "emulation_picker.reason.unreadable",
}

-- Why a registry layout the app only downloads is greyed until it is installed:
-- the layout manager shows its author and licence before the download.
local DOWNLOAD_FIRST_KEY = "emulation_picker.reason.download_first"

--- Checks the saved-sources port of the menu.
--- @param saved any { list = function() -> source_store.lua saved entries,
---   choose = function(file) -> committed, composer_id = the composed layout's id }
local function check_saved(saved)
	if type(saved) ~= "table" or type(saved.list) ~= "function" or type(saved.choose) ~= "function"
		or type(saved.composer_id) ~= "string" then
		error("The layout to emulate needs its saved layout sources port: list, choose and composer_id.")
	end
end

--- The picker choices of the saved layout sources, read afresh, by name.
--- @param opts table The menu options (t, fold, saved).
--- @param current string The choice in force.
--- @return table choices Array of { id, label, current, disabled?, reason? }.
local function saved_choices(opts, current)
	check_saved(opts.saved)
	local result = {}
	for _, entry in ipairs(opts.saved.list()) do
		local choice = { id = M.SAVED_PREFIX .. entry.file, label = entry.name,
			current = current == opts.saved.composer_id and entry.composed == true }
		if entry.emulable ~= true then
			local key = M.SAVED_REASONS[entry.reason]
			if key == nil then error("A saved layout source is greyed for an unknown reason: " .. tostring(entry.reason)) end
			choice.current, choice.disabled, choice.reason = false, true, opts.t(key)
		end
		result[#result + 1] = choice
	end
	table.sort(result, FoldCollation.comparator(opts.fold,
		function(choice) return choice.label end, function(choice) return choice.id end))
	return result
end

--- The current choice of the settings, in the vocabulary of the choices.
--- @param settings table layouts/engine/emulation/settings.lua's resolve result.
--- @param emulated_layout string|nil The registry id chosen outside the built-in variants.
--- @return string "none", "ergopti", "ergopti_plus" or a registry id.
local function current_choice(settings, emulated_layout)
	if type(emulated_layout) == "string" and emulated_layout ~= "" then return emulated_layout end
	-- The selection alone: the layer switches select no layout.
	if settings.id == nil then return "none" end
	return settings.id == "ergopti_plus" and "ergopti_plus" or "ergopti"
end

--- Every choice, the choice in force and its label.
--- @param opts table { t, settings, snapshot = layout registry snapshot,
---   fold = text_fold.json's folding map, which orders the registry layouts }
--- @return table choices Array of { value, label, download_first? }, « None » first;
---   download_first: a layout the app does not ship and the user has not installed.
--- @return string current The choice in force.
--- @return string shown The label of the choice in force.
local function all_choices(opts)
	local t, settings, snapshot = opts.t, opts.settings, opts.snapshot or {}
	local registry_ids = {}
	local installed = type(snapshot.installed) == "table" and snapshot.installed or {}
	for _, entry in ipairs(type(snapshot.index) == "table" and snapshot.index.layouts or {}) do
		if type(entry) == "table" and type(entry.id) == "string" and entry.id ~= "ergopti" and entry.id ~= "ergopti_plus" then
			registry_ids[#registry_ids + 1] = { id = entry.id, name = type(entry.name) == "string" and entry.name or entry.id,
				download_first = entry.distribution == "download" and installed[entry.id] == nil }
		end
	end
	for id, entry in pairs(installed) do
		local listed = false
		for _, known in ipairs(registry_ids) do listed = listed or known.id == id end
		if not listed and id ~= "ergopti" and id ~= "ergopti_plus" then
			registry_ids[#registry_ids + 1] = { id = id, name = type(entry.name) == "string" and entry.name or id }
		end
	end
	-- The order Windows reads with StrCompare(..., "Locale"): « bépo » among the b.
	table.sort(registry_ids, FoldCollation.comparator(opts.fold,
		function(entry) return entry.name end, function(entry) return entry.id end))
	-- The id stored in emulated_layout tells a registry choice from a built-in one.
	local emulated_layout = settings.id ~= nil and settings.id ~= "ergopti" and settings.id ~= "ergopti_plus"
		and settings.id or nil
	local current = current_choice(settings, emulated_layout)
	local choices, shown = {}, nil
	local function add(value, label, download_first)
		if value == current then shown = label end
		choices[#choices + 1] = { value = value, label = label, download_first = download_first == true }
	end
	for _, choice in ipairs(M.BUILTIN) do add(choice.value, t(choice.label_key)) end
	for _, entry in ipairs(registry_ids) do add(entry.id, entry.name, entry.download_first) end
	local fallback = false
	if shown == nil then
		-- A stored layout absent from the catalogue stays named, never "none".
		shown, fallback = current, true
		add(current, current)
	end
	return choices, current, shown, fallback
end

--- The « Layout to emulate » submenu: one radio group of « None » and the
--- quick choices (the layout in force and the ones chosen last,
--- layouts/engine/emulation/recents.lua), then « Others… », which opens the
--- picker of every layout (maintainer decision of 2026-11-25).
--- @param opts table { t, settings, status = { active, id, error }, snapshot = layout registry snapshot,
---   fold = text_fold.json's folding map, choose = function(choice) -> committed, open_picker = function({ choices, choose }),
---   others_rows = function(open) -> rows }: open_picker is the driver's picker window
---   (ui/emulation_picker), handed the choices of M.picker_choices and the same choose
---   the radio rows run; others_rows renders the menu manifest's
---   layout_emulation_others_commands with open as the « Others… » command.
--- @return table rows One row holding the choices.
function M.choice_rows(opts)
	if type(opts.choose) ~= "function" or type(opts.open_picker) ~= "function"
		or type(opts.others_rows) ~= "function" then
		error("The layout to emulate needs its choose and open_picker actions and the menu templates.")
	end
	local t = opts.t
	local choices, current, shown = all_choices(opts)
	local labels, offered = {}, {}
	for _, choice in ipairs(choices) do
		labels[choice.value] = choice.label
		offered[choice.value] = not choice.download_first or choice.value == current
	end
	local recents = type(opts.settings.recents) == "table" and opts.settings.recents or {}
	local quick = Recents.quick(current, recents, function(id) return offered[id] == true end)
	local items = {}
	local function add(value)
		-- One choice of several: drawn as a radio where the tray has one.
		items[#items + 1] = { label = labels[value], checked = value == current, radio = true,
			action = function() opts.choose(value) end }
	end
	add("none")
	for _, id in ipairs(quick) do add(id) end
	check_saved(opts.saved)
	local others = opts.others_rows(function()
		return opts.open_picker({ choices = function() return M.picker_choices(opts) end, choose = function(id)
			-- A saved layout source is emulated through the composer's slot.
			if id:sub(1, #M.SAVED_PREFIX) == M.SAVED_PREFIX then return opts.saved.choose(id:sub(#M.SAVED_PREFIX + 1)) end
			return opts.choose(id)
		end })
	end)
	if type(others) ~= "table" then error("The menu manifest refused layout_emulation_others_commands.") end
	for _, row in ipairs(others) do items[#items + 1] = row end
	if type(opts.status) == "table" and opts.status.error ~= nil then
		shown = shown .. " — " .. t("menu.layout.emulation_failed")
	end
	return { { label = LabelValue.compose(t, t("menu.layout.emulated_layout"), shown), items = items } }
end

--- The choices of the emulation picker window (_shared/ui/emulation_picker):
--- every layout the menu could emulate, « None » left to the menu's first row:
--- the built-in variants, the layouts saved from the layout editor (read at
--- each opening, so one saved a moment ago is there), then the registry ones.
--- @param opts table { t, settings, snapshot = layout registry snapshot, fold = text_fold.json's folding map,
---   saved = { list, choose, composer_id } }
--- @return table choices Array of { id, label, current, disabled?, reason? }.
function M.picker_choices(opts)
	local choices, current, _, fallback = all_choices(opts)
	local saved = saved_choices(opts, current)
	local saved_current = false
	for _, choice in ipairs(saved) do saved_current = saved_current or choice.current end
	local result = {}
	for index, choice in ipairs(choices) do
		-- The composed layout in force is named by the saved source it types.
		local unnamed = fallback and index == #choices and saved_current
		if choice.value ~= "none" and not unnamed then
			result[#result + 1] = { id = choice.value, label = choice.label, current = choice.value == current
				and not (saved_current and choice.value == opts.saved.composer_id) }
			if choice.download_first then
				local row = result[#result]
				row.current, row.disabled, row.reason = false, true, opts.t(DOWNLOAD_FIRST_KEY)
			end
		end
		if index == #M.BUILTIN then
			for _, entry in ipairs(saved) do result[#result + 1] = entry end
		end
	end
	return result
end

--- « Touches de jeu » (maintainer decision of 2026-11-26), in the tuning section:
--- one submenu holding the global choice (one radio row per choice, greyed with
--- why where the OS cannot honour it, the checked choice's limit beneath) and
--- the front application's own choice, which makes it a game.
--- @param opts table { t, settings = game_keys.lua resolve result, route = function(choice, game) ->
---   game_keys.lua route, app = the front application's identity or nil,
---   app_name = the name the row shows for it (default `app`; an identity such as a bundle id or an
---   executable file name is no name a person reads), app_choice = its own choice or nil,
---   choose = function(choice), choose_app = function(choice|nil),
---   chat = { keys = the front game's chat keys (game_chat.lua keys_for), edit = function() opening
---   the chat-key prompt, resync_label = the resync chord as a person reads it ("AltGr+`"),
---   reason_key = a platform_reason.* key greying a part the OS cannot do here, or nil,
---   vision = nil, or the front game's chat detection: { has_ref = boolean, capture = function(),
---   remove = function(), can_capture = boolean (its window was seen in front), refused_key = the
---   locale key of why its looks stopped (game_chat_vision.lua reason_key), or nil } } }
--- @return table rows One row holding the choices.
function M.game_keys_rows(opts)
	if type(opts.choose) ~= "function" or type(opts.choose_app) ~= "function" or type(opts.route) ~= "function" then
		error("The game keys need their choose, choose_app and route ports.")
	end
	local chat = opts.chat
	if type(chat) ~= "table" or type(chat.edit) ~= "function" or type(chat.keys) ~= "table"
		or type(chat.resync_label) ~= "string" then
		error("The game keys need their chat port: keys, edit and resync_label.")
	end
	local GameChat = require("layouts.engine.emulation.game_chat")
	local t = opts.t
	local GameKeys = require("layouts.engine.emulation.game_keys")
	local function choice_row(choice, checked, game, action)
		local route = opts.route(choice, game)
		local row = { label = t("menu.layout.game_keys." .. choice), checked = checked, radio = true, action = action }
		if route.available ~= true then row.disabled, row.disabled_reason_key = true, route.reason_key end
		return row, route
	end
	local items, note = {}, nil
	for _, choice in ipairs(GameKeys.CHOICES) do
		local row, route = choice_row(choice, choice == opts.settings.choice, false, function() opts.choose(choice) end)
		if row.checked then note = route.note_key end
		items[#items + 1] = row
	end
	if note ~= nil then items[#items + 1] = { label = t(note), disabled = true } end
	-- How a listed game behaves, and what the OS cannot do of it here.
	items[#items + 1] = { label = t("menu.layout.game_chat_help"):gsub("{1}", function() return chat.resync_label end),
		disabled = true }
	if chat.reason_key ~= nil then items[#items + 1] = { label = t(chat.reason_key), disabled = true } end
	if opts.app == nil then
		items[#items + 1] = { label = t("menu.layout.game_keys_no_app"), disabled = true }
	else
		local own = { { label = t("menu.layout.game_keys_app_default"), checked = opts.app_choice == nil, radio = true,
			action = function() opts.choose_app(nil) end } }
		for _, choice in ipairs(GameKeys.CHOICES) do
			own[#own + 1] = (choice_row(choice, choice == opts.app_choice, true, function() opts.choose_app(choice) end))
		end
		-- A listed game: the keys that open its chat (game mode until one of them).
		if opts.app_choice ~= nil then
			own[#own + 1] = { separator = true }
			local keys_label = GameChat.format(chat.keys)
			own[#own + 1] = { label = t("menu.layout.game_chat_app_keys"):gsub("{1}", function() return keys_label end),
				action = chat.edit }
			-- Its chat detection on screen (phase 2): why the looks stopped, then
			-- capture its chat box or remove it.
			local vision = chat.vision
			if type(vision) == "table" then
				if vision.refused_key ~= nil then
					own[#own + 1] = { label = t("menu.layout.game_chat_vision_refused") .. " — " .. t(vision.refused_key),
						disabled = true }
				end
				if vision.has_ref then
					own[#own + 1] = { label = t("menu.layout.game_chat_vision_remove"), action = vision.remove }
				else
					own[#own + 1] = { label = t("menu.layout.game_chat_vision_capture"), action = vision.capture,
						disabled = vision.can_capture ~= true }
				end
			end
		end
		local app_name = opts.app_name or opts.app
		local title = t("menu.layout.game_keys_app"):gsub("{1}", function() return app_name end)
		local shown = opts.app_choice ~= nil and t("menu.layout.game_keys." .. opts.app_choice)
			or t("menu.layout.game_keys_app_default")
		items[#items + 1] = { label = LabelValue.compose(t, title, shown), items = own }
	end
	return { { label = LabelValue.compose(t, t("menu.layout.game_keys"), t("menu.layout.game_keys." .. opts.settings.choice)),
		items = items } }
end

--- One switch row of the emulation.
--- @param opts table { t, label_key, checked, toggle = function(new_value) }
--- @return table row
function M.switch_row(opts)
	local checked = opts.checked == true
	return { label = opts.t(opts.label_key), checked = checked, action = function() opts.toggle(not checked) end }
end

return M
