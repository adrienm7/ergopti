--- tests/unit/keyboard/tap_hold/test_manager_publication.lua

--- ==============================================================================
--- MODULE: What The Tap-Hold Manager Still Vouches For (Linux)
--- DESCRIPTION:
--- The manager publishes its binding catalogue, its pair options and its key
--- reservations only while everything they were built from is still what it
--- built them from. Each part is replaced in turn: the publication is withdrawn,
--- and comes back with the original.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.input_owner_fixture")

local CHORDS = '[mod_combos.config.tab_then_caps_lock]\ncombo="copy"\n'

--- A manager session with the given options; `chords` saves one key pair first.
local function session(options, body)
	if options.chords then
		options.public_chords = true
		options.before_manager = function(s) s.bytes = CHORDS end
	end
	Fixture.with_manager_session(options, body)
end

--- Replaces one field for the length of one check.
local function field(target, name, value)
	return function()
		local kept = rawget(target, name)
		rawset(target, name, value)
		return function() rawset(target, name, kept) end
	end
end

local function loaded_as(name, value) return field(package.loaded, name, value or {}) end

local function wrapped(target, name)
	local original = target[name]
	return field(target, name, function(...) return original(...) end)
end

local function metatable_on(target)
	return function()
		local kept = getmetatable(target)
		setmetatable(target, {})
		return function() setmetatable(target, kept) end
	end
end

--- Each tamper makes `observe` answer no, and the original answers yes again.
local function each(tampers, observe)
	helpers.assert_eq(observe(), true, "before any change")
	for _, tamper in ipairs(tampers) do
		local restore = tamper[2]()
		local ok, seen = pcall(observe)
		restore()
		helpers.assert_eq({ tamper[1], ok, seen }, { tamper[1], true, false })
		helpers.assert_eq(observe(), true, "after " .. tamper[1])
	end
end

--- The replacements of the modules and ports every publication rests on.
local function module_tampers()
	local Loader = require("tap_hold.engine.loader")
	local Engine = require("tap_hold.engine.engine")
	local Pairs = require("keyboard.engine.keys.combination_engine")
	return {
		{ "loader module", loaded_as("tap_hold.engine.loader") },
		{ "loader load", wrapped(Loader, "load") },
		{ "loader document", wrapped(Loader, "load_document") },
		{ "engine module", loaded_as("tap_hold.engine.engine") },
		{ "engine constructor", wrapped(Engine, "new") },
	}, Loader, Engine, Pairs
end

local function catalogue_cases()
	helpers.it("vouches for its key catalogue only while what built it is unchanged", function()
		session({ chords = true }, function(s)
			local manager, owner = s.manager, s.owner
			local tampers, Loader, Engine = module_tampers()
			local Combinations = require("shortcuts.engine.key_combinations")
			local loaded = manager.configuration_snapshot().loaded
			for _, tamper in ipairs({
				{ "manager module", loaded_as("tap_hold.engine.manager") },
				{ "manager metatable", metatable_on(manager) },
				{ "pair source metatable", metatable_on(Combinations) },
				{ "pair source module", loaded_as("shortcuts.engine.key_combinations") },
				{ "pair source constructor", wrapped(Combinations, "new") },
				{ "pair source currency", wrapped(Combinations, "instance_is_current") },
				{ "engine metatable", metatable_on(Engine) },
				{ "engine key codes", field(Engine.KEY_CODES, "tab", 1) },
				{ "loader metatable", metatable_on(Loader) },
				{ "owner metatable", metatable_on(owner) },
				{ "owner options", wrapped(owner, "engine_options") },
				{ "catalogue", field(loaded.catalog[1], "id", "other") },
				{ "keys", field(loaded.keys, "another", {}) },
				{ "hold picker", field(loaded.hold_picker, "modifiers", {}) },
			}) do tampers[#tampers + 1] = tamper end
			each(tampers, function() return manager.managed_combination_catalogue_current(owner) end)
			helpers.assert_eq(manager.managed_combination_catalogue_current({}), false)
			helpers.assert_eq(manager.managed_combination_catalogue_current(nil), false)
		end)
	end)

	helpers.it("publishes the catalogue only through its own observer and identity", function()
		session({ chords = true }, function(s)
			local manager = s.manager
			local Identity = require("settings.engine.publication.binding_identity")
			each({
				{ "observer replaced", field(manager, "managed_combination_catalogue_current", function() return true end) },
				{ "identity module", loaded_as("settings.engine.publication.binding_identity") },
				{ "identity metatable", metatable_on(Identity) },
				{ "identity catalogue", wrapped(Identity, "combination_binding_catalogue") },
				{ "engine key codes", field(require("tap_hold.engine.engine").KEY_CODES, "tab", 1) },
			}, function() return manager.published_binding_catalogue() ~= nil end)
		end)
	end)
end

--- The options the manager enrolled when it built the pair engine.
local function enrolled(manager)
	local index = 1
	while true do
		local name, value = debug.getupvalue(manager.managed_pair_options_current, index)
		assert(name, "the manager keeps its enrolled options")
		if name == "managed_options" then return (assert(next(value), "a pair engine was built")) end
		index = index + 1
	end
end

local function pair_cases()
	helpers.it("vouches for enrolled pair options only while nothing they rest on moved", function()
		session({ chords = true }, function(s)
			local manager, owner = s.manager, s.owner
			local configured = enrolled(manager)
			local tampers, _, _, Pairs = module_tampers()
			local Combinations = require("shortcuts.engine.key_combinations")
			local Catalogue = require("_generated.action_catalogue")
			local loaded = manager.configuration_snapshot().loaded
			for _, tamper in ipairs({
				{ "options metatable", metatable_on(configured) },
				{ "chords metatable", metatable_on(configured.chords) },
				{ "chords gone", field(configured, "chords", false) },
				{ "unknown chord action", field(configured.chords, "extra", "private_unlisted") },
				{ "manager metatable", metatable_on(manager) },
				{ "manager module", loaded_as("tap_hold.engine.manager") },
				{ "pair source module", loaded_as("shortcuts.engine.key_combinations") },
				{ "pair source constructor", wrapped(Combinations, "new") },
				{ "pair engine module", loaded_as("keyboard.engine.keys.combination_engine") },
				{ "pair engine constructor", wrapped(Pairs, "new") },
				{ "action catalogue module", loaded_as("_generated.action_catalogue") },
				{ "action catalogue entry", field(Catalogue.actions, "private_unlisted", {}) },
				{ "owner metatable", metatable_on(owner) },
				{ "owner options", wrapped(owner, "engine_options") },
				{ "catalogue", field(loaded.catalog[1], "id", "other") },
				{ "keys", field(loaded.keys, "another", {}) },
				{ "hold picker", field(loaded.hold_picker, "modifiers", {}) },
			}) do tampers[#tampers + 1] = tamper end
			each(tampers, function() return manager.managed_pair_options_current(owner, configured) end)
			helpers.assert_eq(manager.managed_pair_options_current({}, configured), false)
			helpers.assert_eq(manager.managed_pair_options_current(owner, {}), false)
			helpers.assert_eq(manager.set_paused(true), true)
			helpers.assert_eq(manager.managed_pair_options_current(owner, configured), false)
		end)
	end)
end

--- The modules whose replacement withdraws the navigation layer's provenance.
local function layer_tampers()
	local Nav = require("keyboard.engine.layers.nav_layer")
	local Paths = require("core.fs.engine.paths")
	local Codec = require("core.text.engine.toml_codec")
	local Engine = require("tap_hold.engine.engine")
	local Pairs = require("keyboard.engine.keys.combination_engine")
	local tampers = {
		{ "layer module", loaded_as("keyboard.engine.layers.nav_layer") },
		{ "layer metatable", metatable_on(Nav) },
		{ "layer load", wrapped(Nav, "load") },
		{ "layer observation", wrapped(Nav, "capture_source_observation") },
		{ "paths module", loaded_as("core.fs.engine.paths") },
		{ "shared root", wrapped(Paths, "shared_root") },
		{ "codec module", loaded_as("core.text.engine.toml_codec") },
		{ "codec decode", wrapped(Codec, "decode") },
		{ "engine module", loaded_as("tap_hold.engine.engine") },
		{ "engine metatable", metatable_on(Engine) },
		{ "pair engine module", loaded_as("keyboard.engine.keys.combination_engine") },
		{ "pair engine constructor", wrapped(Pairs, "new") },
	}
	for _, port in ipairs({ "new", "process", "tick", "handles", "release_all", "input_arm_state" }) do
		tampers[#tampers + 1] = { "engine " .. port, wrapped(Engine, port) }
	end
	return tampers
end

--- A session whose engine stands alone: a bound layer, no rolling key and no key
--- pair, so the manager judges the engine's own state.
local function alone(body)
	local text = ""
	for _, key in ipairs({ "escape", "tab", "enter", "space", "backspace", "delete" }) do
		text = text .. "[tap_hold.keys." .. key .. "]\nenabled = false\n"
	end
	session({ nav_fixture = true, tap_hold_text = text,
		before_manager = function(s) s.bytes = "[mod_combos]\nenabled = false\n" end }, body)
end

local function inventory_cases()
	helpers.it("reserves the keys of a bound layer only while its sources are the originals", function()
		alone(function(s)
			local manager, engine = s.manager, s.engine
			local frame = assert(manager.capture_collision_inventory(), "an idle engine is observed")
			local function observed()
				return manager.capture_collision_inventory() ~= nil and frame.current() == true
			end
			local tampers = layer_tampers()
			for _, tamper in ipairs({
				{ "base metatable", metatable_on(engine) },
				{ "layer map", field(engine, "nav_layer", {}) },
				{ "combinations flag", field(engine, "has_combinations", true) },
				{ "own arm observer", field(engine, "input_arm_state", function() end) },
				{ "layer in use", field(engine, "layer_depth", 1) },
				{ "undecided key", field(engine, "undecided", {}) },
				{ "armed one-shot", field(engine, "one_shot_until", 1) },
				{ "held key", field(engine.held, 30, true) },
				{ "layer key", field(engine.layer_keys, 30, true) },
				{ "counted key", field(engine.key_refs, 30, 1) },
				{ "physical key", field(engine.physical_down, 30, true) },
				{ "native key", field(engine.native_keys, 30, true) },
				{ "instant key", field(engine.instant_down, 30, true) },
				{ "one-shot key", field(engine.one_shot_keys, 30, true) },
				{ "swallowed key", field(engine.one_shot_swallowed, 30, true) },
				{ "passed key", field(engine.passed_down, 30, true) },
				{ "held modifier", field(engine.modifiers_down, 30, true) },
				{ "file reader", wrapped(require("core.fs.adapters.file_system"), "read_with_status") },
				{ "observer", wrapped(manager, "capture_collision_inventory") },
			}) do tampers[#tampers + 1] = tamper end
			each(tampers, observed)
			helpers.assert_eq(manager.set_paused(true), true)
			helpers.assert_nil(manager.capture_collision_inventory())
			helpers.assert_eq({ frame.current(), frame.sealed() }, { false, false })
		end)
	end)

	helpers.it("claims each configured tap-hold key and layer key once", function()
		alone(function(s)
			local frame = assert(s.manager.capture_collision_inventory())
			local seen, layer = {}, 0
			for _, claim in ipairs(frame.claims) do
				helpers.assert_eq({ claim.kind, claim.unmodified_only, #claim.codes }, { "prefix", true, 1 })
				helpers.assert_nil(seen[claim.binding], claim.binding)
				seen[claim.binding] = true
				if claim.binding:find("^nav_layer__") then layer = layer + 1 end
			end
			helpers.assert_true(seen.tap_hold__caps_lock or seen.tap_hold__left_shift or false)
			helpers.assert_true(layer > 0)
			helpers.assert_true(frame.sealed())
		end)
	end)
end

helpers.describe("tap-hold manager publication (binding-inventory)", catalogue_cases)
helpers.describe("tap-hold manager pair options (binding-inventory)", pair_cases)
helpers.describe("tap-hold manager key reservations (binding-inventory)", inventory_cases)
