--- shortcuts/engine/tap_keys.lua

--- ==============================================================================
--- MODULE: Number-Row Tap Keys (Linux)
--- DESCRIPTION:
--- The three keys at the edges of the number row, the key left of 1
--- (KEY_GRAVE) and the two right of 0 (KEY_MINUS, KEY_EQUAL), each assignable
--- to any catalogue action. A plain tap runs the action and the key is
--- swallowed; with a modifier held, on the AltGr level, or while the key is
--- unassigned, it reaches the application untouched.
---
--- FEATURES & RATIONALE:
--- 1. Decided in the keyboard hook's consumption callback, the one place this
---    daemon can keep a key from the application: under the grab it is the only
---    path to it. The hook then swallows the release and the auto-repeats of the
---    consumed press too.
--- 2. The action runs on the next loop tick, not inside the callback: the hook
---    is mid-decision about a physical event, and an action that types (send_text)
---    must not start injecting before that decision has returned.
--- 3. The key identity, the order and the default action are shared data
---    (common/shortcuts/data/actions/tap_keys.json and the manifest's
---    shortcuts.tap_keys entries), so the three drivers offer the same keys.
--- 4. The menu names each key by what a tap on it types under the keymap the
---    session has loaded (adapters/keyboard_layout over infra/xkb_keymap), a dead
---    key with a hint, never a fixed AZERTY or Ergopti legend.
--- ==============================================================================

local M = {}
local BindingPublication = require("settings.engine.publication.binding_publication")

local Logger = require("core.logger.engine.shim")
local ConfigOutdated = require("settings.engine.migration.outdated")
local Paths = require("core.fs.engine.paths")
local AiActions = require("shortcuts.engine.ai_actions")
local Manifest = require("menu.engine.manifest_reader")
local TomlCodec = require("core.text.engine.toml_codec")
local TomlWriter = require("core.text.engine.toml_codec.writer")
local ShortcutCatalogue = require("shortcuts.engine.catalogue")
local ConfigKeys = require("settings._generated.keys")

local LOG = "shortcuts.engine.tap_keys"

-- Where the assignments live: one preference per key, so a corrupt entry costs
-- one binding instead of all three.
local PREF_PREFIX = "shortcuts.tap_keys."

-- The modifiers that make a press "not a plain tap". AltGr is one: it selects a
-- layout level, and the key must type that level's character.
local BLOCKING_MODIFIERS = { "ctrl", "shift", "alt", "altgr", "meta" }

-- The shared key list (tap_keys.json) in menu order and its published identity,
-- shared with macOS.
local TapKeys = ShortcutCatalogue.new_tap_keys({
	keys_rel_path = "shortcuts/data/actions/tap_keys.json",
	-- Resolved on every read: tests redirect Paths.shared to a throwaway file.
	resolve_path = function(rel) return Paths.shared(rel) end,
	read = function(path)
		local body, status
		if path then body, status = require("core.text.engine.toml_codec.writer").read_classified(path) end
		if status ~= "ok" then error("tap_keys: cannot read " .. tostring(path)) end
		return body
	end,
	decode = function(body)
		local ok, parsed = pcall(require("core.text.engine.json").decode, body)
		return ok and parsed or nil
	end,
	valid_entry = function(entry) return type(entry.id) == "string" and type(entry.linux) == "number" end,
	invalid_entry_message = "lacks its id or evdev code",
	owner = M,
})

-- tap key id -> action id, read once from config.toml over the manifest defaults.
local _assignments = nil
-- The load owner, built below read_assignments(): get_action() runs on the key
-- path, so a failed read is kept and retried off it (config_load).
local _loader

-- Injected by init(): whether this action may act now (feature on, not paused).
local function NEVER_ACTIVE() return false end
local _is_active = NEVER_ACTIVE

-- Injected by init(): queues a function for the next loop tick.
local _defer = nil
local _pause_epoch = nil
local _configuration_owner = nil
local _dispatch_generation = 0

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
-- ======= 1/ Keys and assignments =========
-- =========================================
-- =========================================

--- The shared key list, read once. A missing or malformed file raises: the
--- menu would otherwise show no tap key and nothing would say why.
--- @return table Array of { id, linux }.
function M.keys() return TapKeys.keys() end

--- Returns only the detached identity of the acknowledged current native source.
--- A changed source withdraws publication; this accessor performs no IO.
--- @return table|nil catalogue
function M.published_binding_catalogue() return TapKeys.published_binding_catalogue() end

--- The binding id a tap key dispatches under.
--- @param id string
--- @return string
function M.binding_id(id) return TapKeys.binding_id(id) end

--- The gestures manager, whose catalogue decides which ids a key may hold.
--- @return table|nil
local function action_catalogue() return ShortcutCatalogue.action_catalogue(Logger, LOG) end

--- Visits exactly the canonical assignments consumed by this owner.
--- @param decoded table Decoded config.toml.
--- @param consume function Consumer receiving key id and value.
local function walk_assignments(decoded, consume)
	-- Another shape is outdated configuration: reported once, walked as empty.
	local shortcuts = ConfigOutdated.settings_table(decoded.shortcuts, { "shortcuts" }, Logger) or {}
	local assignments = ConfigOutdated.settings_table(shortcuts.tap_keys, { "shortcuts", "tap_keys" }, Logger) or {}
	for _, key in ipairs(M.keys()) do
		if assignments[key.id] ~= nil then consume(key.id, assignments[key.id]) end
	end
end

--- Whether a stored tap-key action still names something this build runs.
--- A retired action is outdated configuration: warned about once, run as
--- "none" and offered by the config cleanup, never an error or a refusal.
--- @param id string Tap key id.
--- @param value any Stored value.
--- @param catalogue table Action catalogue owner.
--- @return boolean known
local function stored_action_known(id, value, catalogue)
	if value == "none" or (type(value) == "string" and catalogue.is_assignable(value)) then return true end
	ConfigOutdated.report({ "shortcuts", "tap_keys", id },
		"action '" .. tostring(value) .. "' no longer exists", Logger)
	return false
end

--- Marks exactly the preferences read by the assignment loader. A key whose
--- action no longer exists is left unmarked, so the cleanup offers it.
--- @param decoded table Decoded config.toml.
--- @param mark function Segment-based ownership collector.
function M.mark_config_reads(decoded, mark)
	local catalogue = action_catalogue()
	walk_assignments(decoded, function(id, value)
		-- Without a catalogue nothing can be proved outdated: keep every key.
		if not catalogue or stored_action_known(id, value, catalogue) then
			mark("shortcuts", "tap_keys", id)
		end
	end)
end

--- Reads every assignment from config.toml, or the manifest default.
local function read_assignments()
	local path = require("settings.engine.paths").config("config.toml")
	local content, status, detail = TomlWriter.read_classified(path)
	if status ~= "ok" and status ~= "absent" then
		error("tap_keys: cannot read configuration: " .. tostring(detail))
	end
	local decoded = {}
	if status == "ok" then
		local ok, parsed = pcall(TomlCodec.decode, content)
		if not ok or type(parsed) ~= "table" then
			error("tap_keys: malformed configuration: " .. tostring(parsed))
		end
		decoded = parsed
	end
	local Gestures = action_catalogue()
	local configured = {}
	walk_assignments(decoded, function(id, value)
		if Gestures and not stored_action_known(id, value, Gestures) then value = "none" end
		configured[id] = value
	end)
	local loaded = {}
	for _, key in ipairs(M.keys()) do
		local value = configured[key.id]
		if value == nil then value = Manifest.default_for(PREF_PREFIX .. key.id) end
		if value ~= "none" and not (Gestures and Gestures.is_assignable(value)) then
			Logger.warn(LOG, "Tap key '%s' holds unknown action '%s' — left unassigned.",
				key.id, tostring(value))
			value = "none"
		end
		loaded[key.id] = value
	end
	_assignments = loaded
	Logger.info(LOG, "Tap keys loaded.")
end

_loader = require("shortcuts.engine.config_load").new({
	log = LOG, label = "Tap keys", read = read_assignments,
	loaded = function() return _assignments ~= nil end,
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

--- The action a tap key runs, or "none".
--- @param id string
--- @return string
function M.get_action(id)
	load_assignments()
	return _assignments[id] or "none"
end

--- Assigns an action to a tap key ("none" gives the key back).
--- @param id string
--- @param action_id string
--- @return boolean Whether the assignment was stored.
function M.set_action(id, action_id)
	if _configuration_owner ~= nil then return false end
	load_assignments()
	if _assignments[id] == nil then
		Logger.error(LOG, "set_action(): '%s' is not a tap key — nothing bound.", tostring(id))
		return false
	end
	local Gestures = action_catalogue()
	if action_id ~= "none" and not (Gestures and Gestures.is_assignable(action_id)) then
		Logger.warn(LOG, "set_action(): refusing unknown action '%s' for tap key '%s'.",
			tostring(action_id), id)
		return false
	end
	local path = require("settings.engine.paths").config("config.toml")
	local assignments, generation = _assignments, _dispatch_generation
	local bytes, status = TomlWriter.read_classified(path)
	if status ~= "ok" and status ~= "absent" then return false end
	local ok, expected = pcall(function()
		return M.configuration_candidate((TomlCodec.decode(bytes or ""))).assignments
	end)
	if not ok or type(expected) ~= "table" or _assignments ~= assignments
		or _dispatch_generation ~= generation or _configuration_owner ~= nil then return false end
	for key, value in pairs(assignments) do
		if expected[key] ~= value then
			Logger.warn(LOG, "Tap key configuration changed externally; reload shortcuts before editing.")
			return false
		end
	end
	for key, value in pairs(expected) do if assignments[key] ~= value then return false end end
	local committed, detail = TomlWriter.batch_write(path, {
		{ section = ConfigKeys.KEY.SHORTCUTS_TAP_KEYS, key = id, value = action_id },
	}, nil, { status = status, content = bytes })
	if committed ~= true then
		Logger.error(LOG, "set_action(): could not persist tap key '%s': %s.", id, tostring(detail))
		return false
	end
	_assignments[id] = action_id
	_dispatch_generation = _dispatch_generation + 1
	Logger.info(LOG, "Tap key '%s' → '%s'.", id, action_id)
	return true
end





-- ===========================================
-- ===========================================
-- ======= 2/ The consumption decision =======
-- ===========================================
-- ===========================================

--- Wires the daemon's state in.
--- @param opts table { is_active = fn(action|nil) -> boolean, defer = fn(fn) -> boolean }
---   Optional pause_epoch = fn() -> number identifies the active pause lifetime.
function M.init(opts)
	if _configuration_owner ~= nil then return false end
	if type(opts) ~= "table" or type(opts.is_active) ~= "function" or type(opts.defer) ~= "function" then
		error("tap_keys.init() needs is_active and defer functions")
	end
	if opts.pause_epoch ~= nil and type(opts.pause_epoch) ~= "function" then
		error("tap_keys.init() pause_epoch must be a function")
	end
	_is_active = opts.is_active
	_defer = opts.defer
	_pause_epoch = opts.pause_epoch
end

--- Decides one key press from the keyboard hook's consumption callback.
--- @param detail table { code, mods } as the hook reports it.
--- @return boolean consumed True when the press ran a tap key's action and
---   must not reach the application.
function M.on_key(detail)
	if _configuration_owner ~= nil then return false end
	if type(detail) ~= "table" or type(detail.code) ~= "number" then return false end
	local id = nil
	for _, key in ipairs(M.keys()) do
		if key.linux == detail.code then id = key.id break end
	end
	if not id then return false end
	local mods = type(detail.mods) == "table" and detail.mods or {}
	for _, name in ipairs(BLOCKING_MODIFIERS) do
		if mods[name] then return false end
	end
	-- Initial admission is itself a foreign callback and can revoke this source.
	local generation, active, epoch_reader = _dispatch_generation, _is_active, _pause_epoch
	local epoch
	if epoch_reader then
		local called, value = pcall(epoch_reader)
		if not called or type(value) ~= "number" then return false end
		epoch = value
	end
	local function epoch_current()
		if _pause_epoch ~= epoch_reader then return false end
		if not epoch_reader then return true end
		local called, value = pcall(epoch_reader)
		return called and value == epoch and _pause_epoch == epoch_reader
	end
	local action = M.get_action(id)
	local function current()
		if _configuration_owner ~= nil or generation ~= _dispatch_generation or _is_active ~= active
			or not epoch_current() then return false end
		-- Re-read at delivery: the AI may be switched off between press and run.
		if AiActions.blocked(action) then return false end
		local admitted = active(action)
		return admitted == true and _configuration_owner == nil and generation == _dispatch_generation and _is_active == active
			and epoch_current()
	end
	if action == "none" or not current() then return false end
	if not _defer then
		Logger.error(LOG, "Tap key '%s' pressed before init() — the key is typed instead.", id)
		return false
	end
	local queued = _defer(function()
		if not current() then return end
		local Gestures = action_catalogue()
		if not Gestures then return end
		Logger.debug(LOG, "Tap key '%s' fired → '%s'.", id, action)
		-- Admission and logging may synchronously revoke this queued source.
		if not current() then return end
		Gestures.execute_action(action, M.binding_id(id))
	end)
	if queued ~= true then
		Logger.error(LOG, "Tap key '%s' could not queue '%s' — the key is typed instead.", id, action)
		return false
	end
	return true
end




-- =========================================
-- =========================================
-- ======= 3/ Live key labels ==============
-- =========================================
-- =========================================

--- The key's name in a menu row: what a tap types under the loaded keymap, a
--- dead key's symbol with a hint, or a localized description of its position.
--- @param id string
--- @param layout table The keyboard layout adapter (base_symbol(keycode)).
--- @param i18n table The i18n module.
--- @return string
function M.display_name(id, layout, i18n)
	local code = nil
	for _, key in ipairs(M.keys()) do
		if key.id == id then code = key.linux end
	end
	local symbol = code and layout and type(layout.base_symbol) == "function"
		and layout.base_symbol(code) or nil
	if type(symbol) ~= "table" or type(symbol.text) ~= "string" or symbol.text == "" then
		return i18n.get("menu.shortcuts.tap_keys." .. tostring(id))
	end
	if symbol.dead then
		local template = i18n.get("menu.shortcuts.tap_keys.dead_key")
		local at = template:find("{1}", 1, true)
		if not at then return symbol.text end
		return template:sub(1, at - 1) .. symbol.text .. template:sub(at + 3)
	end
	return symbol.text
end

--- Test seam: forgets what was loaded.
function M._reset()
	_configuration_owner = nil
	_dispatch_generation = _dispatch_generation + 1
	TapKeys.reset()
	_assignments = nil
	_loader.clear()
	_is_active = NEVER_ACTIVE
	_defer = nil
	_pause_epoch = nil
end


--- Resolves the exact tap-key catalogue against a detached configuration.
--- @param document table Decoded configuration.
--- @param written boolean|nil True for the document a scope just wrote: an
---   unassignable key there is that write's failure and raises.
--- @return table state
function M.configuration_candidate(document, written)
	local values, assignments = {}, {}
	local catalogue = assert(action_catalogue(), "tap-key action catalogue is unavailable")
	walk_assignments(document, function(id, value)
		assert(not written or value == "none" or (type(value) == "string" and catalogue.is_assignable(value)),
			"invalid tap-key assignment: " .. id)
		-- The loader's rule: an outdated action runs as "none".
		values[id] = stored_action_known(id, value, catalogue) and value or "none"
	end)
	for _, key in ipairs(M.keys()) do
		local action = values[key.id]
		if action == nil then action = Manifest.default_for(PREF_PREFIX .. key.id) end
		assert(type(action) == "string" and (action == "none" or catalogue.is_assignable(action)), "invalid tap-key assignment: " .. key.id)
		assignments[key.id] = action
	end
	return { assignments = assignments }
end

--- Identifies an actual tap-key parameter binding from the key catalogue.
--- @param binding string Runtime binding identity.
--- @return string|nil domain
function M.configuration_domain(binding)
	for _, key in ipairs(M.keys()) do if binding == M.binding_id(key.id) then return "tap_key" end end
	return nil
end

--- Captures the current desired assignments under exclusive ownership.
--- @param owner table Exact acquisition token.
--- @return table|nil state
function M.configuration_snapshot(owner)
	if _configuration_owner ~= owner then return nil end
	load_assignments()
	local copy = {}
	for id, action in pairs(_assignments) do copy[id] = action end
	return { assignments = copy }
end

--- Applies a complete detached tap map without writing the source file.
--- @param owner table Exact acquisition token.
--- @param state table Candidate or saved state.
--- @return boolean acknowledged
function M.apply_configuration(owner, state)
	if _configuration_owner ~= owner or type(state) ~= "table" or type(state.assignments) ~= "table" then return false end
	local keys, copy = {}, {}
	local catalogue = action_catalogue()
	if not catalogue then return false end
	for _, key in ipairs(M.keys()) do
		local action = state.assignments[key.id]
		if type(action) ~= "string" or (action ~= "none" and not catalogue.is_assignable(action)) then return false end
		keys[key.id], copy[key.id] = true, action
	end
	for id in pairs(state.assignments) do if not keys[id] then return false end end
	_assignments = copy
	_loader.clear()
	_dispatch_generation = _dispatch_generation + 1
	return true
end

BindingPublication.register(ShortcutCatalogue.TAP_OWNER, ShortcutCatalogue.TAP_MODULE, M, M.published_binding_catalogue)


--- Captures the actual plain-tap claims and their canonical source/runtime epoch.
function M.capture_collision_inventory()
	load_assignments()
	if _configuration_owner ~= nil then return nil end
	local Routes = require("settings.engine.paths")
	local route, read, factory = Routes.config, TomlWriter.read_classified, M.capture_collision_inventory
	local path = route("config.toml")
	local bytes, status = read(path)
	if status ~= "ok" and status ~= "absent" then return nil end
	local expected = M.configuration_candidate((TomlCodec.decode(bytes or ""))).assignments
	local actual, keys, epoch, active = _assignments, TapKeys.loaded_keys(), _dispatch_generation, _is_active
	local key_source = {}; for index, key in ipairs(keys) do key_source[index] = { row = key, id = key.id, code = key.linux } end
	local function runtime()
		if not rawequal(package.loaded["shortcuts.engine.tap_keys"], M) or _configuration_owner ~= nil
			or _dispatch_generation ~= epoch or not rawequal(_assignments, actual) or not rawequal(TapKeys.loaded_keys(), keys)
			or _is_active ~= active or not rawequal(package.loaded["settings.engine.paths"], Routes)
			or Routes.config ~= route or TomlWriter.read_classified ~= read or M.capture_collision_inventory ~= factory then return false end
		if #keys ~= #key_source then return false end
		for index, key in ipairs(keys) do
			local saved = key_source[index]
			if not saved or not rawequal(saved.row, key) or saved.id ~= key.id or saved.code ~= key.linux then return false end
		end
		for key, value in pairs(actual) do if expected[key] ~= value then return false end end
		for key, value in pairs(expected) do if actual[key] ~= value then return false end end
		return true
	end
	local enabled = active() == true
	local admitted = {}
	for id, action in pairs(actual) do admitted[id] = active(action) == true end
	local function admission_current()
		if (active() == true) ~= enabled then return false end
		for id, action in pairs(actual) do
			if (active(action) == true) ~= admitted[id] then return false end
		end
		return true
	end
	local function current()
		if not runtime() or route("config.toml") ~= path or not admission_current() then return false end
		local content, classification = read(path)
		return content == bytes and classification == status and route("config.toml") == path
			and admission_current() and runtime()
	end
	if not current() then return nil end
	local claims = {}
	for _, key in ipairs(keys) do
		if enabled and admitted[key.id] and actual[key.id] ~= "none" then
			claims[#claims + 1] = { kind = "chord", binding = M.binding_id(key.id), code = key.linux, mods = {} }
		end
	end
	if not current() then return nil end
	return { claims = claims, path = path, content = bytes, status = status, current = current, sealed = runtime }
end

return M
