--- tap_hold/ui/home_row.lua

--- ==============================================================================
--- MODULE: Home Row Window (Linux)
--- DESCRIPTION:
--- Presents the shared window of the home row modifiers (_shared/ui/home_row) and
--- binds it to the shared session (_shared/tap_hold/engine/home_row_editor.lua):
--- this host writes tap_hold.toml through the tray's writer and has the keyboard
--- hook tell its decisions while the test field has the focus.
---
--- FEATURES & RATIONALE:
--- 1. Works while paused, as every configuration window does (EDD-1).
--- ==============================================================================

local Editor = require("tap_hold.engine.home_row_editor")
local FileSystem = require("core.fs.adapters.file_system")
local Json = require("core.text.engine.json")
local SessionWindow = require("core.ui.ui.session_window")
local UserFile = require("tap_hold.ui.user_file")
local Settings = require("tap_hold.engine.home_row_settings")
local TomlCodec = require("core.text.engine.toml_codec")
local UserPaths = require("settings.engine.paths")

local PLATFORM = "linux"

local window = SessionWindow.new({ app_id = Editor.APP_ID, receive = Editor.RECEIVE, name = "home row window" })
-- The manager opens a page only for the bridge its host names.
local M = SessionWindow.page(window, Editor.BRIDGE_NAME)

local function manager() return require("tap_hold.engine.manager") end

--- The physical key of each evdev code.
local function physical_names()
	local names = {}
	for code, key in pairs(Json.decode(UserFile.read_shared("layouts/data/keycodes/physical_keys.json")).keys) do
		if key.evdev then names[key.evdev] = code end
	end
	return names
end

--- Has the hook tell its decisions, by the names the page knows the keys under.
local function test(decide)
	if decide == nil then return manager().watch_home_row(nil) end
	local names = physical_names()
	return manager().watch_home_row(function(key, ...) if names[key] then decide(names[key], ...) end end)
end

--- The fingering profile the Studio stored, nil when there is none.
local function fingering()
	local layouts = Json.decode(UserFile.read_shared("layouts/data/defaults.json"))
	return (FileSystem.read(Editor.fingering_path(UserPaths.get_config_dir(), layouts)))
end

--- The ports of one session.
local function ports(owner)
	return {
		platform = PLATFORM, read = UserFile.read, fingering = fingering, test = test,
		write = function(what, mutate) return require("tap_hold.engine.writer").edit_document(what, mutate) end,
		board = function() return TomlCodec.decode(UserFile.read_shared(Settings.DATA_PATH)) end,
		layout = function() return require("keyboard.ui.typed_layout").now() end,
		lone_tap_ms = function() return manager().lone_tap_max_ms() end,
		reason = function() return not manager().is_enabled() and Editor.OFF_REASON or nil end,
		push = function(state) window:send(owner, state) end,
	}
end

--- Opens the window, or brings forward the one already open.
--- @return boolean opened
function M.open() return Editor.open(window, ports) end

return M
