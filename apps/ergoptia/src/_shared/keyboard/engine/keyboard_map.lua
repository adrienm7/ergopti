--- _shared/keyboard/engine/keyboard_map.lua

--- ==============================================================================
--- MODULE: Keyboard Map Snapshot (Shared)
--- DESCRIPTION:
--- Builds the snapshot « My keyboard » draws (_shared/ui/keyboard_map/model.js
--- describes its rows) for the macOS and Linux drivers; the Windows twin is
--- keyboard/engine/keyboard_map.ahk. A driver hands over what its engines hold
--- in memory, one call per setting; nothing here reads a file, so the window
--- shows what runs and not what a file says.
---
--- FEATURES & RATIONALE:
--- 1. An unset slot ("" or "none") adds no row, so a driver passes every slot
---    it knows without asking which one is set.
--- 2. A row says what it is, never what it means: the page finds the conflicts.
--- 3. The labels of the actions used travel once, in the user's language, from
---    the driver's own resolver.
--- ==============================================================================

local M = {}

local Grammar = require("shortcuts.engine.sequences.grammar")
local PhysicalSlots = require("shortcuts.engine.physical_slots")
local SettingEditors = require("keyboard.engine.setting_editors")
local SlotRoles = require("shortcuts.engine.slot_roles")
local TableUtil = require("core.text.engine.table_util")

M.SCHEMA = 1
-- The page's identity, read by every host: its folder under _shared/ui/ and
-- apps.manifest.json key, and the bridge it posts to (host_bridge.js).
-- config-key-literal-ok: the page directory, named like its row
M.APP_ID = "keyboard_map"
M.BRIDGE_NAME = "keyboard_map_bridge"
M.RECEIVE = "receiveKeyboardMap"

local NONE = "none"
local NAV_LAYER = "nav"
-- The settings edited whole, in a window of their own, and the session port that opens each.
local LAYER, SEQUENCES = "layer", "sequences"
local EDITOR_PORTS = { [LAYER] = "edit_layer", [SEQUENCES] = "edit_sequences" }
-- The character of the star key's slots, beside the signs the sequences name.
local STAR = { star = "★" }

local Builder = {}
Builder.__index = Builder

--- Whether a slot holds something.
local function set(value)
	return type(value) == "string" and value ~= "" and value ~= NONE
end

--- The layout in use: what the emulation types, and on the keys it leaves alone
--- (a row switched off) what the system's layout does, so no key looks empty.
--- @param system string|nil The name of the system's layout.
--- @param base table What it types unshifted: W3C code -> text, or { dead = its accent }.
--- @param emulated string|nil The emulated layout's id.
--- @param levels table|nil emulation_levels M.of's shape; nil without emulation.
--- @return string name
--- @return table levels
function M.over_system(system, base, emulated, levels)
	if levels == nil then return system or "", { base = base } end
	for code, cell in pairs(levels.base or {}) do base[code] = cell end
	levels.base = base
	return emulated, levels
end

--- Starts a snapshot.
--- @param opts table { os, paused, layout = the layout's name, levels = emulation_levels
---   M.of's shape, label = function(action) -> its label, hold_label = function(modifiers)
---   -> the name of held modifiers such as "ctrl+shift", dance = { fields =
---   tap_dance_fields M.parse's result, hold_of = function(value) -> what a hold after some
---   taps does, as add_hold()'s hold } }
--- @return table builder
function M.new(opts)
	if type(opts) ~= "table" or type(opts.label) ~= "function" or type(opts.hold_label) ~= "function" then
		error("The keyboard map needs its label functions.", 2)
	end
	if type(opts.dance) ~= "table" or type(opts.dance.fields) ~= "table" or type(opts.dance.hold_of) ~= "function" then
		error("The keyboard map needs the tap-dance fields.", 2)
	end
	return setmetatable({ opts = opts, rows = {}, labels = {} }, Builder)
end

--- What opens a row's editor: a window, or the picker its menu row offers; nil for none.
local function editor(ref)
	return ref ~= nil and (EDITOR_PORTS[ref.family] ~= nil or SettingEditors.has(ref)) and ref or nil
end

--- Adds a row that runs an action.
--- @param row table A row without its action.
--- @param action string Action id; an unset one adds nothing.
--- @param on boolean Whether it runs now.
--- @param ref any What opens its editor, given back by the page; nil for none.
function Builder:add(row, action, on, ref)
	if not set(action) then return end
	if self.labels[action] == nil then self.labels[action] = self.opts.label(action) end
	row.action, row.on, row.ref = action, on == true, editor(ref)
	self.rows[#self.rows + 1] = row
end

--- Adds a hold: a layer to open, modifiers, or an action held.
--- @param row table A row without its effect.
--- @param hold table { layer, modifier, action }, the first one set counting.
--- @param on boolean
--- @param ref any
function Builder:add_hold(row, hold, on, ref)
	row.hold = true
	if set(hold.layer) then
		row.opens, row.on, row.ref = hold.layer, on == true, editor(ref)
		self.rows[#self.rows + 1] = row
	elseif set(hold.modifier) then
		local action = "hold:" .. hold.modifier
		self.labels[action] = self.opts.hold_label(hold.modifier)
		self:add(row, action, on, ref)
	else
		self:add(row, hold.action, on, ref)
	end
end

--- Adds a tap-hold key: its taps, its holds, its repeated taps.
--- @param key string Shared key id (caps_lock…).
--- @param fields table The key's fields as the engine runs them (tap_hold/data/SCHEMA.md).
--- @param on boolean Whether the feature runs now.
function Builder:tap_hold(key, fields, on)
	local live = on and fields.enabled ~= false
	local function ref(slot) return { family = "tap_hold", key = key, slot = slot } end
	self:add({ family = "tap_hold", keys = { key } }, fields.tap_action, live, ref("tap"))
	self:add_hold({ family = "tap_hold", keys = { key } },
		{ layer = fields.hold_layer, modifier = fields.hold_modifier, action = fields.hold_action }, live, ref("hold"))
	local dance = self.opts.dance
	for count = 2, dance.fields.max_count do
		local tap, hold = dance.fields.taps[count], dance.fields.holds[count]
		self:add({ family = "tap_hold", keys = { key }, taps = count }, fields[tap], live, ref(tap))
		if set(fields[hold]) then
			self:add_hold({ family = "tap_hold", keys = { key }, taps = count }, dance.hold_of(fields[hold]), live, ref(hold))
		end
	end
end

--- Adds an ordered pair of keys: its tap, its hold, and the two pressed together.
--- @param first string Shared key id held first.
--- @param second string
--- @param slots table { tap, hold = { layer, modifier, action }, chord }
--- @param on boolean
function Builder:pair(first, second, slots, on)
	local function row(family) return { family = family, keys = { first, second } } end
	local function ref(slot) return { family = "pair", first = first, second = second, slot = slot } end
	self:add(row("pair"), slots.tap, on, ref("tap"))
	self:add_hold(row("pair"), slots.hold or {}, on, ref("hold"))
	self:add(row("chord"), slots.chord, on, ref("chord"))
end

--- Adds a chord that manages the app (AltGr with a key).
--- @param slot string script_altgr_<key>.
--- @param action string
--- @param on boolean
function Builder:script(slot, action, on)
	self:add({ family = "script", keys = { "alt_gr", (slot:gsub("^script_altgr_", "")) } }, action, on,
		{ family = "script", slot = slot })
end

--- Adds a number-row key that runs an action when tapped alone.
--- @param id string tap_keys.json id.
--- @param code string Its physical key, a W3C code.
--- @param action string
--- @param on boolean
function Builder:tap_key(id, code, action, on)
	self:add({ family = "key", keys = { code } }, action, on, { family = "tap_key", id = id })
end

--- A slot's key as the page reads one: by the character it types, or by its name.
local function key_of(name)
	local character = STAR[name] or Grammar.data.key_signs[name] or (#name == 1 and name) or nil
	return character and "char:" .. character or name
end

--- The steps of a trigger as the page reads them; one with neither key nor
--- modifier is the leader nobody set.
local function steps_of(steps)
	local read = {}
	for index, step in ipairs(steps) do
		read[index] = { key = step.key and key_of(step.key), modifiers = #step.modifiers > 0 and step.modifiers or nil }
	end
	return read
end

--- Adds a double tap, a sequence or a release; a trigger the listing cannot read
--- is shown as a sequence, by the way it is written.
--- @param found table A row of shortcuts/engine/sequences/listing.lua.
function Builder:sequence(found)
	local row = { family = found.kind or Grammar.SEQUENCE, scope = found.scope ~= "all" and found.scope or nil,
		apps = found.scope ~= "all" and found.apps or nil, refused = found.refused ~= false or nil }
	if found.kind == Grammar.RELEASE then
		row.keys = { found.steps[1].key, found.steps[2].key }
	elseif #found.steps == 0 then
		row.where = found.id
	else
		row.steps = steps_of(found.steps)
		row.taps = found.count > 0 and found.count or nil
	end
	self:add(row, found.action, found.enabled, { family = SEQUENCES })
end

--- Adds every double tap, sequence and release.
--- @param list table The driver's shortcuts.engine.sequences list().
function Builder:sequences(list)
	for _, found in ipairs(list) do self:sequence(found) end
end

--- The keys and modifiers of a shortcut slot.
--- @return string[] keys, string[] modifiers
local function slot_parts(os, slot, physical)
	if PhysicalSlots.is_namespace(slot) then
		local found = physical(slot)
		local modifiers = {}
		for _, name in ipairs(PhysicalSlots.modifiers()) do
			if found.mods[name] then modifiers[#modifiers + 1] = name end
		end
		return { found.code }, modifiers
	end
	local native = SlotRoles.native(os, slot)
	return { key_of(native.key) }, native.modifiers
end

--- Adds a keyboard shortcut.
--- @param slot string Slot id (primary_g, physical…).
--- @param action string
--- @param on boolean
--- @param physical function(slot) -> { code, mods } of a slot named by its physical key.
function Builder:shortcut(slot, action, on, physical)
	if not set(action) then return end
	local keys, modifiers = slot_parts(self.opts.os, slot, physical)
	self:add({ family = "shortcut", keys = keys, modifiers = modifiers }, action, on,
		{ family = "shortcut", slot = slot })
end

--- Adds every keyboard shortcut.
--- @param assignments table slot -> action.
--- @param on boolean
--- @param physical function As shortcut()'s.
function Builder:shortcuts(assignments, on, physical)
	for _, slot in ipairs(TableUtil.sorted_keys(assignments)) do
		self:shortcut(slot, assignments[slot], on, physical)
	end
end

--- Adds the number-row keys.
--- @param tap_keys table shortcuts.engine.tap_keys.
--- @param on boolean
--- @param code_of function(key) -> the W3C code of a key of tap_keys.keys().
function Builder:tap_keys(tap_keys, on, code_of)
	for _, key in ipairs(tap_keys.keys()) do self:tap_key(key.id, code_of(key), tap_keys.get_action(key.id), on) end
end

--- Adds every key of the navigation layer, as the user's file writes it: the
--- page names a binding as the layer editor does.
--- @param written table key code -> binding value.
--- @param on boolean
function Builder:layer(written, on)
	for _, code in ipairs(TableUtil.sorted_keys(written)) do
		self.rows[#self.rows + 1] = { family = "layer", layer = NAV_LAYER, keys = { code }, binding = written[code],
			on = on == true, ref = editor({ family = LAYER }) }
	end
end

--- Adds a gesture, whose name the driver gives.
--- @param slot string
--- @param where string Its name.
--- @param action string
--- @param on boolean
function Builder:gesture(slot, where, action, on)
	self:add({ family = "gesture", keys = {}, where = where }, action, on, { family = "gesture", slot = slot })
end

--- Adds every gesture.
--- @param assignments table slot -> action.
--- @param on boolean
--- @param label function(slot) -> its name.
function Builder:gestures(assignments, on, label)
	for _, slot in ipairs(TableUtil.sorted_keys(assignments)) do
		self:gesture(slot, label(slot), assignments[slot], on)
	end
end

--- The snapshot, ready to be encoded.
--- @return table snapshot
function Builder:snapshot()
	local opts = self.opts
	return { schema = M.SCHEMA, os = opts.os, paused = opts.paused == true, layout = opts.layout or "",
		levels = opts.levels or {}, labels = self.labels, rows = self.rows }
end




-- ==================================
-- ==================================
-- ======= Page messages ============
-- ==================================
-- ==================================

local Session = {}
Session.__index = Session

--- Opens the session of one window (core.ui.ui.session_window).
--- @param opts table { snapshot = function() -> table, edit_layer = function() -> opens the
---   layer's editor, edit_sequences = function() -> opens the sequences' }
--- @return table session
function M.session(opts)
	for _, port in ipairs({ "snapshot", EDITOR_PORTS[LAYER], EDITOR_PORTS[SEQUENCES] }) do
		if type(opts) ~= "table" or type(opts[port]) ~= "function" then
			error("The keyboard map window needs its " .. port .. " port.", 2)
		end
	end
	return setmetatable({ opts = opts, closed = false }, Session)
end

--- Handles one page message.
--- @param payload any "ready", or { action = "refresh" | "edit" | "close", ref }.
--- @return table|nil reply The snapshot to push.
--- @return boolean close Whether the host closes the window.
function Session:handle(payload)
	if self.closed then return nil, false end
	local action = type(payload) == "table" and payload.action or payload
	if action == "ready" or action == "refresh" then return self.opts.snapshot(), false end
	if action == "close" then
		self.closed = true
		return nil, true
	end
	if action == "edit" and type(payload.ref) == "table" then
		local port = EDITOR_PORTS[payload.ref.family]
		if port then self.opts[port]() else SettingEditors.open(payload.ref) end
	end
	return nil, false
end

--- Ends the session: later messages are refused.
function Session:close()
	self.closed = true
end

return M
