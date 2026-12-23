--- _shared/keyboard/engine/caps_word_auto_off.lua

--- ==============================================================================
--- MODULE: CapsWord Auto-Off Policy (shared)
--- DESCRIPTION:
--- Decides what ends CapsWord on its own, from the [shortcuts.caps_word]
--- settings: a delay without a keystroke, the word delimiters of the hotstring
--- delimiter catalogue, and the pointer kinds of [shortcuts.caps_word.pointer].
--- Native drivers keep event detection, timers and the deactivation itself.
---
--- FEATURES & RATIONALE:
--- 1. One Catalogue: the delimiters are the hotstring catalogue's built-in
---    entries (keymap.terminators_catalogue, generated from
---    Terminators.spec.js). Their keys, characters, order, separators and labels
---    come from there, so no driver keeps a list of its own.
--- 2. One Rule per Event: a typed payload ends CapsWord when any of its
---    characters belongs to a checked delimiter; a native key binding asks by
---    the delimiter key it types; a pointer event asks by its declared kind;
---    any other key asks by its kind (KEY_KINDS), read from its output.
--- 3. Fail Fast: compile() refuses a malformed value, an unknown delimiter or
---    an undeclared or missing pointer kind instead of guessing; asking about a
---    key or kind the settings never declared raises.
--- The AHK port is _shared/settings/data/features/caps_word_auto_off_policy.ahk; both
--- replay _shared/tests/corpus/caps_word/auto_off_vectors.json.
--- ==============================================================================

local M = {}

-- LuaJIT has no utf8 table: ask the shim for the same functions instead of
-- depending on a global the entry point may not have installed.
local utf8_lib = (type(utf8) == "table" and utf8.codes and utf8.char) and utf8 or require("core.lifecycle.engine.compat.utf8")
local Catalogue = require("layouts.engine.layers.terminators_catalogue")
local TableUtil = require("core.text.engine.table_util")
local ValueCheck = require("settings.engine.value_check")

local MS_PER_SECOND = 1000

-- Built-in delimiter key -> its characters, from the generated catalogue only.
local CHARS_BY_KEY = {}
for _, def in ipairs(Catalogue) do
	if def.key and not def.custom then CHARS_BY_KEY[def.key] = def.chars end
end





-- ======================================
-- ======================================
-- ======= 1/ Settings Validation =======
-- ======================================
-- ======================================

-- The editing and navigation keys that always end CapsWord, whatever the
-- delimiter settings: macOS's fixed Karabiner exits (capsword.json), which
-- Windows and Linux follow (decision of 2026-11-06). Backspace keeps CapsWord.
M.FIXED_EXIT_KEYS = {
	"escape", "delete", "up", "down", "left", "right", "home", "end", "page_up", "page_down",
	"f1", "f2", "f3", "f4", "f5", "f6", "f7", "f8", "f9", "f10", "f11", "f12",
}
local FIXED_EXIT_SET = {}
for _, key in ipairs(M.FIXED_EXIT_KEYS) do FIXED_EXIT_SET[key] = true end

-- The key settings, one checkbox each. A key is judged by what comes OUT of it,
-- so a tap-hold, a layer or a remap follows the same box as the physical key.
M.KEY_KINDS = { "navigation", "shortcut", "tap_action", "other_key", "deletion" }

-- Keys that delete, whatever modifiers extend them to a word or a line.
M.DELETION_KEYS = { "backspace", "delete" }
M.NAVIGATION_KEYS = { "up", "down", "left", "right", "home", "end", "page_up", "page_down" }

-- Keys that decide nothing: a modifier alone waits for the key it is held with
-- (Cmd before Backspace), and Caps Lock has an owner of its own on every driver.
M.WAITING_KEYS = { "shift", "ctrl", "alt", "meta", "altgr", "caps_lock" }

-- The modifiers a key can carry, by neutral name: whether one makes the key a
-- shortcut. Shift and AltGr only choose the character. AltGr is always reported
-- as "altgr", never as the Ctrl+Alt some layouts send for it.
M.SHORTCUT_MODIFIERS = { shift = false, altgr = false, ctrl = true, alt = true, meta = true }

-- The catalogue actions that continue the word: they type text the text rule
-- judges, arm the capital of the next character, or own CapsLock themselves.
-- Every sticky_* action only arms modifiers for the next key, which decides.
M.CONTINUING_ACTIONS = {
	"none", "one_shot_shift", "send_text", "caps_word", "capsword", "caps_lock", "toggle_capslock",
}
local STICKY_PREFIX = "sticky_"
M.DELETION_ACTIONS = {
	"backspace", "ctrl_backspace", "opt_backspace", "cmd_backspace",
	"delete", "ctrl_delete", "opt_delete_fwd", "cmd_delete_fwd", "delete_line_end",
}
M.NAVIGATION_ACTIONS = {
	"arrow_up", "arrow_down", "arrow_left", "arrow_right", "home", "end", "page_up", "page_down",
}
M.OTHER_KEY_ACTIONS = { "escape" }

local KEY_KIND_OF, ACTION_KIND_OF, WAITING, CONTINUING = {}, {}, {}, {}
for _, key in ipairs(M.DELETION_KEYS) do KEY_KIND_OF[key] = "deletion" end
for _, key in ipairs(M.NAVIGATION_KEYS) do KEY_KIND_OF[key] = "navigation" end
for _, key in ipairs(M.WAITING_KEYS) do WAITING[key] = true end
for _, action in ipairs(M.CONTINUING_ACTIONS) do CONTINUING[action] = true end
for _, action in ipairs(M.DELETION_ACTIONS) do ACTION_KIND_OF[action] = "deletion" end
for _, action in ipairs(M.NAVIGATION_ACTIONS) do ACTION_KIND_OF[action] = "navigation" end
for _, action in ipairs(M.OTHER_KEY_ACTIONS) do ACTION_KIND_OF[action] = "other_key" end

--- Whether `key` is one of the editing or navigation keys that always end CapsWord.
--- @param key any Neutral key name (FIXED_EXIT_KEYS spelling).
--- @return boolean
function M.is_fixed_exit_key(key)
	return type(key) == "string" and FIXED_EXIT_SET[key] == true
end

--- Whether `key` names a built-in delimiter of the hotstring catalogue.
--- @param key any Candidate delimiter key.
--- @return boolean
function M.is_terminator_key(key)
	return type(key) == "string" and CHARS_BY_KEY[key] ~= nil
end

--- Validates the stored inactivity delay.
--- Its type and range are the shared value schema declaration (0 to 3600 s,
--- 0 = never). A positive delay that rounds to 0 ms would expire at once here
--- and mean "never" on the AHK port, so it is refused instead of quantized.
--- @param value any Candidate number of seconds (0 = never).
--- @return boolean valid
--- @return string|nil reason Stable refusal reason.
function M.validate_idle_timeout(value)
	local checked = ValueCheck.check_value(
		ValueCheck.declaration(ValueCheck.KEY.SHORTCUTS_CAPS_WORD_IDLE_TIMEOUT_SECONDS), value)
	if not checked.ok then return false, "invalid_idle_timeout" end
	if value > 0 and value * MS_PER_SECOND < 0.5 then return false, "invalid_idle_timeout" end
	return true
end

--- Validates the stored delimiter list.
--- @param value any Candidate array of delimiter keys.
--- @return boolean valid
--- @return string|nil reason Stable refusal reason.
function M.validate_terminators(value)
	if type(value) ~= "table" then return false, "invalid_terminators" end
	local count, seen = TableUtil.count(value), {}
	if count ~= #value then return false, "invalid_terminators" end
	for _, key in ipairs(value) do
		if not M.is_terminator_key(key) then return false, "unknown_terminator" end
		if seen[key] then return false, "duplicate_terminator" end
		seen[key] = true
	end
	return true
end

--- Validates the key switches: one boolean for each of KEY_KINDS, nothing else.
--- @param value any Candidate table of kind -> boolean.
--- @return boolean valid
--- @return string|nil reason Stable refusal reason.
local function validate_key_kinds(value)
	if type(value) ~= "table" then return false, "invalid_key_kinds" end
	local declared = {}
	for _, kind in ipairs(M.KEY_KINDS) do
		declared[kind] = true
		if type(value[kind]) ~= "boolean" then return false, "invalid_key_kinds" end
	end
	for kind in pairs(value) do
		if not declared[kind] then return false, "unknown_key_kind" end
	end
	return true
end

--- Compiles validated settings into an immutable-by-convention policy.
--- @param values table { idle_timeout_seconds, terminators, pointer, key_kinds }.
---   Without key_kinds the policy answers no key question: asking one raises.
--- @param pointer_kinds table Dense array of the declared pointer kind ids.
--- @return table|nil policy
--- @return string|nil reason Stable refusal reason.
function M.compile(values, pointer_kinds)
	if type(values) ~= "table" then return nil, "invalid_settings" end
	if type(pointer_kinds) ~= "table" or #pointer_kinds == 0 then return nil, "invalid_pointer_kinds" end
	local idle_ok, idle_reason = M.validate_idle_timeout(values.idle_timeout_seconds)
	if not idle_ok then return nil, idle_reason end
	local list_ok, list_reason = M.validate_terminators(values.terminators)
	if not list_ok then return nil, list_reason end
	local pointer = values.pointer
	if type(pointer) ~= "table" then return nil, "invalid_pointer" end
	local declared, kinds = {}, {}
	for _, kind in ipairs(pointer_kinds) do
		if type(kind) ~= "string" or kind == "" or declared[kind] then return nil, "invalid_pointer_kinds" end
		declared[kind] = true
		if type(pointer[kind]) ~= "boolean" then return nil, "invalid_pointer" end
		kinds[kind] = pointer[kind]
	end
	for kind in pairs(pointer) do
		if not declared[kind] then return nil, "unknown_pointer_kind" end
	end
	local key_kinds
	if values.key_kinds ~= nil then
		local keys_ok, keys_reason = validate_key_kinds(values.key_kinds)
		if not keys_ok then return nil, keys_reason end
		key_kinds = {}
		for _, kind in ipairs(M.KEY_KINDS) do key_kinds[kind] = values.key_kinds[kind] end
	end
	local keys, chars = {}, {}
	for _, key in ipairs(values.terminators) do
		keys[key] = true
		for _, char in ipairs(CHARS_BY_KEY[key]) do chars[char] = true end
	end
	local seconds = values.idle_timeout_seconds
	return {
		idle_ms = seconds > 0 and math.floor(seconds * MS_PER_SECOND + 0.5) or nil,
		keys = keys,
		chars = chars,
		pointer = kinds,
		key_kinds = key_kinds,
	}
end





-- =====================================
-- =====================================
-- ======= 2/ Deactivation Rules =======
-- =====================================
-- =====================================

local function require_policy(policy)
	if type(policy) ~= "table" or type(policy.keys) ~= "table" or type(policy.chars) ~= "table"
		or type(policy.pointer) ~= "table" then
		error("keyboard.engine.caps_word_auto_off: a compiled policy is required", 3)
	end
end

--- Whether one typed payload ends CapsWord: any of its characters belongs to
--- a checked delimiter. A composed or multi-codepoint payload (a French
--- spaced punctuation carrier, an IME commit) is read character by character.
--- @param policy table Compiled policy.
--- @param text any Characters of one typed event.
--- @return boolean
function M.ends_on_text(policy, text)
	require_policy(policy)
	if type(text) ~= "string" or text == "" then return false end
	if policy.chars[text] then return true end
	local ok, ends = pcall(function()
		for _, codepoint in utf8_lib.codes(text) do
			if policy.chars[utf8_lib.char(codepoint)] then return true end
		end
		return false
	end)
	return ok and ends == true
end

--- Whether a native key the driver binds itself ends CapsWord, by the
--- delimiter key it types.
--- @param policy table Compiled policy.
--- @param key string Built-in delimiter key.
--- @return boolean
function M.ends_on_key(policy, key)
	require_policy(policy)
	if not M.is_terminator_key(key) then
		error("keyboard.engine.caps_word_auto_off: unknown delimiter key " .. tostring(key), 2)
	end
	return policy.keys[key] == true
end

--- Whether the settings end CapsWord on one kind of key.
--- @param policy table Compiled policy.
--- @param kind string One of KEY_KINDS.
--- @return boolean
local function ends_on_key_kind(policy, kind)
	if type(policy.key_kinds) ~= "table" then
		error("keyboard.engine.caps_word_auto_off: the policy was compiled without key settings", 3)
	end
	return policy.key_kinds[kind]
end

--- Whether held modifiers make a shortcut of the key they are held with.
--- @param mods table Set of neutral modifier names.
--- @return boolean
local function makes_shortcut(mods)
	if type(mods) ~= "table" then
		error("keyboard.engine.caps_word_auto_off: the held modifiers are required", 3)
	end
	local shortcut = false
	for name, held in pairs(mods) do
		local makes = M.SHORTCUT_MODIFIERS[name]
		if makes == nil then
			error("keyboard.engine.caps_word_auto_off: unknown modifier " .. tostring(name), 3)
		end
		if held and makes then shortcut = true end
	end
	return shortcut
end

--- Whether a character key ends CapsWord by the modifiers held with it.
--- @param policy table Compiled policy.
--- @param mods table Set of neutral modifier names (SHORTCUT_MODIFIERS spelling).
--- @return boolean
function M.ends_on_chord(policy, mods)
	require_policy(policy)
	return makes_shortcut(mods) and ends_on_key_kind(policy, "shortcut")
end

--- Whether a key that types no letter ends CapsWord, by the key that comes out
--- (of a tap-hold, a layer or a remap too). A deletion stays one under any
--- modifier; another key under Ctrl, Alt or Cmd is a shortcut; a bare delimiter
--- key follows its own box. A key that types a character is judged by
--- ends_on_text, and by ends_on_chord under held modifiers.
--- @param policy table Compiled policy.
--- @param key string Neutral key name.
--- @param mods table Set of neutral modifier names held with it.
--- @return boolean
function M.ends_on_keystroke(policy, key, mods)
	require_policy(policy)
	if type(key) ~= "string" or key == "" then
		error("keyboard.engine.caps_word_auto_off: a named key is required", 2)
	end
	local shortcut = makes_shortcut(mods)
	if WAITING[key] then return false end
	local kind = KEY_KIND_OF[key]
	if kind == "deletion" then return ends_on_key_kind(policy, kind) end
	if shortcut then return ends_on_key_kind(policy, "shortcut") end
	if M.is_terminator_key(key) then return M.ends_on_key(policy, key) end
	return ends_on_key_kind(policy, kind or "other_key")
end

--- Whether the catalogue action a tap-hold's tap runs ends CapsWord. An action
--- that only presses a key follows that key's box, any other the tap-hold one.
--- A tap whose output is a key the caller knows (its own key, a send_key
--- parameter) is judged by ends_on_keystroke instead.
--- @param policy table Compiled policy.
--- @param action string Catalogue action id.
--- @return boolean
function M.ends_on_action(policy, action)
	require_policy(policy)
	if type(action) ~= "string" or action == "" then
		error("keyboard.engine.caps_word_auto_off: a catalogue action is required", 2)
	end
	if CONTINUING[action] or action:sub(1, #STICKY_PREFIX) == STICKY_PREFIX then return false end
	if M.is_terminator_key(action) then return M.ends_on_key(policy, action) end
	return ends_on_key_kind(policy, ACTION_KIND_OF[action] or "tap_action")
end

--- Watches the contacts of touch devices for one that is new. A driver whose
--- device repeats its frames while a finger rests cannot tell a landing from a
--- finger already there when CapsWord starts: the contacts seen within
--- resting_ms of the activation are that finger. It ends nothing until it lifts
--- and lands again; moving it is pointer motion. A contact the device itself
--- names a palm is no touch.
--- @param armed_ms number Clock of the activation.
--- @param resting_ms number How long after it a contact counts as already there.
--- @return table watch `observe(source, contacts, now_ms)`.
function M.new_contact_watch(armed_ms, resting_ms)
	if type(armed_ms) ~= "number" or type(resting_ms) ~= "number" or resting_ms < 0 then
		error("keyboard.engine.caps_word_auto_off: a contact watch needs its clock and its delay", 2)
	end
	local known = {}
	local watch = {}

	--- Records one frame of one device: every contact it reports now.
	--- @param source any Device identity.
	--- @param contacts table Dense array of { id, palm }.
	--- @param now_ms number Clock of the frame.
	--- @return boolean new Whether a finger landed.
	function watch.observe(source, contacts, now_ms)
		local before, now, landed = known[source] or {}, {}, false
		for _, contact in ipairs(contacts) do
			if not contact.palm then
				now[contact.id] = true
				if not before[contact.id] then landed = true end
			end
		end
		known[source] = now
		return landed and now_ms - armed_ms >= resting_ms
	end

	return watch
end

--- Whether a pointer event of a declared kind ends CapsWord.
--- @param policy table Compiled policy.
--- @param kind string Declared pointer kind id.
--- @return boolean
function M.ends_on_pointer(policy, kind)
	require_policy(policy)
	local enabled = policy.pointer[kind]
	if type(enabled) ~= "boolean" then
		error("keyboard.engine.caps_word_auto_off: undeclared pointer kind " .. tostring(kind), 2)
	end
	return enabled
end

--- The inactivity delay in milliseconds, or nil when CapsWord never times out.
--- @param policy table Compiled policy.
--- @return number|nil
function M.idle_delay_ms(policy)
	require_policy(policy)
	return policy.idle_ms
end

--- Whether the delay has passed since the last keystroke.
--- @param policy table Compiled policy.
--- @param last_ms number Clock of the last keystroke (or the activation).
--- @param now_ms number Same clock, now.
--- @return boolean
function M.idle_expired(policy, last_ms, now_ms)
	require_policy(policy)
	if type(last_ms) ~= "number" or type(now_ms) ~= "number" then
		error("keyboard.engine.caps_word_auto_off: idle_expired needs two clock readings", 2)
	end
	return policy.idle_ms ~= nil and now_ms - last_ms >= policy.idle_ms
end





-- ===============================
-- ===============================
-- ======= 3/ Menu Helpers =======
-- ===============================
-- ===============================

--- The delimiter checkbox rows, in catalogue order with its separators.
--- @return table Dense array of { key, label_key } or { separator = true }.
function M.terminator_rows()
	local rows = {}
	for _, def in ipairs(Catalogue) do
		-- keymap.terminators appends custom delimiters to this table at run
		-- time; they carry a label, not a label_key, and are not offered here.
		if def.key and not def.custom then
			rows[#rows + 1] = { key = def.key, label_key = def.label_key }
		elseif def.type == "separator" then
			rows[#rows + 1] = { separator = true }
		end
	end
	return rows
end

--- Returns the delimiter list with `key` checked or unchecked, in catalogue
--- order, so every driver stores the same array for the same choice.
--- @param list table Valid current delimiter list.
--- @param key string Built-in delimiter key.
--- @param checked boolean Wanted state.
--- @return table|nil list
--- @return string|nil reason Stable refusal reason.
function M.with_terminator(list, key, checked)
	local ok, reason = M.validate_terminators(list)
	if not ok then return nil, reason end
	if not M.is_terminator_key(key) then return nil, "unknown_terminator" end
	if type(checked) ~= "boolean" then return nil, "invalid_state" end
	local wanted = {}
	for _, current in ipairs(list) do wanted[current] = true end
	wanted[key] = checked or nil
	local out = {}
	for _, def in ipairs(Catalogue) do
		if def.key and not def.custom and wanted[def.key] then out[#out + 1] = def.key end
	end
	return out
end

return M
