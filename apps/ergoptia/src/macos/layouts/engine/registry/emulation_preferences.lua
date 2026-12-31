--- layouts/engine/registry/emulation_preferences.lua

--- ==============================================================================
--- MODULE: Layout Emulation Preferences (macOS)
--- DESCRIPTION:
--- Reads and writes the [layout] settings of the layout emulation through the
--- menu's preference state (settings/engine/preferences/preferences.lua flat keys layout_emulated_layout,
--- layout_ergopti_variant, layout_ergopti_base, layout_ergopti_alt_gr,
--- layout_emulate_<row>, the « Touches de jeu » layout_game_keys and
--- layout_game_keys_apps, and game chat mode's layout_game_chat_default_keys,
--- layout_game_chat_keys and layout_game_chat_resync_key, and its chat detection's
--- layout_game_chat_vision and layout_game_chat_vision_interval_ms), so the keyboard-layout scope's restore and clear, the
--- session demotions and every save see them like any other row. The emulation
--- (layouts/engine/registry/emulation.lua) reads config.toml through the shared
--- resolver after each save.
--- ==============================================================================

local M = {}
local Manifest = require("menu.engine.manifest_reader")
local Logger = require("core.logger.engine.logger")
local Settings = require("layouts.engine.emulation.settings")
local GameKeys = require("layouts.engine.emulation.game_keys")
local GameChat = require("layouts.engine.emulation.game_chat")
local GameChatVision = require("layouts.engine.emulation.game_chat_vision")
local ConfigKeys = require("settings._generated.keys")
local LOG = "layouts.engine.registry.emulation_preferences"

--- The flat state key of one [layout] path.
local function flat_key(path)
	return assert(require("settings.engine.preferences.preferences").flat_key_for(path), "no preference owner for " .. tostring(path))
end

--- The emulation settings the menu state holds.
--- @param state table The menu preference state.
--- @return table settings layouts/engine/emulation/settings.lua's resolve result.
function M.settings(state)
	local layout = {}
	for _, leaf in ipairs(Settings.LEAVES) do
		local section, key = leaf.path:match("^([^.]+)%.([^.]+)$")
		if section == "layout" and type(state) == "table" then layout[key] = state[flat_key(leaf.path)] end
	end
	return Settings.resolve({ layout = layout }, Manifest.default_for)
end

--- The value of one switch in the state.
--- @param state table
--- @param path string One of the shared resolver's SWITCHES.
--- @return boolean
function M.switch(state, path)
	return Settings.switch_value(M.settings(state), path)
end

--- Stores several leaves in the state and saves them; the state is rolled back
--- when the save is refused.
--- @return boolean committed
local function publish(state, save_prefs, values)
	if type(state) ~= "table" or type(save_prefs) ~= "function" then
		Logger.error(LOG, "No preference state to store the layout emulation settings in.")
		return false
	end
	-- A list, not a key → value map: a leaf that was absent has a nil previous
	-- value, which a map would drop, leaving the refused value in the state.
	local previous = {}
	for path, value in pairs(values) do
		local key = flat_key(path)
		previous[#previous + 1] = { key = key, value = state[key] }
		state[key] = value
	end
	if save_prefs() ~= true then
		for _, entry in ipairs(previous) do state[entry.key] = entry.value end
		Logger.error(LOG, "Layout emulation settings were not persisted.")
		return false
	end
	Logger.debug(LOG, "Layout emulation settings persisted.")
	return true
end

--- Sets one switch.
--- @param state table
--- @param save_prefs function
--- @param path string One of the shared resolver's SWITCHES.
--- @param value boolean
--- @return boolean committed
function M.set_switch(state, save_prefs, path, value)
	return Settings.set_switch(path, value, function(values) return publish(state, save_prefs, values) end, Logger, LOG)
end

--- Chooses the emulated layout: "none", a built-in Ergopti variant or a registry id.
--- The layout chosen leads the recent layouts, saved with it.
--- @param state table
--- @param save_prefs function
--- @param choice string
--- @return boolean committed
function M.choose(state, save_prefs, choice)
	return Settings.choose(choice, M.settings(state),
		function(values) return publish(state, save_prefs, values) end, Logger, LOG)
end

--- Gives the emulated layout switch (layouts/engine/emulation/switch.lua) this
--- menu's preferences, so a key changes the layout exactly as a click there does.
--- @param state table
--- @param save_prefs function
--- @param notify function notify(text, title, level)
--- @param redraw function Draws the menu again.
function M.bind_switch(state, save_prefs, notify, redraw)
	require("layouts.engine.emulation.switch").install({
		settings = function() return M.settings(state) end,
		choose = function(id) return M.choose(state, save_prefs, id) end,
		registry = require("layouts.engine.registry.registry"), emulation = require("layouts.engine.registry.emulation"),
		read = require("core.fs.adapters.file_system").read, shared = require("core.fs.engine.paths").shared,
		translate = function(key) return require("core.i18n.engine.i18n").get(key) end,
		redraw = redraw,
		notify = function(text, level) notify(text, nil, level) end,
	})
end

--- Chooses whose shortcuts the emulated layout sends: "own", "azerty" or "qwerty".
--- @param state table
--- @param save_prefs function
--- @param choice string
--- @return boolean committed
function M.set_shortcut_layout(state, save_prefs, choice)
	return Settings.set_shortcut_layout(choice, function(values) return publish(state, save_prefs, values) end, Logger, LOG)
end

--- The « Touches de jeu » settings the menu state holds.
--- @param state table The menu preference state.
--- @return table settings layouts/engine/emulation/game_keys.lua's resolve result.
function M.game_keys(state)
	local layout = {}
	if type(state) == "table" then
		layout[ConfigKeys.LEAF.GAME_KEYS] = state[flat_key(ConfigKeys.KEY.LAYOUT_GAME_KEYS)]
		layout[ConfigKeys.LEAF.GAME_KEYS_APPS] = state[flat_key(ConfigKeys.KEY.LAYOUT_GAME_KEYS_APPS)]
	end
	return GameKeys.resolve({ layout = layout }, Manifest.default_for, function(segments, detail)
		require("settings.engine.migration.outdated").report(segments, detail, Logger)
	end)
end

--- Saves the global « Touches de jeu » choice, or an application's own.
--- @param state table
--- @param save_prefs function
--- @param app string|nil The application's bundle identifier; nil for the global choice.
--- @param choice string|nil "physical" or "letters"; nil to follow the global one again.
--- @return boolean committed
function M.set_game_keys(state, save_prefs, app, choice)
	local values = GameKeys.write_values(M.game_keys(state), "macos", app, choice)
	return values ~= nil and publish(state, save_prefs, values)
end

--- The game chat settings the menu state holds.
--- @param state table The menu preference state.
--- @return table settings layouts/engine/emulation/game_chat.lua's resolve result.
function M.game_chat(state)
	local layout = {}
	if type(state) == "table" then
		for _, leaf in ipairs({ "GAME_CHAT_DEFAULT_KEYS", "GAME_CHAT_KEYS", "GAME_CHAT_RESYNC_KEY" }) do
			layout[ConfigKeys.LEAF[leaf]] = state[flat_key(ConfigKeys.KEY["LAYOUT_" .. leaf])]
		end
	end
	return GameChat.resolve({ layout = layout }, Manifest.default_for, function(segments, detail)
		require("settings.engine.migration.outdated").report(segments, detail, Logger)
	end)
end

--- Saves a game's own chat keys.
--- @param state table
--- @param save_prefs function
--- @param app string The game's bundle identifier.
--- @param codes table|nil Its chat keys; nil to use the default keys again.
--- @return boolean committed
function M.set_game_chat_keys(state, save_prefs, app, codes)
	local values = GameChat.write_values(M.game_chat(state), "macos", app, codes)
	return values ~= nil and publish(state, save_prefs, values)
end

--- The chat detection settings the menu state holds.
--- @param state table The menu preference state.
--- @return table settings layouts/engine/emulation/game_chat_vision.lua's resolve result.
function M.game_chat_vision(state)
	local layout = {}
	if type(state) == "table" then
		for _, leaf in ipairs({ "GAME_CHAT_VISION", "GAME_CHAT_VISION_INTERVAL_MS" }) do
			layout[ConfigKeys.LEAF[leaf]] = state[flat_key(ConfigKeys.KEY["LAYOUT_" .. leaf])]
		end
	end
	return GameChatVision.resolve({ layout = layout }, Manifest.default_for, function(segments, detail)
		require("settings.engine.migration.outdated").report(segments, detail, Logger)
	end)
end

--- Saves or removes a game's chat reference.
--- @param state table
--- @param save_prefs function
--- @param app string The game's bundle identifier.
--- @param ref table|nil Its reference; nil to stop detecting its chat.
--- @return boolean committed
function M.set_game_chat_vision(state, save_prefs, app, ref)
	return GameChatVision.set_reference(M.game_chat_vision(state), "macos", app, ref,
		function(values) return publish(state, save_prefs, values) end, Logger, LOG)
end

return M
