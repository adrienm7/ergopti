--- tap_hold/engine/engine_dance.lua

--- ==============================================================================
--- MODULE: Tap-Hold Engine — Tap Dance Keys (Linux)
--- DESCRIPTION:
--- The keys that count their taps: each one is decided by the shared machine
--- (tap_hold.tap_dance) in front of the engine's own tap-hold rules
--- (engine.lua, 7.), and runs its taps and holds on the engine's primitives, so
--- a modifier held by a dance and one held by a tap-hold are counted together.
---
--- FEATURES & RATIONALE:
--- 1. The engine hands its primitives over once (bind): this file holds no
---    state of its own; a dance's state lives in the engine that built it.
--- ==============================================================================

local TapDance = require("tap_hold.engine.tap_dance")
local TapDanceFields = require("tap_hold.engine.tap_dance_fields")
local InputEvent = require("platform.input.event")

local M = {}

-- The engine's primitives and key tables (engine.lua hands them to bind).
local E = {}

local DOWN, REPEAT = InputEvent.VALUE_DOWN, InputEvent.VALUE_REPEAT

--- Takes the engine's primitives.
--- @param engine table The functions and key tables named at the call.
function M.bind(engine) E = engine end

-- The tap-dance fields, as the loader derives them from
-- _shared/tap_hold/data/shared_file.toml [tap_dance]. The engine is given
-- them so it reads no file.
local function dance_field_names(options)
	local names = options.tap_dance_fields
	if names == nil then return nil end
	if type(names) ~= "table" or type(names.taps) ~= "table" or type(names.holds) ~= "table"
		or type(names.max_count) ~= "number" or type(names.at_once) ~= "table" then
		error("tap_dance_fields must be the loader's { taps, holds, max_count, at_once }", 3)
	end
	return names
end

--- What a tap-dance hold holds: { mods } for a modifier combination, { layer }
--- for a layer, { action } for a tap action run once when the hold starts.
local function dance_hold(key_id, value)
	if value == "nav" then return { layer = value } end
	local all_modifiers = true
	for part in value:gmatch("[^+]+") do
		if not E.MODIFIER_CODES[part] then all_modifiers = false end
	end
	if all_modifiers then return { mods = E.modifier_codes(key_id, value, nil) } end
	return { action = value }
end

--- What a hold holds, as the machine compares holds: two slots with the same
--- identity are the same hold.
local function hold_identity(spec)
	if spec.layer then return "layer:" .. spec.layer end
	if spec.action then return "action:" .. spec.action end
	local codes = {}
	for index, mod in ipairs(spec.mods) do codes[index] = mod end
	table.sort(codes)
	return "mods:" .. table.concat(codes, "+")
end

--- The key's ordinary hold, count 1's, or nil: what its own configuration
--- holds, or the modifier it is when nothing is configured (a left Shift that
--- only dances is still Shift).
local function ordinary_hold(code, entry)
	if entry and entry.layer then return { layer = entry.layer } end
	if entry and #entry.mods > 0 then return { mods = entry.mods } end
	if E.MODIFIER_KEYS[code] then return { mods = { code } } end
	return nil
end

--- The actions of a key's dance slots, each by its number of taps.
--- @return table taps { [count] = action }, count 1's tap left to the key.
--- @return table holds { [count] = what it holds }.
local function read_slots(key_id, config, names)
	local taps, holds = {}, {}
	for count, field in pairs(names.taps) do
		if type(config[field]) == "string" and config[field] ~= "" then taps[count] = config[field] end
	end
	for count, field in pairs(names.holds) do
		if type(config[field]) == "string" and config[field] ~= "" then holds[count] = dance_hold(key_id, config[field]) end
	end
	return taps, holds
end

--- The shape the shared machine decides from (tap_dance.lua shape).
--- @param self table The engine.
--- @param key table { id, config, entry, tap_one, taps, holds, interrupt } of one key.
--- @param names table The dance fields.
--- @return table shape
local function shape_of(self, key, names)
	local taps, holds, actions = { [1] = true }, {}, { [1] = key.tap_one }
	for count, action in pairs(key.taps) do taps[count], actions[count] = true, action end
	for count, spec in pairs(key.holds) do holds[count] = hold_identity(spec) end
	local held_as_modifier = key.interrupt == "hold" and key.holds[1] ~= nil and key.holds[1].mods ~= nil
	return TapDance.shape({ taps = taps, holds = holds,
		term_ms = math.floor((tonumber(key.config.time_activation_seconds) or 0) * 1000 + 0.5),
		interrupt = key.interrupt, max_count = names.max_count, at_once = names.at_once[key.id] == true,
		early = TapDanceFields.early_taps(names, actions, holds),
		-- A key held as a modifier keeps its own rules: pressed alone it taps
		-- up to the lone window, and a brush is no tap (engine.lua, 6.).
		lone_tap_ms = key.entry and key.entry.lone_modifier and self.lone_tap_max_ms or 0,
		tap_min_ms = held_as_modifier and self.tap_min_ms or 0 })
end

--- The dance of one configured key, or nil when it has none.
local function dance_of(self, key_id, config, names, roll_keys)
	local code = E.KEY_CODES[key_id]
	if not code or type(config) ~= "table" or config.enabled == false then return nil end
	local entry = self.by_code[code]
	local taps, holds = read_slots(key_id, config, names)
	holds[1] = ordinary_hold(code, entry)
	local tap_one = type(config.tap_action) == "string" and config.tap_action or ""
	local interrupt = roll_keys[key_id] and "tap" or "hold"
	local shape = shape_of(self, { id = key_id, config = config, entry = entry, tap_one = tap_one,
		taps = taps, holds = holds, interrupt = interrupt }, names)
	if not TapDance.is_dance(shape) then return nil end
	return {
		code = code, id = key_id, shape = shape, machine = TapDance.new(shape),
		tap_one = tap_one, taps = taps, holds = holds,
		-- A modifier hold that takes the other key's press takes it at
		-- key-down too, whatever its count, as the key's ordinary hold does
		-- (engine.lua, 1.): a chord or a click under it never waits.
		eager = interrupt == "hold",
		needs_up = E.TAP_NEEDS_UP[key_id] or {},
		needs_up_at_release = entry and entry.tap_needs_up_at_release or {},
		held = nil,
		sources = {}, -- the keyboards holding the key: source -> generation
	}
end

--- One machine per key that has a tap-dance slot, by evdev code, or nil when
--- no key has one (the hot path then never looks further).
--- @param self table The engine.
--- @param options table The engine's options.
--- @param roll_keys table The keys that type under another key.
--- @return table|nil dances
function M.build(self, options, roll_keys)
	local names = dance_field_names(options)
	if not names then return nil end
	local dances = nil
	for key_id, config in pairs(type(options.keys) == "table" and options.keys or {}) do
		local dance = dance_of(self, key_id, config, names, roll_keys)
		if dance then
			dances = dances or {}
			dances[dance.code] = dance
		end
	end
	return dances
end

--- Runs one tap action of a dance key, as the key's release runs its tap. An
--- action the hook runs is a row of its own, in its place among the keys: an
--- action run after them would copy once the letter struck next had replaced
--- the selection.
local function run_dance_tap(self, out, dance, tap, now_ms)
	if tap == "none" then return end
	if tap ~= "" and tap ~= "one_shot_shift" and not E.KEY_TAPS[tap]
		and self.tap_blocked and self.tap_blocked(tap) == true then tap = "" end
	if tap == "one_shot_shift" then
		E.arm_one_shot(self, now_ms)
		return
	end
	local typed = tap == "" and dance.code or E.KEY_TAPS[tap]
	if typed then tap = E.type_key_tap(self, out, { id = dance.id }, typed, now_ms) end
	if tap ~= nil then out[#out + 1] = { tap = tap, binding = "tap_hold__" .. dance.id } end
end

local function press_dance_hold(self, out, dance, spec)
	local held = { mods = {}, layer = false }
	for _, mod in ipairs(spec.mods or {}) do
		E.press(self, out, mod)
		held.mods[#held.mods + 1] = mod
	end
	if spec.layer then
		held.layer = true
		self.layer_depth = self.layer_depth + 1
	end
	dance.held = held
end

local function release_dance_hold(self, out, dance)
	local held = dance.held
	if not held then return end
	dance.held = nil
	for index = #held.mods, 1, -1 do E.release(self, out, held.mods[index]) end
	if held.layer then
		self.layer_depth = math.max(0, self.layer_depth - 1)
		E.reset_repeat_off_layer(self)
	end
end

--- Lets go of a modifier taken at key-down whose press turned out a tap,
--- masked if alone it would open a menu.
local function release_eager_hold(self, out, dance)
	if not dance.eager_down then return end
	dance.eager_down = nil
	E.mask_lone_release(self, out, { emitted = dance.held and dance.held.mods or {} })
	release_dance_hold(self, out, dance)
end

--- Runs the machine's decisions for one dance key, appending to `out`.
local function run_dance(self, out, dance, decisions, now_ms)
	for _, decision in ipairs(decisions) do
		if decision.kind == "tap" then
			release_eager_hold(self, out, dance)
			local slot, times = TapDance.tap_plan(dance.shape, decision.count)
			local tap = slot == 1 and dance.tap_one or dance.taps[slot]
			for _ = 1, times do run_dance_tap(self, out, dance, tap, now_ms) end
		elseif decision.kind == "hold" then
			local spec = dance.holds[decision.count]
			if dance.eager_down then
				dance.eager_down = nil
			elseif spec.action then
				run_dance_tap(self, out, dance, spec.action, now_ms)
			else
				press_dance_hold(self, out, dance, spec)
			end
		else
			-- Pressed alone and released: masked as any lone modifier release is.
			if dance.machine.alone then E.mask_lone_release(self, out, { emitted = dance.held and dance.held.mods or {} }) end
			release_dance_hold(self, out, dance)
		end
	end
	if not dance.machine:busy() and self.dance_active == dance then self.dance_active = nil end
end

--- Another key's press interrupts the active dance: its decisions run before
--- that key.
function M.interrupt(self, out, now_ms)
	local dance = self.dance_active
	if dance then run_dance(self, out, dance, dance.machine:other_down(now_ms), now_ms) end
end

--- Whether a key is pressed under one it is bound with (left Shift under left
--- Ctrl): letting both go runs that shortcut, never the key's tap.
--- @param self table The engine.
--- @param code integer
--- @return boolean
function M.under_partner(self, code)
	for _, partner in ipairs(self.release_partners[code] or {}) do
		if self.physical_down[partner] then return true end
	end
	return false
end

--- The key goes down on the first keyboard that holds it.
local function dance_down(self, out, dance, now_ms)
	local machine, code = dance.machine, dance.code
	-- A tap-hold key held under it is used in a chord, as any key makes it.
	E.cancel_taps(self, code)
	local blocked = M.under_partner(self, code)
	for _, needed_up in ipairs(dance.needs_up) do blocked = blocked or self.physical_down[needed_up] == true end
	self.physical_down[code] = true
	self.dance_active = dance
	local decisions = machine:down(now_ms)
	local spec = dance.holds[machine.count]
	if dance.eager and machine.stage == "down" and spec and spec.mods then
		press_dance_hold(self, out, dance, spec)
		dance.eager_down = true
	end
	run_dance(self, out, dance, decisions, now_ms)
	-- LCtrl struck under CapsLock or LAlt is part of their chord, never a tap.
	if blocked then M.interrupt(self, out, now_ms) end
end

--- The key comes up on the last keyboard that held it.
local function dance_up(self, out, dance, now_ms)
	local machine = dance.machine
	for _, needed_up in ipairs(dance.needs_up_at_release) do
		if self.physical_down[needed_up] then M.interrupt(self, out, now_ms) break end
	end
	self.physical_down[dance.code] = nil
	local decisions = machine:up(now_ms)
	-- Released with a later count waiting, or a brush: the modifier goes up now.
	if #decisions == 0 then release_eager_hold(self, out, dance) end
	run_dance(self, out, dance, decisions, now_ms)
end

--- The event of a dance key itself. The same key held on two keyboards is one
--- press: the first keyboard starts it, the last one to let go ends it, and
--- being held twice at once is no tap, as for a tap-hold key.
--- @return table out
function M.key(self, dance, value, now_ms, receipt)
	local out = {}
	local source = type(receipt) == "table" and receipt.source or ""
	local generation = type(receipt) == "table" and receipt.generation or 0
	if value == REPEAT then
		-- Only an at-once key repeats, on the keyboard that holds it.
		if dance.shape.at_once and dance.sources[source] == generation and dance.machine.stage == "fired" then
			run_dance(self, out, dance, dance.machine:down(now_ms), now_ms)
		end
	elseif value == DOWN then
		if dance.sources[source] ~= nil then return out end
		local shared = next(dance.sources) ~= nil
		dance.sources[source] = generation
		if shared then
			run_dance(self, out, dance, dance.machine:other_down(now_ms), now_ms)
		else
			if self.dance_active ~= dance then M.interrupt(self, out, now_ms) end
			dance_down(self, out, dance, now_ms)
		end
	elseif dance.sources[source] == generation then
		dance.sources[source] = nil
		if next(dance.sources) == nil then dance_up(self, out, dance, now_ms) end
	end
	return out
end

--- Whether this event of a dance key is its dance's: a press already under
--- way, or a new one off the layer and, for a typing key, under no modifier
--- (Alt+Tab, Ctrl+Backspace are the key itself, as for a tap-hold key).
function M.takes(self, dance, value)
	if dance.machine:key_down() then return true end
	return value == DOWN and self.layer_depth == 0
		and not (E.NATIVE_UNDER_MODIFIER[dance.code] and E.modifier_held(self))
end

--- The active dance's due decisions, a click under it first.
--- @param rows table M:tick's rows, appended to, each with its owner.
function M.tick(self, rows, now_ms)
	local dance = self.dance_active
	local interrupted = self.dance_interrupted
	self.dance_interrupted = nil
	if not dance then return end
	local out = {}
	if interrupted then M.interrupt(self, out, now_ms) end
	run_dance(self, out, dance, dance.machine:tick(now_ms), now_ms)
	for _, row in ipairs(out) do
		row.owner = dance.code
		rows[#rows + 1] = row
	end
end

--- Lets go of what a dance holds while a pair runs under it.
--- @param self table The engine.
--- @param dance table A dance that holds something.
--- @return table out The key-ups.
--- @return table frame What M.restore gives back.
function M.lift(self, dance)
	local out, frame = {}, { dance = dance, held = dance.held, lifted = { mods = {}, layer = false } }
	for index = #dance.held.mods, 1, -1 do E.release(self, out, dance.held.mods[index]) end
	if dance.held.layer then self.layer_depth = self.layer_depth - 1 end
	dance.held = frame.lifted
	return out, frame
end

--- Gives back what M.lift let go of, unless its key was released meanwhile.
--- @param self table The engine.
--- @param frame table What M.lift returned.
--- @return table out The key-downs.
function M.restore(self, frame)
	local out = {}
	if frame.dance.held ~= frame.lifted then return out end
	for _, code in ipairs(frame.held.mods) do E.press(self, out, code) end
	if frame.held.layer then self.layer_depth = self.layer_depth + 1 end
	frame.dance.held = frame.held
	return out
end

--- Forgets every dance under way; the engine lets go of its keys.
--- @param self table The engine.
function M.forget(self)
	for _, dance in pairs(self.dances or {}) do
		dance.machine:cancel()
		dance.held, dance.eager_down, dance.sources = nil, nil, {}
	end
	self.dance_active, self.dance_interrupted = nil, nil
end

return M
