--- tap_hold/ui/home_row.lua

--- ==============================================================================
--- MODULE: Home Row Window (macOS)
--- DESCRIPTION:
--- Presents the shared window of the home row modifiers (_shared/ui/home_row) and
--- binds it to the shared session (_shared/tap_hold/engine/home_row_editor.lua):
--- this host writes tap_hold.toml through the remap facade, whose commit deploys
--- the rules.
---
--- FEATURES & RATIONALE:
--- 1. Karabiner tells nobody what it decides. While the test field has the focus
---    its home row rules stand aside, the page sends its keys and the shared
---    machine decides them, as it does on the other systems.
--- 2. That state is a variable of the running generation, so a reload or a new
---    deployment always starts with the rules at work.
--- ==============================================================================

local M = {}

local Editor = require("tap_hold.engine.home_row_editor")
local FileSystem = require("core.fs.adapters.file_system")
local HomeRowEvents = require("tap_hold.engine.home_row_events")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local SessionWindow = require("core.ui.ui.session_window")
local Settings = require("tap_hold.engine.home_row_settings")
local TomlCodec = require("core.text.engine.toml_codec")
local UserPaths = require("settings.engine.paths")

local PLATFORM = "macos"

local window = SessionWindow.new({
	app_id = Editor.APP_ID, bridge = Editor.BRIDGE_NAME, receive = Editor.RECEIVE, name = "home row window",
})

--- The text of a file of the shared tree.
local function read_shared(path)
	return assert(FileSystem.read(Paths.shared(path)), path)
end

--- The file as it is now, empty when there is none.
local function read()
	local path = UserPaths.get("TapHoldConfigPath")
	local text, status = FileSystem.read_with_status(path)
	if status == "absent" then return {} end
	if status ~= "ok" then error("the tap-hold file cannot be read: " .. tostring(path), 0) end
	return TomlCodec.decode(text)
end

--- The fingering profile the Studio stored, nil when there is none.
local function fingering()
	local layouts = Json.decode(read_shared("layouts/data/defaults.json"))
	local text, status = FileSystem.read_with_status(Editor.fingering_path(UserPaths.get_config_dir(), layouts))
	return status == "ok" and text or nil
end

--- Whether the rules leave the letters to the page.
local function set_aside(on)
	require("keyboard.adapters.karabiner.ke_variables").set(HomeRowEvents.name("test_field"), on and 1 or 0)
end

--- The ports of one session.
local function ports(karabiner, commit)
	return function(owner)
		return {
			platform = PLATFORM, read = read, fingering = fingering, set_aside = set_aside,
			write = function(_, mutate) return commit(function() return karabiner.edit_document(mutate) end) end,
			board = function() return TomlCodec.decode(read_shared(Settings.DATA_PATH)) end,
			layout = function() return require("keyboard.ui.typed_layout").now() end,
			lone_tap_ms = function() return karabiner.get_lone_modifier_tap_max_ms() end,
			reason = function() return not karabiner.get_tap_holds_enabled() and Editor.OFF_REASON or nil end,
			push = function(state) window:send(owner, state) end,
		}
	end
end

--- Opens the window, or brings forward the one already open.
--- @param karabiner table Remap facade.
--- @param commit function (mutate) Saves and deploys one change; returns whether it did.
--- @return boolean opened
function M.open(karabiner, commit) return Editor.open(window, ports(karabiner, commit)) end

return M
