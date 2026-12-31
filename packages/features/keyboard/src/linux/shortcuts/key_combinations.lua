--- shortcuts/engine/key_combinations.lua

--- Canonical config-backed ordered pairs. Runtime selection and publication
--- retain separate exact leases; unknown/future pairs are never rewritten here.
local Shared = require("tap_hold.engine.key_combinations")
local TableUtil = require("core.text.engine.table_util")
local Codec = require("core.text.engine.toml_codec")
local Files = require("core.fs.adapters.file_system")
local ConfigPaths = require("settings.engine.paths")
local Logger = require("core.logger.engine.shim")
local HoldOptions = require("tap_hold.engine.hold_options")
local Features = require("menu.engine.manifest_reader")
local ModuleSource = require("core.fs.engine.module_source_identity")
local ModuleDirectory = require("core.fs.engine.module_source_directory")
local ConfigKeys = require("settings._generated.keys")
local Timings = require("core.timing.engine.timings")
local original_debug_info = debug.getinfo
local module_directory = ModuleDirectory.capture()
local manager_source = ModuleSource.sibling(original_debug_info(1,"S").source,
 "shortcuts/engine/key_combinations.lua","tap_hold/engine/manager.lua",module_directory)

local original_default, original_find = Features.default_for, Features.find_entry_by_path
local declarations = {}
for _,path in ipairs({ConfigKeys.KEY.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS,ConfigKeys.KEY.MOD_COMBOS_SYMMETRIC}) do
	local called,entry=pcall(original_find,path)
	if called and type(entry)=="table" then
		declarations[path]={entry=entry,type=entry.type,default=entry.default}
	end
end
-- Only the captured declaration/getter supplies Linux absence defaults. A
-- replaced getter or mutated declaration cannot grant fresh pending custody.
local function declared_settings()
	if next(declarations)==nil then return nil end
	assert(Features.default_for==original_default and Features.find_entry_by_path==original_find,"chord declaration getter changed")
	local values={}
	for _,path in ipairs({ConfigKeys.KEY.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS,ConfigKeys.KEY.MOD_COMBOS_SYMMETRIC}) do
		local captured=assert(declarations[path],"incomplete Linux chord declaration")
		local entry=original_find(path)
		assert(entry==captured.entry and entry.type==captured.type and entry.default==captured.default,"chord declaration changed")
		values[path]=original_default(path)
		assert(values[path]==captured.default,"chord default getter disagrees with declaration")
	end
	assert(declarations[ConfigKeys.KEY.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS].type=="number"
		and declarations[ConfigKeys.KEY.MOD_COMBOS_SYMMETRIC].type=="boolean","typed Linux chord declaration required")
	local settings=Shared.chord_settings({simultaneous_threshold_ms=values[ConfigKeys.KEY.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS],
		combo_symmetric=values[ConfigKeys.KEY.MOD_COMBOS_SYMMETRIC]})
	assert(Features.default_for==original_default and Features.find_entry_by_path==original_find,"chord declaration getter changed during read")
	return settings
end
local M, instance = {}, nil
-- Actions no chord runs: the shared list (the one-shot Shift, refused in a
-- chord on every OS by the maintainer decision of 2026-11-06). A program launch
-- and the monitor Alt-Tab run in a chord, through the chord's own owner guard
-- (maintainer decision KCD-2 of 2026-11-22). Windows refuses the same list
-- (KEY_COMBINATION_CHORD_REFUSED_ACTIONS). The read and the menu admit from it.
local CHORD_REFUSED_ACTIONS = TableUtil.shallow_copy(Shared.CHORD_REFUSED_EVERYWHERE)
local original_pair, original_pair_separator = Shared.pair, Shared.PAIR_SEPARATOR
local identity_receipts = setmetatable({}, { __mode = "k" })
-- A proof takes its options as an argument and never keeps them: a value that
-- reaches its own weak key keeps it for ever in Lua.
local buffered_settings = setmetatable({}, {__mode="k"})
local clone = TableUtil.shallow_copy
local function equal(left, right)
	for key, value in pairs(left) do if right[key] ~= value then return false end end
	for key in pairs(right) do if left[key] == nil then return false end end
	return true
end
function M.new(options)
	assert(type(options) == "table" and type(options.keys) == "table" and type(options.is_paused) == "function" and type(options.changed) == "function")
	local files = options.files or Files
	local route = options.route or function() return ConfigPaths.config("config.toml") end
	local key_ids, known, holds = {}, {}, { none = true }
	local pair = Shared.pair
	local original_policy = rawequal(rawget(package.loaded, "tap_hold.engine.key_combinations"), Shared)
		and getmetatable(Shared) == nil and pair == original_pair
		and rawget(Shared, "PAIR_SEPARATOR") == original_pair_separator
	for _, key in ipairs(options.keys) do
		assert(type(key.id) == "string" and type(key.key) == "string", "Linux physical catalogue required")
		assert(key.combinations == nil or type(key.combinations) == "boolean", "pair membership must be a boolean")
		-- A key the catalogue keeps out of the pairs (the Menu key) has none.
		if key.combinations ~= false then key_ids[#key_ids + 1] = key.id end
	end
	for _, first in ipairs(key_ids) do for _, second in ipairs(key_ids) do
		if first ~= second then known[pair(first, second)] = true end
	end end
	for _, hold in ipairs(HoldOptions.build(options.hold_picker)) do
		if hold.kind ~= "none" then holds[hold.id] = true end
	end
	local catalogue = options.actions or require("gestures.engine.manager")
	local owner, state, lease, generation, busy = {}, nil, nil, 0, false
	local delivery_fence
	local function candidate(document, strict, shapes)
		assert(type(document) == "table", "decoded canonical config required")
		local function namespace(value)
			assert(value == nil or type(value)=="table" and not (shapes and shapes.arrays[value]),"pair namespace shape refused")
			return value or {}
		end
		local shortcuts = namespace(document.shortcuts)
		assert(shortcuts == nil or type(shortcuts) == "table", "shortcut config shape refused")
		shortcuts = shortcuts or {}
		local taps, held = shortcuts.key_combination_taps or {}, shortcuts.key_combination_holds or {}
		namespace(taps); namespace(held)
		local result = { taps = {}, holds = {}, enabled = true }
		local categories = document.category_enabled
		assert(categories == nil or type(categories) == "table", "category config shape refused")
		if categories and categories.key_combinations ~= nil then
			assert(type(categories.key_combinations) == "boolean", "pair feature state must be boolean")
			result.enabled = categories.key_combinations
		end
		for pair in pairs(known) do
			local action, hold = taps[pair] or "none", held[pair] or "none"
			local action_ok = action == "none" or type(action) == "string" and catalogue.is_assignable(action)
			local hold_ok = type(hold) == "string" and holds[hold] == true
			assert(not strict or action_ok and hold_ok, "invalid known pair slot")
			-- A slot read as none is said, never dropped in silence, as Windows does.
			if not action_ok then
				Logger.warn("shortcuts.engine.key_combinations",
					"The %s pair's tap action '%s' is not available here; that tap does nothing.", pair, tostring(action))
			end
			if not hold_ok then
				Logger.warn("shortcuts.engine.key_combinations",
					"The %s pair's hold '%s' is not available here; that hold does nothing.", pair, tostring(hold))
			end
			result.taps[pair] = action_ok and action or "none"
			result.holds[pair] = hold_ok and hold or "none"
		end
		for _, slots in ipairs(strict and {} or { taps, held }) do
			for pair in pairs(slots) do
				if not known[pair] then
					Logger.warn("shortcuts.engine.key_combinations",
						"The pair '%s' names a key this keyboard lacks; it is kept in the file and does nothing here.", tostring(pair))
				end
			end
		end

		-- Declared Linux absence values are read from Features, never hs_timeouts.
		-- Without that declaration, the predecessor explicit-source contract stays
		-- unchanged; malformed/occupied known fields never become default values.
		local combos = document.mod_combos
		local normalized, third = pcall(function()
			local defaults=declared_settings()
			if defaults then combos=namespace(combos) else assert(type(combos)=="table") end
			local delay,symmetric=combos.simultaneous_threshold_ms,combos.symmetric
			-- A stored delay the shared value schema refuses is reported, never
			-- dropped silently, and the declared delay applies, as on Windows and
			-- macOS (maintainer decision KCD-3 of 2026-11-21). A strict candidate,
			-- a write being validated, still refuses it.
			if delay~=nil then
				local ValueCheck=require("settings.engine.value_check")
				local checked=ValueCheck.check_value(ValueCheck.declaration(ConfigKeys.KEY.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS),delay)
				if not checked.ok and defaults and not strict then
					require("settings.engine.migration.outdated").report(ConfigKeys.KEY.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS,
						string.format("%s is refused (%s, %s..%s ms); the declared %s ms applies until it is fixed", tostring(delay),
							checked.reason, tostring(checked.min), tostring(checked.max), tostring(defaults.simultaneous_threshold_ms)))
					delay=nil
				end
			end
			if delay==nil and defaults then delay=defaults.simultaneous_threshold_ms end
			if symmetric==nil and defaults then symmetric=defaults.combo_symmetric end
			local settings = Shared.chord_settings({ simultaneous_threshold_ms=delay,combo_symmetric=symmetric })
			-- The chords' own switch is on unless it says false, as on Windows
			-- (_KeyCombinationChordBootEnabled) and macOS: a value that is not a
			-- boolean is reported and the chords stay on (KCD-3).
			local chords_on=combos.enabled
			if chords_on~=nil and type(chords_on)~="boolean" then
				assert(not strict,"chord switch must be an exact boolean")
				Logger.warn("shortcuts.engine.key_combinations",
					"[mod_combos] enabled = %s is not a boolean; the key chords stay on until it is fixed.", tostring(chords_on))
				chords_on=nil
			end
			local configured=defaults and namespace(combos.config) or assert(combos.config)
			assert(type(configured)=="table")
			local chords,explicit={},false
			for pair in pairs(known) do
				local row=namespace(configured[pair])
				local action=row.combo
				if action==nil then action="none" end
				local valid=action=="none" or type(action)=="string" and not CHORD_REFUSED_ACTIONS[action]
					and catalogue.is_assignable(action)==true
				assert(not strict or valid,"invalid known chord slot")
				-- One action this driver lacks (another OS's, in the shared
				-- tap_hold.toml) costs that pair only, as macOS drops one leaf:
				-- every other chord stays (TCL-003).
				if not valid then
					Logger.warn("shortcuts.engine.key_combinations",
						"The %s chord's action '%s' is not available to a chord here; that chord does nothing.", pair, tostring(action))
					action="none"
				end
				chords[pair]=action; explicit=explicit or row.combo~=nil
			end
			assert(defaults or explicit)
			return {chords=chords,settings=settings,enabled=chords_on~=false,defaults=defaults}
		end)
		if strict and combos~=nil and (next(declarations)~=nil or type(combos)=="table" and combos.config~=nil) then
			assert(normalized,"invalid known chord source")
		end
		if normalized then
			result.chords,result.chord_settings,result.chord_enabled,result.chord_defaults=third.chords,third.settings,third.enabled,third.defaults
		end
		return result
	end
	local function chords_equal(left, right)
		if left.chords == nil or right.chords == nil then return left.chords == right.chords end
		return equal(left.chords,right.chords) and left.chord_enabled == right.chord_enabled
			and equal(left.chord_settings,right.chord_settings)
			and (left.chord_defaults==nil and right.chord_defaults==nil or left.chord_defaults~=nil and right.chord_defaults~=nil and equal(left.chord_defaults,right.chord_defaults))
	end
	local function read()
		local path = route()
		assert(type(path) == "string" and path:sub(1,1) == "/" and not path:find("\0",1,true), "pair canonical route refused")
		local bytes, status = files.read_with_status(path)
		assert(status == "ok" or status == "absent", "pair source unreadable")
		local document,shapes={},nil
		if status=="ok" then document,shapes=Codec.decode_with_shapes(bytes) end
		return candidate(document,false,shapes), path, bytes, status
	end
	local refused = false
	local function safe_read()
		local ok, selected, path, bytes, status = pcall(read)
		if not ok then
			if not refused then Logger.error("shortcuts.engine.key_combinations", "Canonical combination source refused; native admission is disabled.") end
			refused = true; return nil
		end
		refused = false
		return selected, path, bytes, status
	end
	state = safe_read() or candidate({}, false)
	function owner.has_bindings()
		if not state.enabled then return false end
		for pair in pairs(known) do if state.taps[pair] ~= "none" or state.holds[pair] ~= "none"
				or state.chord_enabled and state.chords[pair] ~= "none" then return true end end
		return false
	end
	function owner.get_action(pair) return known[pair] and state.taps[pair] or "none" end
	function owner.configuration_domain(binding)
		local pair = type(binding) == "string" and binding:match("^combination__(.+)$")
		return pair and known[pair] and "combination" or nil
	end
	function owner.chord_pair(pair)
		if not known[pair] then return nil end
		if not state.chord_settings or not state.chord_settings.combo_symmetric then return pair end
		return Shared.chord_policy({pairs=owner.configuration_entries(),chords=state.chords,settings=state.chord_settings}).canonical_pair(pair)
	end
	function owner.get_chord(pair)
		local target=owner.chord_pair(pair)
		return target and state.chords and state.chords[target] or Shared.NONE
	end
	function owner.chord_settings() return state.chord_settings and clone(state.chord_settings) or nil end
	function owner.configuration_entries()
		local entries={}
		for _,first in ipairs(key_ids) do for _,second in ipairs(key_ids) do
			if first~=second then entries[#entries+1]={id=pair(first,second),first=first,second=second} end
		end end
		return entries
	end
	function owner.get_hold(pair) return known[pair] and state.holds[pair] or Shared.NONE end
	function owner.is_enabled() return state.enabled == true end
	--- A private menu receipt; canonical bytes are never sent to the page.
	--- A pause does not refuse it: a pause stops typing, not configuration
	--- (EDD-1, maintainer decision 2026-11-12). Runtime capture keeps the pause.
	function owner.capture_edit_source(token)
		-- Only a retained delivery token can inspect the settled native frame.
		local function permitted() return delivery_fence == nil or type(token) == "table" and delivery_fence == token end
		if busy or lease or not permitted() then return nil end
		local prior, path, bytes, status = safe_read()
		if not prior then return nil end
		if prior.enabled ~= state.enabled or not equal(prior.taps,state.taps) or not equal(prior.holds,state.holds) or not chords_equal(prior,state) then return nil end
		local captured, revision = state, generation
		local receipt = { path = path, status = status, content = status == "ok" and bytes or nil }
		receipt.guard = function()
			if busy or lease or not permitted() or state ~= captured or generation ~= revision then return false end
			local routed, current_path = pcall(route)
			if not routed or current_path ~= path then return false end
			local called, current, current_status = pcall(files.read_with_status,path)
			local final_route, final_path = pcall(route)
			return called and current_status == status and (status ~= "ok" or current == bytes)
				and final_route and final_path == path and not busy and not lease and permitted()
				and state == captured and generation == revision
		end
		if receipt.guard() ~= true then return nil end
		return receipt
	end
	--- Captures every ordered/third-slot claim from this installed source owner.
	function owner.capture_collision_inventory()
		if not rawequal(instance, owner) then return nil end
		local source = owner.capture_edit_source()
		if not source then return nil end
		local captured, revision = state, generation
		local entries = owner.configuration_entries()
		local claims = {}
		for _, entry in ipairs(entries) do
			if state.enabled and (state.taps[entry.id] ~= "none" or state.holds[entry.id] ~= "none"
				or state.chord_enabled and owner.get_chord(entry.id) ~= "none") then
				claims[#claims + 1] = { binding = "combination__" .. entry.id, first = entry.first, second = entry.second }
			end
		end
		local function current()
			return rawequal(instance, owner) and state == captured and generation == revision
				and source.guard() == true and rawequal(instance, owner) and state == captured and generation == revision
		end
		if not current() then return nil end
		return { claims = claims, path = source.path, content = source.content, status = source.status, current = current,
			sealed = function() return rawequal(instance, owner) and state == captured and generation == revision
				and not busy and lease == nil and delivery_fence == nil end }
	end
	function owner.engine_options(thresholds)
		local configured = { keys = clone(key_ids), taps = clone(state.taps), holds = clone(state.holds), thresholds = clone(thresholds),
			tap_min_ms = Timings.ms("tap_hold", "tap_min_duration_ms"),
			chords = state.chord_enabled and clone(state.chords) or nil, chord_settings = state.chord_settings and clone(state.chord_settings) or nil, capture_chord = owner.capture_chord,
			enabled = state.enabled and lease == nil and options.is_paused() == false, revision = generation, capture = owner.capture_runtime, capture_action = owner.capture_action }
		-- Only this actual config-reading owner issues pending settings. A copied
		-- normalized table or positive caller closure has no enrollment here.
		local manager=package.loaded["tap_hold.engine.manager"]
		local observe=type(manager)=="table" and rawget(manager,"managed_pair_options_current") or nil
		local source=type(observe)=="function" and original_debug_info(observe,"S").source or nil
		if options.files == nil and options.route == nil and configured.chords and type(observe)=="function"
			and ModuleSource.same(source,manager_source,module_directory) then
			local captured, revision, fields, maps = state, generation, {}, {}
			for name,value in pairs(configured) do
				fields[name]=value
				if type(value)=="table" then maps[name]=clone(value) end
			end
			local function private_current(issued)
				if state~=captured or generation~=revision or busy or lease or delivery_fence or getmetatable(issued)~=nil then return false end
				if package.loaded["tap_hold.engine.manager"]~=manager or rawget(manager,"managed_pair_options_current")~=observe then return false end
				local called,current=pcall(observe,owner,issued)
				if not called or current~=true then return false end
				for name,value in pairs(issued) do if fields[name]~=value then return false end end
				for name,value in pairs(fields) do if issued[name]~=value then return false end end
				for name,copy in pairs(maps) do if getmetatable(issued[name])~=nil or not equal(issued[name],copy) then return false end end
				return true
			end
			buffered_settings[configured]=function(issued)
				if not private_current(issued) then return false end
				local guard=owner.capture_runtime()
				return type(guard)=="function" and guard()==true and private_current(issued)
			end
		end
		return configured
	end

	local function same_route(path)
		local ok,current = pcall(route); return ok and current == path
	end
	function owner.capture_runtime()
		if busy or lease or delivery_fence or not state.enabled or options.is_paused() ~= false then return nil end
		local prior, path, bytes, status = safe_read()
		if not prior or status ~= "ok" or prior.enabled ~= state.enabled or not equal(prior.taps,state.taps) or not equal(prior.holds,state.holds) or not chords_equal(prior,state) then return nil end
		local captured, revision = state, generation
		return function()
			if busy or lease or delivery_fence or state ~= captured or generation ~= revision or options.is_paused() ~= false or not same_route(path) then return false end
			local current_ok, current, current_status = pcall(files.read_with_status,path)
			-- Native route and pause getters may acquire a new configuration lease.
			-- Check private currency only after every external callback has returned.
			local pause_ok, paused = pcall(options.is_paused)
			local routed = same_route(path)
			return current_ok and current_status == "ok" and current == bytes and pause_ok and paused == false and routed
				and not busy and lease == nil and delivery_fence == nil and state == captured and generation == revision
		end
	end
	function owner.capture_action(binding, action)
		local pair = type(binding) == "string" and binding:match("^combination__(.+)$")
		if busy or lease or delivery_fence or not pair or not known[pair] or state.taps[pair] ~= action
			or not state.enabled or options.is_paused() ~= false then return nil end
		local prior, path, bytes, status = safe_read()
		if not prior or status ~= "ok" or prior.enabled ~= state.enabled or not equal(prior.taps,state.taps)
			or not equal(prior.holds,state.holds) or not chords_equal(prior,state) then return nil end
		local revision, captured = generation, state
		return function()
			if busy or lease or delivery_fence or state ~= captured or generation ~= revision or not state.enabled
				or options.is_paused() ~= false or state.taps[pair] ~= action or not same_route(path) then return false end
			local current_ok, current, current_status = pcall(files.read_with_status,path)
			local pause_ok, paused = pcall(options.is_paused)
			local routed = same_route(path)
			return current_ok and current_status == "ok" and current == bytes and pause_ok and paused == false and routed
				and not busy and lease == nil and delivery_fence == nil and state == captured and generation == revision and state.enabled and state.taps[pair] == action
		end
	end
	--- Binds third-slot action admission to the same exact source/configuration owner.
	function owner.capture_chord(binding, action)
		local pair = type(binding) == "string" and binding:match("^combination__(.+)$")
		if not pair or not known[pair] or not state.chord_enabled or state.chords[pair] ~= action then return nil end
		local captured, revision = state, generation
		local guard = owner.capture_runtime()
		if type(guard) ~= "function" then return nil end
		return function()
			if guard() ~= true then return false end
			return state == captured and generation == revision and not busy and lease == nil and delivery_fence == nil
				and state.enabled and state.chord_enabled and state.chords[pair] == action
		end
	end
	function owner.acquire_configuration(token)
		if type(token) ~= "table" or busy or lease ~= nil and lease ~= token
			or delivery_fence ~= nil and delivery_fence ~= token then return false end
		lease, generation, busy = token, generation + 1, true
		local ok, stopped = pcall(options.changed)
		busy = false
		if not ok or stopped ~= true then return false end
		return true
	end
	--- Stages native installation without admitting delivery during terminal callbacks.
	function owner.acquire_delivery_fence(token)
		if type(token) ~= "table" or token ~= lease or busy
			or delivery_fence ~= nil and delivery_fence ~= token then return false end
		delivery_fence = token; return true
	end
	function owner.owns_delivery_fence(token) return type(token) == "table" and delivery_fence == token end
	--- The final private ACK has no external callbacks after it opens delivery.
	function owner.release_delivery_fence(token)
		if type(token) ~= "table" or delivery_fence ~= token or lease ~= nil or busy then return false end
		delivery_fence = nil; return true
	end
	function owner.configuration_pending() return lease ~= nil end
	function owner.owns_configuration(token) return type(token) == "table" and lease == token end
	function owner.validate_slot(kind, pair, value)
		if not known[pair] or type(value) ~= "string" then return false end
		-- The one-shot Shift is a pair tap like any action, as the read and the
		-- Windows and macOS menus admit it (maintainer decision KCD-4 of
		-- 2026-11-21); only a chord refuses it.
		if kind == "tap" then return value == "none" or catalogue.is_assignable(value) == true end
		if kind == "combo" then
			local declared=pcall(declared_settings)
			return declared and next(declarations)~=nil and (value=="none" or not CHORD_REFUSED_ACTIONS[value] and catalogue.is_assignable(value)==true)
		end
		if kind == "hold" then return holds[value] == true end
		return false
	end
	function owner.release_configuration(token)
		if token ~= lease or busy then return false end
		-- Resume only after the current desired state is physically installed.
		busy = true
		local prior = lease; lease = nil
		local ok, installed = pcall(options.changed)
		busy = false
		if not ok or installed ~= true then lease = prior; return false end
		return true
	end
	--- Reads a coherent source frame while the exact native lease is held.
	--- @param token table Exact configuration owner.
	function owner.configuration_source(token)
		if token ~= lease or busy then return nil end
		local captured, revision = state, generation
		local prior, path, bytes, status = safe_read()
		local routed, current_path = pcall(route)
		if not prior or not routed or current_path ~= path
			or token ~= lease or busy or state ~= captured or generation ~= revision
			or prior.enabled ~= state.enabled or not equal(prior.taps,state.taps) or not equal(prior.holds,state.holds) or not chords_equal(prior,state) then return nil end
		return {path=path,status=status,content=status == "ok" and bytes or nil}
	end
	--- Checks source identity after external native callbacks without requiring
	--- the candidate state to equal the previous unpublished runtime snapshot.
	--- @param token table Exact configuration owner.
	--- @param source table Exact canonical source frame.
	function owner.configuration_source_matches(token, source)
		if token ~= lease or busy or type(source) ~= "table" then return false end
		local captured, revision = state, generation
		local prior, path, bytes, status = safe_read()
		local routed, current_path = pcall(route)
		return prior ~= nil and routed and current_path == path
			and path == source.path and status == source.status and (status ~= "ok" or bytes == source.content)
			and token == lease and not busy and state == captured and generation == revision
	end
	function owner.configuration_snapshot(token)
		if lease ~= token then return nil end
		local snapshot = { taps = clone(state.taps), holds = clone(state.holds), enabled = state.enabled }
		if state.chords then snapshot.chords, snapshot.chord_settings, snapshot.chord_enabled = clone(state.chords), clone(state.chord_settings), state.chord_enabled end
		return snapshot
	end
	function owner.configuration_candidate(document, strict) return candidate(document,strict) end
	function owner.apply_configuration(token, selected)
		if lease ~= token or busy or type(selected) ~= "table" then return false end
		local document = {shortcuts={key_combination_taps=selected.taps,key_combination_holds=selected.holds}, category_enabled={key_combinations=selected.enabled}}
		if selected.chords then
			local configured = {}; for pair, action in pairs(selected.chords) do configured[pair] = {combo=action} end
			document.mod_combos = { config=configured, enabled=selected.chord_enabled,
				symmetric=selected.chord_settings.combo_symmetric, simultaneous_threshold_ms=selected.chord_settings.simultaneous_threshold_ms }
		end
		local copy = candidate(document,true)
		state, generation, busy = copy, generation + 1, true
		local ok, installed = pcall(options.changed)
		busy = false
		return ok and installed == true
	end
	-- A logical identity receipt observes the actual private constructor result;
	-- it never enrolls an active assignment or changes native/input admission.
	identity_receipts[owner] = { keys = clone(key_ids), known = clone(known), original_policy = original_policy }
	return owner
end
--- Pure logical identity of the published owner; no runtime or file port runs.
--- @param owner table Exact Manager-issued combinations owner.
--- @param keys table Complete immutable key source saved by its actual issuer.
--- @return boolean current
function M.instance_is_current(owner, keys)
	local receipt = type(owner) == "table" and identity_receipts[owner] or nil
	if not rawequal(instance, owner) or receipt == nil or type(keys) ~= "table" or getmetatable(keys) ~= nil
		or receipt.original_policy ~= true
		or not rawequal(rawget(package.loaded, "tap_hold.engine.key_combinations"), Shared)
		or getmetatable(Shared) ~= nil or rawget(Shared, "pair") ~= original_pair
		or rawget(Shared, "PAIR_SEPARATOR") ~= original_pair_separator then return false end
	local entries, count = {}, 0
	for index, key in next, keys do
		if type(index) ~= "number" or index < 1 or index % 1 ~= 0 or type(key) ~= "table"
			or getmetatable(key) ~= nil or type(rawget(key, "id")) ~= "string"
			or rawget(key, "combinations") ~= nil and type(rawget(key, "combinations")) ~= "boolean" then return false end
		entries[index], count = key, count + 1
	end
	local ids = {}
	for index = 1, count do
		local key = entries[index]
		if key == nil then return false end
		if rawget(key, "combinations") ~= false then ids[#ids + 1] = rawget(key, "id") end
	end
	if #ids ~= #receipt.keys then return false end
	for index, id in ipairs(ids) do if receipt.keys[index] ~= id then return false end end
	local expected = {}
	for _, first in ipairs(ids) do
		for _, second in ipairs(ids) do
			if first ~= second then expected[first .. original_pair_separator .. second] = true end
		end
	end
	return equal(receipt.known, expected)
end
function M.set_instance(owner)
	if type(owner) ~= "table" or type(owner.capture_runtime) ~= "function" then return false end
	instance = owner; return true
end
function M.install(options)
	if instance then return false end
	instance = M.new(options)
	return true
end
for _, name in ipairs({"get_action","get_hold","get_chord","chord_pair","chord_settings","configuration_entries","is_enabled","capture_edit_source","has_bindings","configuration_domain","capture_action","engine_options",
	"capture_runtime","capture_chord","capture_collision_inventory","acquire_delivery_fence","owns_delivery_fence","release_delivery_fence","configuration_pending","owns_configuration","validate_slot","acquire_configuration","release_configuration","configuration_snapshot","configuration_source","configuration_source_matches","configuration_candidate","apply_configuration"}) do
	M[name] = function(...)
		if not instance then return name == "get_action" and "none" or nil end
		return instance[name](...)
	end
end
--- Validates the exact privately issued source-backed pending settings.
--- @param configured table Original options object, never a caller copy.
--- @return boolean current
function M.buffered_settings_current(configured)
	local current=buffered_settings[configured]
	return type(current)=="function" and current(configured)==true or false
end
return M
