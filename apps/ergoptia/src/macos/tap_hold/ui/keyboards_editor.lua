--- tap_hold/ui/keyboards_editor.lua

--- ==============================================================================
--- MODULE: Keyboards Editor Window (macOS)
--- DESCRIPTION:
--- Presents the shared editor of the keys one keyboard sets apart
--- (_shared/ui/keyboards_editor) and binds it to the shared session
--- (_shared/tap_hold/engine/keyboards_editor.lua): this host lists the
--- keyboards of the I/O Registry, saves through the remap facade and opens the
--- shared action picker.
---
--- FEATURES & RATIONALE:
--- 1. A change goes through the menu's own commit: one save that keeps the
---    file's other lines, then the exact regeneration of the rules.
--- 2. The page speaks the file's names; the catalogue's are translated here.
--- ==============================================================================

local M = {}

local ConnectedKeyboards = require("keyboard.engine.runtime.connected_keyboards")
local Editor = require("tap_hold.engine.keyboards_editor")
local SessionWindow = require("core.ui.ui.session_window")
local TapHoldFile = require("tap_hold.engine.file")

local PLATFORM = "macos"
local KIND_OF_FIELD = { hold_modifier = "modifier", hold_layer = "layer" }

local window = SessionWindow.new({
	app_id = Editor.APP_ID, bridge = Editor.BRIDGE_NAME, receive = Editor.RECEIVE, name = "keyboards editor",
})

--- The catalogue's id of an action the file names.
local function action_id(name) return TapHoldFile.context().hs_of_action[name] or name end

--- The label of an action the file names.
local function label_of(karabiner)
	return function(name)
		local id = action_id(name)
		for _, action in ipairs(karabiner.AVAILABLE_ACTIONS or {}) do if action.id == id then return action.label end end
		return require("gestures.engine").get_action_label(id) or name
	end
end

--- What a key may do while it is held, among the actions the file has a field for.
local function holds_of(karabiner)
	local holds = {}
	for _, action in ipairs(karabiner.AVAILABLE_ACTIONS or {}) do
		local spelled = action.holdable == true and TapHoldFile.context().hold_of_action[action.id]
		if spelled then holds[#holds + 1] = { kind = KIND_OF_FIELD[spelled.field], id = spelled.value, label = action.label } end
	end
	return holds
end

--- Opens the shared action picker for a key or a chord.
local function picker(karabiner)
	return function(target, current, on_picked)
		return require("tap_hold.ui.slot_picker").pick_tap(karabiner, {
			suffix = target.name, current = action_id(current), named = current,
		}, function(id) return on_picked(TapHoldFile.context().shared_of_action[id] or id) end)
	end
end

--- The file as it is now, empty when there is none.
local function read()
	local path = require("settings.engine.paths").get("TapHoldConfigPath")
	local text, status = require("core.fs.adapters.file_system").read_with_status(path)
	if status == "absent" then return {} end
	if status ~= "ok" then error("the tap-hold file cannot be read: " .. tostring(path), 0) end
	return require("core.text.engine.toml_codec").decode(text)
end

--- The ports of one editor session.
local function ports(karabiner, commit, connected)
	return function(owner)
		return {
			platform = PLATFORM, read = read, pick = picker(karabiner), label = label_of(karabiner),
			write = function(_, mutate) return commit(function() return karabiner.edit_keyboards(mutate) end) end,
			connected = function() return connected end,
			holds = function() return holds_of(karabiner) end,
			layout = function() return require("keyboard.ui.typed_layout").now() end,
			push = function(state) window:send(owner, state) end,
		}
	end
end

--- Opens or focuses the editor, once the connected keyboards are known.
--- @param karabiner table Remap facade.
--- @param commit function (mutate) Saves and deploys one change; returns whether it did.
--- @return boolean requested
function M.open(karabiner, commit)
	ConnectedKeyboards.list(function(connected) Editor.open(window, ports(karabiner, commit, connected)) end)
	return true
end

return M
