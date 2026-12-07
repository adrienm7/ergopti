--- infra/layout_emulation_preferences.lua

--- ==============================================================================
--- MODULE: Layout Emulation Preferences (Linux)
--- DESCRIPTION:
--- Reads and writes the [layout] settings of the layout emulation in
--- config.toml: which layout is emulated (emulated_layout, ergopti_variant,
--- ergopti_base), its AltGr layer (ergopti_alt_gr) and its four row switches
--- (emulate_<row>), « Touches de jeu » (game_keys, game_keys_apps) and the
--- chat keys of game mode (game_chat_default_keys, game_chat_keys,
--- game_chat_resync_key) and its chat detection on screen (game_chat_vision,
--- game_chat_vision_interval_ms). The
--- emulation (modules/keymap/layout_emulation.lua) reads them through the
--- shared resolvers; this module writes them for the menu.
---
--- FEATURES & RATIONALE:
--- 1. Read on every use, so a hand edit applies the next time the emulation reloads.
--- 2. Sparse durable writes through the shared writer's compare-and-swap
---    publication, several leaves in one batch; a value equal to its default
---    deletes the key. Which leaves a choice writes is the shared resolver's.
--- ==============================================================================

local M = {}
local Manifest = require("menu.engine.manifest_reader")
local ConfigPaths = require("settings.engine.paths")
local Writer = require("core.text.engine.toml_codec.writer")
local Codec = require("core.text.engine.toml_codec")
local Logger = require("core.logger.engine.shim")
local ConfigOutdated = require("settings.engine.migration.outdated")
local Settings = require("layouts.engine.emulation.settings")
local GameKeys = require("layouts.engine.emulation.game_keys")
local GameChat = require("layouts.engine.emulation.game_chat")
local GameChatVision = require("layouts.engine.emulation.game_chat_vision")
local LOG = "infra.layout_emulation_preferences"

--- Reads config.toml and its exact source.
--- @return table config Parsed config.toml.
--- @return table source Classified source bytes for a conditional write.
function M.snapshot()
	local bytes, status, detail = Writer.read_classified(ConfigPaths.config("config.toml"))
	assert(status == "ok" or status == "absent", "layout emulation preferences are unreadable: " .. tostring(detail))
	return Codec.decode(bytes or ""), { status = status, content = bytes }
end

--- The emulation settings in force.
--- @param config table|nil A parsed config.toml already read; read now when nil.
--- @return table settings layouts/engine/emulation/settings.lua's resolve result.
function M.settings(config)
	return Settings.resolve(config or (M.snapshot()), Manifest.default_for,
		function(segments, detail) ConfigOutdated.report(segments, detail, Logger) end)
end

--- The value of one switch in force.
--- @param path string One of the shared resolver's SWITCHES.
--- @return boolean
function M.switch(path)
	return Settings.switch_value(M.settings(), path)
end

--- Publishes several leaves in one batch while preserving the rest of config.toml.
--- @param values table path -> value.
--- @return boolean committed
local function publish(values)
	local called, committed, detail = pcall(function()
		local _, source = M.snapshot()
		return Writer.batch_write(ConfigPaths.config("config.toml"),
			Settings.operations(values, Manifest.sparse_operation), nil, source)
	end)
	if not called or committed ~= true then
		Logger.error(LOG, "Layout emulation settings were not persisted: %s.", tostring(called and detail or committed))
		return false
	end
	Logger.debug(LOG, "Layout emulation settings persisted.")
	return true
end

--- Sets one switch.
--- @param path string One of the shared resolver's SWITCHES.
--- @param value boolean
--- @return boolean committed
function M.set_switch(path, value)
	if Settings.SWITCHES[path] == nil or type(value) ~= "boolean" then
		Logger.error(LOG, "Refused layout emulation switch %s = %s.", tostring(path), tostring(value))
		return false
	end
	return publish({ [path] = value })
end

--- Chooses the emulated layout: "none", a built-in Ergopti variant or a registry id.
--- The layout chosen leads the recent layouts, written in the same batch.
--- @param choice string
--- @return boolean committed
function M.choose(choice)
	local values = Settings.choice_values(choice, M.settings().recents)
	if values == nil then
		Logger.error(LOG, "Refused emulated layout choice %s.", tostring(choice))
		return false
	end
	return publish(values)
end

--- The « Touches de jeu » settings in force.
--- @param config table|nil A parsed config.toml already read; read now when nil.
--- @return table settings layouts/engine/emulation/game_keys.lua's resolve result.
function M.game_keys(config)
	return GameKeys.resolve(config or (M.snapshot()), Manifest.default_for,
		function(segments, detail) ConfigOutdated.report(segments, detail, Logger) end)
end

--- Sets the global « Touches de jeu » choice, or an application's own.
--- @param app string|nil The application's WM class or app_id; nil for the global choice.
--- @param choice string|nil "physical" or "letters"; nil to follow the global one again.
--- @return boolean committed
function M.set_game_keys(app, choice)
	local values = GameKeys.write_values(M.game_keys(), "linux", app, choice)
	return values ~= nil and publish(values)
end


--- The chat settings of game mode in force.
--- @param config table|nil A parsed config.toml already read; read now when nil.
--- @return table settings layouts/engine/emulation/game_chat.lua's resolve result.
function M.game_chat(config)
	return GameChat.resolve(config or (M.snapshot()), Manifest.default_for,
		function(segments, detail) ConfigOutdated.report(segments, detail, Logger) end)
end

--- Sets a game's own chat keys.
--- @param app string The game's WM class or app_id.
--- @param codes table|nil W3C codes; nil to use the default chat keys again.
--- @return boolean committed
function M.set_game_chat_keys(app, codes)
	local values = GameChat.write_values(M.game_chat(), "linux", app, codes)
	return values ~= nil and publish(values)
end

--- The chat detection settings in force.
--- @param config table|nil A parsed config.toml already read; read now when nil.
--- @return table settings layouts/engine/emulation/game_chat_vision.lua's resolve result.
function M.game_chat_vision(config)
	return GameChatVision.resolve(config or (M.snapshot()), Manifest.default_for,
		function(segments, detail) ConfigOutdated.report(segments, detail, Logger) end)
end

--- Sets or removes a game's chat reference.
--- @param app string The game's WM class or app_id.
--- @param ref table|nil The reference; nil removes it.
--- @return boolean committed
function M.set_game_chat_vision(app, ref)
	local called, values = pcall(GameChatVision.write_values, M.game_chat_vision(), "linux", app, ref)
	if not called then
		Logger.error(LOG, "Refused chat reference for %s: %s.", tostring(app), tostring(values))
		return false
	end
	return publish(values)
end

return M
