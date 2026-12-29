--- keyboard/engine/layers/nav_layer.lua

--- ==============================================================================
--- MODULE: Navigation Layer Rule (Karabiner)
--- DESCRIPTION:
--- Turns the navigation layer's bindings — the user's layers.toml, resolved for
--- macOS by the shared loader (_shared/layouts/engine/layers/layers.lua) — into the
--- Karabiner rule the generator deploys, in place of the hand-written
--- data/layer_keys.json it used to append verbatim. That file survives as
--- ../../data/legacy_layer_keys.json, the anchor that proves and removes the blocks
--- older releases wrote before rules carried a lease.
---
--- FEATURES & RATIONALE:
--- 1. The layer_active contract is unchanged: every manipulator fires only while
---    the layer variable is 1, whatever modifier is held, and the generator
---    scopes the variable to the lease like every other rule.
--- 2. Inputs and outputs both use the registry's ISO projection
---    (KEYBOARD_FORM): the ANSI virtual keyboard (the Automatic choice) passes
---    the ISO pair through unswapped, so an output reaches the keycode the
---    physical key itself produces (#99). The ISO product swaps the pair, so
---    outputs are renamed for it (layouts/engine/layout.lua product_key_name).
--- 3. F1-F12 reach the function keys in either top-row mode: sent plain while
---    macOS uses them as standard keys, with Fn added while it treats the row as
---    media keys (Karabiner's system.use_fkeys_as_standard_function_keys).
--- 4. Driver-native handlers ([call_handlers].macos in layer_actions.toml) and
---    the `none` action have Karabiner forms of their own. A repeat count is
---    the Karabiner variable nav_repeat_count, Windows' NumberOfRepetitions: a
---    repeat_count:<N> key sets it, a repeatable action has one variant per
---    count the layer sets that sends its last chord that many times, every
---    keystroke resets it to 1, and so does entering the layer (../runtime/generator.lua
---    prepend_nav_layer_sentinel).
--- 5. No binding, no rule: Karabiner refuses a rule without manipulators, and
---    an absent layers.toml means the keys behave natively.
--- 6. The wheel stays out of the Karabiner rule, which cannot take wheel input:
---    load() turns the wheel bindings into the strokes Hammerspoon posts while
---    the layer is held (wheel_slots, run by shortcuts/engine/actions/system.lua
---    bind_layer_wheel between the F20 and F19 sentinels).
--- 7. The layer comes with its key: importing the recommended key whose hold
---    enters the layer (the first-run wizard, the Tap-Holds « Restore
---    recommended values ») also creates layers.toml from Ergopti's recommended
---    layer when the folder has none (keymap.layer_preset); an existing file is
---    the user's and is never replaced.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Layout = require("layouts.engine.layout")
local Json = require("core.text.engine.json")
local TomlCodec = require("core.text.engine.toml_codec")
local Layers = require("layouts.engine.layers.layers")
local Writer = require("core.text.engine.toml_codec.writer")
local TableUtil = require("core.text.engine.table_util")

local LOG = "karabiner.nav_layer"

-- The layer a tap-hold key's hold_layer "nav" enters
-- (_shared/tap_hold/data/defaults.toml [tap_hold.hold_picker].layers).
M.NAV_LAYER_ID = "nav"

-- The tap-hold hold action (../../data/actions.json) that sets layer_active, the
-- one way a macOS key enters the layer.
M.HOLD_ACTION_ID = "layer"

local OS = "macos"





-- ============================
-- ============================
-- ======= 1/ Constants =======
-- ============================
-- ============================

-- The registry form the key codes are read for (physical_keys.json "forms").
-- The layer editor host reads the keys' legends in the same form.
local KEYBOARD_FORM = "iso"
M.KEYBOARD_FORM = KEYBOARD_FORM

-- The Karabiner variable the hold actions set while the layer is held.
local LAYER_ACTIVE_VAR_NAME = "layer_active"
local LAYER_ACTIVE_ON_VALUE = 1

-- The Karabiner variable holding the repeat count (lease-scoped like
-- layer_active, keyboard/adapters/karabiner/lease_contract.lua), and its resting value.
local REPEAT_COUNT_VAR_NAME = "nav_repeat_count"
local REPEAT_COUNT_RESET_VALUE = 1
M.REPEAT_COUNT_VAR_NAME = REPEAT_COUNT_VAR_NAME
M.REPEAT_COUNT_RESET_VALUE = REPEAT_COUNT_RESET_VALUE

-- Karabiner's mirror of "Use F1, F2, etc. keys as standard function keys".
local FKEYS_STANDARD_VAR_NAME = "system.use_fkeys_as_standard_function_keys"

-- Karabiner's modifier names for the layer vocabulary's modifiers.
local KARABINER_MODIFIERS = {
	ctrl = "control", alt = "option", shift = "shift", meta = "command", fn = "fn",
}

-- Karabiner's no-op key: the `none` action swallows the key it is bound to.
local NO_OP_KEY_CODE = "vk_none"

-- The fields of a Karabiner event object that name the key it is.
local EVENT_FIELDS = { "key_code", "consumer_key_code", "pointing_button" }

local RULE_DESCRIPTION = "Navigation layer — generated from layers.toml, active while layer_active == 1"

-- The registry kind of a wheel direction, and the keys a wheel stroke sends as
-- system-defined media events (hs.eventtap.event.newSystemKeyEvent), which a
-- plain key event cannot drive.
local WHEEL_KIND = "wheel"
local SYSTEM_KEYS = {
	AudioVolumeUp = "SOUND_UP", AudioVolumeDown = "SOUND_DOWN", AudioVolumeMute = "MUTE",
}

-- Hammerspoon's modifier names for the layer vocabulary's modifiers.
local HS_MODIFIERS = { ctrl = "ctrl", alt = "alt", shift = "shift", meta = "cmd", fn = "fn" }





-- ===================================
-- ===================================
-- ======= 2/ Karabiner events =======
-- ===================================
-- ===================================

--- The Karabiner event of one physical key on the app's board, as a fresh table.
--- @param code string A registry key code.
--- @param registry table Decoded physical_keys.json.
--- @return table event { key_code | consumer_key_code | pointing_button = name }
local function karabiner_event(code, registry)
	local entry = registry.keys[code]
	if type(entry) ~= "table" then error("nav_layer: " .. tostring(code) .. " is not in the physical-key registry", 3) end
	local source = entry.karabiner
	local override = type(entry["macos_" .. KEYBOARD_FORM]) == "table"
		and entry["macos_" .. KEYBOARD_FORM].karabiner
	if type(override) == "table" then source = override end
	-- core/text/engine/json.lua decodes a JSON null to a sentinel table, so check for a real field.
	if type(source) == "table" then
		for _, field in ipairs(EVENT_FIELDS) do
			if type(source[field]) == "string" then return { [field] = source[field] } end
		end
	end
	error("nav_layer: Karabiner cannot take or send " .. tostring(code), 3)
end

--- Whether a key is one of the function keys F1-F12.
local function is_function_key(code, registry)
	local entry = registry.keys[code]
	return type(entry) == "table" and entry.group == "function" and code:match("^F%d+$") ~= nil
end

--- The `to` events of a keystroke, with Fn added to every function key when asked.
--- @param chords table Resolved chords { mods, key }.
--- @param add_fn boolean Whether F1-F12 are sent with Fn.
--- @param product string Deployed virtual keyboard product, "ansi" or "iso".
--- @return table events
local function keystroke_events(chords, registry, add_fn, product)
	local events = {}
	for _, chord in ipairs(chords) do
		local event = karabiner_event(chord.key, registry)
		-- The virtual keyboard product renames the ISO pair it receives.
		if event.key_code ~= nil then event.key_code = Layout.product_key_name(event.key_code, product) end
		local mods, has_fn = {}, false
		for _, mod in ipairs(chord.mods) do
			local name = KARABINER_MODIFIERS[mod]
			if not name then error("nav_layer: Karabiner cannot send the " .. tostring(mod) .. " modifier", 3) end
			if mod == "fn" then has_fn = true end
			mods[#mods + 1] = name
		end
		if add_fn and not has_fn and is_function_key(chord.key, registry) then mods[#mods + 1] = KARABINER_MODIFIERS.fn end
		if #mods > 0 then event.modifiers = mods end
		events[#events + 1] = event
	end
	return events
end

--- Whether a keystroke sends a function key, and so needs a variant per top-row mode.
local function sends_function_key(chords, registry)
	for _, chord in ipairs(chords) do
		if is_function_key(chord.key, registry) then return true end
	end
	return false
end





-- =========================================
-- =========================================
-- ======= 3/ Driver-native handlers =======
-- =========================================
-- =========================================

-- [call_handlers].macos in _shared/layouts/data/layer_actions.toml; each fills the
-- manipulator's outputs.
local Brightness = require("shortcuts.engine.brightness_actions").load()
local CALL_HANDLERS = {
	brightness_up = function(manipulator)
		manipulator.to = { { consumer_key_code = Brightness.actions.brightness_up.karabiner_consumer } }
	end,
	brightness_down = function(manipulator)
		manipulator.to = { { consumer_key_code = Brightness.actions.brightness_down.karabiner_consumer } }
	end,
	-- Escape on a tap; Option+Shift while held, the Ergopti keylayout's symbol level.
	tap_escape_hold_option_shift = function(manipulator, registry)
		local shift = karabiner_event("ShiftLeft", registry)
		shift.modifiers = { karabiner_event("AltLeft", registry).key_code }
		manipulator.to_if_alone = { karabiner_event("Escape", registry) }
		manipulator.to = { shift }
	end,
}
M.CALL_HANDLERS = CALL_HANDLERS





-- =================================
-- =================================
-- ======= 4/ The layer rule =======
-- =================================
-- =================================

--- A manipulator firing on one key while the layer is held.
local function base_manipulator(code, registry, description, extra_condition)
	local from = karabiner_event(code, registry)
	from.modifiers = { optional = { "any" } }
	local conditions = { { type = "variable_if", name = LAYER_ACTIVE_VAR_NAME, value = LAYER_ACTIVE_ON_VALUE } }
	-- Copied: the generator rewrites runtime variable names in place.
	if extra_condition then
		local condition = {}
		for key, value in pairs(extra_condition) do condition[key] = value end
		conditions[#conditions + 1] = condition
	end
	return { type = "basic", description = description, conditions = conditions, from = from }
end

--- What a resolution is called in a manipulator's description.
local function resolution_label(resolution)
	if resolution.action then return resolution.action end
	if resolution.kind == "repeat_count" then return "repeat_count:" .. tostring(resolution.count) end
	local parts = {}
	for _, chord in ipairs(resolution.chords or {}) do
		local tokens = {}
		for _, mod in ipairs(chord.mods) do tokens[#tokens + 1] = mod end
		tokens[#tokens + 1] = chord.key
		parts[#parts + 1] = table.concat(tokens, "+")
	end
	return table.concat(parts, ", ")
end

--- The chords of a repeatable resolution sent `times` times: every chord
--- once, then the last one again until it has been sent `times` times.
local function counted_chords(chords, times)
	local out = {}
	for _, chord in ipairs(chords) do out[#out + 1] = chord end
	for _ = 2, times do out[#out + 1] = chords[#chords] end
	return out
end

--- The set_variable event that puts the repeat count back to rest.
local function repeat_reset_event()
	return { set_variable = { name = REPEAT_COUNT_VAR_NAME, value = REPEAT_COUNT_RESET_VALUE } }
end

--- The keystroke manipulators of one top-row variant: a counted one per count
--- the layer sets (first: Karabiner runs the first manipulator that matches),
--- then the plain one. With no count in the layer, the plain one alone, as
--- before repeat counts existed.
local function keystroke_variants(code, resolution, registry, product, label, add_fn, condition, counts)
	local manipulators = {}
	if resolution.repeatable then
		for _, times in ipairs(counts) do
			local counted = base_manipulator(code, registry, label .. " (×" .. times .. ")", condition)
			counted.conditions[#counted.conditions + 1] = { type = "variable_if", name = REPEAT_COUNT_VAR_NAME, value = times }
			counted.to = keystroke_events(counted_chords(resolution.chords, times), registry, add_fn, product)
			counted.to[#counted.to + 1] = repeat_reset_event()
			manipulators[#manipulators + 1] = counted
		end
	end
	local plain = base_manipulator(code, registry, label, condition)
	plain.to = keystroke_events(resolution.chords, registry, add_fn, product)
	if counts.any then plain.to[#plain.to + 1] = repeat_reset_event() end
	manipulators[#manipulators + 1] = plain
	return manipulators
end

--- The manipulators of one bound key.
--- @param counts table The counts above 1 the layer's repeat_count keys set,
---   ascending, with `any` true when the layer binds a repeat_count at all.
--- @return table manipulators
local function manipulators_for(code, resolution, registry, product, counts)
	local label = "Navigation layer: " .. code .. " — " .. resolution_label(resolution)
	if resolution.kind == "keystroke" then
		if not sends_function_key(resolution.chords, registry) then
			return keystroke_variants(code, resolution, registry, product, label, false, nil, counts)
		end
		local manipulators = keystroke_variants(code, resolution, registry, product,
			label .. " (Fn added: the top row is media keys)", true,
			{ type = "variable_unless", name = FKEYS_STANDARD_VAR_NAME, value = true }, counts)
		for _, standard in ipairs(keystroke_variants(code, resolution, registry, product,
			label .. " (the top row is standard function keys)", false,
			{ type = "variable_if", name = FKEYS_STANDARD_VAR_NAME, value = true }, counts)) do
			manipulators[#manipulators + 1] = standard
		end
		return manipulators
	end
	if resolution.kind == "repeat_count" then
		local manipulator = base_manipulator(code, registry, label)
		manipulator.to = { { set_variable = { name = REPEAT_COUNT_VAR_NAME, value = resolution.count } } }
		return { manipulator }
	end
	if resolution.kind == "none" then
		local manipulator = base_manipulator(code, registry, label)
		manipulator.to = { { key_code = NO_OP_KEY_CODE } }
		return { manipulator }
	end
	if resolution.kind == "call" then
		local handler = CALL_HANDLERS[resolution.handler]
		if not handler then error("nav_layer: no macOS handler implements call:" .. tostring(resolution.handler), 3) end
		local manipulator = base_manipulator(code, registry, label)
		handler(manipulator, registry)
		return { manipulator }
	end
	error("nav_layer: Karabiner has no " .. tostring(resolution.kind) .. " resolution", 3)
end

--- Whether a layer binds a repeat_count key, and so needs the count reset
--- when it is entered (../runtime/generator.lua prepend_nav_layer_sentinel).
--- @param bindings table|nil Key code -> resolution, resolved for macOS.
--- @return boolean
function M.binds_repeat_count(bindings)
	for _, resolution in pairs(bindings or {}) do
		if type(resolution) == "table" and resolution.kind == "repeat_count" then return true end
	end
	return false
end

--- Builds the Karabiner rule of the navigation layer.
--- @param bindings table Key code -> resolution, resolved for macOS.
--- @param registry table Decoded physical_keys.json.
--- @param product string Deployed virtual keyboard product, "ansi" or "iso": the outputs name the
---   ISO pair for it (inputs are the physical device's usages, whatever the product).
--- @return table|nil rule { description, manipulators }, nil when nothing is bound.
function M.build_rule(bindings, registry, product)
	if type(bindings) ~= "table" or type(registry) ~= "table" or type(registry.keys) ~= "table" then
		error("nav_layer.build_rule needs the bindings and the physical-key registry", 2)
	end
	if product ~= "ansi" and product ~= "iso" then
		error("nav_layer.build_rule needs the virtual keyboard product, ansi or iso, got " .. tostring(product), 2)
	end
	local codes = {}
	for code in pairs(bindings) do
		-- A wheel direction is Hammerspoon's to run (M.wheel_slots).
		local entry = registry.keys[code]
		if not (type(entry) == "table" and entry.kind == WHEEL_KIND) then codes[#codes + 1] = code end
	end
	if #codes == 0 then return nil end
	-- Sorted: Lua tables have no order, and a stable rule keeps the deployed
	-- karabiner.json identical from one regeneration to the next.
	table.sort(codes)
	-- The counts the layer's repeat_count keys set: a count of 1 is the resting
	-- value, which the plain manipulator already sends.
	local counts, seen = { any = false }, {}
	for _, code in ipairs(codes) do
		local resolution = bindings[code]
		if resolution.kind == "repeat_count" then
			counts.any = true
			if resolution.count > REPEAT_COUNT_RESET_VALUE and not seen[resolution.count] then
				seen[resolution.count] = true
				counts[#counts + 1] = resolution.count
			end
		end
	end
	table.sort(counts)
	local manipulators = {}
	for _, code in ipairs(codes) do
		for _, manipulator in ipairs(manipulators_for(code, bindings[code], registry, product, counts)) do
			manipulators[#manipulators + 1] = manipulator
		end
	end
	return { description = RULE_DESCRIPTION, manipulators = manipulators }
end





-- ===================================
-- ===================================
-- ======= 5/ The wheel slots ========
-- ===================================
-- ===================================

--- The strokes of one wheel binding: what Hammerspoon posts for a turn of the
--- wheel while the layer is held.
--- @param code string A registry wheel code.
--- @param resolution table Its macOS resolution.
--- @param registry table Decoded physical_keys.json.
--- @return table|nil strokes Array of { system = "SOUND_UP" } or
---   { mods = { "cmd", … }, keycode = n }; empty for `none`.
--- @return string|nil problem Why the binding cannot run on the wheel.
local function wheel_strokes(code, resolution, registry, form)
	if resolution.kind == "none" then return {} end
	if resolution.kind == "call" and Brightness.actions[resolution.handler] then
		return { { system = Brightness.actions[resolution.handler].macos_system } }
	end
	if resolution.kind ~= "keystroke" then
		return nil, "a " .. tostring(resolution.kind) .. " resolution is no stroke a wheel turn can send"
	end
	local strokes = {}
	for _, chord in ipairs(resolution.chords) do
		local system = SYSTEM_KEYS[chord.key]
		if system and #chord.mods == 0 then
			strokes[#strokes + 1] = { system = system }
		else
			local entry = registry.keys[chord.key]
			local override = type(entry) == "table" and entry["macos_" .. form]
			local keycode = type(override) == "table" and override.hs or (type(entry) == "table" and entry.hs)
			if type(keycode) ~= "number" then
				return nil, tostring(chord.key) .. " has no macOS keycode to send for " .. code
			end
			local mods = {}
			for _, mod in ipairs(chord.mods) do mods[#mods + 1] = HS_MODIFIERS[mod] end
			strokes[#strokes + 1] = { mods = mods, keycode = keycode }
		end
	end
	return strokes
end

--- The wheel bindings of a layer, by axis and direction.
--- @param bindings table Key code -> resolution, resolved for macOS.
--- @param registry table Decoded physical_keys.json.
--- @param form string|nil Captured active layout convention for Quartz output.
--- @return table slots { vertical = { [1] = slot, [-1] = slot }, horizontal = … },
---   a slot being { code, strokes }; a direction the layer leaves unbound, or
---   binds to what a wheel turn cannot send (logged), has none.
function M.wheel_slots(bindings, registry, form)
	if form ~= nil then
		assert(form == "ansi" or form == "iso", "wheel output requires the declared virtual keyboard convention")
	end
	local slots = { vertical = {}, horizontal = {} }
	for code, resolution in pairs(bindings) do
		local entry = registry.keys[code]
		if type(entry) == "table" and entry.kind == WHEEL_KIND then
			form = form or Layout.keyboard_form()
			local strokes, problem = wheel_strokes(code, resolution, registry, form)
			if strokes and slots[entry.axis] then
				slots[entry.axis][entry.direction] = { code = code, strokes = strokes }
			else
				Logger.warn(LOG, "The wheel binding %s is left out: %s.", code, tostring(problem))
			end
		end
	end
	return slots
end





-- ===============================
-- ===============================
-- ======= 6/ Loading ============
-- ===============================
-- ===============================

--- Reads the user's layer file: only genuine absence is nil; failed read or
--- close acknowledgement must not lend its bytes to the navigation loader.
local function read_user_file(path)
	local content, status, detail = Writer.read_classified(path)
	if status == "ok" and type(content) == "string" then return content end
	if status == "absent" and content == nil then return nil end
	error("nav_layer: cannot read " .. path .. ": " .. tostring(detail or "source read was not acknowledged"), 0)
end

--- Shipped context has no optional-file contract: even genuine absence is fatal.
local function read_shipped(path)
	local content = read_user_file(path)
	if content == nil then error("nav_layer: cannot read " .. path .. ": source is absent", 0) end
	return content
end

--- Says where a loader error sits: layer.section.key, or the file as a whole.
local function error_where(err)
	local parts = {}
	for _, field in ipairs({ "layer", "section", "key" }) do
		if err[field] ~= nil then parts[#parts + 1] = tostring(err[field]) end
	end
	return #parts > 0 and table.concat(parts, ".") or "the whole file"
end

--- Loads the navigation layer's bindings from the user's layers.toml.
--- @param opts table|nil { shared_root, config_dir }; each defaults to the driver's own.
--- @return table layer { bindings = key code -> resolution for macOS, registry =
---   physical_keys.json, wheel = M.wheel_slots of the bindings, written = key
---   code -> the value the file binds it to }
function M.load(opts)
	opts = opts or {}
	local shared_root = opts.shared_root or require("core.fs.engine.paths").shared_root()
	local config_dir = opts.config_dir or require("settings.engine.paths").get_config_dir()
	if type(shared_root) ~= "string" then error("nav_layer: the _shared tree is unreachable", 2) end
	if type(config_dir) ~= "string" then error("nav_layer: the configuration folder is unknown", 2) end
	-- The shipped registry and vocabulary first: a broken copy raises before this
	-- load has started, and the regeneration logs that failure.
	local ctx = Layers.load_context({
		shared_root = shared_root,
		json_decode = Json.decode,
		toml_decode = TomlCodec.decode,
		read_file = read_shipped,
	})
	Logger.start(LOG, "Loading the navigation layer from '%s'…", config_dir)
	local result = Layers.load_user_file({
		config_dir  = config_dir,
		os          = OS,
		ctx         = ctx,
		toml_decode = TomlCodec.decode,
		read_file = read_user_file,
	})
	for _, err in ipairs(result.errors) do
		Logger.warn(LOG, "%s: %s (%s) — %s.", result.path, tostring(err.code), error_where(err), tostring(err.detail))
	end
	-- A file rejected as a whole is this load's failure: the error closes the
	-- START, and no SUCCESS may follow it for a layer that binds nothing.
	if not result.ok and next(result.layers) == nil then
		Logger.error(LOG, "'%s' could not be used as a whole: the navigation layer binds no key.", result.path)
		return { bindings = {}, registry = ctx.registry, wheel = M.wheel_slots({}, ctx.registry), written = {} }
	end
	for layer_id in pairs(result.layers) do
		if layer_id ~= M.NAV_LAYER_ID then
			Logger.warn(LOG, "Layer '%s' in '%s' has no hold key to activate it on macOS; only '%s' does.",
				layer_id, result.path, M.NAV_LAYER_ID)
		end
	end
	local bindings = result.layers[M.NAV_LAYER_ID] or {}
	local count = TableUtil.count(bindings)
	local wheel = M.wheel_slots(bindings, ctx.registry)
	Logger.success(LOG, "Navigation layer loaded: %d key(s) bound.", count)
	return { bindings = bindings, registry = ctx.registry, wheel = wheel,
		written = result.written[M.NAV_LAYER_ID] or {} }
end





-- ===========================================
-- ===========================================
-- ======= 7/ Recommended layer import =======
-- ===========================================
-- ===========================================

--- Whether the shipped recommendation of one of the keys holds the layer.
--- @param key_ids table Key ids of tap_hold_keys.json.
--- @param presets table Key id -> { tap, hold } (platform.remap.defaults tap_hold).
--- @return boolean enters
function M.recommendation_enters_layer(key_ids, presets)
	if type(key_ids) ~= "table" or type(presets) ~= "table" then
		error("nav_layer.recommendation_enters_layer needs the key ids and the presets", 2)
	end
	for _, key_id in ipairs(key_ids) do
		local preset = presets[key_id]
		if type(preset) == "table" and preset[2] == M.HOLD_ACTION_ID then return true end
	end
	return false
end

--- Creates the user's layers.toml from Ergopti's recommended layer when the
--- configuration folder has none; an existing file is kept as it is.
--- @param opts table|nil { shared_root, config_dir, file_adapter }; each defaults to the driver's own.
--- @return table|nil import What keymap.layer_preset.import_if_absent() returned.
--- @return string|nil err Why the absent file could not be created.
--- @return table|nil failed Private refused-import cleanup record.
function M.import_recommended(opts)
	opts = opts or {}
	local shared_root = opts.shared_root or require("core.fs.engine.paths").shared_root()
	local config_dir = opts.config_dir or require("settings.engine.paths").get_config_dir()
	local LayerPreset = require("layouts.engine.layers.preset")
	Logger.start(LOG, "Importing the recommended navigation layer into '%s' when it has none…", tostring(config_dir))
	local ok, import, err, failed = pcall(LayerPreset.import_if_absent, {
		shared_root  = shared_root,
		config_dir   = config_dir,
		toml_decode  = require("core.text.engine.toml_codec").decode,
		file_adapter = opts.file_adapter or require("core.fs.adapters.file_system"),
	})
	if not ok then import, err = nil, tostring(import) end
	if not import then
		Logger.error(LOG, "The recommended navigation layer was not imported: %s.", tostring(err))
		return nil, err, failed
	end
	if import.status == LayerPreset.IMPORTED then
		Logger.success(LOG, "Recommended navigation layer imported into '%s'.", import.path)
	else
		Logger.success(LOG, "'%s' is kept as the user's own layer%s.", import.path,
			import.detail and (" (" .. import.detail .. ")") or "")
	end
	return import
end

--- Removes a layers.toml import_recommended() created, while it holds the preset's bytes.
--- @param import table|nil What import_recommended() returned.
--- @param file_adapter table|nil The adapter it wrote through; the driver's own by default.
--- @return boolean undone
function M.undo_import(import, file_adapter)
	local undone, err = require("layouts.engine.layers.preset").undo(import, file_adapter or require("core.fs.adapters.file_system"))
	if undone ~= true then
		Logger.error(LOG, "The navigation layer '%s' could not be removed again: %s.",
			tostring(import and import.path), tostring(err))
	end
	return undone == true
end

--- Tells the owner of the layer's wheel bindings, which Hammerspoon runs
--- rather than Karabiner, to read a layers.toml that was just created.
--- @param label string For the logs.
function M.reconcile_wheel(label)
	local reconciled, committed = pcall(function()
		return require("shortcuts.engine.layer_wheel").reconcile()
	end)
	if not reconciled or committed ~= true then
		Logger.warn(LOG, "%s: the scroll wheel takes the layer's wheel bindings at the next save or resume (%s).",
			tostring(label), tostring(reconciled and "its owner refused them" or committed))
	end
end

-- A refused publication or undo can retain the exact writer capability. Keep
-- it until cleanup settles before allowing another hold mutation to proceed.
local pending_hold_cleanups = {}
local hold_cleanup_running = false

local function settle_hold_cleanup()
	if #pending_hold_cleanups == 0 then return true end
	if hold_cleanup_running then return false end
	hold_cleanup_running = true
	while #pending_hold_cleanups > 0 do
		local record = pending_hold_cleanups[1]
		local called, settled = pcall(M.undo_import, record)
		if not called or settled ~= true then
			hold_cleanup_running = false
			Logger.error(LOG, "Navigation layer cleanup remains pending; hold change refused.")
			return false
		end
		table.remove(pending_hold_cleanups, 1)
	end
	hold_cleanup_running = false
	return true
end

--- Retains the exact cleanup owner until its undo succeeds.
function M.undo_owned(record)
	if record ~= nil then pending_hold_cleanups[#pending_hold_cleanups + 1] = record end
	return settle_hold_cleanup()
end

--- Imports a wizard layer while retaining failed publication cleanup.
function M.import_owned(opts)
	if not settle_hold_cleanup() then return nil, "navigation layer cleanup remains pending" end
	local imported, err, failed = M.import_recommended(opts)
	if not imported and failed then M.undo_owned(failed) end
	return imported, err
end

--- Runs a hold setter with the layer its action enters. A hold on the
--- navigation layer creates the folder's layers.toml from the app's
--- recommended layer when there is none, before the setter saves: a key set
--- to hold the layer in a folder without that file entered a layer that binds
--- no key. An existing file is the user's and stays; a setter that does not
--- save takes the created file back.
--- @param label string For the logs.
--- @param action_id string The hold action being set.
--- @param commit function Saves the hold; returns true once it is committed.
--- @return boolean committed
function M.commit_hold(label, action_id, commit)
	if not settle_hold_cleanup() then return false end
	local layer = nil
	if action_id == M.HOLD_ACTION_ID then
		local import, layer_err, failed = M.import_recommended()
		if not import then
			if failed then
				M.undo_owned(failed)
			end
			Logger.error(LOG, "%s refused: the recommended navigation layer cannot be imported (%s).",
				tostring(label), tostring(layer_err))
			return false
		end
		layer = import
	end
	local committed = commit()
	if committed ~= true then
		if layer then
			M.undo_owned(layer)
		end
		return committed
	end
	if layer and layer.status == require("layouts.engine.layers.preset").IMPORTED then
		M.reconcile_wheel(label)
	end
	return committed
end

return M
