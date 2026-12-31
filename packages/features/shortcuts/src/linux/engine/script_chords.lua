--- shortcuts/engine/script_chords.lua

--- ==============================================================================
--- MODULE: Script-Management Chords (Linux)
--- DESCRIPTION:
--- AltGr with Enter, Backspace, Delete or Escape, the four chords every driver
--- shares (common/shortcuts/data/actions/script_chords.json), each running the action
--- of its slot of [shortcuts.script_control]: by default pause, reload, open
--- the personal shortcuts and quit. The submenu's switch (chords_enabled) turns
--- them all off and keeps every slot's action.
---
--- FEATURES & RATIONALE:
--- 1. A chord belongs to the daemon only while its slot runs an action
---    (common/keyboard/engine/layers/script_chords.lua): an unassigned slot, every slot while the
---    switch is off, and while paused every action outside script management
---    reach the application untouched, as on Windows and macOS. An AI action
---    while the AI is off is one more such case (shortcuts/engine/ai_actions).
--- 2. Decided in the keyboard hook's consumption callback, the one place this
---    daemon can keep a key from the application; the hook then swallows the
---    release and the auto-repeats of the consumed press too. AltGr is the
---    level-3 key of the loaded keymap, so a layout whose right Alt is a plain
---    Alt has no chord: Alt+Escape stays Alt+Escape there.
--- 3. The action runs on the next loop tick, not inside the callback, and is
---    judged again there: a pause that began in between keeps it from running.
--- 4. A missing key is the slot's preset (the maintainer's decision of
---    2026-09-30), so a clear writes "none" explicitly; the Shortcuts scope
---    owns restore and clear through the configuration_* ports below.
--- 5. A change made while paused is saved at once and runs from the resume:
---    the chords live at pause time keep answering until then, so the chord
---    that resumes cannot move away under a paused daemon.
--- 6. A chord is a sequence: AltGr pressed, then the slot's key, with no other
---    key pressed between (the hook's prior_role). Typing AltGr symbols then
---    Enter or Backspace before AltGr is up is text: on Ergopti+ a fast « (# »
---    then Enter paused the driver (the maintainer, 2026-11-17), as on Windows.
--- ==============================================================================

local M = {}
local BindingPublication = require("settings.engine.publication.binding_publication")

local Logger = require("core.logger.engine.shim")
local ShortcutCatalogue = require("shortcuts.engine.catalogue")
local ConfigOutdated = require("settings.engine.migration.outdated")
local Paths = require("core.fs.engine.paths")
local Manifest = require("menu.engine.manifest_reader")
local ScriptChords = require("keyboard.engine.layers.script_chords")
local TomlCodec = require("core.text.engine.toml_codec")
local TomlWriter = require("core.text.engine.toml_codec.writer")
local ConfigKeys = require("settings._generated.keys")
local AiActions = require("shortcuts.engine.ai_actions")

local LOG = "shortcuts.engine.script_chords"

-- The manifest section of the slots and of the switch.
local SECTION = ConfigKeys.KEY.SHORTCUTS_SCRIPT_CONTROL
local SWITCH_KEY = "chords_enabled"

-- The binding a slot's action runs under and stores its parameter under, the
-- same on every driver.
local BINDING_PREFIX = "script__"

-- The shared catalogue, relative to the shared tree.
local CATALOGUE_REL_PATH = "shortcuts/data/actions/script_chords.json"

-- A chord is AltGr with the slot's key. Shift may ride along, as on Windows;
-- any other modifier makes it another chord, which stays the application's.
local BLOCKING_MODIFIERS = { "ctrl", "alt", "meta" }

-- The validated catalogue; nil until read.
local _catalogue = nil
local _binding_catalogue = nil

-- Slot id -> action id and the switch, read once from config.toml over the
-- manifest defaults; nil until then.
local _assignments = nil
local _chords_on = nil
-- The load owner, built below read_assignments(): every AltGr chord asks on
-- the key path, so a failed read is kept and retried off it (config_load).
local _loader

-- Injected by init(): whether the daemon is paused, and the next-tick queue.
local function NEVER_PAUSED() return false end
local _is_paused = NEVER_PAUSED
local _defer = nil
local _pause_epoch = nil

local _configuration_owner = nil
local _dispatch_generation = 0

-- The chords live when the pause began, kept while the menu changes them during
-- that pause (the maintainer's decision of 2026-11-14): a change is saved at
-- once and takes effect on resume, so the chord that resumes stays the one
-- active at pause time. { epoch, assignments, chords_on }, or nil.
local _paused_live = nil

-- What a restart carried of them, kept from the restored pause until init()
-- knows that pause; nil otherwise.
local _carried_text = nil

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





-- ========================================
-- ========================================
-- ======= 1/ Slots and assignments =======
-- ========================================
-- ========================================

--- The validated shared catalogue, read once. A missing or malformed file
--- raises: the daemon must not run without its way back from a pause.
--- @return table catalogue See ScriptChords.catalogue.
function M.catalogue()
	if _catalogue then return _catalogue end
	local path = Paths.shared(CATALOGUE_REL_PATH)
	local body, status
	if path then body, status = require("core.text.engine.toml_codec.writer").read_classified(path) end
	if status ~= "ok" then error("script_chords: cannot read " .. tostring(path)) end
	local ok, parsed = pcall(require("core.text.engine.json").decode, body)
	if not ok or type(parsed) ~= "table" then
		error("script_chords: " .. tostring(path) .. " is malformed")
	end
	for _, slot in ipairs(parsed.slots or {}) do
		if type(slot.linux) ~= "number" then
			error("script_chords: a slot of " .. tostring(path) .. " lacks its evdev code")
		end
	end
	local catalogue = ScriptChords.catalogue(parsed)
	local binding = { prefix = "script__", slots = {} }
	for _, slot in ipairs(catalogue.slots) do binding.slots[slot.id] = true end
	require("settings.engine.publication.binding_identity").script_binding_fits("script__", binding)
	_catalogue, _binding_catalogue = catalogue, binding
	return _catalogue
end

--- Returns a detached complete publication without reading or initializing an owner.
--- @return table|nil catalogue
function M.published_binding_catalogue()
	return BindingPublication.slot_publication("script", "shortcuts.engine.script_chords", M, _binding_catalogue)
end

--- The chord slots in menu order, as catalogue rows (id, linux...).
--- @return table slots
function M.slots()
	return M.catalogue().slots
end

--- The binding id a slot dispatches under.
--- @param slot_id string
--- @return string
function M.binding_id(slot_id)
	return BINDING_PREFIX .. tostring(slot_id)
end

--- The gestures manager, whose catalogue decides which ids a slot may hold.
--- @return table|nil
local function action_catalogue() return ShortcutCatalogue.action_catalogue(Logger, LOG) end

--- Visits the canonical values this owner consumes: each slot and the switch.
--- @param decoded table Decoded config.toml.
--- @param consume function Consumer receiving key and value.
local function walk_values(decoded, consume)
	-- Another shape is outdated configuration: reported once, walked as empty.
	local shortcuts = ConfigOutdated.settings_table(decoded.shortcuts, { "shortcuts" }, Logger) or {}
	local section = ConfigOutdated.settings_table(shortcuts.script_control,
		{ "shortcuts", ConfigKeys.LEAF.SCRIPT_CONTROL }, Logger) or {}
	for _, slot in ipairs(M.slots()) do
		if section[slot.id] ~= nil then consume(slot.id, section[slot.id]) end
	end
	if section[SWITCH_KEY] ~= nil then consume(SWITCH_KEY, section[SWITCH_KEY]) end
end

--- Whether a stored value is one this build runs. A retired action or a
--- switch that is not a boolean is outdated configuration: warned about once,
--- read as its manifest default and offered by the config cleanup.
--- @param key string Slot id or the switch.
--- @param value any Stored value.
--- @param catalogue table|nil Action catalogue owner.
--- @return boolean known
local function stored_value_known(key, value, catalogue)
	if key == SWITCH_KEY then
		if type(value) == "boolean" then return true end
		ConfigOutdated.report({ "shortcuts", ConfigKeys.LEAF.SCRIPT_CONTROL, key }, "the switch is not a boolean", Logger)
		return false
	end
	if value == "none" or (type(value) == "string" and catalogue and catalogue.is_assignable(value)) then
		return true
	end
	ConfigOutdated.report({ "shortcuts", ConfigKeys.LEAF.SCRIPT_CONTROL, key },
		"action '" .. tostring(value) .. "' no longer exists", Logger)
	return false
end

--- Marks exactly the preferences read by the loader. A value no longer
--- understood is left unmarked, so the cleanup offers it.
--- @param decoded table Decoded config.toml.
--- @param mark function Segment-based ownership collector.
function M.mark_config_reads(decoded, mark)
	local catalogue = action_catalogue()
	walk_values(decoded, function(key, value)
		-- Without a catalogue no action can be proved outdated: keep every slot.
		if (key ~= SWITCH_KEY and not catalogue) or stored_value_known(key, value, catalogue) then
			mark("shortcuts", ConfigKeys.LEAF.SCRIPT_CONTROL, key)
		end
	end)
end

--- Resolves a decoded document into every slot's action and the switch, over
--- the manifest defaults (each slot's preset).
--- @param decoded table Decoded config.toml.
--- @param catalogue table|nil Action catalogue owner.
--- @param written boolean|nil True for a document a scope just wrote.
--- @return table assignments, boolean chords_on
local function resolve(decoded, catalogue, written)
	local configured, chords_on = {}, Manifest.default_for(SECTION .. "." .. SWITCH_KEY)
	walk_values(decoded, function(key, value)
		local known = stored_value_known(key, value, catalogue)
		assert(not written or known, "invalid script chord value: " .. key)
		if key == SWITCH_KEY then
			if known then chords_on = value end
		elseif known then
			configured[key] = value
		end
	end)
	local assignments = {}
	for _, slot in ipairs(M.slots()) do
		local action = configured[slot.id]
		if action == nil then action = Manifest.default_for(SECTION .. "." .. slot.id) end
		assignments[slot.id] = action
	end
	assert(type(chords_on) == "boolean", "script chords: the switch must be a boolean")
	return assignments, chords_on
end

--- Reads every slot and the switch from config.toml, or the manifest defaults.
local function read_assignments()
	local path = require("settings.engine.paths").config("config.toml")
	local content, status, detail = TomlWriter.read_classified(path)
	if status ~= "ok" and status ~= "absent" then
		error("script_chords: cannot read configuration: " .. tostring(detail))
	end
	local decoded = {}
	if status == "ok" then
		local ok, parsed = pcall(TomlCodec.decode, content)
		if not ok or type(parsed) ~= "table" then
			error("script_chords: malformed configuration: " .. tostring(parsed))
		end
		decoded = parsed
	end
	_assignments, _chords_on = resolve(decoded, action_catalogue())
	Logger.info(LOG, "Script chords loaded (%s).", _chords_on and "on" or "off")
end

_loader = require("shortcuts.engine.config_load").new({
	log = LOG, label = "Script chords", read = read_assignments,
	loaded = function() return _assignments ~= nil end,
})

--- Loads the chords once. A failed read raises on every call without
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

--- The action a slot runs, or "none".
--- @param slot_id string
--- @return string
function M.get_action(slot_id)
	load_assignments()
	return _assignments[slot_id] or "none"
end

--- Whether the chords' switch is on.
--- @return boolean
function M.chords_enabled()
	load_assignments()
	return _chords_on
end

--- The pause lifetime a snapshot belongs to, nil without an epoch reader.
--- @return any epoch
local function current_pause_epoch()
	if not _pause_epoch then return nil end
	local called, value = pcall(_pause_epoch)
	return called and value or nil
end

--- Keeps the chords live at pause time before a paused change replaces them.
local function keep_live_chords_for_pause()
	if not _is_paused() then return end
	local epoch = current_pause_epoch()
	if _paused_live and _paused_live.epoch == epoch then return end
	local copy = {}
	for id, action in pairs(_assignments) do copy[id] = action end
	_paused_live = { epoch = epoch, assignments = copy, chords_on = _chords_on }
end

--- The chords a press runs now: those live at pause time while that pause
--- lasts, the configured ones otherwise.
--- @return table assignments, boolean chords_on
local function live_chords()
	if _paused_live then
		if _is_paused() and _paused_live.epoch == current_pause_epoch() then
			return _paused_live.assignments, _paused_live.chords_on
		end
		_paused_live = nil
	end
	return _assignments, _chords_on
end

--- The chords this pause answers, as a restart carries them.
--- @return string|nil text Nil while awake, and when config.toml could not be read:
---   no chord answers then, and the restart is the way out.
function M.pause_text()
	if not _is_paused() or not pcall(load_assignments) then return nil end
	return ScriptChords.pause_text(M.catalogue(), live_chords())
end

--- Keeps the chords of the pause a restart carried. Called when that pause is
--- restored, before init(); the configuration may have moved them since.
--- @param text string What pause_text() wrote.
function M.carry_pause_text(text)
	_carried_text = text
end

--- Makes the carried chords those of the pause in force.
local function adopt_carried_chords()
	local text = _carried_text
	_carried_text = nil
	if text == nil or not _is_paused() then return end
	local ok, assignments, chords_on = pcall(function()
		return ScriptChords.read_pause_text(M.catalogue(), text, assert(action_catalogue(), "no action catalogue").is_assignable)
	end)
	if not ok then
		Logger.error(LOG, "The script chords of pause time could not be restored (%s); the configured chords answer.",
			tostring(assignments))
		return
	end
	_paused_live = { epoch = current_pause_epoch(), assignments = assignments, chords_on = chords_on }
	Logger.info(LOG, "Script chords of pause time restored after a restart while paused.")
end

--- Persists one row, deleting it when it equals the manifest default.
--- @param key string Slot id or the switch.
--- @param value any
--- @return boolean committed
local function persist(key, value)
	local path = require("settings.engine.paths").config("config.toml")
	local assignments, enabled, generation = _assignments, _chords_on, _dispatch_generation
	local bytes, status = TomlWriter.read_classified(path)
	if status ~= "ok" and status ~= "absent" then return false end
	local ok, expected = pcall(function()
		return M.configuration_candidate((TomlCodec.decode(bytes or "")))
	end)
	if not ok or type(expected) ~= "table" or type(expected.assignments) ~= "table"
		or _assignments ~= assignments or _chords_on ~= enabled or _dispatch_generation ~= generation
		or _configuration_owner ~= nil then return false end
	local same = expected.chords_on == enabled
	for id, action in pairs(assignments) do if expected.assignments[id] ~= action then same = false end end
	for id, action in pairs(expected.assignments) do if assignments[id] ~= action then same = false end end
	if not same then
		Logger.warn(LOG, "Script chord configuration changed externally; reload shortcuts before editing.")
		return false
	end
	local committed, detail = TomlWriter.batch_write(path, {
		Manifest.sparse_operation(SECTION .. "." .. key, value),
	}, nil, { status = status, content = bytes })
	if committed ~= true then
		Logger.error(LOG, "Could not persist script chord '%s': %s.", key, tostring(detail))
		return false
	end
	return true
end

--- Assigns an action to a slot ("none" gives the chord back to the system).
--- @param slot_id string
--- @param action_id string
--- @return boolean Whether the assignment was stored.
function M.set_action(slot_id, action_id)
	if _configuration_owner ~= nil then return false end
	load_assignments()
	if _assignments[slot_id] == nil then
		Logger.error(LOG, "set_action(): '%s' is not a script chord slot — nothing bound.", tostring(slot_id))
		return false
	end
	local Gestures = action_catalogue()
	if action_id ~= "none" and not (Gestures and Gestures.is_assignable(action_id)) then
		Logger.warn(LOG, "set_action(): refusing unknown action '%s' for script chord '%s'.",
			tostring(action_id), slot_id)
		return false
	end
	if not persist(slot_id, action_id) then return false end
	keep_live_chords_for_pause()
	_assignments[slot_id] = action_id
	_dispatch_generation = _dispatch_generation + 1
	Logger.info(LOG, "Script chord '%s' → '%s'.", slot_id, action_id)
	return true
end

--- Turns the chords' switch on or off. Off leaves every chord to the system
--- and keeps every slot's action.
--- @param on boolean
--- @return boolean Whether the switch was stored.
function M.set_chords_enabled(on)
	if _configuration_owner ~= nil then return false end
	if type(on) ~= "boolean" then
		Logger.error(LOG, "set_chords_enabled(): the switch must be a boolean.")
		return false
	end
	load_assignments()
	if not persist(SWITCH_KEY, on) then return false end
	keep_live_chords_for_pause()
	_chords_on = on
	_dispatch_generation = _dispatch_generation + 1
	Logger.info(LOG, "Script chords switched %s.", on and "on" or "off")
	return true
end

--- Whether a slot runs its action now (switch, assignment, pause, AI switch).
--- @param slot_id string
--- @param paused boolean|nil The pause state to judge by; the daemon's by default.
--- @return boolean
function M.slot_runs(slot_id, paused)
	load_assignments()
	if paused == nil then paused = _is_paused() end
	local assignments, chords_on = live_chords()
	-- An AI action is unarmed while the AI is off: the key keeps its own meaning.
	if AiActions.blocked(assignments[slot_id]) then return false end
	return ScriptChords.runs(M.catalogue(), assignments[slot_id], chords_on, paused)
end

--- The slot whose chord the tray shows beside an action's row: the first slot
--- whose live chord runs it (the shared rule, ScriptChords.hint_slot).
--- @param action string The tray row's action id.
--- @return string|nil slot_id Nil when no chord runs it.
function M.hint_slot(action)
	load_assignments()
	local assignments, chords_on = live_chords()
	return ScriptChords.hint_slot(M.catalogue(), assignments, chords_on, action)
end





-- ===========================================
-- ===========================================
-- ======= 2/ The consumption decision =======
-- ===========================================
-- ===========================================

--- Wires the daemon's state in.
--- @param opts table { is_paused = fn() -> boolean, defer = fn(fn) -> boolean }
---   Optional pause_epoch = fn() -> number identifies the active pause lifetime.
function M.init(opts)
	if _configuration_owner ~= nil then return false end
	if type(opts) ~= "table" or type(opts.is_paused) ~= "function" or type(opts.defer) ~= "function" then
		error("script_chords.init() needs is_paused and defer functions")
	end
	if opts.pause_epoch ~= nil and type(opts.pause_epoch) ~= "function" then
		error("script_chords.init() pause_epoch must be a function")
	end
	_is_paused = opts.is_paused
	_defer = opts.defer
	_pause_epoch = opts.pause_epoch
	-- Read at boot, not at the first AltGr chord: a malformed catalogue stops
	-- the daemon instead of a key press.
	M.catalogue()
	adopt_carried_chords()
	return true
end

--- Decides one key press from the keyboard hook's consumption callback.
--- @param detail table { code, mods, prior_role } as the hook reports it.
--- @return boolean consumed True when the press is a chord whose slot runs an
---   action; it then never reaches the application.
function M.on_key(detail)
	if _configuration_owner ~= nil then return false end
	if type(detail) ~= "table" or type(detail.code) ~= "number" then return false end
	local mods = type(detail.mods) == "table" and detail.mods or {}
	if not mods.altgr then return false end
	-- Only right after AltGr itself: « (# » then Enter while AltGr is held is text.
	if detail.prior_role ~= "altgr" then return false end
	for _, name in ipairs(BLOCKING_MODIFIERS) do
		if mods[name] then return false end
	end
	local slot_id = nil
	for _, slot in ipairs(M.slots()) do
		if slot.linux == detail.code then slot_id = slot.id break end
	end
	if not slot_id or not M.slot_runs(slot_id) then return false end
	if not _defer then
		Logger.error(LOG, "Script chord '%s' pressed before init() — the key goes to the application.", slot_id)
		return false
	end
	local generation, paused, runs, epoch_reader = _dispatch_generation, _is_paused, M.slot_runs, _pause_epoch
	local action = (live_chords())[slot_id]
	local script_action = require("shortcuts.engine.script_actions").runs_while_paused(action)
	local epoch
	if epoch_reader and not script_action then
		local called, value = pcall(epoch_reader)
		if not called or type(value) ~= "number" then return false end
		epoch = value
	end
	local function epoch_current()
		if _pause_epoch ~= epoch_reader then return false end
		if script_action or not epoch_reader then return true end
		local called, value = pcall(epoch_reader)
		return called and value == epoch and _pause_epoch == epoch_reader
	end
	local function current()
		if _configuration_owner ~= nil or generation ~= _dispatch_generation
			or _is_paused ~= paused or M.slot_runs ~= runs or not epoch_current() then return false end
		local admitted = runs(slot_id)
		return admitted == true and _configuration_owner == nil and generation == _dispatch_generation
			and _is_paused == paused and M.slot_runs == runs and epoch_current()
	end
	local queued = _defer(function()
		-- A pause that began after the press: the chord was taken, and only a
		-- script-management action may still run.
		if not current() then
			Logger.info(LOG, "Script chord '%s' no longer runs '%s' — nothing done.", slot_id, action)
			return
		end
		local Gestures = action_catalogue()
		if not Gestures then return end
		Logger.debug(LOG, "Script chord '%s' fired → '%s'.", slot_id, action)
		-- Admission and logging may synchronously revoke this queued source.
		if not current() then return end
		Gestures.execute_action(action, M.binding_id(slot_id))
	end)
	if queued ~= true then
		Logger.error(LOG, "Script chord '%s' could not queue '%s' — the key goes to the application.",
			slot_id, action)
		return false
	end
	return true
end

--- Test seam: forgets what was loaded.
function M._reset()
	_configuration_owner = nil
	_dispatch_generation = _dispatch_generation + 1
	_catalogue = nil
	_binding_catalogue = nil
	_assignments = nil
	_loader.clear()
	_chords_on = nil
	_paused_live = nil
	_carried_text = nil
	_is_paused = NEVER_PAUSED
	_defer = nil
	_pause_epoch = nil
end





-- ========================================
-- ========================================
-- ======= 3/ Scope ownership ports =======
-- ========================================
-- ========================================

--- Resolves the exact chords against a detached configuration.
--- @param document table Decoded configuration.
--- @param written boolean|nil True for the document a scope just wrote: an
---   unassignable slot there is that write's failure and raises.
--- @return table state { assignments, chords_on }
function M.configuration_candidate(document, written)
	local catalogue = assert(action_catalogue(), "script chord action catalogue is unavailable")
	local assignments, chords_on = resolve(document, catalogue, written)
	for id, action in pairs(assignments) do
		assert(type(action) == "string" and (action == "none" or catalogue.is_assignable(action)),
			"invalid script chord assignment: " .. id)
	end
	return { assignments = assignments, chords_on = chords_on }
end

--- Identifies a script chord's parameter binding.
--- @param binding string Runtime binding identity.
--- @return string|nil domain
function M.configuration_domain(binding)
	for _, slot in ipairs(M.slots()) do if binding == M.binding_id(slot.id) then return "script" end end
	return nil
end

--- Captures the current chords under exclusive ownership.
--- @param owner table Exact acquisition token.
--- @return table|nil state
function M.configuration_snapshot(owner)
	if _configuration_owner ~= owner then return nil end
	load_assignments()
	local copy = {}
	for id, action in pairs(_assignments) do copy[id] = action end
	return { assignments = copy, chords_on = _chords_on }
end

--- Applies a complete detached state without writing the source file.
--- @param owner table Exact acquisition token.
--- @param state table Candidate or saved state.
--- @return boolean acknowledged
function M.apply_configuration(owner, state)
	if _configuration_owner ~= owner or type(state) ~= "table" or type(state.assignments) ~= "table"
		or type(state.chords_on) ~= "boolean" then return false end
	local catalogue = action_catalogue()
	if not catalogue then return false end
	local slots, copy = {}, {}
	for _, slot in ipairs(M.slots()) do
		local action = state.assignments[slot.id]
		if type(action) ~= "string" or (action ~= "none" and not catalogue.is_assignable(action)) then return false end
		slots[slot.id], copy[slot.id] = true, action
	end
	for id in pairs(state.assignments) do if not slots[id] then return false end end
	if _loader.failed() then
		-- Nothing was loaded, so no chord was live when a pause began.
		_loader.clear()
	else
		load_assignments()
		keep_live_chords_for_pause()
	end
	_assignments, _chords_on = copy, state.chords_on
	_dispatch_generation = _dispatch_generation + 1
	return true
end

BindingPublication.register("script", "shortcuts.engine.script_chords", M, M.published_binding_catalogue)

return M
