--- tests/unit/keyboard/pair_scope_world.lua

--- ==============================================================================
--- MODULE: Pair Editor World
--- DESCRIPTION:
--- A small keyboard of two keys around the real pair editor
--- (keyboard/engine/keys/combinations_scope.lua): the configuration file, the
--- pairs in force, their action parameters and the three leases an edit takes.
---
--- FEATURES & RATIONALE:
--- 1. Real Publication: the editor runs with its real transaction, TOML writer
---    and settings plan. Only the disk and the two runtime owners are doubles.
--- 2. Leases Behave: the doubles refuse a second owner, install only for the
---    holder and read back what was installed, so a test compares the file with
---    what the keyboard does instead of counting calls.
--- 3. Any Answer Can Fail: break_answer() makes the calls of one owner raise or
---    answer something else, before or after it took effect.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codec = require("core.text.engine.toml_codec")
local Defaults = require("settings.engine.publication.defaults")
local Shared = require("tap_hold.engine.key_combinations")

local M = {}

M.PATH = "/controlled/config.toml"
M.BACKUP = "/controlled/config.bak"
M.PAIR = "caps_lock_then_tab"
M.REVERSE = "tab_then_caps_lock"
M.PARAMETER = "combination__caps_lock_then_tab__open_url"
M.SOURCE = table.concat({
	"[shortcuts.key_combination_taps]",
	'caps_lock_then_tab = "open_url"',
	'future_then_tab = "future"',
	"[shortcuts.key_combination_holds]",
	'caps_lock_then_tab = "shift"',
	"[gesture_parameters]",
	'combination__caps_lock_then_tab__open_url = "https://old.example"',
	'tap_key__tab__open_url = "https://foreign.example"',
	"[unrelated]",
	"keep = 42",
	"",
}, "\n")

-- Every tap is already its pair's chord: copying them has nothing to write.
M.COPIED = M.SOURCE .. '[mod_combos.config.caps_lock_then_tab]\ncombo = "open_url"\n'

local TAP_ACTIONS = { none = true, open_url = true, copy = true, one_shot_shift = true }
local CHORD_ACTIONS = { none = true, open_url = true, copy = true, alt_tab_monitor = true }
local HOLDS = { none = true, shift = true, alt = true }
local ENTRIES = {
	{ id = M.PAIR, first = "caps_lock", second = "tab" },
	{ id = M.REVERSE, first = "tab", second = "caps_lock" },
}
local KNOWN = { [M.PAIR] = true, [M.REVERSE] = true }

--- The settings this small keyboard declares, in the form of the generated manifest.
--- @return table manifest
function M.declarations()
	local function feature(path, kind, default)
		return { path = path, type = kind, default = default, recommended = default }
	end
	local function leaf(prefix, depth, suffix, recommended)
		return { prefix = prefix, depth = depth, suffix = suffix, default = "none", recommended = recommended }
	end
	return {
		features = {
			feature("category_enabled.key_combinations", "boolean", true),
			feature("mod_combos.simultaneous_threshold_ms", "number", 100),
			feature("mod_combos.symmetric", "boolean", false),
		},
		scopes = {
			shortcuts = { prefixes = { "shortcuts" } },
			key_combinations = {
				dynamic_defaults = {
					leaf("shortcuts.key_combination_taps", 1, nil, "copy"),
					leaf("shortcuts.key_combination_holds", 1, nil, "alt"),
					leaf("mod_combos.config", 2, "combo", "none"),
				},
				action_parameters = { restore = "remove", domains = { "combination" } },
			},
		},
	}
end

--- The reader the editor plans its writes with.
--- @param declarations table|nil Defaults to M.declarations().
--- @return table manifest
function M.manifest(declarations)
	declarations = declarations or M.declarations()
	local contract, entries = Defaults.new(declarations), {}
	for _, entry in ipairs(declarations.features) do entries[entry.path] = entry end
	return {
		find_entry_by_path = function(path) return entries[path] end,
		sparse_operation = contract.operation,
		scope_plan = contract.scope_plan,
	}
end

local function copy(value)
	if type(value) ~= "table" then return value end
	local result = {}
	for key, item in pairs(value) do result[key] = copy(item) end
	return result
end

local function same(left, right)
	if type(left) ~= "table" or type(right) ~= "table" then return left == right end
	for key, value in pairs(left) do if not same(value, right[key]) then return false end end
	for key in pairs(right) do if left[key] == nil then return false end end
	return true
end

--- What the keyboard does with a decoded configuration. An unknown value of one of
--- its pairs is read as none, except in a configuration about to be written.
local function pairs_of(document, strict)
	local function value(accepted, stored)
		if stored == nil or accepted[stored] then return stored or "none" end
		assert(not strict, "invalid known pair slot")
		return "none"
	end
	local shortcuts, combos = document.shortcuts or {}, document.mod_combos or {}
	local taps, holds = shortcuts.key_combination_taps or {}, shortcuts.key_combination_holds or {}
	local chords = combos.config or {}
	local result = { taps = {}, holds = {}, chords = {},
		enabled = (document.category_enabled or {}).key_combinations ~= false,
		delay = combos.simultaneous_threshold_ms or 100, symmetric = combos.symmetric == true }
	for id in pairs(KNOWN) do
		result.taps[id], result.holds[id] = value(TAP_ACTIONS, taps[id]), value(HOLDS, holds[id])
		result.chords[id] = value(CHORD_ACTIONS, (chords[id] or {}).combo)
	end
	return result
end

--- The pair parameters of a decoded configuration.
local function parameters_of(document)
	local result = {}
	for key, value in pairs(document.gesture_parameters or {}) do result[key] = value end
	return result
end

local function new_files(world)
	return {
		read_with_status = function(target)
			local content = world.bytes[target]
			return content, content and "ok" or "absent"
		end,
		write = function() error("an unconditional write is forbidden") end,
		remove_if_unchanged = function(target, expected)
			if world.bytes[target] ~= expected.content then return false, "changed meanwhile" end
			world.bytes[target] = nil
			return true
		end,
		write_if_unchanged = function(target, content, expected)
			if world.before_write then world.before_write(target, content) end
			if world.refused_path == target then return false, "refused by the disk" end
			if world.bytes[target] ~= expected.content then return false, "changed meanwhile" end
			world.bytes[target] = content
			if target == M.PATH then world.publications = world.publications + 1 end
			return true
		end,
	}
end

local function new_combinations(world)
	local owner = {}
	local function document()
		local content = world.bytes[M.PATH]
		return content and Codec.decode(content) or {}, content
	end
	local function frame()
		local decoded, content = document()
		if not same(pairs_of(decoded), world.pairs) then return nil end
		return { path = M.PATH, status = content and "ok" or "absent", content = content }
	end
	function owner.acquire_configuration(token)
		if world.pair_lease and world.pair_lease ~= token or world.fence and world.fence ~= token then return false end
		world.pair_lease = token
		return true
	end
	function owner.owns_configuration(token) return world.pair_lease == token end
	function owner.release_configuration(token)
		if world.pair_lease ~= token then return false end
		world.pair_lease = nil
		return true
	end
	function owner.acquire_delivery_fence(token)
		if world.pair_lease ~= token then return false end
		world.fence = token
		return true
	end
	function owner.owns_delivery_fence(token) return world.fence == token end
	function owner.release_delivery_fence(token)
		if world.fence ~= token or world.pair_lease then return false end
		world.fence = nil
		return true
	end
	function owner.configuration_domain(binding)
		local id = type(binding) == "string" and binding:match("^combination__(.+)$")
		return id and KNOWN[id] and "combination" or nil
	end
	function owner.validate_slot(kind, id, value)
		local accepted = ({ tap = TAP_ACTIONS, hold = HOLDS, combo = CHORD_ACTIONS })[kind]
		return KNOWN[id] == true and accepted ~= nil and accepted[value] == true
	end
	function owner.configuration_snapshot(token)
		return world.pair_lease == token and copy(world.pairs) or nil
	end
	function owner.configuration_source(token) return world.pair_lease == token and frame() or nil end
	function owner.configuration_source_matches(token, source)
		local content = world.bytes[M.PATH]
		return world.pair_lease == token and type(source) == "table" and source.path == M.PATH
			and source.status == (content and "ok" or "absent") and source.content == content
	end
	function owner.capture_edit_source(token)
		if world.pair_lease or world.fence and world.fence ~= token then return nil end
		local receipt = frame()
		if receipt then receipt.guard = function() return world.bytes[M.PATH] == receipt.content end end
		return receipt
	end
	function owner.configuration_candidate(decoded, strict) return pairs_of(decoded, strict) end
	function owner.apply_configuration(token, selected)
		if world.pair_lease ~= token then return false end
		world.pairs = copy(selected)
		return true
	end
	function owner.configuration_entries() return copy(ENTRIES) end
	function owner.chord_settings()
		return { simultaneous_threshold_ms = world.pairs.delay, combo_symmetric = world.pairs.symmetric }
	end
	return owner
end

local function new_parameters(world)
	local owner = {}
	local function matches(document)
		local stored = parameters_of(document)
		for _, side in ipairs({ { world.parameters, stored }, { stored, world.parameters } }) do
			for key, value in pairs(side[1]) do
				if side[2][key] ~= value then return false end
			end
		end
		return true
	end
	function owner.acquire_parameter_configuration(token)
		if world.parameter_lease and world.parameter_lease ~= token then return false end
		world.parameter_lease = token
		return true
	end
	function owner.release_parameter_configuration(token)
		if world.parameter_lease ~= token then return false end
		world.parameter_lease = nil
		return true
	end
	function owner.parameter_configuration_snapshot(token)
		return world.parameter_lease == token and copy(world.parameters) or nil
	end
	function owner.apply_parameter_configuration(token, values)
		if world.parameter_lease ~= token or type(values) ~= "table" then return false end
		world.parameters = copy(values)
		return true
	end
	-- As the real owner: every parameter of the file is compared, but only those
	-- whose binding the caller recognizes.
	function owner.parameter_configuration_matches(token, document, recognizes)
		return world.parameter_lease == token and (recognizes("any") ~= true or matches(document))
	end
	function owner.capture_parameter_source_guard(document, recognizes)
		return function() return owner.parameter_configuration_matches(nil, document, recognizes) end
	end
	function owner.split_action_parameter_key(key)
		if type(key) ~= "string" then return nil, nil end
		return key:match("^(.+)__(open_url)$")
	end
	function owner.get_action_parameter_spec(action) return action == "open_url" and "url" or nil end
	function owner.validate_action_parameter(action, value)
		return action == "open_url" and type(value) == "string" and value:match("^https://") ~= nil
	end
	function owner.stop_programs() return true end
	return owner
end

--- Builds the keyboard, its file and, unless asked otherwise, its pair editor.
--- @param settings table|nil { source = string|false, manifest, options }.
--- @return table world
function M.new(settings)
	settings = settings or {}
	local source = settings.source
	if source == nil then source = M.SOURCE end
	local document = source and Codec.decode(source) or {}
	local world = { bytes = { [M.PATH] = source or nil }, publications = 0,
		pairs = pairs_of(document), parameters = parameters_of(document) }
	world.source, world.initial_pairs, world.initial_parameters = source or nil, copy(world.pairs), copy(world.parameters)
	world.files = new_files(world)
	world.combinations, world.gestures = new_combinations(world), new_parameters(world)
	world.manifest = settings.manifest or M.manifest()
	--- Creates one pair editor over this keyboard.
	function world.editor(options)
		local ports = { path = M.PATH, backup_path = M.BACKUP, files = world.files, manifest = world.manifest,
			combinations = world.combinations, parameters = world.gestures }
		for key, value in pairs(options or {}) do ports[key] = value end
		return require("keyboard.engine.keys.combinations_scope").new(ports)
	end
	--- The decoded configuration file.
	function world.document() return Codec.decode(world.bytes[M.PATH]) end
	return world
end

--- Makes some calls of an owner answer wrongly.
--- @param owner table world.combinations or world.gestures.
--- @param name string Method name.
--- @param fault table { answer = any } or { raises = true }; `late` lets the call take effect first.
--- @param from number|nil The first failing call, counted from now. Defaults to 1.
--- @param to number|nil The last failing call. Defaults to every later one.
--- @return function repair Puts the owner's own method back.
--- @return function calls How many calls were made since.
function M.break_answer(owner, name, fault, from, to)
	local original, count = owner[name], 0
	from, to = from or 1, to or math.huge
	owner[name] = function(...)
		count = count + 1
		if count < from or count > to then return original(...) end
		if fault.late then original(...) end
		if fault.raises then error("PRIVATE NATIVE FAILURE") end
		return fault.answer
	end
	return function() owner[name] = original end, function() return count end
end

--- Asserts that the file and the keyboard are as they were before the edit.
function M.assert_untouched(world, label)
	helpers.assert_eq(world.bytes[M.PATH], world.source, label .. ": the file is as it was")
	helpers.assert_eq(world.pairs, world.initial_pairs, label .. ": the pairs in force are as they were")
	helpers.assert_eq(world.parameters, world.initial_parameters, label .. ": the parameters are as they were")
end

--- Asserts that no lease is left, so typing and the next edit are free again.
function M.assert_free(world, label)
	helpers.assert_eq(world.pair_lease, nil, label .. ": the pair lease is given back")
	helpers.assert_eq(world.parameter_lease, nil, label .. ": the parameter lease is given back")
	helpers.assert_eq(world.fence, nil, label .. ": key delivery is open again")
end

--- An edit row of one slot of the first pair.
--- @param slot string "tap", "hold", "combo" or "parameter".
--- @param value string|nil nil deletes it.
function M.row(slot, value)
	local sections = { tap = Shared.TAP_SECTION, hold = Shared.HOLD_SECTION,
		combo = "mod_combos.config." .. M.PAIR, parameter = "gesture_parameters" }
	local keys = { tap = M.PAIR, hold = M.PAIR, combo = "combo", parameter = M.PARAMETER }
	return { section = sections[slot], key = keys[slot], value = value, delete = value == nil or nil }
end

--- Edits the tap, the hold and the parameter of the first pair at once.
function M.edit(editor)
	return editor.edit({ M.row("tap", "copy"), M.row("hold", "alt"), M.row("parameter", "https://new.example") })
end

--- Copies the taps to the chords.
function M.copy_chords(editor) return editor.copy_taps_to_chords() end

return M
