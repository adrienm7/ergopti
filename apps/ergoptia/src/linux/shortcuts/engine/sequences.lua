--- shortcuts/engine/sequences.lua

--- ==============================================================================
--- MODULE: Double-Tap and Chord-Sequence Shortcuts (Linux)
--- DESCRIPTION:
--- The daemon's adapter of the shared sequence session (ADR 013): reads the
--- bindings from config.toml, turns what the keyboard hook reports into steps
--- (a chord into its neutral slot, a lone modifier tap into its role), and
--- gives the session the daemon's clock, timer, action runner, uinput replay
--- and notification.
---
--- FEATURES & RATIONALE:
--- 1. Every press reaches on_key() from the hook's consumption callback, before
---    the key is forwarded, so a sequence's steps never reach the application.
---    While nothing waits, an ordinary key costs one table lookup.
--- 2. Lone modifier taps come from the physical-key callback: a modifier down
---    then up with no other key between. A key the tap-hold engine gives a tap
---    action (a tap dance included) is never such a tap, and Right Alt, AltGr
---    on most layouts, is never Alt.
--- 3. Actions run on the next loop tick, never inside the hook's callback, as
---    the keyboard slots do (keyboard_shortcuts.consume).
--- 4. Explicit lifecycle: start() once, reload() after a configuration change,
---    stop() before the hook goes; a second start() is refused.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local Codec = require("core.text.engine.toml_codec")
local TableUtil = require("core.text.engine.table_util")
local Writer = require("core.text.engine.toml_codec.writer")
local Monotonic = require("core.logger.engine.monotonic")
local Timings = require("core.timing.engine.timings")
local Manifest = require("menu.engine.manifest_reader")
local SlotRoles = require("shortcuts.engine.slot_roles")
local EvdevCodes = require("platform.input.evdev_codes")
local CapsWord = require("shortcuts.engine.caps_word_auto_off")

local M = {}

local LOG = "shortcuts.engine.sequences"
local DRIVER = "linux"

-- The hook's modifier names, in the native ids of slot_roles.json for Linux.
local NATIVE_OF_HELD = { ctrl = "ctrl", alt = "alt", meta = "super", shift = "shift" }
local HELD_ORDER = { "ctrl", "alt", "meta", "shift" }

-- The role a physical modifier key taps alone. Right Alt is absent: it is
-- AltGr on most layouts and selects a level, it does not form a chord.
local ROLE_OF_MODIFIER_CODE = {
	[EvdevCodes.KEY_LEFTSHIFT] = "shift", [EvdevCodes.KEY_RIGHTSHIFT] = "shift",
	[EvdevCodes.KEY_LEFTCTRL] = "primary", [EvdevCodes.KEY_RIGHTCTRL] = "primary",
	[EvdevCodes.KEY_LEFTALT] = "alt",
	[EvdevCodes.KEY_LEFTMETA] = "meta", [EvdevCodes.KEY_RIGHTMETA] = "meta",
}

-- The physical id of every modifier key, for the ones released together: AltGr
-- included, since a chord held under it is another one.
local ID_OF_MODIFIER_CODE = {
	[EvdevCodes.KEY_LEFTSHIFT] = "left_shift", [EvdevCodes.KEY_RIGHTSHIFT] = "right_shift",
	[EvdevCodes.KEY_LEFTCTRL] = "left_ctrl", [EvdevCodes.KEY_RIGHTCTRL] = "right_ctrl",
	[EvdevCodes.KEY_LEFTALT] = "left_alt", [EvdevCodes.KEY_RIGHTALT] = "alt_gr",
	[EvdevCodes.KEY_LEFTMETA] = "win", [EvdevCodes.KEY_RIGHTMETA] = "right_win",
}

-- The combo_emitter name of each native modifier, for the replay.
local COMBO_MODIFIER = { ctrl = "ctrl", alt = "alt", super = "super", shift = "shift" }
-- The combo_emitter name of a step's key where it is not the step's own name.
local COMBO_KEY = { enter = "Return" }

local KEY_DOWN, KEY_UP = 1, 0


--- Reads the decoded config.toml ({} when absent); raises on an unreadable file.
function M.read_config()
	local path = require("settings.engine.paths").config("config.toml")
	local content, status, detail = Writer.read_classified(path)
	if status == "absent" then return {} end
	if status ~= "ok" then error("shortcut sequences: cannot read configuration: " .. tostring(detail), 0) end
	local ok, decoded = pcall(Codec.decode, content)
	if not ok or type(decoded) ~= "table" then error("shortcut sequences: malformed configuration: " .. tostring(decoded), 0) end
	return decoded
end

--- The step a hook detail is: its neutral slot when a modifier is held, its
--- key alone otherwise, "escape" for Escape.
--- @param detail table { key, code, mods } from the hook.
--- @return string|nil step
--- @return string|nil key The slot key id, for the fast path.
function M.step_of(detail)
	if type(detail) ~= "table" then return nil end
	if detail.code == EvdevCodes.KEY_ESC then return "escape", "escape" end
	local key = require("shortcuts.engine.keyboard_shortcuts").collision_identity(detail.key)
	if key == nil then return nil end
	local held = type(detail.mods) == "table" and detail.mods or {}
	local natives = {}
	for _, name in ipairs(HELD_ORDER) do
		if held[name] == true then natives[#natives + 1] = NATIVE_OF_HELD[name] end
	end
	if #natives == 0 then return key, key end
	return (SlotRoles.from_native(DRIVER, natives, key)), key
end

--- The combo that replays a step on the uinput device.
--- @param step string A neutral slot.
--- @return string|nil combo
function M.combo_of(step)
	local native = SlotRoles.native(DRIVER, step)
	if native == nil then return nil end
	local parts = {}
	for _, modifier in ipairs(native.modifiers) do parts[#parts + 1] = COMBO_MODIFIER[modifier] end
	parts[#parts + 1] = COMBO_KEY[native.key] or native.key
	return table.concat(parts, "+")
end

--- Whether a physical modifier is a tap-hold key with a tap or a tap dance of its own.
local function has_tap_action(code)
	local ok, Manager = pcall(require, "tap_hold.engine.manager")
	if not ok or not Manager.is_initialized() or not Manager.is_active() then return false end
	local Engine = require("tap_hold.engine.engine")
	for id, key_code in pairs(Engine.KEY_CODES) do
		if key_code == code then return Manager.claims_tap(id) end
	end
	return false
end

--- Builds the session from the current configuration.
local function build(deps)
	local TapHold = require("tap_hold.engine.manager")
	local window = TapHold.is_initialized() and TapHold.lone_tap_max_ms() or 0
	local I18n = require("core.i18n.engine.i18n")
	local session = require("shortcuts.engine.sequences.driver").session({
		driver = DRIVER,
		tag = LOG,
		logger = Logger,
		decoded = M.read_config(),
		slots = require("shortcuts.engine.sequences.driver").assigned_slots(),
		manifest_default = Manifest.default_for,
		manifest_rows = Manifest.declared_section_entries,
		-- A strict tap-hold (0) still lets a modifier tap alone for the hold delay.
		modifier_tap_max_ms = window > 0 and window or Timings.ms("tap_hold", "default_activation_ms"),
		now = function() return math.floor(Monotonic.now_ms()) end,
		schedule = function(fn, delay_ms) return deps.defer(fn, delay_ms) end,
		execute = function(action, binding_id)
			deps.defer(function()
				CapsWord.tell_action(action)
				deps.execute(action, binding_id)
			end, 0)
		end,
		replay = function(step)
			local combo = M.combo_of(step)
			if combo == nil then
				Logger.error(LOG, "Cannot replay %s: no uinput combo for it.", step)
				return
			end
			deps.defer(function()
				CapsWord.tell_chord(SlotRoles.native(DRIVER, step).modifiers)
				deps.press(combo)
			end, 0)
		end,
		-- A notification is the one surface every desktop reads aloud; it
		-- expires by itself, so hiding has nothing to close.
		show_text = function(title, body) deps.notify(body, { title = title }) end,
		hide_text = function() end,
		notify = function(title, message) deps.notify(message, { title = title }) end,
		translate = I18n.get,
		action_label = deps.action_label,
	})
	TapHold.set_release_pairs(session:release_pairs(), deps.enabled)
	return session
end

--- The one session of this adapter, built from the configuration.
local Owner = require("shortcuts.engine.sequences.driver").owner({
	tag = LOG, logger = Logger, build = build,
	required = { "defer", "execute", "press", "notify", "app", "active", "enabled", "action_label" },
})

--- Starts the adapter; a second start is refused.
--- @param deps table { defer(fn, delay_ms), execute(action, binding_id), press(combo), notify(message, opts),
---   app() -> string|nil, active() -> boolean (each step), enabled() -> boolean (the Shortcuts switch),
---   action_label(action) -> string }.
M.start = Owner.start

--- Rebuilds the session after a configuration change.
M.reload = Owner.reload

--- Stops the adapter; start() may run again. The tap-holds tap as if no pair were bound.
function M.stop()
	Owner.stop()
	require("tap_hold.engine.manager").set_release_pairs({}, function() return false end)
end

--- Lets every key through while the editor records one.
M.suspend = Owner.suspend

--- The hook's consumption callback: whether the press is swallowed.
--- @param detail table { key, code, mods } from the hook.
--- @return boolean consumed
function M.on_key(detail)
	local session, deps = Owner.session(), Owner.deps()
	if session == nil then return false end
	local step, key = M.step_of(detail)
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
	return session:press(step, { app = deps.app })
end

--- The hook's physical-key callback, for lone modifier taps.
--- @param code number evdev key code.
--- @param value number 1 down, 0 up (repeats never reach it).
function M.on_physical(code, value)
	local session, deps = Owner.session(), Owner.deps()
	if session == nil then return end
	local id = ID_OF_MODIFIER_CODE[code]
	if id ~= nil and (value == KEY_DOWN or value == KEY_UP) then
		if not deps.active() then session:key_down() end
		session:physical_modifier(id, value == KEY_DOWN, { app = deps.app })
	end
	local role = ROLE_OF_MODIFIER_CODE[code]
	if role == nil then
		-- Any other key under a held modifier makes it a chord, not a lone tap.
		if value == KEY_DOWN then session:key_down() end
		return
	end
	if value ~= KEY_DOWN and value ~= KEY_UP then return end
	session:modifier(role, value == KEY_DOWN, { app = deps.app, claimed = has_tap_action(code) })
	-- A paused edge still reaches the session, so no key stays counted as held;
	-- spoiling after it keeps a tap or a pair begun while paused from firing.
	if not deps.active() then session:key_down() end
end

--- The pairs of keys bound to their release together, none while nothing runs.
--- @return table pairs Array of { key, key }.
function M.release_pairs()
	local session = Owner.session()
	return session and session:release_pairs() or {}
end

--- A pointer button or the wheel was used: a modifier held through it is no tap.
function M.on_pointer()
	local session = Owner.session()
	if session ~= nil then session:key_down() end
end

--- The modifiers a lone tap can come from, for the editor: { role, key } with
--- the tap-hold id of the ones that have one, in a fixed order.
--- @return table modifiers
function M.modifiers()
	local id_of = {}
	for id, code in pairs(require("tap_hold.engine.engine").KEY_CODES) do id_of[code] = id end
	local list = {}
	for _, code in ipairs(TableUtil.sorted_keys(ROLE_OF_MODIFIER_CODE)) do
		list[#list + 1] = { role = ROLE_OF_MODIFIER_CODE[code], key = id_of[code] }
	end
	return list
end

--- Every double tap, sequence and release, refused ones included, for a window
--- that draws them. Raises when nothing runs and config.toml cannot be read.
--- @return table rows See _shared/shortcuts/engine/sequences/listing.lua M.list.
function M.list()
	return require("shortcuts.engine.sequences.driver").list(DRIVER, Owner, Manifest, M.read_config)
end

--- Test seam: the running session.
function M._session() return Owner.session() end

return M
