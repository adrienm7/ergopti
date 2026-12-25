--- tap_hold/ui/keyboards_editor.lua

--- ==============================================================================
--- MODULE: Keyboards Editor Window (Linux)
--- DESCRIPTION:
--- Presents the shared editor of the keys one keyboard sets apart
--- (_shared/ui/keyboards_editor) and binds it to the shared session
--- (_shared/tap_hold/engine/keyboards_editor.lua): this host lists the
--- keyboards the kernel has, writes tap_hold.toml through the tray's writer and
--- opens the shared action picker.
---
--- FEATURES & RATIONALE:
--- 1. An action that needs a value stays listed and greyed, with the reason:
---    this window has no place to ask for it.
--- 2. Works while paused, as every configuration window does (EDD-1).
--- ==============================================================================

local Editor = require("tap_hold.engine.keyboards_editor")
local EveryAction = require("shortcuts.engine.actions.every_action")
local HoldOptions = require("tap_hold.engine.hold_options")
local I18n = require("core.i18n.engine.i18n")
local SessionWindow = require("core.ui.ui.session_window")

-- The manager opens a page only for the bridge its host names.
local M = { bridge_name = Editor.BRIDGE_NAME }
local PLATFORM = "linux"

local window = SessionWindow.new({ app_id = Editor.APP_ID, receive = Editor.RECEIVE, name = "keyboards editor" })

--- The label of a tap, as the tray's Tap-Hold rows say it.
local function label(action)
	return require("tap_hold.ui.menu_tap_holds")._tap_hold_action_label(action, require("gestures.engine.manager"))
end

--- The picker's items: every tap this driver runs, one that needs a value greyed.
local function picker_items(TapHolds, Gestures)
	local items = {}
	for _, id in ipairs(TapHolds.tap_actions()) do items[#items + 1] = { type = "action", id = id, label = label(id) } end
	EveryAction.grey_valued(items, Gestures.get_action_parameter_spec, I18n.get)
	EveryAction.append_refused(items, "linux", I18n.get)
	table.sort(items, function(left, right) return left.label < right.label end)
	return items
end

--- Opens the shared action picker for a key or a chord.
local function pick(target, current, on_picked)
	local Gestures = require("gestures.engine.manager")
	return require("shortcuts.ui.action_picker.bridge").open({
		presentation_id = "tap_hold_action", presentation_suffix = target.name, current = current,
		items = picker_items(require("tap_hold.engine.manager"), Gestures),
	}, function(action)
		if type(action) ~= "string" or Gestures.get_action_parameter_spec(action)
			or not require("tap_hold.engine.manager").is_tap_action(action) then return false end
		return on_picked(action)
	end) ~= false
end

--- What a key may do while it is held: the modifiers and the layers of the tray's list.
local function holds()
	local options = {}
	for _, option in ipairs(require("tap_hold.engine.manager").hold_options()) do
		if option.kind ~= "none" then
			options[#options + 1] = { kind = option.kind, id = option.id, label = HoldOptions.label(option, I18n.get, PLATFORM) }
		end
	end
	return options
end

--- The text of a file of the shared tree.
local function read_shared(path)
	return assert(require("core.fs.adapters.file_system").read(require("core.fs.engine.paths").shared(path)), path)
end

--- The file as it is now, empty when there is none.
local function read()
	local path = require("tap_hold.engine.manager").user_path()
	local text, status = require("core.text.engine.toml_codec.writer").read_classified(path)
	if status == "absent" then return {} end
	if status ~= "ok" then error("the tap-hold file cannot be read: " .. tostring(path), 0) end
	return require("core.text.engine.toml_codec").decode(text)
end

-- The hook's receipt while the page waits for a key.
local _listening = nil
-- The order the file spells a chord's modifiers in.
local MODIFIER_ORDER = { "ctrl", "alt", "shift", "super" }

--- Hears the next key when it is one a browser has no name for: most of them never
--- reach a window, their codes being above the ones a desktop reads.
local function hear(on, heard)
	local Hook = require("platform.input.keyboard_hook")
	if _listening then Hook.cancel_position(_listening) end
	_listening = nil
	if not on then return end
	_listening = Hook.capture_position(function() return true end, function(position)
		_listening = nil
		local name = require("tap_hold.engine.keyboards_apart").usage_of(position.native_code, read_shared)
		if name == nil then return true end
		local parts = {}
		for _, modifier in ipairs(MODIFIER_ORDER) do if position.mods[modifier] then parts[#parts + 1] = modifier end end
		parts[#parts + 1] = name
		heard(table.concat(parts, "_"))
		return true
	end)
end

--- The ports of one editor session.
local function ports(owner)
	return {
		platform = PLATFORM, read = read, pick = pick, label = label, holds = holds,
		write = function(what, mutate) return require("tap_hold.engine.writer").edit_keyboards(what, mutate) end,
		connected = function() return require("hotstrings.engine.device_finder").connected_keyboards() end,
		layout = function() return require("keyboard.ui.typed_layout").now() end,
		hear = hear,
		push = function(state) window:send(owner, state) end,
	}
end

--- Opens the editor, or brings forward the one already open.
--- @return boolean opened
function M.open() return Editor.open(window, ports) end

--- Handles only messages from the currently owned native page.
--- @param payload any Page message.
--- @param _state table|nil Unused daemon state.
--- @param context table Native manager context with epoch and close capability.
function M.on_message(payload, _state, context) window:on_message(payload, context) end

--- Retires only the session belonging to the closed page.
--- @param epoch number Closed native page epoch.
function M.on_window_closed(epoch) window:on_window_closed(epoch) end

--- Test seam: forgets the session.
function M._reset() window:reset() end

return M
