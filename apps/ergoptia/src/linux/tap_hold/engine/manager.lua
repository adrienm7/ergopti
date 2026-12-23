--- tap_hold/engine/manager.lua

--- ==============================================================================
--- MODULE: Tap-Hold Manager (Linux)
--- DESCRIPTION:
--- Owns the daemon's tap-hold engine: loads the configuration, installs the
--- engine in the keyboard hook, runs the tap actions, and takes it out again on
--- pause or when the feature is switched off.
---
--- FEATURES & RATIONALE:
--- 1. One owner for "is a tap-hold active right now": the runtime switch, the
---    config.toml [tap_holds] enabled row and the daemon's pause all meet in
---    _apply(), so none of them can leave a half-installed engine. The keys come
---    from tap_hold.toml, the switch and the timings from the config.toml
---    beside it: every source guard covers the bytes of both files.
--- 2. Every change goes through the hook's set_remapper(), which releases what
---    the previous engine held first — switching off or pausing while CapsLock
---    is down cannot leave Ctrl pressed.
--- 3. reload() re-reads the files and swaps the engine live: a change made from
---    the tray takes effect on the next keystroke, with no process to restart.
--- ==============================================================================

local M = {}
local TableUtil = require("core.text.engine.table_util")

local Logger = require("core.logger.engine.shim")
local NativePath = require("core.fs.engine.native_path")
local Config = require("tap_hold.engine.loader")
local Engine = require("tap_hold.engine.engine")
local Combinations = require("shortcuts.engine.key_combinations")
local AiActions = require("shortcuts.engine.ai_actions")
local original_combination_constructor = Combinations.new
local original_combination_instance_current = Combinations.instance_is_current
local BindingIdentity = require("settings.engine.publication.binding_identity")
local BindingPublication = require("settings.engine.publication.binding_publication")
local original_combination_catalogue = BindingIdentity.combination_binding_catalogue
local original_engine_constructor = Engine.new
local ReleasePartners = require("tap_hold.engine.release_partners")
local original_config_load, original_config_document = Config.load, Config.load_document
local NativeCatalogue = require("_generated.action_catalogue")
local PairModule = require("keyboard.engine.keys.combination_engine")
-- A private original constructor port; later module export replacements are refused.
local CombinationEngine = { new = PairModule.new }
local original_pair_constructor = CombinationEngine.new
local Timings = require("core.timing.engine.timings")
local HoldOptions = require("tap_hold.engine.hold_options")
local EmitActions = require("_generated.gesture_emit_actions")
local ScriptActions = require("shortcuts.engine.script_actions")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local NavLayer = require("keyboard.engine.layers.nav_layer")
local Outdated = require("settings.engine.migration.outdated")
local Codec = require("core.text.engine.toml_codec")

local LOG = "tap_hold.engine.manager"
local MS_PER_SECOND = 1000


-- =========================================
-- =========================================
-- ======= 1/ State ========================
-- =========================================
-- =========================================

-- Weak-key values never retain their engine key (including the bare engine).
-- A source observation is configured-map provenance, not Hook installation.
local nav_builds = setmetatable({}, { __mode = "k" })
local nav_maps = setmetatable({}, { __mode = "k" })
local original_nav_load, original_nav_capture = NavLayer.load, NavLayer.capture_source_observation
local original_shared_root = Paths.shared_root
local original_input_arm_state = Engine.input_arm_state
local original_codec_decode = Codec.decode
local nav_engine_ports = {}
local NAV_ENGINE_PORT_NAMES = { "new", "process", "tick", "handles", "release_all", "input_arm_state" }
for _, name in ipairs(NAV_ENGINE_PORT_NAMES) do
	nav_engine_ports[name] = Engine[name]
end

local function nav_ports_current()
	if not rawequal(package.loaded["keyboard.engine.layers.nav_layer"], NavLayer) or getmetatable(NavLayer) ~= nil
		or rawget(NavLayer, "load") ~= original_nav_load
		or type(original_nav_capture) ~= "function" or rawget(NavLayer, "capture_source_observation") ~= original_nav_capture
		or not rawequal(package.loaded["core.fs.engine.paths"], Paths) or rawget(Paths, "shared_root") ~= original_shared_root
		or not rawequal(package.loaded["core.text.engine.toml_codec"], Codec) or rawget(Codec, "decode") ~= original_codec_decode
		or not rawequal(package.loaded["tap_hold.engine.engine"], Engine) or getmetatable(Engine) ~= nil
		or not rawequal(package.loaded["keyboard.engine.keys.combination_engine"], PairModule)
		or rawget(PairModule, "new") ~= original_pair_constructor then return false end
	for _, name in ipairs(NAV_ENGINE_PORT_NAMES) do
		local port = nav_engine_ports[name]
		if type(port) ~= "function" or rawget(Engine, name) ~= port then return false end
	end
	return true
end

local function nav_mapping_current(engine, record)
	if not record or record.unavailable or not nav_ports_current()
		or type(record.observation) ~= "table" or getmetatable(record.observation) ~= nil
		or rawget(record.observation, "current") ~= record.current
		or rawget(record.observation, "sealed") ~= record.sealed or record.sealed() ~= true then return false end
	local base, base_metatable = record.base[1], record.base[2]
	local metatable, index = record.metatable[1], record.metatable[2]
	if not base or not base_metatable or not rawequal(getmetatable(base), base_metatable)
		or rawget(base_metatable, "__index") ~= Engine or not rawequal(rawget(base, "nav_layer"), record.map)
		or not metatable or not index or not rawequal(getmetatable(engine), metatable)
		or rawget(metatable, "__index") ~= index then return false end
	if record.wrapped then
		-- The genuine base was captured before wrapping, retained only weakly.
		-- No wrapper getter or native installation observation is invoked here.
		return record.empty and type(index) == "function" and rawget(engine, "nav_layer") == nil
			and record.sealed() == true
	end
	if not rawequal(base, engine) or index ~= Engine then return false end
	if record.empty then return true end
	if rawget(engine, "has_combinations")
		or rawget(engine, "input_arm_state") ~= nil
		or rawget(engine, "layer_depth") ~= 0 or rawget(engine, "undecided") ~= nil
		or rawget(engine, "one_shot_until") ~= nil then return false end
	for _, field in ipairs({ "held", "layer_keys", "key_refs", "physical_down", "native_keys", "instant_down",
		"one_shot_keys", "one_shot_swallowed", "passed_down", "modifiers_down" }) do
		local value = rawget(engine, field)
		if type(value) ~= "table" or getmetatable(value) ~= nil or next(value) ~= nil then return false end
	end
	local observed, state = pcall(original_input_arm_state, engine)
	return observed and state == nil
end

local _initialized = false
local _hook = nil            -- The keyboard hook the engine is installed in.
local _native_hook = nil     -- Request receiver only; no native authority snapshot.
local _execute_action = nil  -- Runs a catalogue action by name.
local _dry_run = false       -- Keeps native remaps while refusing catalogue payloads.
local _action_names = nil    -- The action catalogue's ids.
local _on_text_injected = nil -- Told of text the injector typed for a one-shot.
local _defaults_path = nil
local _user_path = nil
local _config_path = nil     -- The config.toml beside _user_path: switch and timings.
local _loaded = nil          -- Config.load() result.
local _engine = nil          -- Built from _loaded; nil when there is nothing to run.
local _one_shot = nil        -- The shared one-shot Shift results, read with _loaded.
local _enabled = true        -- The runtime feature switch (« Disable all »).
local _paused = false        -- The daemon's pause.
local _game = false          -- A game has the focus: its keys skip every tap-hold (« Touches de jeu »).
local _combinations = nil
local _installed_engine = nil
local _generation = 0        -- Revokes queued actions across runtime installations.
local _tap_copy = nil        -- Checks each tap's copy (keyboard/engine/tap_copy.lua).

local _copies_once = nil     -- Whether the focus is a terminal, whose copy is never sent again.

-- The catalogue action whose tap is checked against the clipboard.
local COPY_ACTION = "copy"
local managed_options = setmetatable({}, { __mode = "k" })
local managed_owners = setmetatable({}, { __mode = "k" })


-- =========================================
-- =========================================
-- ======= 2/ Internals ====================
-- =========================================
-- =========================================

--- Runs one tap action: the engine returns the catalogue actions it cannot
--- express as key events of its own, and the one-shot Shift's results the
--- layout has no key for, which the injector types. The injector's text never
--- reaches the hotstring engine, so the daemon is told to reset its buffer, as
--- after its other injections.
--- @param action string|table A catalogue action id, or { type_text }.
--- @param binding string|nil Exact key identity returned with a catalogue tap.
local function _run_tap(action, binding)
	-- This is intent, not an ACK: only Hook's original live-frame controller
	-- can mint and publish the input arm. Late public exports grant no authority.
	if action == "one_shot_shift" then return action end
	-- CapsWord is an ordinary catalogue action, as on Windows: the executor
	-- toggles the shortcuts manager's session, the one the tray row shows,
	-- which locks CapsLock and ends on the [shortcuts.caps_word] settings.
	if type(action) == "table" then
		local ok, result = pcall(function()
			return require("hotstrings.engine.injector").inject(0, action.type_text)
		end)
		if not ok or type(result) ~= "table" or not result.ok then
			Logger.error(LOG, "The one-shot Shift could not type its result: %s.",
				tostring(ok and type(result) == "table" and result.error or result))
			return false
		end
		_on_text_injected(action.type_text)
		return true
	end
	-- A logging sink may synchronously revoke or republish the engine. Capture
	-- its Manager before the callback, then join again before the irreversible
	-- action. Pair taps additionally retain their original configured source.
	local pair_current, tap_current
	local execute = _execute_action
	if type(binding) == "string" and binding:match("^combination__") then
		local combinations, engine, generation = _combinations, _engine, _generation
		if type(combinations) ~= "table" or type(combinations.capture_runtime) ~= "function" then return false end
		local captured, guard = pcall(combinations.capture_runtime)
		if not captured or type(guard) ~= "function" then return false end
		pair_current = function()
			local checked, current = pcall(guard)
			return checked and current == true and _initialized and not _paused
				and rawequal(_combinations, combinations) and rawequal(_engine, engine)
				and _generation == generation and _execute_action == execute
		end
		if not pair_current() then return false end
	else
		local loaded, engine, generation = _loaded, _engine, _generation
		tap_current = function()
			return _initialized and not _paused and _enabled and loaded ~= nil and loaded.enabled
				and engine ~= nil and rawequal(_loaded, loaded) and rawequal(_engine, engine)
				and rawequal(_installed_engine, engine) and _generation == generation and _execute_action == execute
		end
		if not tap_current() then return false end
	end
	-- Re-read at delivery: the AI may be switched off between the key and its run.
	if AiActions.blocked(action) then
		Logger.debug(LOG, "Tap action '%s' held back: the AI is off.", action)
		return false
	end
	Logger.debug(LOG, "Tap action '%s'.", action)
	require("shortcuts.engine.caps_word_auto_off").tell_action(action)
	if pair_current and not pair_current() then return false end
	if tap_current and not tap_current() then return false end
	local source = binding or "tap_hold"
	local ok, err
	-- A dry run keeps the physical remap and touches no clipboard at all, not
	-- even its counter: the copy is sent unchecked there. So is a terminal's:
	-- a tap with nothing selected must not strike its copy key twice.
	if action == COPY_ACTION and _tap_copy then _tap_copy:stop() end
	if action == COPY_ACTION and _tap_copy and not _dry_run and not _copies_once() then
		-- The copy is checked against the clipboard's change counter and sent
		-- once more when it did not land (keyboard/engine/tap_copy.lua).
		ok, err = pcall(_tap_copy.run, _tap_copy, source, function()
			local sent, send_err = pcall(execute, action, source)
			if not sent then error(send_err, 0) end
			return send_err
		end, tap_current or pair_current)
	else
		ok, err = pcall(execute, action, source)
	end
	if not ok then
		Logger.error(LOG, "Tap action '%s' failed: %s.", action, tostring(err))
		return false
	end
	return err ~= false
end

--- Builds the copy owner over the live clipboard, timer and notifier.
--- @param execute function The catalogue executor init() was handed.
--- @return table owner keyboard/engine/tap_copy.lua
local function build_tap_copy(execute, capture_destination)
	return require("keyboard.engine.tap_copy").new({
		verify_ms = Timings.ms("tap_hold", "copy_verify_ms"),
		read_counter = function() return require("clipboard.adapters.clipboard").change_counter() end,
		capture_destination = function()
			if type(capture_destination) ~= "function" then return nil end
			return capture_destination()
		end,
		-- The retry runs on a timer: only while this initialisation still owns the
		-- executor and the daemon is not paused.
		send_copy = function()
			if not _initialized or _paused or _execute_action ~= execute then return false end
			local called, result = pcall(execute, COPY_ACTION, "tap_hold")
			return called and result ~= false
		end,
		after = function(delay_ms, callback)
			local handle = require("core.events.timer_scheduler").after(delay_ms / MS_PER_SECOND, callback)
			return handle.armed == true and handle or nil
		end,
		cancel = function(handle) require("core.events.timer_scheduler").cancel(handle) end,
		log = function(level, fmt, ...) Logger[level](LOG, fmt, ...) end,
		warn_user = function()
			local sent_ok, sent = pcall(require("platform.system.notifier").send,
				require("core.i18n.engine.i18n").get("notify.tap_hold.copy_failed"), { level = "warning" })
			if not sent_ok or sent == false then
				Logger.error(LOG, "Copy failure notice was not delivered: %s.", tostring(sent))
			end
		end,
	})
end

--- Revokes a pending copy retry after physical input or pointer navigation.
function M.observe_copy_activity()
	if _tap_copy then _tap_copy:activity() end
end

--- Reads what the one-shot Shift types for a character, from the table the
--- Windows driver reads too (_shared/tap_hold/data/one_shot_shift.json).
--- @return table { results = { [char] = result }, magic_key_result = string }
local function _read_one_shot()
	local path = Paths.shared("tap_hold/data/one_shot_shift.json")
	local fh = require("core.fs.engine.regular_file_reader").open_source(path)
	if not fh then error("the one-shot Shift results are unreadable: " .. tostring(path), 0) end
	local read_ok, raw = pcall(fh.read, fh, "*a")
	local close_ok, closed = pcall(fh.close, fh)
	if not read_ok or type(raw) ~= "string" or not close_ok or closed ~= true then
		error("the one-shot Shift results are unreadable: " .. tostring(path), 0)
	end
	local ok, data = pcall(Json.decode, raw)
	if not ok or type(data) ~= "table" or type(data.results) ~= "table" or type(data.magic_key_result) ~= "string" then
		error("the one-shot Shift results are malformed: " .. tostring(path), 0)
	end
	local results = {}
	for _, entry in ipairs(data.results) do results[entry.char] = entry.result end
	return { results = results, magic_key_result = data.magic_key_result }
end

--- What the one-shot Shift types for `char` instead of its capital, if
--- anything: the magic key's result, before any result the character has (the
--- magic key is the user's choice), or its shared result.
--- @param char string
--- @return string|nil
local function _one_shot_result(char)
	if char == require("hotstrings.engine.magic_key").get() then return _one_shot.magic_key_result end
	return _one_shot.results[char]
end

--- Whether the engine should be in the hook now.
--- @return boolean
local function _active()
	return not _paused and not (_combinations and _combinations.configuration_pending()) and _engine ~= nil and _loaded ~= nil
		and ((_enabled and _loaded.enabled and not _game) or (_combinations and _combinations.has_bindings()))
end

local function _pair_thresholds(loaded)
	local thresholds = {}
	for _, row in ipairs(loaded.catalog) do
		local key = loaded.keys[row.id]
		thresholds[row.id] = math.floor((key and key.time_activation_seconds or loaded.global_seconds) * MS_PER_SECOND + 0.5)
	end
	return thresholds
end


-- Only this construction path records a saved/public pending configuration.
-- SourceOwner still owns disk/state currency; it cannot enroll a caller's
-- catalogue by merely returning a normalized options object.
local copy_fields = TableUtil.deep_copy
local function fields_equal(value,captured)
 if type(value)~="table" or type(captured)~="table" then return value==captured end
 if getmetatable(value)~=nil then return false end
 for key,item in pairs(captured) do if not fields_equal(value[key],item) then return false end end
 for key in pairs(value) do if captured[key]==nil then return false end end
 return true
end

--- Whether this action is a physical remap or an admitted lifecycle command.
--- @param action string Configured action id.
--- @return boolean admitted
local function action_admitted(action)
	return not _dry_run or action == "" or action == "none" or action == "one_shot_shift" or action == "caps_word"
		or Engine.KEY_TAPS[action] ~= nil or EmitActions[action] ~= nil or ScriptActions.is_script_action(action)
end
local original_engine_key_codes = copy_fields(rawget(Engine, "KEY_CODES"))
local catalogue_snapshot=copy_fields(rawget(NativeCatalogue,"actions"))
local function managed_owner_current(loaded,combinations)
 local issuer=managed_owners[combinations]
 return issuer~=nil and issuer.loaded==loaded and getmetatable(combinations)==nil
  and rawget(combinations,"engine_options")==issuer.engine_options
  and fields_equal(loaded.catalog,issuer.catalogue) and fields_equal(loaded.keys,issuer.keys)
  and fields_equal(loaded.hold_picker,issuer.holds)
end
--- Observes only the original complete logical key catalogue and its issuer.
--- Pause, installed hooks, enabled assignments and physical frames grant no rights.
--- @param owner table Exact original Manager-created combinations owner.
--- @return boolean current No action callbacks, native operations, registration or IO.
function M.managed_combination_catalogue_current(owner)
	local issuer = type(owner) == "table" and managed_owners[owner] or nil
	return issuer ~= nil and _initialized and type(_loaded) == "table" and getmetatable(_loaded) == nil
		and rawequal(owner, _combinations) and type(owner) == "table"
		and getmetatable(M) == nil and rawequal(package.loaded["tap_hold.engine.manager"], M)
		and getmetatable(Combinations) == nil
		and rawequal(package.loaded["shortcuts.engine.key_combinations"], Combinations)
		and rawget(Combinations, "new") == original_combination_constructor
		and rawget(Combinations, "instance_is_current") == original_combination_instance_current
		and original_combination_instance_current(owner, issuer.catalogue) == true
		and rawequal(package.loaded["tap_hold.engine.loader"], Config)
		and rawequal(package.loaded["tap_hold.engine.engine"], Engine)
		and getmetatable(Engine) == nil and rawget(Engine, "new") == original_engine_constructor
		and fields_equal(rawget(Engine, "KEY_CODES"), original_engine_key_codes)
		and getmetatable(Config) == nil and rawget(Config, "load") == original_config_load
		and rawget(Config, "load_document") == original_config_document
		and managed_owner_current(_loaded, owner)
end
local original_logical_catalogue_current = M.managed_combination_catalogue_current

--- Returns a detached complete logical publication from the original build issuer.
--- @return table|nil catalogue Withdrawn ownership remains unjudged without IO.
function M.published_binding_catalogue()
	if not BindingPublication.owner_is_current("combination", "tap_hold.engine.manager", M)
		or rawget(M, "managed_combination_catalogue_current") ~= original_logical_catalogue_current
		or not original_logical_catalogue_current(_combinations)
		or not rawequal(package.loaded["settings.engine.publication.binding_identity"], BindingIdentity)
		or getmetatable(BindingIdentity) ~= nil
		or rawget(BindingIdentity, "combination_binding_catalogue") ~= original_combination_catalogue then return nil end
	local issuer = managed_owners[_combinations]
	local okay, catalogue = pcall(original_combination_catalogue, issuer.catalogue)
	return okay and catalogue or nil
end

local function pair_options(loaded,combinations)
 local issuer=assert(managed_owners[combinations],"original managed pair constructor required")
 assert(issuer.loaded==loaded and getmetatable(combinations)==nil
  and rawget(combinations,"engine_options")==issuer.engine_options
  and fields_equal(loaded.catalog,issuer.catalogue) and fields_equal(loaded.keys,issuer.keys)
  and fields_equal(loaded.hold_picker,issuer.holds),"managed pair getter or loaded catalogue changed")
 local configured=issuer.engine_options(_pair_thresholds(loaded))
 managed_options[configured]={owner=combinations,loaded=loaded,catalogue=copy_fields(loaded.catalog),
  keys=copy_fields(loaded.keys),holds=copy_fields(loaded.hold_picker),options_getter=issuer.engine_options,
  action_names=_action_names,execute_action=_execute_action}
 -- Original options are sealed by their source owner. A separate projection
 -- can remove payloads before consumption without changing their authority.
 local projection
 if _dry_run then
  projection={taps={},chords=configured.chords and {} or nil}
  for pair,action in pairs(configured.taps) do projection.taps[pair]=action_admitted(action) and action or "none" end
  for pair,action in pairs(configured.chords or {}) do projection.chords[pair]=action_admitted(action) and action or "none" end
 end
 return configured,projection
end
--- Observes only an original Manager-created configuration after installation.
--- @param owner table Original private combinations owner.
--- @param configured table Exact original options object.
--- @return boolean current No allocation, callbacks, registration or IO.
function M.managed_pair_options_current(owner,configured)
 local record=managed_options[configured]
 if record==nil or type(_loaded)~="table" or getmetatable(_loaded)~=nil or type(configured)~="table"
  or getmetatable(configured)~=nil or type(configured.chords)~="table" or getmetatable(configured.chords)~=nil then return false end
 -- A trusted callback's true/extra name is not an original catalogue action.
 for _,action in pairs(configured.chords) do
  if action~="none" and catalogue_snapshot[action]==nil then return false end
 end
 return getmetatable(M)==nil and rawequal(package.loaded["tap_hold.engine.manager"],M)
  and record~=nil and rawequal(record.owner,owner) and rawequal(_combinations,owner) and rawequal(record.loaded,_loaded)
  and rawequal(record.engine,_engine) and rawequal(_installed_engine,_engine) and record.generation==_generation
  and _initialized and not _paused and rawequal(_hook,_native_hook) and type(_native_hook)=="table"
  and rawequal(package.loaded["shortcuts.engine.key_combinations"],Combinations)
  and rawget(Combinations,"new")==original_combination_constructor
  and rawget(Engine,"new")==original_engine_constructor
  and rawequal(package.loaded["tap_hold.engine.engine"],Engine)
  and rawequal(package.loaded["keyboard.engine.keys.combination_engine"],PairModule)
  and rawget(PairModule,"new")==original_pair_constructor
  and rawequal(package.loaded["tap_hold.engine.loader"],Config)
  and rawget(Config,"load")==original_config_load and rawget(Config,"load_document")==original_config_document
  and rawequal(package.loaded["_generated.action_catalogue"],NativeCatalogue)
  and fields_equal(rawget(NativeCatalogue,"actions"),catalogue_snapshot)
  and getmetatable(owner)==nil and rawget(owner,"engine_options")==record.options_getter
  and _action_names==record.action_names and _execute_action==record.execute_action
  and fields_equal(_loaded.catalog,record.catalogue) and fields_equal(_loaded.keys,record.keys)
  and fields_equal(_loaded.hold_picker,record.holds)
end


--- Selects original pending-input receivers; the Hook alone issues their tokens
--- during genuine dispatch. No table-normalized settings or Boolean lends rights.
local function _buffered_ports()
	if _hook ~= _native_hook or type(_native_hook) ~= "table" then return nil end
	local ports = {}
	for _,name in ipairs({"capture_buffered_input","buffered_input_current","buffered_input_view"}) do
		local port = rawget(_native_hook,name)
		if type(port) ~= "function" then return nil end
		ports[name]=port
	end
	return ports
end

--- Installs or removes the engine to match the current state.
local original_roll_runtime, original_roll_tap, original_roll_get_tap, original_roll_is_active
local cached_roll_proof
local function roll_ports_current()
	return rawequal(package.loaded["tap_hold.engine.manager"], M)
		and type(original_roll_runtime) == "function" and type(original_roll_tap) == "function"
		and type(original_roll_get_tap) == "function" and type(original_roll_is_active) == "function"
		and rawget(M, "is_active") == original_roll_is_active
		and rawget(M, "capture_configuration_edit") == original_roll_runtime
		and rawget(M, "capture_tap_action") == original_roll_tap and rawget(M, "get_tap_action") == original_roll_get_tap
end
local function roll_capture_runtime()
	if not roll_ports_current() then return nil end
	local cached = cached_roll_proof
	if cached and cached.current() == true then return cached end
	cached_roll_proof = nil
	local combinations = _combinations
	local issuer = combinations and managed_owners[combinations]
	local capture = issuer and issuer.capture_collision_inventory
	if type(capture) ~= "function" or rawget(combinations, "capture_collision_inventory") ~= capture
		or not original_logical_catalogue_current(combinations) then return nil end
	local runtime = original_roll_runtime()
	local loaded = _loaded
	if type(runtime) ~= "function" or type(loaded) ~= "table" then return nil end
	local generation, engine, installed, enabled, file_enabled = _generation, _engine, _installed_engine, _enabled, loaded.enabled
	local path, defaults = _user_path, _defaults_path
	local keys_ref, rolls_ref, catalog_ref, holds_ref = loaded.keys, loaded.roll_keys, loaded.catalog, loaded.hold_picker
	local one_shot_ms = loaded.one_shot_timeout_ms
	local lone, rolls, catalog, holds, keys = loaded.lone_tap_max_ms, copy_fields(loaded.roll_keys),
		copy_fields(loaded.catalog), copy_fields(loaded.hold_picker), copy_fields(loaded.keys)
	local inventory = capture()
	local source_current = type(inventory) == "table" and rawget(inventory, "current") or nil
	local source_sealed = type(inventory) == "table" and rawget(inventory, "sealed") or nil
	if type(source_current) ~= "function" or type(source_sealed) ~= "function" then return nil end
	local function sealed()
		return roll_ports_current() and _initialized and not _paused and _generation == generation
			and rawequal(_engine, engine) and rawequal(_installed_engine, installed) and _enabled == enabled
			and _user_path == path and _defaults_path == defaults and rawequal(_loaded, loaded)
			and loaded.enabled == file_enabled and loaded.lone_tap_max_ms == lone
			and loaded.one_shot_timeout_ms == one_shot_ms
			and rawequal(loaded.keys, keys_ref) and rawequal(loaded.roll_keys, rolls_ref)
			and rawequal(loaded.catalog, catalog_ref) and rawequal(loaded.hold_picker, holds_ref)
			and rawequal(_combinations, combinations) and rawget(combinations, "capture_collision_inventory") == capture
			and rawget(inventory, "current") == source_current and rawget(inventory, "sealed") == source_sealed
			and source_sealed() == true
	end
	local function complete()
		return fields_equal(loaded.keys, keys) and fields_equal(loaded.roll_keys, rolls)
			and fields_equal(loaded.catalog, catalog) and fields_equal(loaded.hold_picker, holds)
			and original_logical_catalogue_current(combinations)
	end
	local function current()
		return sealed() and complete() and runtime() == true and source_current() == true and complete() and sealed()
	end
	if not current() then return nil end
	local proof = { current = current, sealed = sealed }
	cached_roll_proof = proof
	return proof
end
local function roll_capture_tap(binding, action)
	if not roll_ports_current() then return nil end
	local key = type(binding) == "string" and binding:match("^tap_hold__(.+)$") or nil
	local runtime = cached_roll_proof
	if not key or type(runtime) ~= "table" or type(runtime.current) ~= "function"
		or type(runtime.sealed) ~= "function" or runtime.current() ~= true then return nil end
	local generation, engine, loaded = _generation, _engine, _loaded
	local function sealed()
		return roll_ports_current() and runtime == cached_roll_proof and runtime.sealed() == true
			and _initialized and not _paused and _enabled and _generation == generation
			and rawequal(_engine, engine) and rawequal(_loaded, loaded) and original_roll_get_tap(key) == action
	end
	local function current() return sealed() and runtime.current() == true and sealed() end
	if not current() then return nil end
	return { current = current, sealed = sealed }
end
local function roll_ports()
	return { capture_runtime = roll_capture_runtime, capture_tap = roll_capture_tap, current = roll_ports_current }
end

local function engine_has_roll(engine)
	if type(engine) ~= "table" or type(engine.by_code) ~= "table" then return false end
	for _, config in pairs(engine.by_code) do
		if type(config) == "table" and config.roll == true then return true end
	end
	return false
end

local function _apply()
	_generation = _generation + 1
	local function install(engine, on_tap)
		local result = _hook.set_remapper(engine, on_tap)
		if result ~= false then _installed_engine = engine end
		return result
	end
	if _combinations and not managed_owner_current(_loaded,_combinations) then return false end
	if _engine and _combinations and _combinations.has_bindings() and not _engine.has_combinations then
		if install(nil) == false then return false end
		local configured, projection = pair_options(_loaded,_combinations)
		_engine = CombinationEngine.new(_engine, configured, _buffered_ports(), projection, roll_ports())
	end
	if _engine and _engine.has_combinations then
		if install(nil) ~= true then return false end
		local configured, projection = pair_options(_loaded,_combinations)
		if _engine:configure(configured, _buffered_ports(), projection, roll_ports()) ~= true then return false end
		if _engine:set_tap_holds_enabled(_enabled and _loaded.enabled and not _game) ~= true then return false end
	end
	if _active() then
		local installed = install(_engine, _run_tap)
		if installed == false or _engine.has_combinations and installed ~= true then return false end
	else
		if install(nil) == false then return false end
	end
	_installed_engine = _active() and _engine or nil
	for _,record in pairs(managed_options) do
		if record.owner==_combinations and record.loaded==_loaded then
			record.engine,record.generation=_installed_engine,_generation
		end
	end
	if _combinations then Combinations.set_instance(_combinations) end
	return true
end

--- The ids a tap can be set to, as a set: the key taps the engine types
--- itself, the one-shot Shift, and every catalogue action this driver runs.
--- @return table id -> true
local function _tap_action_set()
	local set = { one_shot_shift = true }
	for id in pairs(Engine.KEY_TAPS) do set[id] = true end
	for id in pairs(EmitActions) do set[id] = true end
	for _, id in ipairs(_action_names()) do
		if type(id) == "string" and id ~= "" then set[id] = true end
	end
	set.none = nil
	return set
end

--- Warns about every tap the configuration asks for that this driver cannot
--- run: the key would otherwise hold as configured and do nothing on a tap,
--- with the only trace a DEBUG line at each press. A tap the user's file
--- names is an outdated entry (a retired action, or one only another driver
--- runs): warned once, naming the file, not at every reload.
local function _warn_unsupported_taps(loaded)
	local supported = _tap_action_set()
	for _, entry in ipairs(loaded.catalog) do
		local key_id = entry.id
		local key = loaded.keys[key_id]
		local tap = key and key.enabled ~= false and key.tap_action
		if type(tap) == "string" and tap ~= "" and tap ~= "none" and not supported[tap] then
			if (loaded.user_fields[key_id] or {}).tap_action then
				Outdated.report_in_file(loaded.user_path, { "tap_hold", "keys", key_id, "tap_action" },
					"this driver runs no tap action '" .. tap .. "'; the tap does nothing")
			else
				Logger.warn(LOG, "Tap-hold key '%s': tap action '%s' has no Linux implementation — its tap does nothing.",
					key_id, tap)
			end
		end
	end
end

--- Raises unless the catalogue's Linux column is exactly the keys the engine
--- has an evdev code for: a listed key the engine cannot remap would be a tray
--- row that does nothing, an unlisted one a key the tray cannot reach.
--- @param catalog table The loader's `catalog`, this driver's column.
local function _check_catalog(catalog)
	local listed = {}
	for _, entry in ipairs(catalog) do
		if not Engine.KEY_CODES[entry.id] then
			error(string.format("[tap_hold.catalog] lists '%s', which the Linux engine cannot remap", entry.id), 0)
		end
		listed[entry.id] = true
	end
	for key_id in pairs(Engine.KEY_CODES) do
		if not listed[key_id] then
			error(string.format("[tap_hold.catalog] has no Linux entry for the engine's key '%s'", key_id), 0)
		end
	end
end

--- Builds a fresh engine from a loaded configuration; the old one stays until
--- the caller publishes the result and calls _apply().
--- @param loaded table Config.load() or Config.load_document() result.
--- @param boot boolean|nil Whether this is the initial daemon load.
--- @return table loaded, table one_shot, table engine
local function _build(loaded, boot)
 local issued={loaded=loaded,catalogue=copy_fields(loaded.catalog),keys=copy_fields(loaded.keys),holds=copy_fields(loaded.hold_picker)}
	_check_catalog(loaded.catalog)
	local one_shot = _read_one_shot()
	local config_dir = assert(NativePath.dirname(_user_path), "tap-hold path needs a configuration folder")
	local nav_eligible = nav_ports_current()
	local root_port = nav_eligible and original_shared_root or Paths.shared_root
	local shared_root = root_port()
	if not nav_ports_current() then nav_eligible = false end
	local nav_load = nav_eligible and original_nav_load or NavLayer.load
	local nav_layer, nav_issuance = nav_load({ shared_root = shared_root, config_dir = config_dir, boot = boot == true })
	local nav_observation
	if nav_eligible and nav_ports_current() then
		nav_observation = original_nav_capture(nav_layer, nav_issuance, shared_root, config_dir)
	end
	_warn_unsupported_taps(loaded)
	local count = 0
	for _, key in pairs(loaded.keys) do
		if key.enabled ~= false then count = count + 1 end
	end
	local runtime_keys = loaded.keys
	if _dry_run then
		runtime_keys = copy_fields(loaded.keys)
		for _, key in pairs(runtime_keys) do
			-- Empty tap already means the original physical key. Its hold, layer,
			-- release accounting and no-hold pass-through stay in the native engine.
			if not action_admitted(key.tap_action or "") then key.tap_action = "" end
		end
	end
	local engine = original_engine_constructor({
		keys = runtime_keys,
		roll_keys = loaded.roll_keys,
		-- The tap-dance fields of _shared/tap_hold/data/shared_file.toml [tap_dance].
		tap_dance_fields = loaded.tap_dance_fields,
		release_partners = ReleasePartners.by_code, partners_live = ReleasePartners.live,
		nav_layer = nav_layer,
		tap_min_ms = Timings.ms("tap_hold", "tap_min_duration_ms"),
		-- config.toml's [tap_holds] lone_modifier_tap_max_ms, or the manifest's default.
		lone_tap_max_ms = loaded.lone_tap_max_ms,
		-- config.toml's [tap_holds] sticky_timeout_ms, or the timing registry's default.
		one_shot_timeout_ms = loaded.one_shot_timeout_ms,
		key_text = function(code) return _hook.key_text(code) end,
		plan_text = function(text) return (require("layouts.adapters.keyboard_layout").plan(text)) end,
		one_shot_result = _one_shot_result,
		-- An AI action is unarmed while the AI is off: the key keeps its own tap.
		tap_blocked = AiActions.blocked,
		held_modifiers = function() return _hook.held_modifiers() end,
		held_text_modifier_codes = function() return _hook.held_text_modifier_codes() end,
		held_shortcut_modifier_codes = function() return _hook.held_shortcut_modifier_codes() end,
		caps_locked = function() return require("layouts.adapters.xkb_capture").caps_locked() end,
	})
	local nav_base, nav_wrapped = engine, false
	assert(rawget(Combinations,"new")==original_combination_constructor and rawget(Engine,"new")==original_engine_constructor
  and rawget(PairModule,"new")==original_pair_constructor,
  "original pair/base constructors required")
 local combinations = original_combination_constructor({ keys = loaded.catalog, hold_picker = loaded.hold_picker,
		is_paused = function() return _paused end, changed = _apply,
		actions = { is_assignable = function(action)
			-- Native adapter identity selects the request route; frame/source/output
			-- admission still belongs exclusively to its original controller.
			-- CapsWord runs through the executor like any action (_run_tap).
			return (action ~= "one_shot_shift" or _hook == _native_hook)
				and _tap_action_set()[action] == true
		end } })
	issued.engine_options=rawget(combinations,"engine_options")
	issued.capture_edit_source=rawget(combinations,"capture_edit_source")
	issued.capture_collision_inventory=rawget(combinations,"capture_collision_inventory")
 managed_owners[combinations]=issued
	if combinations.has_bindings() or engine_has_roll(engine) then
		local configured, projection = pair_options(loaded,combinations)
		engine = CombinationEngine.new(engine, configured, _buffered_ports(), projection, roll_ports())
		nav_wrapped = true
	end
	local nav_record = { unavailable = true }
	if nav_observation and nav_ports_current() then
		local empty = next(nav_layer) == nil
		if empty or not nav_wrapped then
			nav_record = { map = nav_layer, empty = empty, observation = nav_observation,
				base = setmetatable({ nav_base, getmetatable(nav_base) }, { __mode = "v" }),
				current = nav_observation.current, sealed = nav_observation.sealed,
				metatable = setmetatable({ getmetatable(engine), rawget(getmetatable(engine), "__index") }, { __mode = "v" }),
				wrapped = nav_wrapped, shared_root = shared_root }
		end
	end
	-- A nonempty wrapped route remains explicitly unsupported. No record value
	-- retains the engine key, so retirement works on LuaJIT's weak-key collector.
	nav_builds[engine] = nav_record
	nav_maps[engine] = nav_layer
	Logger.info(LOG, "Tap-holds loaded: %d key(s), feature %s.", count, loaded.enabled and "on" or "off")
	return loaded, one_shot, engine, combinations
end

--- Pure currency of the original loader module and its captured entry ports.
--- @return boolean current
local function config_exports_current()
	return rawequal(package.loaded["tap_hold.engine.loader"],Config)
		and rawget(Config,"load")==original_config_load and rawget(Config,"load_document")==original_config_document
end

--- Reads the files and builds a fresh engine; the old one stays until _apply().
--- @param boot boolean|nil Whether this is the initial daemon load.
local function _load(boot)
	assert(config_exports_current(),"original tap-hold loader exports changed")
	local decoded=original_config_load(_defaults_path,_user_path,_config_path)
	assert(config_exports_current(),"original tap-hold loader exports changed during read")
	if not boot and decoded.user_error then error("tap-hold user file " .. tostring(decoded.user_error), 0) end
	local loaded,one_shot,engine,combinations=_build(decoded,boot)
	assert(config_exports_current(),"original tap-hold loader exports changed during construction")
	_loaded,_one_shot,_engine,_combinations=loaded,one_shot,engine,combinations
end

local function _require_init()
	if not _initialized then error("tap-hold manager used before init()", 2) end
end


-- =========================================
-- =========================================
-- ======= 3/ Public API ===================
-- =========================================
-- =========================================

--- Loads the configuration and installs the engine.
--- @param opts table { keyboard_hook, execute_action(action, binding),
---   action_names() -> ids, on_text_injected(text), told of each one-shot
---   result the injector typed, defaults_path, user_path, config_path|nil (the
---   config.toml beside user_path by default), dry_run = boolean|nil }
function M.init(opts)
	if _initialized then error("tap-hold manager already initialised", 2) end
	if type(opts) ~= "table" then error("tap-hold manager options must be a table", 2) end
	if opts.dry_run ~= nil and type(opts.dry_run) ~= "boolean" then error("tap-hold dry_run must be a boolean", 2) end
	if type(opts.keyboard_hook) ~= "table" or type(opts.keyboard_hook.set_remapper) ~= "function"
		or type(opts.keyboard_hook.key_text) ~= "function"
		or type(opts.keyboard_hook.held_modifiers) ~= "function"
		or type(opts.keyboard_hook.held_text_modifier_codes) ~= "function"
		or type(opts.keyboard_hook.held_shortcut_modifier_codes) ~= "function" then
		error("tap-hold manager requires a keyboard hook with set_remapper(), key_text(), held_modifiers(), "
			.. "held_text_modifier_codes() and held_shortcut_modifier_codes()", 2)
	end
	for _, name in ipairs({ "execute_action", "action_names", "on_text_injected" }) do
		if type(opts[name]) ~= "function" then error("tap-hold manager requires " .. name, 2) end
	end
	for _, name in ipairs({ "defaults_path", "user_path" }) do
		if type(opts[name]) ~= "string" or opts[name] == "" then
			error("tap-hold manager requires " .. name, 2)
		end
	end
	if opts.config_path ~= nil and (type(opts.config_path) ~= "string" or opts.config_path == "") then
		error("tap-hold manager config_path must be a path", 2)
	end
	-- Keystats imports Manager before Hook. Select the loaded receiver at init,
	-- before callbacks; its private frame controller alone proves native rights.
	_native_hook = package.loaded["platform.input.keyboard_hook"]
	Logger.start(LOG, "Initialising tap-holds…")
	_hook = opts.keyboard_hook
	_dry_run = opts.dry_run == true
	_execute_action = opts.execute_action
	_action_names = opts.action_names
	_on_text_injected = opts.on_text_injected
	_tap_copy = build_tap_copy(opts.execute_action, opts.capture_copy_owner)
	_copies_once = opts.copies_once or function() return false end
	-- Wayland's copy check counts the selection changes a watcher sees; it
	-- lives as long as the copy owner (clipboard/adapters/wayland_selection_counter.lua).
	if not _dry_run and require("core.ui.engine.display_server").is_wayland() then
		require("clipboard.adapters.wayland_selection_counter").start()
	end
	_defaults_path = opts.defaults_path
	_user_path = opts.user_path
	_config_path = opts.config_path or Config.config_path_for(opts.user_path)
	_enabled, _paused = true, false
	_load(true)
	_initialized = true
	local installed = _apply()
	if not installed then
		-- When no engine was installed, an ordinary refusal leaves no hook
		-- ownership to retire and a caller may retry initialization.
		if _installed_engine == nil then _initialized = false end
		return false
	end
	Logger.success(LOG, "Tap-holds initialised (feature %s, engine %s).", M.feature_enabled() and "on" or "off",
		M.is_active() and "active" or "inactive")
	return true
end

local function apply_candidate(previous)
	local candidate = _engine
	local applied, result = pcall(_apply)
	if applied and result then return true end
	if not applied then
		-- A throwing hook cannot acknowledge which engine it retained.
		_installed_engine = nil
		Logger.error(LOG, "Tap-hold installation failed: %s.", tostring(result))
	end
	-- A refused hook operation can leave the previous engine installed, or it
	-- can have removed it before a later operation failed. Keep the effective
	-- configuration, while _installed_engine records which case actually held.
	if _engine == candidate then
		_loaded, _one_shot, _engine, _combinations = previous[1], previous[2], previous[3], previous[4]
	end
	return false
end

--- Re-reads the configuration and swaps the engine in place.
--- @return boolean True when the new configuration is in force.
function M.reload()
	_require_init()
	local previous = { _loaded, _one_shot, _engine, _combinations }
	local ok, err = pcall(_load)
	if not ok then
		Logger.error(LOG, "Tap-hold reload failed, the previous configuration stays: %s.", tostring(err))
		return false
	end
	return apply_candidate(previous)
end

--- Captures the configuration in force, for a scope transaction's inverse.
--- @return table snapshot Opaque, detached from later loads.
function M.configuration_snapshot()
	_require_init()
	return { loaded = _loaded, one_shot = _one_shot, engine = _engine, combinations = _combinations }
end

--- Puts a candidate user document in force before its file is published, so a
--- scope transaction acknowledges exactly what it is about to write.
--- @param document table Decoded candidate tap_hold.toml.
--- @param shapes table|nil Canonical receipt bound to this exact candidate.
--- @param config table|nil Decoded candidate config.toml (switch and timings);
---   nil reads the file as it stands.
--- @return boolean True once the candidate engine is installed.
function M.apply_configuration(document, shapes, config)
	_require_init()
	if type(document) ~= "table" then
		Logger.error(LOG, "Tap-hold scope candidate must be a decoded document — nothing changed.")
		return false
	end
	local ok, loaded, one_shot, engine, combinations = pcall(function()
		assert(config_exports_current(),"original tap-hold loader exports changed")
		if config == nil then config = Config.read_config(_config_path) end
		local decoded=original_config_document(_defaults_path,document,nil,_user_path,shapes,config,_config_path)
		assert(config_exports_current(),"original tap-hold loader exports changed during candidate read")
		local loaded,one_shot,engine,combinations=_build(decoded)
		assert(config_exports_current(),"original tap-hold loader exports changed during construction")
		return loaded,one_shot,engine,combinations
	end)
	if not ok then
		Logger.error(LOG, "Tap-hold scope candidate refused, the previous configuration stays: %s.", tostring(loaded))
		return false
	end
	local previous = { _loaded, _one_shot, _engine, _combinations }
	_loaded, _one_shot, _engine, _combinations = loaded, one_shot, engine, combinations
	return apply_candidate(previous)
end

--- Reinstalls a configuration captured by configuration_snapshot().
--- @param snapshot table Result of configuration_snapshot().
--- @return boolean True once the captured engine is installed again.
function M.restore_configuration(snapshot)
	_require_init()
	if type(snapshot) ~= "table" or type(snapshot.loaded) ~= "table" or type(snapshot.one_shot) ~= "table" then
		Logger.error(LOG, "Tap-hold configuration snapshot is invalid — nothing restored.")
		return false
	end
	local previous = { _loaded, _one_shot, _engine, _combinations }
	_loaded, _one_shot, _engine, _combinations = snapshot.loaded, snapshot.one_shot, snapshot.engine, snapshot.combinations
	return apply_candidate(previous)
end

--- Whether the runtime feature switch is on.
--- @return boolean
function M.is_enabled()
	return _enabled
end

--- Sets the runtime feature switch.
--- @param enabled boolean
--- @return boolean True when the requested state is in force.
function M.set_enabled(enabled)
	_require_init()
	if type(enabled) ~= "boolean" then
		Logger.error(LOG, "Tap-hold state must be a boolean — nothing changed.")
		return false
	end
	local previous = _enabled
	_enabled = enabled
	local called, installed = pcall(_apply)
	if not called or not installed then
		if _enabled == enabled then _enabled = previous end
		if not called then
			_installed_engine = nil
			Logger.error(LOG, "Tap-hold switch installation failed: %s.", tostring(installed))
		end
		return false
	end
	Logger.info(LOG, "Tap-holds switched %s.", enabled and "on" or "off")
	return true
end

--- How long a modifier key pressed alone still taps, in milliseconds (0 = strict):
--- the value of the configuration in force, read from config.toml.
--- @return number
function M.lone_tap_max_ms()
	_require_init()
	return _loaded.lone_tap_max_ms
end

--- Sets how long a modifier key pressed alone still taps: written to
--- config.toml by the writer, which reloads this manager, so the file stays
--- the one source of the value.
--- @param ms number 0 (strict) or a positive whole number of milliseconds.
--- @param guard function|nil Original deferred editor, strict true required.
--- @return boolean True when the new engine is in force.
function M.set_lone_tap_max_ms(ms, guard)
	_require_init()
	return require("tap_hold.engine.writer").set_lone_tap_max_ms(ms, guard)
end

--- How long a one-shot Shift waits for its key, in milliseconds: the value of
--- the configuration in force, read from config.toml.
--- @return number
function M.one_shot_timeout_ms()
	_require_init()
	return _loaded.one_shot_timeout_ms
end

--- Sets how long a one-shot Shift waits for its key: written to config.toml
--- by the writer, which reloads this manager.
--- @param ms number A positive whole number of milliseconds.
--- @param guard function|nil Original deferred editor, strict true required.
--- @return boolean True when the new engine is in force.
function M.set_one_shot_timeout_ms(ms, guard)
	_require_init()
	return require("tap_hold.engine.writer").set_one_shot_timeout_ms(ms, guard)
end

--- Follows the daemon's pause: a paused script remaps nothing.
--- @param paused boolean
function M.set_paused(paused)
	_require_init()
	_paused = paused == true
	if _paused and _tap_copy then _tap_copy:stop() end
	return _apply()
end

--- Follows the focused application: a game (an application with its own
--- « Touches de jeu » choice) skips every tap-hold, so a held key goes out at
--- once and stays held; the key combinations keep their bindings.
--- @param game boolean
--- @return boolean applied
function M.set_game(game)
	_require_init()
	if _game == (game == true) then return true end
	_game = game == true
	Logger.info(LOG, "Tap-holds %s: a game %s the focus.", _game and "skipped" or "back", _game and "has" or "left")
	return _apply()
end

--- Whether init() ran, for a caller that follows the focus before the remaps start.
--- @return boolean
function M.is_initialized() return _initialized end

--- Whether the engine is in the hook right now.
--- @return boolean
function M.is_active()
	return _initialized and _active() and _installed_engine == _engine
end

--- Whether the tap-hold feature is on: the config.toml switch and the runtime
--- switch both. The one state the tray row, its check, the diagnostic page and
--- the start-up lines report. is_active() is not it: the engine also runs for
--- key combinations alone, with the feature off and no tap-hold key at all.
--- @return boolean|nil nil before init(): no state to report yet.
function M.feature_enabled()
	if not _initialized then return nil end
	return _enabled == true and _loaded.enabled == true
end

--- The effective keys, key id → fields, as the engine runs them.
--- @return table
function M.keys()
	_require_init()
	return _loaded.keys
end

--- What the navigation layer in force puts on each key, as the user's file
--- writes it, for the keyboard map window.
--- @return table written key code -> binding value.
function M.nav_layer()
	local map = nav_maps[_engine]
	return map and require("keyboard.engine.layers.nav_layer").written(map) or {}
end

--- The GLOBAL delay in seconds: what a key with no delay of its own waits before
--- its hold fires. The user's `[tap_hold] time_activation_seconds`, else the
--- timing registry's default.
--- @return number
function M.global_seconds()
	_require_init()
	return _loaded.global_seconds
end

--- Whether the user gave a key a delay of its own, as opposed to it following the
--- global delay. The tray names the delay « global (N ms) » when this is false.
--- @param key_id string Canonical shared tap-hold key id.
--- @return boolean
function M.has_own_delay(key_id)
	_require_init()
	local own = _loaded.user_fields[key_id]
	return type(own) == "table" and own.time_activation_seconds == true
end

--- Resolves only an actual enabled key of the currently active engine.
--- @param key_id string Canonical shared tap-hold key id.
--- @return string|nil action
function M.get_tap_action(key_id)
	if not M.is_active() or type(key_id) ~= "string" then return nil end
	local code = Engine.KEY_CODES[key_id]
	local key = code and _engine.by_code[code]
	return key and key.id == key_id and key.tap or nil
end

--- Whether a key of the currently active engine has a tap dance. Its native tap
--- may be all get_tap_action() reports, so a caller that reads the key's own
--- lone taps asks this too.
--- @param key_id string Canonical shared tap-hold key id.
--- @return boolean
function M.has_tap_dance(key_id)
	if not M.is_active() or type(key_id) ~= "string" or not _engine.dances then return false end
	local dance = _engine.dances[Engine.KEY_CODES[key_id]]
	return dance ~= nil and dance.id == key_id
end

--- Whether a tap of a key is the tap-hold engine's to run: the key has a tap
--- action or a tap-dance slot. Nothing else may read such a tap (a double-tap
--- shortcut on the same modifier), or one gesture would act twice.
--- @param key_id string
--- @return boolean
function M.claims_tap(key_id)
	return (M.get_tap_action(key_id) or "") ~= "" or M.has_tap_dance(key_id)
end

--- Names the pairs of keys whose release together runs a shortcut (release_partners.lua).
--- @param pairs_bound table Array of { key id, key id }.
--- @param shortcuts_on function () -> boolean, asked at each such tap.
function M.set_release_pairs(pairs_bound, shortcuts_on)
	ReleasePartners.set(Engine.KEY_CODES, pairs_bound, shortcuts_on)
end

--- Captures an editor's original configuration, independently of input authority.
--- Disabled features, an absent user file and a pause remain editable: a pause
--- stops typing, not configuration (EDD-1). The reload of an edit made while
--- paused builds the engine without installing it, and resume installs it. A
--- pause or resume transition retires an editor captured before it, through the
--- generation set_paused() advances.
--- @return function|nil current Strict true only while the original scope survives.
function M.capture_configuration_edit()
	if not _initialized or not _loaded or not config_exports_current() then return nil end
	local Files = require("core.fs.adapters.file_system")
	local read, factory = Files.read_with_status, M.capture_configuration_edit
	local path, defaults, loaded, config_path = _user_path, _defaults_path, _loaded, _config_path
	local engine, installed, generation = _engine, _installed_engine, _generation
	local enabled, combinations = _enabled, _combinations
	local keys, rolls, catalog, holds = copy_fields(loaded.keys), copy_fields(loaded.roll_keys),
		copy_fields(loaded.catalog), copy_fields(loaded.hold_picker)
	local file_enabled, lone, one_shot_ms = loaded.enabled, loaded.lone_tap_max_ms, loaded.one_shot_timeout_ms
	local function runtime()
		return rawequal(package.loaded["tap_hold.engine.manager"], M)
			and M.capture_configuration_edit == factory and _initialized
			and _generation == generation and _user_path == path and _defaults_path == defaults
			and _config_path == config_path
			and rawequal(_loaded, loaded) and rawequal(_engine, engine) and rawequal(_installed_engine, installed)
			and _enabled == enabled and rawequal(_combinations, combinations)
			and loaded.enabled == file_enabled and loaded.lone_tap_max_ms == lone
			and loaded.one_shot_timeout_ms == one_shot_ms
			and fields_equal(loaded.keys, keys) and fields_equal(loaded.roll_keys, rolls)
			and fields_equal(loaded.catalog, catalog) and fields_equal(loaded.hold_picker, holds) and config_exports_current()
			and rawequal(package.loaded["core.fs.adapters.file_system"], Files) and Files.read_with_status == read
	end
	local bytes, status = read(path)
	local shipped, shipped_status = read(defaults)
	local settings, settings_status = read(config_path)
	if not runtime() or (status ~= "ok" and status ~= "absent") or shipped_status ~= "ok"
		or (status == "ok" and type(bytes) ~= "string") or type(shipped) ~= "string"
		or (settings_status ~= "ok" and settings_status ~= "absent") then return nil end
	local ok, decoded = pcall(original_config_load, defaults, path, config_path)
	if not ok or type(decoded) ~= "table" or decoded.enabled ~= file_enabled or decoded.lone_tap_max_ms ~= lone
		or decoded.one_shot_timeout_ms ~= one_shot_ms
		or not fields_equal(decoded.keys, keys) or not fields_equal(decoded.roll_keys, rolls)
		or not fields_equal(decoded.catalog, catalog) or not fields_equal(decoded.hold_picker, holds) or not runtime() then return nil end
	local function current()
		if not runtime() then return false end
		local content, classification = read(path)
		local current_defaults, defaults_status = read(defaults)
		local current_settings, current_settings_status = read(config_path)
		return content == bytes and classification == status and current_defaults == shipped
			and defaults_status == shipped_status and current_settings == settings
			and current_settings_status == settings_status and runtime()
	end
	if current() ~= true then return nil end
	return current
end

--- Captures the effective native tap and its own canonical configuration source.
--- @param binding string Exact tap_hold__ key identity transported by the engine.
--- @param action string Expected native action.
--- @return function|nil guard
--- @return string|nil path
function M.capture_tap_action(binding, action)
	local key_id = type(binding) == "string" and binding:match("^tap_hold__(.+)$") or nil
	if key_id == nil or type(action) ~= "string" or action == "" or M.get_tap_action(key_id) ~= action then return nil end
	local files = require("core.fs.adapters.file_system")
	local path, defaults, config_path = _user_path, _defaults_path, _config_path
	local text, status = files.read_with_status(path)
	local shipped, shipped_status = files.read_with_status(defaults)
	local settings, settings_status = files.read_with_status(config_path)
	if status ~= "ok" or type(text) ~= "string" or shipped_status ~= "ok" or type(shipped) ~= "string"
		or (settings_status ~= "ok" and settings_status ~= "absent") then return nil end
	local ok, loaded = pcall(function()
		local config = settings_status == "ok" and Codec.decode(settings) or nil
		return Config.load_document(defaults, Codec.decode(text), nil, path, nil, config, config_path)
	end)
	if not ok or loaded.enabled ~= _loaded.enabled then return nil end
	-- The source must describe the whole live configuration, including inherited
	-- fields; an unpublished scope candidate cannot authorize native execution.
	local function equal_keys(left, right)
		for id, fields in pairs(left) do
			if type(right[id]) ~= "table" then return false end
			for name, value in pairs(fields) do if right[id][name] ~= value then return false end end
			for name, value in pairs(right[id]) do if fields[name] ~= value then return false end end
		end
		for id in pairs(right) do if left[id] == nil then return false end end
		return true
	end
	if not equal_keys(loaded.keys, _loaded.keys) then return nil end
	local generation, engine = _generation, _engine
	local function current_runtime()
		return generation == _generation and engine == _engine and _user_path == path and _defaults_path == defaults
			and _config_path == config_path
			and M.get_tap_action(key_id) == action and equal_keys(loaded.keys, _loaded.keys)
	end
	local function guard()
		if not current_runtime() then return false end
		local current, current_status = files.read_with_status(path)
		local current_defaults, defaults_status = files.read_with_status(defaults)
		local current_settings, current_settings_status = files.read_with_status(config_path)
		return current_status == "ok" and current == text and defaults_status == "ok" and current_defaults == shipped
			and current_settings_status == settings_status and current_settings == settings
			and current_runtime()
	end
	if guard() ~= true then return nil end
	return guard, path
end

original_roll_runtime, original_roll_tap, original_roll_get_tap, original_roll_is_active = M.capture_configuration_edit, M.capture_tap_action, M.get_tap_action, M.is_active

--- The keys the tray lists, in order, each with its hand and label key: the
--- Linux column of the shared key catalogue ([tap_hold.catalog]).
--- @return table Array of { id, key, hand, label_key }.
function M.key_catalog()
	_require_init()
	return _loaded.catalog
end

--- Whether config.toml sets the feature on (its [tap_holds] enabled).
--- @return boolean
function M.file_enabled()
	_require_init()
	return _loaded.enabled
end

--- The config.toml the switch and the timings are read from.
--- @return string
function M.config_path()
	_require_init()
	return _config_path
end

--- The user's tap_hold.toml path, the file the menu edits.
--- @return string
function M.user_path()
	_require_init()
	return _user_path
end

--- The shared defaults path.
--- @return string
function M.defaults_path()
	_require_init()
	return _defaults_path
end

--- The ids a tap can be set to, sorted: the key taps the engine types itself,
--- the one-shot Shift, and every catalogue action this driver can run.
--- @return table
function M.tap_actions()
	_require_init()
	return TableUtil.sorted_keys(_tap_action_set())
end

--- The tap-dance fields (shared_file.toml [tap_dance]).
--- @return table See tap_hold.engine.tap_dance_fields M.parse.
function M.tap_dance_fields()
	_require_init()
	return _loaded.tap_dance_fields
end

--- Whether `action` is an id a tap can be set to.
--- @param action string
--- @return boolean
function M.is_tap_action(action)
	for _, id in ipairs(M.tap_actions()) do
		if id == action then return true end
	end
	return false
end

--- The hold picker's options, in the shared order: none, every modifier
--- combination, then the layers.
--- @return table { { id, kind, i18n } }
function M.hold_options()
	_require_init()
	return HoldOptions.build(_loaded.hold_picker)
end

--- The canonical id of a hold choice, as the writer stores it and the loader
--- reads it back ("shift+ctrl" is "ctrl+shift").
--- @param kind string "none", "modifier" or "layer".
--- @param id string
--- @return string|nil canonical, string|nil err Why it is not a hold option.
function M.canonical_hold(kind, id)
	_require_init()
	return HoldOptions.canonical(kind, id, _loaded.hold_picker)
end

--- The one tap/hold threshold of the configuration, in milliseconds, for the
--- metrics' tap/hold split. nil when the keys disagree or none is configured:
--- the metrics then decline to split rather than use a number nobody chose.
--- @return number|nil
function M.threshold_ms()
	if not _initialized then return nil end
	local value = nil
	for _, key in pairs(_loaded.keys) do
		if key.enabled ~= false then
			local ms = math.floor(key.time_activation_seconds * MS_PER_SECOND + 0.5)
			if value == nil then
				value = ms
			elseif ms ~= value then
				return nil
			end
		end
	end
	return value
end

--- Test seam: forgets the initialisation so a test can init again.
function M._reset_for_test()
	if _hook and _hook.set_remapper(nil) == false then return false end
	_initialized, _hook, _execute_action, _action_names, _loaded, _engine = false, nil, nil, nil, nil, nil
	_config_path = nil
	_on_text_injected = nil
	if _tap_copy then _tap_copy:stop() end
	_tap_copy = nil
	local counter = package.loaded["clipboard.adapters.wayland_selection_counter"]
	if counter then counter.stop() end
	cached_roll_proof = nil
	_combinations, _installed_engine = nil, nil
	_enabled, _paused = true, false
	_dry_run = false
	return true
end

BindingPublication.register("combination", "tap_hold.engine.manager", M, M.published_binding_catalogue)

--- Captures configured native key-prefix reservations from the original Manager.
--- This observes source/configuration ownership; it grants no physical/output rights.
function M.capture_collision_inventory()
	if not _initialized or not _loaded or _paused or not config_exports_current()
		or original_logical_catalogue_current(_combinations) ~= true then return nil end
	local Files = require("core.fs.adapters.file_system")
	local read, factory = Files.read_with_status, M.capture_collision_inventory
	local path, defaults, loaded, engine, installed, epoch = _user_path, _defaults_path, _loaded, _engine, _installed_engine, _generation
	local config_path = _config_path
	local enabled, paused, combinations = _enabled, _paused, _combinations
	local nav_record = nav_builds[engine]
	if not nav_mapping_current(engine, nav_record) then return nil end
	local bytes, status = read(path)
	local shipped, shipped_status = read(defaults)
	local settings, settings_status = read(config_path)
	if status ~= "ok" or shipped_status ~= "ok" or type(bytes) ~= "string" or type(shipped) ~= "string"
		or (settings_status ~= "ok" and settings_status ~= "absent") then return nil end
	local decoded = original_config_document(defaults, original_codec_decode(bytes), nil, path, nil,
		settings_status == "ok" and original_codec_decode(settings) or nil, config_path)
	if not nav_mapping_current(engine, nav_record) or not config_exports_current() then return nil end
	if decoded.enabled ~= loaded.enabled or not fields_equal(decoded.keys, loaded.keys) then return nil end
	local keys = copy_fields(loaded.keys)
	local codes = copy_fields(original_engine_key_codes)
	local native_records = {}
	if enabled and loaded.enabled and engine and type(engine.by_code) == "table" then
		for id, fields in pairs(keys) do
			local code = codes[id]
			local row = code and engine.by_code[code]
			if fields.enabled ~= false and row ~= nil then
				if type(row) ~= "table" or row.id ~= id then return nil end
				native_records[code] = { row = row, fields = copy_fields(row) }
			end
		end
	end
	local function runtime()
		if not rawequal(nav_builds[engine], nav_record) or not nav_mapping_current(engine, nav_record) then return false end
		if engine and ((engine.layer_depth or 0) ~= 0 or next(engine.held or {}) ~= nil
			or next(engine.key_refs or {}) ~= nil or next(engine.physical_down or {}) ~= nil) then return false end
		for code, saved in pairs(native_records) do
			if not rawequal(engine.by_code[code], saved.row) or not fields_equal(saved.row, saved.fields) then return false end
		end
		return rawequal(package.loaded["tap_hold.engine.manager"], M) and _initialized
			and _user_path == path and _defaults_path == defaults and _config_path == config_path and rawequal(_loaded, loaded)
			and rawequal(_engine, engine) and rawequal(_installed_engine, installed) and _generation == epoch
			and _enabled == enabled and _paused == paused and not paused and config_exports_current()
			and loaded.enabled == decoded.enabled and rawequal(_combinations, combinations)
			and original_logical_catalogue_current(combinations) == true
			and fields_equal(loaded.keys, keys) and fields_equal(Engine.KEY_CODES, codes)
			and rawequal(package.loaded["core.fs.adapters.file_system"], Files) and Files.read_with_status == read
			and M.capture_collision_inventory == factory
	end
	local function current()
		if not runtime() then return false end
		local content, classification = read(path)
		local current_defaults, defaults_status = read(defaults)
		local current_settings, current_settings_status = read(config_path)
		if content ~= bytes or classification ~= status or current_defaults ~= shipped
			or defaults_status ~= shipped_status or current_settings ~= settings
			or current_settings_status ~= settings_status or not runtime() then return false end
		if original_shared_root() ~= nav_record.shared_root or not runtime() or nav_record.current() ~= true then return false end
		return runtime()
	end
	if not current() then return nil end
	local claims = {}
	if enabled and loaded.enabled then
		if not rawequal(installed, engine) or not M.is_active() then return nil end
		for code, saved in pairs(native_records) do
			-- Native tap with no hold has no by_code entry in the actual engine.
			claims[#claims + 1] = { kind = "prefix", binding = "tap_hold__" .. saved.row.id,
				codes = { code }, unmodified_only = true }
		end
		if not nav_record.empty then
			local reachable = false
			for _, saved in pairs(native_records) do
				if type(saved.fields.layer) == "string" and saved.fields.layer ~= "" then reachable = true end
			end
			if reachable then
				for code in pairs(nav_record.map) do
					claims[#claims + 1] = { kind = "prefix", binding = "nav_layer__" .. tostring(code),
						codes = { code }, unmodified_only = true }
				end
			end
		end
	end
	if not current() then return nil end
	return { claims = claims, codes = codes, path = path, content = bytes, status = status, current = current, sealed = runtime }
end

return M
