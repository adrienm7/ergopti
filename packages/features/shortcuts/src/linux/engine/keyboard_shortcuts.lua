--- shortcuts/engine/keyboard_shortcuts.lua

--- ==============================================================================
--- MODULE: Configurable Keyboard Shortcuts (Linux)
--- DESCRIPTION:
--- The user's own modifier chords, bound to the same action catalogue the
--- gestures use. A slot is a modifier prefix plus a key — `primary_shift_p` — and
--- the user assigns an action to it from the tray menu.
---
--- WHY THIS DRIVER HAD NONE:
--- `keyboard_slots` is a manifest row restricted to Windows and macOS, and the
--- reason written beside it was accurate: this driver had no chord capture and
--- nowhere to store an assignment. The hook reported every modified keystroke as
--- the bare string "shortcut" — enough to tell the engine the caret had moved,
--- and not enough to say WHICH shortcut, so there was nothing to match and
--- nothing to record. `keystats.record_shortcut` existed and had no caller for
--- the same reason.
---
--- FEATURES & RATIONALE:
--- 1. The key space is the shared catalogue. `common/shortcuts/data/actions/
---    modifier_chords.json` already lists the forty keys the gesture actions and
---    the Windows driver use; a private list here would be a fourth answer to
---    "which keys exist".
--- 2. The ACTION space is the gestures manager's. One catalogue, one executor,
---    one set of labels — a shortcut that ran a second implementation of
---    "select the word" would drift from the gesture that runs the first.
--- 3. Neutral defaults leave desktop chords untouched. Explicit restoration
---    projects the manifest recommendations, including Ctrl+G for ChatGPT and
---    Super+Space for an AI prediction, into the same assignment map as edits.
--- 4. Matching happens here, not in the kernel. There is no userland API on Linux
---    to reserve a chord — the daemon already sees every key, so it decides.
---    Under the grab (the default) a bound chord is claimed in the keyboard
---    hook's consumption callback (consume) and never reaches the focused
---    application. Without the grab only dispatch runs, after the key was
---    forwarded, so the chord ALSO reaches the application there.
--- ==============================================================================

local M = {}
local TableUtil = require("core.text.engine.table_util")

local Logger = require("core.logger.engine.shim")
local ShortcutCatalogue = require("shortcuts.engine.catalogue")
local ConfigOutdated = require("settings.engine.migration.outdated")
local SlotRoles = require("shortcuts.engine.slot_roles")
local Paths = require("core.fs.engine.paths")
local AiActions = require("shortcuts.engine.ai_actions")
local Manifest = require("menu.engine.manifest_reader")
local Assignment = require("shortcuts.engine.assignment")
local Codec = require("core.text.engine.toml_codec")
local Writer = require("core.text.engine.toml_codec.writer")
local StarSlot = require("shortcuts.engine.star_slot_core")
-- The ★ key's ordinary slot on this driver: Super+★ (meta_star).
local STAR = StarSlot.slot("linux")
local KeyboardPublication = require("settings.engine.publication.keyboard_publication")
local KeyboardComposition = KeyboardPublication.compose
local KeyboardOwnerCurrent = KeyboardPublication.owner_is_current
local KeyboardFacadeCurrent = KeyboardPublication.facade_current
local KEYBOARD_FACADE = { module = KeyboardPublication, compose = KeyboardComposition, owner_is_current = KeyboardOwnerCurrent }
local PhysicalSlots = require("shortcuts.engine.physical_slots")
local PhysicalSlotConstructor = PhysicalSlots.new
local PhysicalAvailability = require("shortcuts.engine.physical_availability")
local ConfigKeys = require("settings._generated.keys")
local KeyNames = require("platform.input.keycodes.key_names")

local LOG = "shortcuts.engine.keyboard_shortcuts"

-- The modifier prefixes a slot id can start with, longest first.
--
-- They come from the role-named families of the shared table
-- (shortcuts.slot_roles): "primary_g" is Ctrl+G, "meta_space" Super+Space.
-- Ordered, and iterated with ipairs: "primary_shift_x" also starts with
-- "primary_", so a shorter prefix reached first would resolve the wrong chord.
--
-- No `cmd`: there is no command key on a PC keyboard. `meta` is what the key
-- between Ctrl and Alt is called here, and calling it cmd would put a label on
-- screen that names a key the user does not have.
local SLOT_MODS = {}
for _, family in ipairs(SlotRoles.families("linux")) do
	local mods = {}
	for index, native in ipairs(family.native) do mods[index] = native == "super" and "meta" or native end
	SLOT_MODS[#SLOT_MODS + 1] = { family.prefix, mods }
end
table.sort(SLOT_MODS, function(a, b) return #a[1] > #b[1] end)

-- What each modifier is drawn as in a menu label. Words rather than symbols:
-- Linux desktops have no single convention for modifier glyphs, and a symbol
-- the user's other applications do not use is a puzzle rather than a shorthand.
local MOD_LABELS = {
	ctrl = "Ctrl",
	shift = "Maj",
	alt = "Alt",
	meta = "Super",
}

--- The text a menu row uses for one modifier or named key, in the active
--- language: the shared key name table's (`meta` reads Super, as the desktops
--- name that key). MOD_LABELS above is the chord's recorded identity
--- (chord_name), not a label.
--- @param name string "ctrl", "shift", "alt", "meta", "space"…
--- @return string
local function key_name(name)
	return KeyNames.label(name, "linux", require("core.i18n.engine.i18n").get)
end

-- The slot suffix of a key the hook reports by the character it types.
local SUFFIX_OF_IDENTITY = {
	[" "] = "space",
	["."] = "period",
	[","] = "comma",
	["\r"] = "enter",
}

-- Suffixes that spell a sign rather than a letter; a named key (Space, Enter)
-- reads as the key name table names it.
local SIGN_KEYS = {
	period = ".",
	comma = ",",
}

-- The groups the menu offers, in display order: the catalogue prefixes. The
-- ★ key's slot (meta_star) is a row of the Super group.
M.SLOT_GROUPS = {
	{ prefix = "primary_", group_key = "menu.shortcuts.ctrl_group", add_key = "menu.shortcuts.ctrl_add" },
	{ prefix = "primary_shift_", group_key = "menu.shortcuts.ctrl_shift_group", add_key = "menu.shortcuts.ctrl_shift_add" },
	{ prefix = "alt_", group_key = "menu.shortcuts.alt_group", add_key = "menu.shortcuts.alt_add" },
	{ prefix = "meta_", group_key = "menu.shortcuts.super_group", add_key = "menu.shortcuts.super_add" },
}

--- The heading of one group's submenu: a modifier group's template filled with its modifiers by the shared key name
--- table (« Raccourcis Ctrl + Maj »), never the template's own spelling.
--- @param group table An entry of M.SLOT_GROUPS.
--- @return string
function M.get_group_label(group)
	local translate = require("core.i18n.engine.i18n").get
	local modifiers = KeyNames.modifiers_label(SlotRoles.family_modifiers("linux", group.prefix), "linux", translate)
	return KeyNames.fill(group.group_key, modifiers, translate)
end

-- The manifest section whose entries are this driver's shipped slot bindings
-- (Super+Space generates an AI prediction).
-- {tools.test}/test-keyboard-slot-recommended-bindings.cjs pins what it holds.
local KEYBOARD_SECTION = ConfigKeys.KEY.SHORTCUTS_KEYBOARD

-- The shared key catalogue.
local CATALOGUE_REL_PATH = "shortcuts/data/actions/modifier_chords.json"

-- Decoded once. `false` after a failed read, so a missing catalogue is reported
-- once rather than on every menu rebuild.
local _catalogue = nil
local _binding_publication = nil
local _physical_slots = nil
local _physical_binding_publication = nil

-- slot_id → action_id, for the slots the user has assigned.
local _assignments = {}

-- Whether the assignments have been read back from config.toml.
local _loaded = false
-- The load owner, built below read_assignments(): consume() runs on the key
-- path, so a failed read is kept and retried off it (config_load).
local _loader
local _configuration_owner = nil
local _dispatch_generation = 0
local _explicit_assignments = {}

--- Exclusively owns mutations and cancels previously queued actions.
--- @param owner table Exact token retained through runtime compensation.
--- @return boolean acquired
function M.acquire_configuration(owner)
	if type(owner) ~= "table" or _configuration_owner ~= nil then return false end
	_configuration_owner = owner
	_dispatch_generation = _dispatch_generation + 1
	return true
end

--- Releases the same owner without reviving its canceled callbacks.
--- @param owner table Exact acquisition token.
--- @return boolean released
function M.release_configuration(owner)
	if type(owner) ~= "table" or _configuration_owner ~= owner then return false end
	_configuration_owner = nil
	return true
end





-- =========================================
-- =========================================
-- ======= 1/ The key catalogue ============
-- =========================================
-- =========================================

--- The ordered key entries from the shared catalogue.
--- @return table|nil
local function catalogue_keys()
	if _catalogue == false then return nil end
	if _catalogue ~= nil then return _catalogue end

	local path = Paths.shared(CATALOGUE_REL_PATH)
	if not path then
		_catalogue = false
		Logger.error(LOG, "Cannot locate the shared tree — no key catalogue, so no slots are offered.")
		return nil
	end
	local body, status = require("core.text.engine.toml_codec.writer").read_classified(path)
	if status ~= "ok" then
		_catalogue = false
		Logger.error(LOG, "The key catalogue at '%s' was not completely read and closed — no slots are offered.", path)
		return nil
	end

	local ok_json, Json = pcall(require, "core.text.engine.json")
	if not ok_json then
		_catalogue = false
		Logger.error(LOG, "No JSON decoder — the key catalogue cannot be read.")
		return nil
	end
	local ok, parsed = pcall(Json.decode, body)
	if not ok or type(parsed) ~= "table" or type(parsed.keys) ~= "table" then
		_catalogue = false
		Logger.error(LOG, "The key catalogue at '%s' is malformed — no slots are offered.", path)
		return nil
	end
	_catalogue = parsed.keys
	local admitted, publication = pcall(KeyboardPublication.publish, _catalogue, SLOT_MODS, STAR.id)
	if admitted then
		_binding_publication = publication
	else
		Logger.error(LOG, "The complete keyboard source cannot publish its binding catalogue.")
	end
	Logger.debug(LOG, "Key catalogue loaded (%d key(s)).", #_catalogue)
	return _catalogue
end




-- =========================================
-- =========================================
-- ======= 2/ Slots ========================
-- =========================================
-- =========================================

--- Reads one immutable shared physical-key registry snapshot.
--- @return table owner Shared physical-slot policy.
local function physical_slots()
	if _physical_slots then return _physical_slots end
	assert(rawequal(rawget(package.loaded, "shortcuts.engine.physical_slots"), PhysicalSlots)
		and getmetatable(PhysicalSlots) == nil and rawequal(rawget(PhysicalSlots, "new"), PhysicalSlotConstructor),
		"physical-key constructor ownership changed")
	local path = assert(Paths.shared("layouts/data/keycodes/physical_keys.json"), "physical-key registry path unavailable")
	local raw, status = require("core.text.engine.toml_codec.writer").read_classified(path)
	assert(status == "ok" and type(raw) == "string", "physical-key registry was not completely read and closed")
	_physical_slots, _physical_binding_publication = PhysicalSlotConstructor(require("core.text.engine.json").decode(raw))
	return _physical_slots
end

--- Resolves a configured user physical slot without logical key fallback.
--- @param slot string Canonical physical configuration key.
--- @return table|nil descriptor Shared registry key and modifiers.
function M.physical_slot_descriptor(slot)
	if not PhysicalSlots.is_namespace(slot) then return nil end
	return physical_slots().parse(slot)
end

--- Names an actual evdev press through canonical registry metadata.
--- @param detail table Physical hook detail carrying evdev code and held modifiers.
--- @return string|nil slot Canonical physical configuration key.
function M.physical_slot(detail)
	if type(detail) ~= "table" or detail.physical ~= true or type(detail.mods) ~= "table" then return nil end
	local held = detail.mods
	if held.altgr or held.fn then return nil end
	for _, name in ipairs({ "ctrl", "alt", "shift", "meta" }) do
		if held[name] ~= nil and type(held[name]) ~= "boolean" then return nil end
	end
	local code = physical_slots().code_for(detail.code, "evdev")
	if not code then return nil end
	return physical_slots().match({ physical = true, code = code,
		mods = { ctrl = held.ctrl == true, alt = held.alt == true,
			shift = held.shift == true, super = held.meta == true } })
end

--- Names the key of an evdev code, for the keyboard map window.
--- @param evdev integer
--- @return string|nil code Its W3C code; nil for a modifier or an unlisted key.
function M.physical_code(evdev)
	return physical_slots().code_for(evdev, "evdev")
end

--- Splits a slot id into its modifier list and its key suffix.
--- @param slot_id string
--- @return table|nil mods, string|nil suffix
local function split_slot(slot_id)
	if type(slot_id) ~= "string" then return nil, nil end
	for _, entry in ipairs(SLOT_MODS) do
		local prefix, mods = entry[1], entry[2]
		if slot_id:sub(1, #prefix) == prefix then
			return mods, slot_id:sub(#prefix + 1)
		end
	end
	return nil, nil
end

--- The label a menu row shows for a slot, e.g. "Ctrl + Maj + P", the way the
--- Windows menu names it.
--- @param slot_id string
--- @return string
function M.get_slot_label(slot_id, reason)
	if slot_id == STAR.id then
		-- The real ★: the slot follows the key typing it, not the magic key.
		local label = key_name("meta") .. " + " .. StarSlot.MARKER
		if reason then label = label .. " (" .. require("core.i18n.engine.i18n").get("menu.shortcuts.keyboard.star_slot_reason." .. reason) .. ")" end
		return label
	end
	local physical = M.physical_slot_descriptor(slot_id)
	if physical then
		local parts = {}
		for _, name in ipairs(PhysicalSlots.modifiers()) do
			if physical.mods[name] then parts[#parts + 1] = key_name(name) end
		end
		parts[#parts + 1] = KeyNames.physical_label(physical.code, "linux", require("core.i18n.engine.i18n").get)
		return table.concat(parts, " + ")
	end
	local mods, suffix = split_slot(slot_id)
	if not mods then return tostring(slot_id) end
	local parts = {}
	for _, mod in ipairs(mods) do parts[#parts + 1] = key_name(mod) end
	local key_label = SIGN_KEYS[suffix]
	if not key_label and KeyNames.canonical(suffix) then key_label = key_name(suffix) end
	if not key_label then
		for _, entry in ipairs(catalogue_keys() or {}) do
			if entry.id == suffix then key_label = entry.label end
		end
	end
	parts[#parts + 1] = key_label or (suffix:sub(1, 1):upper() .. suffix:sub(2))
	return table.concat(parts, " + ")
end

--- The modifier set a chord must hold EXACTLY for a slot to match.
---
--- Exactly, not at least: Ctrl+Shift+P is not Ctrl+P with something extra held.
--- Matching a subset would make the first binding the user creates swallow every
--- longer chord that starts the same way.
--- @param slot_id string
--- @return table|nil { ctrl?, shift?, alt?, meta? }
local function required_modifiers(slot_id)
	local mods = split_slot(slot_id)
	if not mods then return nil end
	local set = {}
	for _, mod in ipairs(mods) do set[mod] = true end
	return set
end

--- Whether the modifier prefix and key suffix both belong to the catalogue.
--- @param slot_id string Candidate slot identity.
--- @return boolean owned
local function owns_slot(slot_id)
	if PhysicalSlots.is_namespace(slot_id) then return physical_slots().owns(slot_id) end
	if slot_id == STAR.id then return true end
	local mods, suffix = split_slot(slot_id)
	if not mods then return false end
	for _, entry in ipairs(catalogue_keys() or {}) do
		if entry.id == suffix then return true end
	end
	return false
end




-- =========================================
-- =========================================
-- ======= 3/ Assignments ==================
-- =========================================
-- =========================================

--- The gestures manager, whose catalogue decides which action ids a slot may
--- hold. Required lazily: the daemon loads it after this module.
--- @return table|nil The manager, or nil (logged) when its catalogue is unavailable.
local function action_catalogue() return ShortcutCatalogue.action_catalogue(Logger, LOG) end

--- The shipped bindings: every manifest shortcuts.keyboard entry for Linux.
--- @return table slot_id → action_id
local function manifest_defaults()
	return Assignment.manifest_defaults(Manifest.features())
end

--- Visits canonical assignments whose chord belongs to this owner. A
--- [shortcuts] or keyboard value of another shape is outdated configuration:
--- reported once and walked as empty, so the cleanup offers it.
--- @param decoded table Decoded configuration.
--- @param consume function Consumer receiving slot and stored value.
local function walk_assignments(decoded, consume, written)
	Assignment.walk(decoded, consume, owns_slot, written, Logger)
end

--- Whether a stored assignment still names something this build runs. An
--- action retired by an update is outdated configuration: ignored, warned
--- about once and offered by the config cleanup, never an error or a refusal.
--- @param slot string Keyboard slot id.
--- @param action any Stored value.
--- @param catalogue table Action catalogue owner.
--- @return boolean known
local function stored_assignment_known(slot, action, catalogue)
	if action == "none" or (type(action) == "string" and catalogue.is_assignable(action)) then return true end
	ConfigOutdated.report({ "shortcuts", "keyboard", slot },
		"action '" .. tostring(action) .. "' no longer exists", Logger)
	return false
end

--- Marks the same recognized entries that the runtime reader consumes. A slot
--- whose action no longer exists is left unmarked, so the cleanup offers it.
--- @param decoded table Decoded configuration.
--- @param mark function Segment-based ownership collector.
function M.mark_config_reads(decoded, mark)
	local catalogue = action_catalogue()
	walk_assignments(decoded, function(slot, action)
		-- Without a catalogue nothing can be proved outdated: keep every slot.
		if not catalogue or stored_assignment_known(slot, action, catalogue) then
			mark("shortcuts", "keyboard", slot)
		end
	end)
end

--- Reads the manifest defaults, then every stored assignment over them: a
--- stored "none" clears a default the user removed.
local function read_assignments()
	local path = require("settings.engine.paths").config("config.toml")
	local content, status, detail = Writer.read_classified(path)
	if status ~= "ok" and status ~= "absent" then
		error("keyboard_shortcuts: cannot read configuration: " .. tostring(detail))
	end
	local decoded = {}
	if status == "ok" then
		local ok, parsed = pcall(Codec.decode, content)
		if not ok or type(parsed) ~= "table" then
			error("keyboard_shortcuts: malformed configuration: " .. tostring(parsed))
		end
		decoded = parsed
	end
	-- The check set_action applies, applied to what was stored: an id the
	-- catalogue does not offer (hand-edited, or retired by an update) would bind
	-- the chord to a no-op. Windows drops it at load the same way.
	local Gestures = assert(action_catalogue(), "the action catalogue went away during the load")
	local loaded = {}
	local explicit = {}
	for slot, action in pairs(manifest_defaults()) do
		if action ~= "none" then
			if Gestures.is_assignable(action) then
				loaded[slot] = action
			else
				Logger.error(LOG, "Manifest default '%s' for %s is not in the catalogue — left unbound.",
					action, slot)
			end
		end
	end
	walk_assignments(decoded, function(slot, action)
		if stored_assignment_known(slot, action, Gestures) and action ~= "none" then
			loaded[slot] = action
			explicit[slot] = action
		else
			loaded[slot] = nil
			explicit[slot] = "none"
		end
	end)
	_assignments = loaded
	_explicit_assignments = explicit
	_loaded = true
	Logger.info(LOG, "Keyboard shortcut assignments loaded (%d bound).", TableUtil.count(_assignments))
end

_loader = require("shortcuts.engine.config_load").new({
	log = LOG, label = "Keyboard shortcuts", read = read_assignments,
	loaded = function() return _loaded end,
	-- A catalogue not built yet is no failure of the file: checked first, with
	-- no read, and never cached.
	precheck = function()
		if not action_catalogue() then
			error("Keyboard shortcut assignments not loaded: no catalogue to check them against.")
		end
	end,
})

--- Loads the assignments once. A failed read raises on every call without
--- reading; the daemon's tick retries it off the key path.
local function load_assignments()
	_loader.load()
end

--- Reads config.toml again after a failed load, when due and while the keyboard
--- is quiet (shortcuts/engine/config_load.lua). Called from the daemon's tick.
--- @param now_ms number|nil Monotonic instant (the clock's own by default).
--- @return boolean recovered
function M.retry_failed_load(now_ms)
	return _loader.retry(now_ms)
end

--- Every assignment the user has made.
--- @return table slot_id → action_id
function M.get_assignments()
	load_assignments()
	local copy = {}
	for slot, action in pairs(_assignments) do copy[slot] = action end
	return copy
end

--- Loads the assignments on the loop's first idle turn, after the ready
--- announcement. The first key used to load them (a config read and a TOML
--- decode, about 8 ms in a measured X11 session) inside its own dispatch; they
--- load once per process either way.
function M.load_ahead()
	local loaded, failure = pcall(load_assignments)
	if not loaded then
		Logger.error(LOG, "Shortcut assignments could not be loaded before the first key: %s.", tostring(failure))
	end
end

--- Lists exact configured physical entries, including explicit native reservations.
--- @return table entries Sorted detached records { id, label, action }.
function M.physical_assignments()
	load_assignments()
	return Assignment.physical_rows(_explicit_assignments, M.get_slot_label)
end

--- The action bound to a slot, or "none".
--- @param slot_id string
--- @return string
function M.get_action(slot_id)
	load_assignments()
	return _assignments[slot_id] or "none"
end

--- Binds a slot to an action, or clears it with "none".
--- @param slot_id string
--- @param action_id string
--- @return boolean Whether the assignment was stored.
function M.set_action(slot_id, action_id)
	if _configuration_owner ~= nil then return false end
	if not owns_slot(slot_id) then
		Logger.error(LOG, "set_action(): '%s' is not a slot this driver knows — nothing bound.",
			tostring(slot_id))
		return false
	end
	load_assignments()

	local path = require("settings.engine.paths").config("config.toml")

	if type(action_id) ~= "string" or action_id == "" then action_id = "none" end
	if PhysicalSlots.is_namespace(slot_id) and action_id ~= "none" then
		if not PhysicalAvailability.ready(M.physical_delivery_available) then return false end
	end
	local Gestures = action_catalogue()
	if not Gestures then
		Logger.error(LOG, "set_action(): '%s' not bound without the action catalogue.", slot_id)
		return false
	end
	if not Gestures.is_assignable(action_id) then
		Logger.warn(LOG, "set_action(): refusing unknown action '%s' for %s.", action_id, slot_id)
		return false
	end
	-- Explicit None is a personal native-behavior claim. Scope removal alone
	-- restores absence; it must never be confused with selecting this action.
	local operation = require("shortcuts.engine.assignment").operation(slot_id, action_id, owns_slot, Gestures.is_assignable)
	local assignments, explicit, generation = _assignments, _explicit_assignments, _dispatch_generation
	local bytes, status = Writer.read_classified(path)
	if status ~= "ok" and status ~= "absent" then return false end
	local ok, expected = pcall(function() return M.configuration_candidate((Codec.decode(bytes or ""))) end)
	if not ok or type(expected) ~= "table" or type(expected.assignments) ~= "table"
		or type(expected.explicit_assignments) ~= "table" or _assignments ~= assignments
		or _explicit_assignments ~= explicit or _dispatch_generation ~= generation or _configuration_owner ~= nil then return false end
	local function same(left, right)
		for key, value in pairs(left) do if right[key] ~= value then return false end end
		for key, value in pairs(right) do if left[key] ~= value then return false end end
		return true
	end
	if not same(assignments, expected.assignments) or not same(explicit, expected.explicit_assignments) then
		Logger.warn(LOG, "Keyboard shortcut configuration changed externally; reload shortcuts before editing.")
		return false
	end
	local committed, detail = Writer.batch_write(path, { operation }, nil, { status = status, content = bytes })
	if committed ~= true then
		Logger.error(LOG, "set_action(): could not persist '%s': %s.", slot_id, tostring(detail))
		return false
	end
	_assignments[slot_id] = action_id ~= "none" and action_id or nil
	_explicit_assignments[slot_id] = action_id
	_dispatch_generation = _dispatch_generation + 1
	Logger.info(LOG, "Bound %s → %s.", M.get_slot_label(slot_id), action_id)
	return true
end

--- Every slot a group offers, whether bound or not.
--- @param prefix string One of SLOT_GROUPS' prefixes.
--- @return table Array of slot ids.
function M.available_slots(prefix)
	local out = {}
	for _, entry in ipairs(catalogue_keys() or {}) do
		if type(entry.id) == "string" then out[#out + 1] = prefix .. entry.id end
	end
	-- The ★ key's slot is the last row of its own modifier group.
	if out[1] ~= nil and select(2, split_slot(STAR.id)) ~= nil and STAR.id == prefix .. select(2, split_slot(STAR.id)) then
		out[#out + 1] = STAR.id
	end
	return out
end

--- The slots of a group the user has actually bound.
--- @param prefix string
--- @return table Array of slot ids, sorted so the menu order is stable.
function M.assigned_slots(prefix)
	load_assignments()
	local out = {}
	for slot in pairs(_assignments) do
		if slot:sub(1, #prefix) == prefix then out[#out + 1] = slot end
	end
	table.sort(out)
	return out
end




-- =========================================
-- =========================================
-- ======= 4/ Dispatch =====================
-- =========================================
-- =========================================

--- The slot suffix a reported key stands for. The hook reports a key by its XKB
--- identity: the space bar as " ", the punctuation keys as their character, and
--- a letter in upper case while Shift is held. Slot suffixes name those keys
--- ("space", "period") and spell letters in lower case.
--- @param key string|nil
--- @return string|nil
local function suffix_of(key)
	if type(key) ~= "string" or key == "" then return nil end
	return SUFFIX_OF_IDENTITY[key] or key:lower()
end

--- Resolves the ★ key's slot through the shared physical-source policy.
--- @param admission table Live master, pause and capture-inhibition proof.
--- @return table decision Shared policy receipt.
function M.star_slot_decision(admission)
	load_assignments()
	local Source = require("shortcuts.engine.star_key_source")
	local source, claims = Source.source(), {}
	for _, candidate in ipairs(source.candidates) do
		if candidate.direct and not candidate.dead then
			local suffix = suffix_of(candidate.native_text or candidate.text)
			local slot = suffix and ("meta_" .. suffix) or nil
			local action = slot and _explicit_assignments[slot] or nil
			if action ~= nil then claims[candidate.identity] = { action = action, binding_id = M.binding_id(slot) } end
			local physical_slot = physical_slots().encode(candidate.code, { super = true })
			local physical_action = physical_slot and _explicit_assignments[physical_slot] or nil
			if physical_action ~= nil then
				claims[candidate.identity] = { action = physical_action, binding_id = M.binding_id(physical_slot) }
			end
		end
	end
	local catalogue = assert(action_catalogue(), "★ key slot action catalogue is unavailable")
	return StarSlot.resolve({ platform = "linux", default_action = Manifest.default_for(STAR.path),
		stored_action = _explicit_assignments[STAR.id], is_action = catalogue.is_assignable,
		source = source, known_codes = Source.known_codes(),
		explicit_claims = claims, configuration_generation = _dispatch_generation, admission = admission })
end

--- The ★ key's slot claims exactly Super plus the key typing ★ at its base level.
local function contextual_match(detail, opts)
	if type(opts.admission) ~= "function" or type(detail) ~= "table" or detail.physical ~= true then return nil end
	local mods = type(detail.mods) == "table" and detail.mods or {}
	if mods.meta ~= true or mods.ctrl or mods.shift or mods.alt or mods.altgr then return nil end
	local decision = M.star_slot_decision(opts.admission())
	if not decision.active or decision.source.native_code ~= detail.code then return nil end
	return { slot = STAR.id, action = decision.action, decision = decision }
end

--- The binding a chord would fire right now, or nil.
---
--- While the script is paused, in dry-run, and while the shortcuts feature is
--- switched off, no keyboard slot fires, one bound to a script action included,
--- as on Windows (slot hotkeys suspended) and macOS (every slot paused): the way
--- back is the AltGr script chords and the menu (SCD-1, decided by the
--- maintainer on 2026-11-11). A binding held back that way is reported, so the
--- caller can leave its key alone.
--- @param detail table|nil { key = string, mods = table } from the hook.
--- @param only_script boolean
--- @return table|nil { slot, action, held_back }.
local function match(detail, only_script)
	if type(detail) ~= "table" then return nil end
	local key = suffix_of(detail.key)
	if not key then return nil end
	local held = type(detail.mods) == "table" and detail.mods or {}
	load_assignments()

	-- Every required modifier held, and no other. AltGr is excluded from the
	-- comparison because it selects a layout level rather than forming a chord:
	-- on a French layout the user holds it to type "@", and a shortcut that
	-- fired on that would be unusable.
	local function find(shift)
		for slot, action in pairs(_assignments) do
			local mods, suffix = split_slot(slot)
			if mods and suffix == key then
				local required = required_modifiers(slot)
				if (required.ctrl == true) == (held.ctrl == true) and (required.shift == true) == shift
					and (required.alt == true) == (held.alt == true) and (required.meta == true) == (held.meta == true) then
					return {
						slot = slot,
						action = action,
						held_back = only_script or AiActions.blocked(action),
					}
				end
			end
		end
		return nil
	end

	local shift = held.shift == true
	local hit = find(shift)
	-- The period of a French keyboard is typed with Shift: there Super+. is
	-- Super+Shift and that key, as the desktops themselves read it. A slot that
	-- names Shift was asked first.
	if hit == nil and shift and SIGN_KEYS[key] ~= nil then hit = find(false) end
	return hit
end

--- Reads the actual acknowledged capture-source epoch before physical delivery.
--- @return number|nil generation Native XKB source generation.
local function physical_source_generation()
	local Capture = require("layouts.adapters.xkb_capture")
	local called, generation = pcall(Capture.source_generation)
	if called and type(generation) == "number" and generation >= 0 and generation % 1 == 0 then return generation end
	return nil
end

--- Rechecks private dispatch ownership and parameter currency after callbacks.
local function physical_current(hit)
	if _configuration_owner ~= nil or hit.dispatch_generation ~= _dispatch_generation then return false end
	if hit.slot and _explicit_assignments[hit.slot] ~= hit.action then return false end
	if hit.parameters ~= nil then
		local called, current = pcall(hit.parameters)
		if not called or current ~= true then return false end
	end
	return _configuration_owner == nil and hit.dispatch_generation == _dispatch_generation
		and (hit.slot == nil or _explicit_assignments[hit.slot] == hit.action)
end

--- Reports whether native source, all-owner collisions and output custody are joined.
--- Turned on by the maintainer on 2026-11-11 (LIN-004): the kernel-model proof
--- (tests/hardware/layouts/run_physical_shortcut_container.py) suppresses a bound key
--- once, reaches the focused window and keeps one owner against hotstrings,
--- tap-hold, the layer and the magic key. Each dispatch still passes the source,
--- collision and output refusals of physical_match and physical_admitted.
--- @return boolean available A native delivery capability, never GUI readiness.
function M.physical_delivery_available()
	return true
end

--- Carries private currency on both sides of live native admission reads.
local function physical_admitted(opts, hit)
	if hit.physical then
		if not PhysicalAvailability.ready(M.physical_delivery_available) then return false end
	end
	if not physical_current(hit) or opts.only_script == true or type(opts.admission) ~= "function" then return false end
	local called, admission = pcall(opts.admission)
	return called and type(admission) == "table" and admission.master == true and admission.paused == false
		and admission.inhibited == false and physical_current(hit)
end

--- Preserves prior logical claims before considering a physical None reservation.
local function physical_match(detail, opts, epoch)
	local hit = { dispatch_generation = epoch }
	local catalogue = action_catalogue()
	local guarded = catalogue and type(catalogue.capture_parameter_delivery_guard) == "function"
	if guarded then hit.parameters = catalogue.capture_parameter_delivery_guard() end
	if not physical_current(hit) then return nil end
	if not physical_admitted(opts, hit) then return nil end
	local slot = M.physical_slot(detail)
	if not slot or not physical_current(hit) then return nil end
	load_assignments()
	if not physical_current(hit) then return nil end
	local explicit = _explicit_assignments[slot]
	if explicit == nil then return nil end
	local key, held = suffix_of(detail.key), detail.mods
	for existing, action in pairs(_explicit_assignments) do
		if not PhysicalSlots.is_namespace(existing) and existing ~= STAR.id then
			local _, suffix = split_slot(existing)
			local required, same = required_modifiers(existing), suffix == key
			if required then
				for _, name in ipairs({ "ctrl", "shift", "alt", "meta" }) do
					if (required[name] == true) ~= (held[name] == true) then same = false end
				end
			end
			if same and required then return nil, action == "none" and existing or nil end
		end
	end
	if explicit == "none" then return nil, slot end
	-- An AI action is unarmed while the AI is off: the key keeps its own meaning.
	if AiActions.blocked(explicit) then return nil end
	if not PhysicalAvailability.ready(M.physical_delivery_available) then return nil end
	hit.slot, hit.action, hit.physical = slot, explicit, true
	if not guarded or not physical_current(hit) then return nil end
	hit.source_generation = physical_source_generation()
	if hit.source_generation == nil or not physical_current(hit) then return nil end
	return hit
end

--- The parameter-store identity used when a keyboard slot dispatches an action.
--- @param slot string Keyboard slot id.
--- @return string
function M.binding_id(slot)
	return "keyboard__" .. slot
end

--- Runs a matched binding.
--- @param hit table The record match() returned.
local function fire(hit, valid)
	Logger.debug(LOG, "Keyboard shortcut fired: %s → %s.", hit.slot, hit.action)
	local ok_gestures, Gestures = pcall(require, "gestures.engine.manager")
	if ok_gestures and type(Gestures.execute_action) == "function" then
		if valid ~= nil and valid() ~= true then return false end
		pcall(Gestures.execute_action, hit.action, M.binding_id(hit.slot))
	else
		Logger.error(LOG,
			"No action executor — '%s' is bound to %s and cannot run.", hit.slot, hit.action)
	end
end

--- Runs the action bound to the chord that was just pressed, if any.
---
--- Called from the daemon's control-key callback with what the hook reported,
--- which happens after the key was forwarded: without the grab this is the only
--- path, and the chord also reaches the application. Returns whether anything
--- fired, so the caller can tell an unbound chord from a handled one — the
--- difference matters for the metrics, not for the user.
--- @param detail table|nil { key = string, mods = table } from the hook.
--- @param opts table|nil { only_script = boolean }
--- @return boolean fired, string|nil slot_id
function M.dispatch(detail, opts)
	if _configuration_owner ~= nil then return false, nil end
	local hit = match(detail, type(opts) == "table" and opts.only_script == true)
	if not hit then return false, nil end
	if hit.held_back then
		Logger.debug(LOG, "Keyboard shortcut %s → %s held back: only script control runs now.",
			hit.slot, hit.action)
		return false, hit.slot
	end
	fire(hit)
	return true, hit.slot
end

--- Claims a bound chord from the keyboard hook's consumption callback.
---
--- Under the grab the hook asks this BEFORE forwarding the key, which is the one
--- place a chord can be kept from the focused application: a bound Super+Space
--- must not also switch the input source. The action runs on the next loop tick,
--- never inside the callback, because the hook is mid-decision about a physical
--- event. A chord that is unbound or held back is left to the application, and a
--- key whose action cannot be queued is typed rather than lost.
--- @param detail table { key, code, physical, mods } from the hook.
--- @param opts table { only_script = boolean, defer = function(fn): boolean,
---   admission = function(): { master, paused, inhibited } Optional live native gates. }
--- @return boolean consumed, string|nil slot_id
function M.consume(detail, opts)
	if _configuration_owner ~= nil then return false, nil end
	if type(opts) ~= "table" or type(opts.defer) ~= "function" then
		Logger.error(LOG, "consume(): no deferral seam — bound chords reach the application.")
		return false, nil
	end
	local entry_generation = _dispatch_generation
	local physical_hit, native_slot = physical_match(detail, opts, entry_generation)
	if _configuration_owner ~= nil or entry_generation ~= _dispatch_generation then return false, nil end
	if native_slot then return false, native_slot end
	local hit = physical_hit or contextual_match(detail, opts) or match(detail, opts.only_script == true)
	if not hit or hit.held_back or _configuration_owner ~= nil or entry_generation ~= _dispatch_generation then return false, nil end
	local generation = _dispatch_generation
	local admission_reader, decision_reader = opts.admission, M.star_slot_decision
	local pause_reader, pause_epoch = opts.pause_epoch, nil
	-- No slot runs through a pause, a script action included (SCD-1), so every
	-- claimed chord is retired by a pause that begins before its delivery.
	if pause_reader ~= nil then
		if type(pause_reader) ~= "function" then return false, nil end
		local called, epoch = pcall(pause_reader)
		if not called or type(epoch) ~= "number" then return false, nil end
		pause_epoch = epoch
	end
	local function pause_current()
		if pause_reader == nil then return true end
		if opts.pause_epoch ~= pause_reader then return false end
		local called, epoch = pcall(pause_reader)
		return called and epoch == pause_epoch and opts.pause_epoch == pause_reader
	end
	-- Ordinary chords have the same live gates as contextual bindings. A pause
	-- or a modal capture can begin after the key was claimed but before delivery.
	local function delivery_current()
		if not pause_current() then return false end
		if hit.physical or hit.decision then
			return _configuration_owner == nil and generation == _dispatch_generation
		end
		local function owner_current()
			return _configuration_owner == nil and generation == _dispatch_generation
				and opts.admission == admission_reader
		end
		if not owner_current() then return false end
		if AiActions.blocked(hit.action) then return false end
		if admission_reader == nil then return true end
		if type(admission_reader) ~= "function" then return false end
		local called, admission = pcall(admission_reader)
		if not called or type(admission) ~= "table" or not owner_current() then return false end
		if type(admission.master) ~= "boolean" or type(admission.paused) ~= "boolean"
			or admission.inhibited ~= false then return false end
		return pause_current() and admission.master == true and admission.paused == false
	end
	if not delivery_current() then return false, nil end
	-- A scheduled callback has no delivery rights until its original queue ACK.
	local deferring, accepted, early, dispatched = true, false, false, false
	local deferred, queued = pcall(opts.defer, function()
		if deferring then early = true; return end
		if not accepted or dispatched then return end
		dispatched = true
		if not delivery_current() then return end
		if hit.physical then
			if not physical_admitted(opts, hit) then return end
			local source = physical_source_generation()
			if source ~= hit.source_generation or not physical_current(hit) then return end
		end
		local function contextual_current()
			local function owner_current()
				return _configuration_owner == nil and generation == _dispatch_generation
					and opts.admission == admission_reader and M.star_slot_decision == decision_reader
			end
			if not owner_current() then return false end
			local called, admission = pcall(admission_reader)
			if not called or type(admission) ~= "table" or not owner_current() then return false end
			local resolved, current = pcall(decision_reader, admission)
			if not resolved or type(current) ~= "table" or not owner_current() then return false end
			-- Source resolution invokes native collaborators after the first gate read.
			local reread, live = pcall(admission_reader)
			if not reread or type(live) ~= "table" then return false end
			return owner_current() and current.active == true
				and StarSlot.can_deliver(hit.decision, { source_generation = current.source_generation,
					configuration_generation = _dispatch_generation, action = current.action,
					master = live.master, paused = live.paused, inhibited = live.inhibited })
		end
		if hit.decision and not contextual_current() then return end
		if _configuration_owner ~= nil or generation ~= _dispatch_generation then return end
		-- Logging and lazy executor loading can reenter after the first live check.
		fire(hit, function()
			if hit.physical and not physical_current(hit) then return false end
			if hit.decision and not contextual_current() then return false end
			return delivery_current()
		end)
	end)
	deferring = false
	if not deferred or queued ~= true or early then
		Logger.error(LOG, "Keyboard shortcut %s could not be queued — the key is typed instead.", hit.slot)
		return false, nil
	end
	if not delivery_current() then return false, nil end
	accepted = true
	return true, hit.slot
end

--- The chord a slot represents, as a string for the metrics.
---
--- Persisted as the shortcut's identity, so the dashboard groups two presses of
--- the same chord together whatever the user has bound to it at the time.
--- @param detail table { key, mods }
--- @return string|nil
function M.chord_name(detail)
	if type(detail) ~= "table" or type(detail.key) ~= "string" then return nil end
	local held = type(detail.mods) == "table" and detail.mods or {}
	local parts = {}
	-- Fixed order, so Ctrl+Shift+P and Shift+Ctrl+P are one row rather than two.
	for _, name in ipairs({ "ctrl", "alt", "meta", "shift" }) do
		if held[name] then parts[#parts + 1] = MOD_LABELS[name] or name end
	end
	if #parts == 0 then return nil end
	parts[#parts + 1] = detail.key
	return table.concat(parts, "+")
end

--- Test seam: forgets what was loaded so a fresh storage can be read.
function M._reset()
	_configuration_owner = nil
	_dispatch_generation = _dispatch_generation + 1
	_assignments = {}
	_explicit_assignments = {}
	_loaded = false
	_loader.clear()
	_catalogue = nil
	_binding_publication = nil
	_physical_slots = nil
	_physical_binding_publication = nil
end


--- Resolves a detached candidate with the same slot catalogue as the reader.
--- @param document table Decoded configuration.
--- @param written boolean|nil True for the document a scope just wrote: every
---   walked slot is then its own output, so an unassignable one is a real
---   failure and raises instead of being read as outdated configuration.
--- @return table state
function M.configuration_candidate(document, written)
	local catalogue = assert(action_catalogue(), "keyboard action catalogue is unavailable")
	local assignments, explicit = {}, {}
	for slot, action in pairs(manifest_defaults()) do
		assert(type(action) == "string" and (action == "none" or catalogue.is_assignable(action)), "invalid keyboard default")
		if action ~= "none" then assignments[slot] = action end
	end
	walk_assignments(document, function(slot, action)
		assert(not written or action == "none" or (type(action) == "string" and catalogue.is_assignable(action)),
			"invalid keyboard assignment: " .. slot)
		-- The loader's rule: an outdated action leaves the slot unbound.
		local known = stored_assignment_known(slot, action, catalogue)
		assignments[slot] = known and action ~= "none" and action or nil
		explicit[slot] = known and action or "none"
	end, written)
	return { assignments = assignments, explicit_assignments = explicit }
end

--- Enumerates only dynamic slots recognized by this runtime owner.
--- @param document table Decoded configuration.
--- @return table paths
function M.configuration_paths(document)
	local found = {}
	walk_assignments(document, function(slot) found[slot] = true end)
	for slot in pairs(_assignments) do found[slot] = true end
	local paths = {}
	for slot in pairs(found) do paths[#paths + 1] = KEYBOARD_SECTION .. "." .. slot end
	return paths
end

--- Identifies an actual keyboard parameter binding without inventing slots.
--- @param binding string Runtime binding identity.
--- @return string|nil domain
function M.configuration_domain(binding)
	local slot = type(binding) == "string" and binding:match("^keyboard__(.+)$") or nil
	if slot and owns_slot(slot) then return "keyboard" end
	return nil
end

--- Captures desired assignments after dispatch admission has closed.
--- @param owner table Exact acquisition token.
--- @return table|nil state
function M.configuration_snapshot(owner)
	if _configuration_owner ~= owner then return nil end
	local assignments, explicit = M.get_assignments(), {}
	for slot, action in pairs(_explicit_assignments) do explicit[slot] = action end
	return { assignments = assignments, explicit_assignments = explicit }
end

--- Applies an acknowledged detached assignment map without persistence.
--- @param owner table Exact acquisition token.
--- @param state table Validated candidate or saved state.
--- @return boolean acknowledged
function M.apply_configuration(owner, state)
	if _configuration_owner ~= owner or type(state) ~= "table" or type(state.assignments) ~= "table"
		or (state.explicit_assignments ~= nil and type(state.explicit_assignments) ~= "table") then return false end
	local copy = {}
	local catalogue = action_catalogue()
	if not catalogue then return false end
	for slot, action in pairs(state.assignments) do
		if not owns_slot(slot) or type(action) ~= "string" or not catalogue.is_assignable(action) then return false end
		copy[slot] = action
	end
	local explicit = {}
	for slot, action in pairs(state.explicit_assignments or state.assignments) do
		if not owns_slot(slot) or type(action) ~= "string" or (action ~= "none" and not catalogue.is_assignable(action)) then return false end
		explicit[slot] = action
	end
	_assignments, _loaded = copy, true
	_loader.clear()
	_explicit_assignments = explicit
	_dispatch_generation = _dispatch_generation + 1
	return true
end


--- Returns a detached complete native publication without reading or dispatching input.
--- @return table|nil catalogue Unavailable or withdrawn sources remain unjudged.
function M.published_binding_catalogue()
	if not KeyboardFacadeCurrent(KEYBOARD_FACADE, M) or _binding_publication == nil
		or _physical_binding_publication == nil then return nil end
	return KeyboardComposition(_binding_publication(_catalogue, SLOT_MODS, STAR.id),
		_physical_binding_publication(_physical_slots))
end

KeyboardPublication.register(M, M.published_binding_catalogue)


--- Captures all effective keyboard claims without acquiring a configuration lease.
--- @return table|nil frame Detached claims and an exact source/runtime guard.
function M.capture_collision_inventory()
	load_assignments()
	if _configuration_owner ~= nil then return nil end
	local Routes = require("settings.engine.paths")
	local route, read, factory = Routes.config, Writer.read_classified, M.capture_collision_inventory
	local path = route("config.toml")
	local bytes, status = read(path)
	if status ~= "ok" and status ~= "absent" then return nil end
	local expected = M.configuration_candidate((Codec.decode(bytes or "")))
	local actual, explicit, epoch = _assignments, _explicit_assignments, _dispatch_generation
	local function same(left, right)
		for key, value in pairs(left) do if right[key] ~= value then return false end end
		for key, value in pairs(right) do if left[key] ~= value then return false end end
		return true
	end
	local function runtime()
		return rawequal(package.loaded["shortcuts.engine.keyboard_shortcuts"], M)
			and _configuration_owner == nil and _dispatch_generation == epoch
			and rawequal(_assignments, actual) and rawequal(_explicit_assignments, explicit)
			and same(actual, expected.assignments) and same(explicit, expected.explicit_assignments)
			and rawequal(package.loaded["settings.engine.paths"], Routes) and Routes.config == route
			and Writer.read_classified == read and M.capture_collision_inventory == factory
	end
	local function current()
		if not runtime() or route("config.toml") ~= path then return false end
		local content, classification = read(path)
		if content ~= bytes or classification ~= status or route("config.toml") ~= path or not runtime() then return false end
		return runtime()
	end
	if not current() then return nil end
	local claims, configured = {}, {}
	for slot, action in pairs(actual) do configured[slot] = action end
	for slot, action in pairs(explicit) do configured[slot] = action end
	for slot in pairs(configured) do
		local descriptor = M.physical_slot_descriptor(slot)
		if descriptor then
			claims[#claims + 1] = { kind = "chord", binding = M.binding_id(slot),
				code = physical_slots().stable_native_code(slot, "evdev"), mods = descriptor.mods }
		elseif slot ~= STAR.id then
			local mods, key = required_modifiers(slot), suffix_of(select(2, split_slot(slot)))
			if not mods or not key then return nil end
			claims[#claims + 1] = { kind = "logical", binding = M.binding_id(slot), key = key,
				mods = { ctrl = mods.ctrl == true, alt = mods.alt == true, shift = mods.shift == true, super = mods.meta == true } }
		end
	end
	-- The ★ key's slot yields to explicit personal claims in the shared policy;
	-- its conditional default is not an occupied reservation.
	if not current() then return nil end
	return { claims = claims, path = path, content = bytes, status = status, current = current, sealed = runtime }
end

--- Translates only the original registry's stable Linux physical identity.
function M.physical_native_code(slot) return physical_slots().stable_native_code(slot, "evdev") end

--- Uses the same logical identity normalization as ordinary dispatch.
function M.collision_identity(identity) return suffix_of(identity) end

return M
