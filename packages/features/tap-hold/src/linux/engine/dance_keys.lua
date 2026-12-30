--- tap_hold/engine/dance_keys.lua

--- ==============================================================================
--- MODULE: Tap-Dance Keys (Linux)
--- DESCRIPTION:
--- The keys of the tap-hold engine that have a tap dance: builds one shared
--- machine (tap_hold.engine.tap_dance) per such key and turns its decisions
--- into the engine's rows.
---
--- FEATURES & RATIONALE:
--- 1. The engine owns the state. Every function takes it first (`self`) and
---    presses, releases and types through its own helpers (`self.ops`, set by
---    engine.lua), so a key held by a dance and by a tap-hold is counted once.
--- 2. In front of the tap-hold: engine.lua asks M.takes, then M.key. A key
---    without a slot builds nothing here.
--- ==============================================================================

local TapDance = require("tap_hold.engine.tap_dance")
local TapDanceFields = require("tap_hold.engine.tap_dance_fields")

local M = {}

local DOWN, REPEAT = 1, 2





-- ======================================
-- ======================================
-- ======= 1/ Building the dances =======
-- ======================================
-- ======================================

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
local function dance_hold(ops, key_id, value)
	if value == "nav" then return { layer = value } end
	local all_modifiers = true
	for part in value:gmatch("[^+]+") do
		if not ops.MODIFIER_CODES[part] then all_modifiers = false end
	end
	if all_modifiers then return { mods = ops.modifier_codes(key_id, value, nil) } end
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
local function ordinary_hold(ops, code, entry)
	if entry and entry.layer then return { layer = entry.layer } end
	if entry and #entry.mods > 0 then return { mods = entry.mods } end
	if ops.MODIFIER_KEYS[ops.native(code)] then return { mods = { ops.native(code) } } end
	return nil
end

--- The actions a key entry gives to the counts of one kind of slot.
--- @param config table The key's fields.
--- @param names table count -> field name.
--- @return table count -> action
local function slot_actions(config, names)
	local out = {}
	for count, field in pairs(names) do
		if type(config[field]) == "string" and config[field] ~= "" then out[count] = config[field] end
	end
	return out
end

--- The key's own rules as one held as a modifier: pressed alone it taps up to
--- the lone window, and a brush is no tap (engine.lua, 6.).
--- @return integer lone_tap_ms, integer tap_min_ms
local function modifier_windows(self, entry, typing_key, hold)
	local as_modifier = not typing_key and hold ~= nil and hold.mods ~= nil
	return entry and entry.lone_modifier and self.lone_tap_max_ms or 0, as_modifier and self.tap_min_ms or 0
end

--- The key's dance, or nil when it has no slot.
--- @param self table The engine under construction, its tap-hold keys read.
--- @param names table See dance_field_names.
--- @param key_id string
--- @param config table The key's fields.
--- @param typing_key boolean Whether another key struck under it types its tap.
--- @param code integer The code the engine knows it by.
--- @param binding string What its actions run under.
--- @return table|nil dance
local function dance_of(self, names, key_id, config, typing_key, code, binding)
	local ops = self.ops
	local entry = self.by_code[code]
	local taps, holds, identities = slot_actions(config, names.taps), {}, {}
	for count, value in pairs(slot_actions(config, names.holds)) do holds[count] = dance_hold(ops, key_id, value) end
	holds[1] = ordinary_hold(ops, code, entry)
	for count, spec in pairs(holds) do identities[count] = hold_identity(spec) end
	taps[1] = type(config.tap_action) == "string" and config.tap_action or ""
	local lone_tap_ms, tap_min_ms = modifier_windows(self, entry, typing_key, holds[1])
	local shape = TapDance.shape({ taps = taps, holds = identities,
		term_ms = math.floor((tonumber(config.time_activation_seconds) or 0) * 1000 + 0.5),
		interrupt = typing_key and "tap" or "hold", max_count = names.max_count, at_once = names.at_once[key_id] == true,
		early = TapDanceFields.early_taps(names, taps, identities),
		lone_tap_ms = lone_tap_ms, tap_min_ms = tap_min_ms })
	if not TapDance.is_dance(shape) then return nil end
	return {
		code = code, id = key_id, binding = binding, shape = shape, machine = TapDance.new(shape), taps = taps, holds = holds,
		-- A modifier hold that takes the other key's press takes it at
		-- key-down too, whatever its count, as the key's ordinary hold does
		-- (engine.lua, 1.): a chord or a click under it never waits.
		eager = not typing_key,
		needs_up = ops.TAP_NEEDS_UP[key_id] or {},
		needs_up_at_release = entry and entry.tap_needs_up_at_release or {},
		held = nil,
		sources = {}, -- the keyboards holding the key: source -> generation
	}
end

--- One machine per key that has a tap-dance slot, by evdev code, or nil when
--- no key has one (the hot path then never looks further).
--- @param self table The engine under construction, its tap-hold keys read.
--- @param options table The engine's options.
--- @param roll_keys table Set of the typing keys.
--- @return table|nil dances
function M.build(self, options, roll_keys)
	local names = dance_field_names(options)
	if not names or type(options.keys) ~= "table" then return nil end
	local dances = nil
	local function add(key_id, code, config, binding, typing)
		if not code or type(config) ~= "table" or config.enabled == false then return end
		local dance = dance_of(self, names, key_id, config, roll_keys[key_id] == true, code, binding)
		if dance then
			dance.native_under_modifier = typing == true or self.ops.NATIVE_UNDER_MODIFIER[self.ops.native(code)] == true
			dances = dances or {}
			dances[code] = dance
		end
	end
	for key_id, config in pairs(options.keys) do add(key_id, self.ops.KEY_CODES[key_id], config, "tap_hold__" .. key_id) end
	for id, codes in pairs(self.keyboards or {}) do
		for key_id, own in pairs(options.keyboards[id].keys) do add(key_id, codes[own.evdev], own.config, own.binding, own.typing) end
	end
	return dances
end





-- ==================================
-- ==================================
-- ======= 2/ Running a dance =======
-- ==================================
-- ==================================

--- Runs one tap action of a dance key, as the key's release runs its tap. An
--- action the hook runs is a row of its own, in its place among the keys: an
--- action run after them would copy once the letter struck next had replaced
--- the selection.
local function run_dance_tap(self, out, dance, tap, now_ms)
	if tap == "none" then return end
	if tap ~= "" and tap ~= "one_shot_shift" and not self.ops.KEY_TAPS[tap]
		and self.tap_blocked and self.tap_blocked(tap) == true then tap = "" end
	if tap == "one_shot_shift" then
		self.ops.arm_one_shot(self, now_ms)
		return
	end
	local typed = tap == "" and self.ops.native(dance.code) or self.ops.KEY_TAPS[tap]
	if typed then tap = self.ops.type_key_tap(self, out, { id = dance.id }, typed, now_ms) end
	if tap ~= nil then out[#out + 1] = { tap = tap, binding = dance.binding } end
end

local function press_dance_hold(self, out, dance, spec)
	local held = { mods = {}, layer = false }
	for _, mod in ipairs(spec.mods or {}) do
		self.ops.press(self, out, mod)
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
	for index = #held.mods, 1, -1 do self.ops.release(self, out, held.mods[index]) end
	if held.layer then
		self.layer_depth = math.max(0, self.layer_depth - 1)
		self.ops.reset_repeat_off_layer(self)
	end
end

--- Lets go of a modifier taken at key-down whose press turned out a tap,
--- masked if alone it would open a menu.
local function release_eager_hold(self, out, dance)
	if not dance.eager_down then return end
	dance.eager_down = nil
	self.ops.mask_lone_release(self, out, { emitted = dance.held and dance.held.mods or {} })
	release_dance_hold(self, out, dance)
end

--- Runs the machine's decisions for one dance key, appending to `out`.
local function run_dance(self, out, dance, decisions, now_ms)
	for _, decision in ipairs(decisions) do
		if decision.kind == "tap" then
			release_eager_hold(self, out, dance)
			local slot, times = TapDance.tap_plan(dance.shape, decision.count)
			local tap = dance.taps[slot]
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
			if dance.machine.alone then self.ops.mask_lone_release(self, out, { emitted = dance.held and dance.held.mods or {} }) end
			release_dance_hold(self, out, dance)
		end
	end
	-- A click that came with the end of a dance says nothing of the next one.
	if not dance.machine:busy() and self.dance_active == dance then
		self.dance_active, self.dance_interrupted = nil, nil
	end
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
	for _, partner in ipairs(self.release_partners[self.ops.native(code)] or {}) do
		if self.physical_down[partner] then return self.partners_live() end
	end
	return false
end

--- The key goes down on the first keyboard that holds it.
local function dance_down(self, out, dance, now_ms)
	local machine, code = dance.machine, dance.code
	-- A tap-hold key held under it is used in a chord, as any key makes it.
	self.ops.cancel_taps(self, code)
	local blocked = M.under_partner(self, code)
	for _, needed_up in ipairs(dance.needs_up) do blocked = blocked or self.physical_down[needed_up] == true end
	self.physical_down[code] = true
	self.dance_active = dance
	-- A press heard before the late tick types the tap that waited first, or
	-- that tap would let go of the modifier this press takes.
	run_dance(self, out, dance, machine:down(now_ms), now_ms)
	local spec = dance.holds[machine.count]
	if dance.eager and machine.stage == "down" and spec and spec.mods then
		press_dance_hold(self, out, dance, spec)
		dance.eager_down = true
	end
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
		and not (dance.native_under_modifier and self.ops.modifier_held(self))
end

--- The active dance's due decisions, a click under it first.
--- @param rows table M:tick's rows, appended to, each with its owner.
function M.tick(self, rows, now_ms)
	local dance, interrupted = self.dance_active, self.dance_interrupted
	self.dance_interrupted = nil
	if not dance then return end
	local out = {}
	if interrupted then M.interrupt(self, out, now_ms) end
	run_dance(self, out, dance, dance.machine:tick(now_ms), now_ms)
	for _, row in ipairs(out) do
		row.owner = self.ops.native(dance.code)
		rows[#rows + 1] = row
	end
end





-- ==============================================
-- ==============================================
-- ======= 3/ Stopping and lending a hold =======
-- ==============================================
-- ==============================================

--- Forgets every dance: what they hold goes up with the engine's other keys.
function M.forget(self)
	for _, dance in pairs(self.dances or {}) do
		dance.machine:cancel()
		dance.held, dance.eager_down, dance.sources = nil, nil, {}
	end
	self.dance_active, self.dance_interrupted = nil, nil
end

--- Lets go of a dance key's hold while a pair runs its action.
--- @param code integer evdev code of the pair's first key.
--- @return table rows
--- @return table|nil frame For M.restore; nil when no dance holds the key.
function M.lift(self, code)
	local dance = self.dances and self.dances[code]
	if not dance or not dance.held then return {}, nil end
	local out, frame = {}, { dance = dance, held = dance.held, lifted = { mods = {}, layer = false } }
	for index = #dance.held.mods, 1, -1 do self.ops.release(self, out, dance.held.mods[index]) end
	if dance.held.layer then self.layer_depth = self.layer_depth - 1 end
	dance.held = frame.lifted
	return out, frame
end

--- Gives a lifted hold back, unless its key was released meanwhile.
--- @param frame table From M.lift.
--- @return table rows
function M.restore(self, frame)
	local out, dance = {}, frame.dance
	if dance.held ~= frame.lifted then return out end
	for _, code in ipairs(frame.held.mods) do self.ops.press(self, out, code) end
	if frame.held.layer then self.layer_depth = self.layer_depth + 1 end
	dance.held = frame.held
	return out
end

return M
