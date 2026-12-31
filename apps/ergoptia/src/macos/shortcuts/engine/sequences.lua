--- shortcuts/engine/sequences.lua

--- ==============================================================================
--- MODULE: Double-Tap and Chord-Sequence Shortcuts (macOS)
--- DESCRIPTION:
--- The Hammerspoon adapter of the shared sequence session (ADR 013): reads the
--- bindings from config.toml, turns what the keymap event taps see into steps
--- (a key down into its neutral slot, a modifier pressed and released alone
--- into its role), and gives the session Hammerspoon's clock, timers, the
--- action catalogue, a synthetic keystroke for a replay and the tooltip.
---
--- FEATURES & RATIONALE:
--- 1. The keymap keyDown tap (hotstrings/engine/expander) asks on_event()
---    before it decodes the key, so a sequence's steps never reach the
---    application; while nothing waits an ordinary key costs one lookup. No
---    hs.hotkey is registered: a double tap that keeps its first press has to
---    let that press through, which only an event tap can do.
--- 2. Lone modifier taps come from the flagsChanged tap. A modifier whose
---    tap-hold has a tap action (Karabiner sends it on release) is never such a
---    tap, and Right Option, which types characters on most layouts, is never
---    Alt.
--- 3. Effects leave the event-tap callback: actions and replays run on a
---    zero-delay timer, as the keyboard slots do.
--- 4. Explicit lifecycle: start() once, reload() after a configuration change,
---    stop() before the taps go; a second start() is refused.
--- ==============================================================================

local Logger = require("core.logger.engine.logger")
local Codec = require("core.text.engine.toml_codec")
local TableUtil = require("core.text.engine.table_util")
local Writer = require("core.text.engine.toml_codec.writer")
local FileSystem = require("core.fs.adapters.file_system")
local ConfigPaths = require("settings.engine.paths")
local Timings = require("core.timing.engine.timings")
local Manifest = require("menu.engine.manifest_reader")
local SlotRoles = require("shortcuts.engine.slot_roles")
local DeferredWork = require("core.timing.engine.deferred_work")
local Host = require("shortcuts.adapters.sequence_host")
local CapsWord = require("keyboard.engine.capsword_reports")

local M = {}

local LOG = "shortcuts.engine.sequences"
local DRIVER = "macos"

-- macOS virtual keycodes (HIToolbox Events.h).
local KEYCODE_ESCAPE = 53
local ROLE_OF_MODIFIER_KEYCODE = {
	[56] = "shift", [60] = "shift",
	[55] = "primary", [54] = "primary",
	[59] = "secondary", [62] = "secondary",
	[58] = "alt",
}
-- The tap-hold key id of each modifier keycode (common/tap_hold/data/defaults.toml, hs column).
local TAP_HOLD_ID_OF_KEYCODE = {
	[56] = "left_shift", [60] = "right_shift", [55] = "left_command", [54] = "right_command",
	[59] = "left_control", [58] = "left_option",
}
-- The physical id of every modifier keycode, for the ones released together, and
-- the flag its key sets.
local ID_OF_MODIFIER_KEYCODE = {
	[56] = { "left_shift", "shift" }, [60] = { "right_shift", "shift" },
	[59] = { "left_ctrl", "ctrl" }, [62] = { "right_ctrl", "ctrl" },
	[58] = { "left_option", "alt" }, [61] = { "right_option", "alt" },
	[55] = { "left_command", "cmd" }, [54] = { "right_command", "cmd" },
}
-- The flag each role's key sets.
local FLAG_OF_ROLE = { shift = "shift", primary = "cmd", secondary = "ctrl", alt = "alt" }
-- hs.eventtap flags in the native ids of slot_roles.json for macOS, in order.
local NATIVE_OF_FLAG = { { "cmd", "cmd" }, { "ctrl", "ctrl" }, { "alt", "option" }, { "shift", "shift" } }
-- Key names hs.keycodes.map gives, as step key ids.
local KEY_OF_NAME = { [" "] = "space", space = "space", ["return"] = "enter", ["."] = "period",
	[","] = "comma", ["'"] = "quote", capslock = "capslock" }
-- The hs.eventtap modifier of each native modifier, and its key name, for a replay.
local REPLAY_MODIFIER = { ["cmd"] = "cmd", ["ctrl"] = "ctrl", ["option"] = "alt", ["shift"] = "shift" }
local REPLAY_KEY = { space = "space", enter = "return", period = ".", comma = ",", quote = "'", capslock = "capslock" }

local _tooltip_cleanup = nil
-- The modifier keys down now, by physical id.
local _modifiers_down = {}
-- The pairs bound to their release.
local _release_pairs = {}
-- Whether the Shortcuts switch is on: off, the two keys of a pair tap as usual.
local _feature_on = true
-- The pairs the Karabiner rules were last built with, nil before the first build.
local _built_pairs = nil

--- Reads the decoded config.toml ({} when absent); raises on an unreadable file.
--- @return table decoded
--- @return table source The exact { status, content } it was read from, for a conditional write.
function M.read_config()
	local content, status, detail = Writer.read_classified(ConfigPaths.get("ConfigTomlPath"), FileSystem)
	if status == "absent" then return {}, { status = status } end
	if status ~= "ok" then error("shortcut sequences: cannot read configuration: " .. tostring(detail), 0) end
	local decoded = Codec.decode(content or "")
	if type(decoded) ~= "table" then error("shortcut sequences: malformed configuration", 0) end
	return decoded, { status = status, content = content }
end

--- The step a key press is: its neutral slot when a modifier is held, its key
--- alone otherwise, "escape" for Escape.
--- @param keycode number The macOS virtual keycode.
--- @param flags table hs.eventtap flags { cmd, ctrl, alt, shift }.
--- @param name string|nil What hs.keycodes.map names the keycode (the live layout).
--- @return string|nil step
--- @return string|nil key The step's key id, for the fast path.
function M.step_of(keycode, flags, name)
	if keycode == KEYCODE_ESCAPE then return "escape", "escape" end
	if type(name) ~= "string" or name == "" then return nil end
	local key = KEY_OF_NAME[name] or (#name == 1 and name:lower()) or nil
	if key == nil then return nil end
	local natives = {}
	for _, pair in ipairs(NATIVE_OF_FLAG) do
		if flags[pair[1]] then natives[#natives + 1] = pair[2] end
	end
	if #natives == 0 then return key, key end
	return (SlotRoles.from_native(DRIVER, natives, key)), key
end

--- The keystroke that replays a step.
--- @param step string A neutral slot.
--- @return table|nil replay { modifiers = { hs.eventtap names }, key = string }
function M.replay_of(step)
	local native = SlotRoles.native(DRIVER, step)
	if native == nil then return nil end
	local modifiers = {}
	for index, modifier in ipairs(native.modifiers) do modifiers[index] = REPLAY_MODIFIER[modifier] end
	return { modifiers = modifiers, key = REPLAY_KEY[native.key] or native.key }
end

--- Whether a modifier keycode is a tap-hold key with a tap or a tap dance of its own.
local function has_tap_action(keycode)
	local id = TAP_HOLD_ID_OF_KEYCODE[keycode]
	if id == nil then return false end
	local loaded = package.loaded["keyboard.engine.init"] or package.loaded["keyboard.engine"]
	if type(loaded) ~= "table" or type(loaded.claims_tap) ~= "function" then return false end
	local ok, claimed = pcall(loaded.claims_tap, id)
	return ok and claimed == true
end

--- Builds the session from the current configuration.
local function build(deps)
	local I18n = require("core.i18n.engine.i18n")
	local Keys = require("settings._generated.keys")
	local decoded = M.read_config()
	-- The lone-tap window is read from config.toml, never asked of the keyboard
	-- module: the shortcuts start before that module is initialized at boot.
	local stored = type(decoded[Keys.KEY.TAP_HOLDS]) == "table" and decoded[Keys.KEY.TAP_HOLDS][Keys.LEAF.LONE_MODIFIER_TAP_MAX_MS] or nil
	local lone = require("tap_hold.engine.lone_tap").validate(
		stored ~= nil and stored or Manifest.default_for(Keys.KEY.TAP_HOLDS_LONE_MODIFIER_TAP_MAX_MS))
	return (require("shortcuts.engine.sequences.driver").session({
		driver = DRIVER,
		tag = LOG,
		logger = Logger,
		decoded = decoded,
		slots = require("shortcuts.engine.sequences.driver").assigned_slots(),
		manifest_default = Manifest.default_for,
		manifest_rows = Manifest.declared_section_entries,
		-- A strict tap-hold (0) still lets a modifier tap alone for the hold delay.
		modifier_tap_max_ms = lone > 0 and lone or Timings.ms("tap_hold", "default_activation_ms"),
		now = Host.now_ms,
		schedule = function(fn, delay_ms) DeferredWork.after(delay_ms / 1000, fn, "shortcut sequence wait") end,
		execute = function(action, binding_id)
			DeferredWork.after(0, function()
				CapsWord.action(action)
				deps.execute(action, binding_id)
			end, "shortcut sequence action")
		end,
		replay = function(step)
			local replay = M.replay_of(step)
			if replay == nil then
				Logger.error(LOG, "Cannot replay %s: no keystroke for it.", step)
				return
			end
			DeferredWork.after(0, function()
				CapsWord.chord(replay.modifiers)
				deps.press(replay.key, replay.modifiers)
			end, "shortcut sequence replay")
		end,
		show_text = function(title, body)
			local Tooltip = require("core.ui.ui.tooltip")
			if Tooltip.show(title .. "\n" .. body, false, true) then _tooltip_cleanup = Tooltip.capture_cleanup() end
		end,
		hide_text = function()
			local cleanup = _tooltip_cleanup
			_tooltip_cleanup = nil
			if cleanup then cleanup() end
		end,
		notify = function(title, message) deps.notify(title, message) end,
		translate = I18n.get,
		action_label = deps.action_label,
	}))
end

--- The one session of this adapter, built from the configuration.
local Owner = require("shortcuts.engine.sequences.driver").owner({
	tag = LOG, logger = Logger, build = build,
	required = { "execute", "press", "notify", "app", "active", "action_label" },
})

--- One text for a list of pairs.
local function pairs_text(list)
	local names = {}
	for index, pair in ipairs(list) do names[index] = table.concat(pair, "+") end
	return table.concat(names, " ")
end

--- The pairs of keys bound to their release together, none while Shortcuts is off.
--- @return table pairs Array of { physical id, physical id }.
function M.release_pairs() return _feature_on and _release_pairs or {} end

--- The same pairs, for the Karabiner rules being built: Karabiner runs the taps
--- of the two keys, so follow_release_pairs compares with what they hold.
--- @return table pairs
function M.pairs_for_rules()
	_built_pairs = M.release_pairs()
	return _built_pairs
end

--- Has the Karabiner rules built again when they hold other pairs. Compared once
--- the caller is done: applying the settings switches Shortcuts off and on again.
local function follow_release_pairs()
	DeferredWork.after(0, function()
		if _built_pairs == nil or pairs_text(_built_pairs) == pairs_text(M.release_pairs()) then return end
		local Keyboard = package.loaded["keyboard.engine.init"] or package.loaded["keyboard.engine"]
		if type(Keyboard) ~= "table" or not Keyboard.get_enabled() then return end
		Keyboard.regenerate()
	end, "release pair rules")
end

--- Reads the pairs of the running session.
local function read_release_pairs()
	_release_pairs, _modifiers_down = Owner.session():release_pairs(), {}
	follow_release_pairs()
end

--- Follows the Shortcuts switch; a pause of the script is no switch.
--- @param on boolean
function M.set_feature(on)
	assert(type(on) == "boolean", "shortcut sequences: the switch is a boolean")
	if on == _feature_on then return end
	_feature_on = on
	follow_release_pairs()
end

--- Starts the adapter; a second start is refused.
--- @param deps table { execute(action, binding_id), press(key, modifiers), notify(title, message),
---   app() -> string|nil, active() -> boolean, action_label(action) -> string }.
function M.start(deps)
	Owner.start(deps)
	read_release_pairs()
end

--- Rebuilds the session after a configuration change.
function M.reload()
	Owner.reload()
	if Owner.session() ~= nil then read_release_pairs() end
end

--- Stops the adapter; start() may run again.
M.stop = Owner.stop

--- Lets every key through while the editor records one.
M.suspend = Owner.suspend

--- The keyDown tap's question: whether the press is swallowed.
--- @param keycode number
--- @param flags table hs.eventtap flags.
--- @param is_repeat boolean An auto-repeat of a held key.
--- @return boolean consumed
function M.on_key_down(keycode, flags, is_repeat)
	local session, deps = Owner.session(), Owner.deps()
	if session == nil then return false end
	local step, key = M.step_of(keycode, flags, Host.key_name(keycode))
	if key == nil or not session:is_candidate(key) then
		session:key_down()
		return false
	end
	session:key_down()
	if not deps.active() then
		session:cancel()
		return false
	end
	if step == nil then return session:interrupt() end
	return session:press(step, { app = deps.app, is_repeat = is_repeat == true })
end

--- Whether a key press is the sequences' to decide: it starts one, or one waits.
--- @param keycode number
--- @param flags table hs.eventtap flags.
--- @return boolean
function M.decides(keycode, flags)
	local session, deps = Owner.session(), Owner.deps()
	if session == nil or not deps.active() then return false end
	local _, key = M.step_of(keycode, flags, Host.key_name(keycode))
	return key ~= nil and session:is_candidate(key)
end

--- The keymap tap's key-down: whether it is swallowed. CapsWord hears the one it
--- left to the sequences and they let through.
--- @param event table hs.eventtap.event of the key-down.
--- @param keycode number Its key code.
--- @return boolean consumed
function M.on_event(event, keycode)
	local flags = event:getFlags()
	local decided = CapsWord.running() and M.decides(keycode, flags)
	if M.on_key_down(keycode, flags, Host.is_repeat(event)) then return true end
	if decided then CapsWord.key(event) end
	return false
end

--- The flagsChanged tap's report of a modifier edge, for lone modifier taps.
--- @param keycode number The modifier's keycode.
--- @param flags table hs.eventtap flags after the edge.
function M.on_flags_changed(keycode, flags)
	local session, deps = Owner.session(), Owner.deps()
	if session == nil then return end
	local key = ID_OF_MODIFIER_KEYCODE[keycode]
	if key ~= nil then
		-- The flag stays set while the same modifier's other key is down: a second
		-- edge of a key that is down is its release.
		local id, is_down = key[1], flags[key[2]] == true and not _modifiers_down[key[1]]
		_modifiers_down[id] = is_down or nil
		if not deps.active() then session:key_down() end
		session:physical_modifier(id, is_down, { app = deps.app })
	end
	local role = ROLE_OF_MODIFIER_KEYCODE[keycode]
	if role == nil then return end
	-- A release is reported while paused too, or the modifier stays held for the
	-- session and the first lone tap after the pause is ignored. It cannot fire:
	-- every role key passed key_down() above, so it is no lone tap.
	local down = flags[FLAG_OF_ROLE[role]] == true
	session:modifier(role, down, { app = deps.app, claimed = has_tap_action(keycode) })
end

--- A mouse button was pressed: a modifier held through it is no tap.
function M.on_pointer()
	local session = Owner.session()
	if session ~= nil then session:key_down() end
end

--- The modifiers a lone tap can come from, for the editor: { role, key } with
--- the tap-hold id of the ones that have one, in a fixed order.
--- @return table modifiers
function M.modifiers()
	local list = {}
	for _, code in ipairs(TableUtil.sorted_keys(ROLE_OF_MODIFIER_KEYCODE)) do
		list[#list + 1] = { role = ROLE_OF_MODIFIER_KEYCODE[code], key = TAP_HOLD_ID_OF_KEYCODE[code] }
	end
	return list
end

--- Every double tap, sequence and release, refused ones included, for a window
--- that draws them. Raises when nothing runs and config.toml cannot be read.
--- @return table rows See common/shortcuts/engine/sequences/listing.lua M.list.
function M.list()
	return require("shortcuts.engine.sequences.driver").list(DRIVER, Owner, Manifest, M.read_config)
end

--- Test seam: the running session.
function M._session() return Owner.session() end

return M
