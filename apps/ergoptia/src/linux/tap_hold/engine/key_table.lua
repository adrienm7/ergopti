--- tap_hold/engine/key_table.lua

--- ==============================================================================
--- MODULE: Tap-Hold Key Table (Linux)
--- DESCRIPTION:
--- Turns the configured keys into the entries the tap-hold engine runs, by the
--- code it knows each key by, with the per-key rules of the Windows hotkeys.
---
--- FEATURES & RATIONALE:
--- 1. Built once per configuration: engine.lua reads the entries on the
---    keystroke path and decides nothing about them again.
--- 2. A key set apart on one keyboard (tap_hold.toml `[keyboards]`) is an entry
---    of its own, under a code no keyboard sends (M.native takes it back).
--- ==============================================================================

local EvdevCodes = require("platform.input.evdev_codes")
local TableUtil = require("core.text.engine.table_util")

local M = {}

local KEY_LEFTSHIFT, KEY_LEFTCTRL, KEY_LEFTALT = 42, 29, 56

-- evdev codes of the holdable modifiers.
local MODIFIER_CODES = { ctrl = 29, shift = 42, alt = 56, alt_gr = 100, win = 125 }
M.MODIFIER_CODES = MODIFIER_CODES




-- =========================================
-- =========================================
-- ======= 1/ Per-key rules ================
-- =========================================
-- =========================================

-- The keys whose plain "ctrl" / "shift" hold is their own side (the right
-- Ctrl holds RCtrl, the right Shift holds RShift), as on Windows.
local OWN_SIDE_MODIFIER_CODES = { right_ctrl = { ctrl = 97 }, right_shift = { shift = 54 } }

-- What a key with a tap and no hold does while it is down, as its Windows
-- tap-only hotkey does (windows/tap_hold/engine/<key>.ahk). Most fire the tap
-- at key-down and at each repeat (see fire_instant). These keys, and these
-- taps, wait for a quick release instead and hold meanwhile what the Windows
-- hotkey holds:
--   - LShift, LCtrl, RShift and AltGr stay the modifier they are, a ~ hotkey
--     that taps on a quick release (lshift_lctrl.ahk, rshift.ahk, altgr.ahk),
--     and so does RCtrl with a Tab tap (rctrl.ahk 7.2); `own` holds the key
--     itself, and a lone Right Alt, a plain Alt on some layouts, is masked
--     before its release (mask_lone_release);
--   - an alt_tab_monitor tap holds Alt for the switcher (tab.ahk 8.1,
--     lalt.ahk 4.3), from key-down as every hold is; LAlt's Tab with no hold
--     layer is no such rule: lalt.ahk 4.2 needs a hold layer, so it is the
--     generic tap-only block 4.9, a Tab at key-down and at each repeat;
--   - RCtrl's one-shot Shift holds Shift for a long press only once its
--     threshold has passed, as rctrl.ahk 7.3 presses it when its KeyWait
--     times out: a key typed sooner is typed unshifted (`hold_past_threshold`,
--     pressed by M:tick);
--   - LAlt's one-shot Shift is armed at key-down and holds Shift until the
--     key comes up (lalt.ahk 4.1): `tap_at_down`. Its hotkey has no *
--     wildcard, so under a held modifier LAlt stays Alt (`native_under_
--     modifier`), and it does nothing at all while RCtrl, CapsLock, LShift or
--     LCtrl is physically down (`skip_while_down`);
--   - the alt_tab_monitor taps and RCtrl's Tab tap wait for their release with
--     the key's own threshold (KS_WaitReleased(.., TapHoldDuration) in
--     tab.ahk 8.1, lalt.ahk 4.3, rctrl.ahk 7.2), never the lone tap window
--     the other held modifiers get (`strict_tap`).
local NO_HOLD_BY_KEY = {
	left_shift = { own = true }, left_ctrl = { own = true }, right_shift = { own = true },
	alt_gr = { own = true },
}
local NO_HOLD_BY_TAP = {
	tab = { alt_tab_monitor = { mods = { KEY_LEFTALT }, strict_tap = true } },
	left_alt = {
		alt_tab_monitor = { mods = { KEY_LEFTALT }, strict_tap = true },
		one_shot_shift = {
			mods = { KEY_LEFTSHIFT }, tap_at_down = true, native_under_modifier = true,
			skip_while_down = { EvdevCodes.KEY_RIGHTCTRL, EvdevCodes.KEY_CAPSLOCK, KEY_LEFTSHIFT, KEY_LEFTCTRL },
		},
	},
	right_ctrl = { tab = { own = true, strict_tap = true }, one_shot_shift = { mods = { KEY_LEFTSHIFT }, hold_past_threshold = true } },
}
-- Every other key and tap.
local NO_RULE = {}
-- The keys that must be up when a key goes down for its tap to fire, by key.
-- LCtrl taps only with CapsLock and LAlt up (lshift_lctrl.ahk 3.1, in its
-- tap-only and its hold variants), so CapsLock+LCtrl or LAlt+LCtrl let go
-- quickly runs no tap. Physical keys, whatever the layout makes of them.
M.TAP_NEEDS_UP = { left_ctrl = { EvdevCodes.KEY_CAPSLOCK, KEY_LEFTALT } }
-- LAlt tapping Backspace with the layer on hold taps only with CapsLock up at
-- its release (lalt.ahk 4.5), against a Backspace on a quick LAlt+CapsLock.
local LAYER_BACKSPACE_TAP_NEEDS_UP_AT_RELEASE = { left_alt = { EvdevCodes.KEY_CAPSLOCK } }
-- The keys the layer swallows while another key holds it, by key, with the tap
-- and the hold that make them so: LAlt tapping Backspace with the layer on hold
-- (nav_layer.ahk, "Fix when LAlt triggers the layer"). Passed through, it was
-- an Alt under every chord of the layer (J gave Ctrl+Alt+Left).
local SWALLOWED_ON_LAYER = { left_alt = { tap = "backspace", layer = "nav" } }




-- =========================================
-- =========================================
-- ======= 2/ Codes ========================
-- =========================================
-- =========================================

-- A key set apart on one keyboard (tap_hold.toml `[keyboards]`) is a key of its
-- own to this engine: the evdev code plus this offset times the keyboard's rank.
-- Its hold, taps and dance are then separate from the same key elsewhere, by the
-- code every table below is keyed on. Evdev codes stop at KEY_MAX, 0x2ff.
local KEYBOARD_CODE_OFFSET = 0x10000
M.FIRST_OWN_CODE = KEYBOARD_CODE_OFFSET

--- The evdev code of a key, whichever keyboard it is set apart on. Nothing but
--- this code may leave the engine or be looked up in a table of evdev codes.
--- @param code integer
--- @return integer
function M.native(code)
	return code >= KEYBOARD_CODE_OFFSET and code % KEYBOARD_CODE_OFFSET or code
end




-- =========================================
-- =========================================
-- ======= 3/ Entries ======================
-- =========================================
-- =========================================

--- The evdev codes of a `+`-joined hold modifier on `key_id`: the right Ctrl
--- and right Shift keys hold their own side unless the side is forced left.
--- @return table codes
function M.modifier_codes(key_id, value, left_forced)
	local codes = {}
	for part in value:gmatch("[^+]+") do
		local modifier_code = MODIFIER_CODES[part]
		local own_side = OWN_SIDE_MODIFIER_CODES[key_id]
		if own_side and own_side[part] and not (left_forced and left_forced[part]) then
			modifier_code = own_side[part]
		end
		if not modifier_code then
			error(string.format("tap-hold key '%s': '%s' is not a canonical hold modifier", tostring(key_id), value), 3)
		end
		codes[#codes + 1] = modifier_code
	end
	return codes
end

--- The modifiers a key's configuration holds.
--- @return table codes
local function hold_modifiers(key_id, config)
	local left_forced = {}
	if type(config.hold_left_modifiers) == "string" then
		for part in config.hold_left_modifiers:gmatch("[^+]+") do left_forced[part] = true end
	end
	if type(config.hold_modifier) ~= "string" or config.hold_modifier == "" then return {} end
	-- The loader hands over canonical ids only: anything else here is a bug
	-- upstream, never a hold to drop without a word.
	return M.modifier_codes(key_id, config.hold_modifier, left_forced)
end

--- Refuses an engine whose one-shot Shift could not ask the layout.
--- @param options table The engine's options.
local function require_layout(options)
	for _, name in ipairs({ "key_text", "plan_text", "one_shot_result" }) do
		if type(options[name]) ~= "function" then
			error("a one-shot Shift needs " .. name .. ": what a key types is the layout's to say", 4)
		end
	end
end

--- A configured text, nil for an absent or empty one.
--- @return string|nil
local function filled(value)
	return type(value) == "string" and value ~= "" and value or nil
end

--- What a key with a tap and no hold does while it is down, as its Windows
--- hotkey does; NO_RULE for one that fires its tap at key-down.
--- @return table rule
local function no_hold_rule(key_id, tap)
	local by_tap = NO_HOLD_BY_TAP[key_id]
	return by_tap and by_tap[tap] or NO_HOLD_BY_KEY[key_id] or NO_RULE
end

--- Whether a tap types the key it is on.
--- @return boolean
local function types_itself(self, tap, code)
	return tap == "" or self.ops.KEY_TAPS[tap] == M.native(code)
end

--- Whether the layer another key holds swallows this key.
--- @return boolean
local function is_swallowed_on_layer(key_id, tap, layer)
	local swallowed = SWALLOWED_ON_LAYER[key_id]
	return swallowed ~= nil and tap == swallowed.tap and layer == swallowed.layer
end

--- Whether an entry is a modifier hold taken at key-down, on a key outside the
--- typing keys: pressed alone, its tap may last up to lone_tap_max_ms (engine.lua,
--- 6.). A one-shot Shift is no such tap: armed by a long press, it would shift the
--- next letter of a Shift the user held and let go unused. Every typing key is
--- left out, as on macOS and Windows, whatever its tap.
--- @return boolean
local function is_lone_modifier(entry, roll_keys, rule)
	return #entry.mods > 0 and not entry.layer and not roll_keys[entry.id]
		and not entry.hold_past_threshold and not entry.tap_at_down and not entry.instant
		and not rule.strict_tap and entry.tap ~= "one_shot_shift"
end

--- What a key holds: what it is configured to, or what its Windows hotkey holds
--- when it has a tap and no hold (NO_HOLD_BY_KEY).
--- @param mods table The configured modifiers' codes.
--- @param layer string|nil The configured layer.
--- @return table mods, string|nil layer
--- @return table|nil rule The rule of a key with no configured hold.
local function hold_of(key_id, code, tap, mods, layer)
	if #mods > 0 then return layer and {} or mods, layer, nil end
	if layer then return mods, layer, nil end
	local rule = no_hold_rule(key_id, tap)
	return rule.own and { M.native(code) } or rule.mods or mods, rule.layer, rule
end

--- Adds one configured key to an engine under construction.
--- @param self table
--- @param options table The engine's options.
--- @param roll_keys table Set of the typing keys.
--- @param key_id string Its tap-hold catalogue id, which the per-key rules name.
--- @param code integer The code this engine knows it by.
--- @param binding string What its actions run under.
--- @param config table Its fields.
local function add_key(self, options, roll_keys, key_id, code, binding, config)
	if type(config) ~= "table" or config.enabled == false then return end
	local configured_layer, tap = filled(config.hold_layer), filled(config.tap_action) or ""
	if tap == "one_shot_shift" then require_layout(options) end
	local mods, layer, rule = hold_of(key_id, code, tap, hold_modifiers(key_id, config), configured_layer)
	local no_hold = rule ~= nil
	-- A native tap and no hold is the key itself: left alone, so it keeps
	-- its autorepeat and its press is not delayed to its release.
	if tap == "" and no_hold then return end
	rule = rule or NO_RULE
	self.by_code[code] = {
		id = key_id,
		key = M.native(code),
		binding = binding,
		tap = tap,
		mods = mods,
		layer = layer,
		swallowed_on_layer = is_swallowed_on_layer(key_id, tap, configured_layer),
		-- The file's own hold modifier, whatever a layer or a rule makes of mods.
		holds_modifier = filled(config.hold_modifier) ~= nil,
		-- A tap and no hold with no rule: nothing to wait for (see fire_instant).
		instant = no_hold and rule == NO_RULE,
		tap_at_down = rule.tap_at_down == true,
		native_under_modifier = rule.native_under_modifier == true,
		hold_past_threshold = rule.hold_past_threshold == true,
		-- A typing key that is itself on a tap and has a hold (see 5.).
		roll = roll_keys[key_id] == true and not no_hold and types_itself(self, tap, code),
		skip_while_down = rule.skip_while_down,
		tap_needs_up = M.TAP_NEEDS_UP[key_id],
		tap_needs_up_at_release = tap == "backspace" and layer and LAYER_BACKSPACE_TAP_NEEDS_UP_AT_RELEASE[key_id] or nil,
		threshold_ms = math.floor((tonumber(config.time_activation_seconds) or 0) * 1000 + 0.5),
	}
	self.by_code[code].lone_modifier = is_lone_modifier(self.by_code[code], roll_keys, rule)
end

--- Marks the entry of a key outside the tap-hold catalogue, which types: itself
--- while a modifier is held, so Ctrl+A stays Ctrl+A when only A is set, and its
--- action runs once a press, whatever the keyboard repeats. A tap that is a key
--- repeats as that key.
local function mark_typing(self, code)
	local entry = self.by_code[code]
	if not entry then return end
	entry.typing, entry.native_under_modifier = true, true
	entry.once = self.ops.KEY_TAPS[entry.tap] == nil
end

--- The bits of a set of modifiers, nil when AltGr is one: it picks a level of
--- the layout, never a shortcut.
--- @param mods table { ctrl, alt, shift, super or meta = true, altgr }
--- @return integer|nil
local function modifier_bits(mods)
	if mods.altgr then return nil end
	return (mods.ctrl and 1 or 0) + (mods.alt and 2 or 0) + (mods.shift and 4 or 0) + ((mods.super or mods.meta) and 8 or 0)
end

--- Adds the chords of one keyboard, each an entry of its own that acts at its press.
--- @param rank integer The first rank no keyboard's code uses.
--- @return integer rank The next free one.
local function set_chords_apart(self, options, id, rank)
	for _, chord in ipairs(options.keyboards[id].chords or {}) do
		if type(options.held_modifiers) ~= "function" then error("a chord needs held_modifiers", 4) end
		local own_code = chord.evdev + rank * KEYBOARD_CODE_OFFSET
		add_key(self, options, {}, chord.binding, own_code, chord.binding, chord.config)
		mark_typing(self, own_code)
		self.by_code[own_code].chord = true
		self.chords = self.chords or {}
		self.chords[id] = self.chords[id] or {}
		self.chords[id][chord.evdev] = self.chords[id][chord.evdev] or {}
		self.chords[id][chord.evdev][modifier_bits(chord.mods)] = own_code
		rank = rank + 1
	end
	return rank
end

--- Adds the keys that some keyboards set apart, each under a code of its own.
--- Leaves `self.keyboards` false when there is none, so that engine is the one a
--- user without the feature has always had.
--- @param options table `keyboards`: id -> { keys = { key id -> { evdev, typing, config,
---   binding } }, chords = array of { evdev, mods, config, binding } };
---   `keyboard_of(source)`: the keyboard a source belongs to, or nil.
local function set_keyboards_apart(self, options, roll_keys)
	if options.keyboards == nil or next(options.keyboards) == nil then return end
	if type(options.keyboard_of) ~= "function" then error("a keyboard set apart needs keyboard_of", 3) end
	self.keyboards, self.keyboard_of = {}, options.keyboard_of
	local ids = TableUtil.sorted_keys(options.keyboards)
	local next_rank = #ids + 1
	for rank, id in ipairs(ids) do
		local codes = {}
		for key_id, own in pairs(options.keyboards[id].keys) do
			local code = assert(own.evdev, "a key set apart needs its evdev code")
			codes[code] = code + rank * KEYBOARD_CODE_OFFSET
			-- Struck in the flow of text, it is decided as Space and Backspace are.
			if own.typing then roll_keys[key_id] = true end
			add_key(self, options, roll_keys, key_id, codes[code], own.binding, own.config)
			if own.typing then mark_typing(self, codes[code]) end
		end
		self.keyboards[id] = codes
		next_rank = set_chords_apart(self, options, id, next_rank)
	end
end

--- Builds every entry of an engine under construction, whose `ops` name the
--- engine's own tables.
--- @param self table
--- @param options table The engine's options.
--- @param roll_keys table Set of the typing keys.
function M.build(self, options, roll_keys)
	for key_id, config in pairs(type(options.keys) == "table" and options.keys or {}) do
		local code = self.ops.KEY_CODES[key_id]
		if code then add_key(self, options, roll_keys, key_id, code, "tap_hold__" .. key_id, config) end
	end
	set_keyboards_apart(self, options, roll_keys)
end

--- The code an engine knows a key by: its evdev code, or its own when the
--- keyboard it is struck on sets it apart.
--- @param self table The engine.
--- @param code integer evdev code, or a code this function returned.
--- @param source string|nil The device it comes from.
--- @return integer
function M.code(self, code, source)
	if not self.keyboards or source == nil or code >= KEYBOARD_CODE_OFFSET then return code end
	local pressed = self.chords and self.pressed_as[source]
	if pressed and pressed[code] then return pressed[code] end
	local id = self.keyboard_of(source)
	local codes = id and self.keyboards[id]
	return codes and codes[code] or code
end

--- The code of a key's event. On a keyboard with chords, a press is the chord of
--- the modifiers held at that instant, or the key; its repeats and its release
--- stay what it was, whichever of the two hands lets go first.
--- @param self table The engine, some keyboard set apart.
--- @param code integer As M.code takes it.
--- @param source string|nil
--- @param value integer 1 for a press, 0 for a release.
--- @return integer
function M.event_code(self, code, source, value)
	if not self.chords or source == nil or code >= KEYBOARD_CODE_OFFSET then return M.code(self, code, source) end
	local pressed = self.pressed_as[source] or {}
	self.pressed_as[source] = pressed
	if value == 1 then
		pressed[code] = nil
		local of_keyboard = self.chords[self.keyboard_of(source) or ""]
		local of_key = of_keyboard and of_keyboard[code]
		local bits = of_key and modifier_bits(self.held_modifiers())
		pressed[code] = bits and of_key[bits] or M.code(self, code, source)
	end
	local own_code = M.code(self, code, source)
	if value == 0 then pressed[code] = nil end
	return own_code
end

return M
