--- tests/unit/keyboard/engine/layers/test_script_chord_sources.lua

--- ==============================================================================
--- MODULE: Script Chord Sources (macOS)
--- DESCRIPTION:
--- The chords that pause, reload or quit Ergopti are built from two shipped
--- files: the chord catalogue and the physical-key registry. A driver without
--- its emergency chords must not start as if it had them, so a file that is
--- missing, half read or malformed raises and names itself.
---
--- COVERAGE:
--- 1. Each way of failing to read either file, apart from a malformed text.
--- 2. Each file is read once.
--- 3. The registry gives every key once, but no button, no holder and no fn.
--- 4. The slots are published to the settings only once read.
--- 5. A plan, a slot or a holder that cannot make a rule is refused.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Json     = require("core.text.engine.json")
local Recorded = require("tests.support.keyboard.recorded_module")

local REGISTRY = "layouts/data/keycodes/physical_keys.json"
local CATALOGUE = "shortcuts/data/actions/script_chords.json"
local HOLDER = "ke_held_right_command"
local CATALOGUE_MODULE = "keyboard.engine.layers.script_chord_catalogue"

local PATHS = { shared = function(rel) return helpers.shared(rel) end }





-- ====================================
-- ====================================
-- ======= 1/ Doubles and setup =======
-- ====================================
-- ====================================

--- Loads the rules with the shipped files; `doubles` replaces modules.
local function with_rules(doubles, scenario)
	local loaded = { ["core.fs.engine.paths"] = PATHS }
	for name, double in pairs(doubles) do loaded[name] = double end
	Recorded.with("keyboard.engine.layers.script_chord_rules", loaded, scenario)
end

--- Loads the catalogue with a manifest double.
local function with_catalogue(defaults, scenario)
	Recorded.with(CATALOGUE_MODULE, {
		["core.fs.engine.paths"] = PATHS,
		["menu.engine.manifest_reader"] = { default_for = function(path)
			return defaults[path:match("[^.]+$")]
		end },
	}, scenario)
end

--- Asserts that a call raises a message holding a text.
local function refuses(expected, why, call, ...)
	local ok, err = pcall(call, ...)
	helpers.assert_eq(ok, false, why)
	helpers.assert_contains(tostring(err), expected, why)
end

--- The keys that end a sequence, read from the rule apply_sequence appends.
local function ending_keys(rules_module)
	local rules, keys = rules_module.apply_sequence({}, HOLDER), {}
	helpers.assert_eq(#rules, 1, "the sequence adds its own rule")
	for _, manipulator in ipairs(rules[1].manipulators) do keys[#keys + 1] = manipulator.from.key_code end
	return keys
end

--- A registry text whose keys have the given Karabiner key codes.
local function registry_of(codes)
	local keys = {}
	for index, code in ipairs(codes) do keys["Key" .. index] = { karabiner = { key_code = code } } end
	return Json.encode({ keys = keys })
end





-- ===================================
-- ===================================
-- ======= 2/ The key registry =======
-- ===================================
-- ===================================

helpers.describe("Script chord sequence keys", function()
	helpers.it("names the key registry it cannot read, complete or decode", function()
		local path = helpers.shared(REGISTRY)
		local function refused(handle, expected, why)
			with_rules({}, function(rules)
				Recorded.with_shipped_file(REGISTRY, handle, function()
					refuses("script chord rules: " .. expected, why, rules.apply_sequence, {}, HOLDER)
				end)
			end)
		end
		refused(nil, "cannot read " .. path, "a missing file")
		for why, handle in pairs(Recorded.broken_handles(registry_of({ "tab" }))) do
			refused(handle, "cannot complete read of " .. path, why)
		end
		for _, text in ipairs({ "{", "5", "{}", '{"keys": 5}' }) do
			refused(Recorded.handle(text), path .. " is malformed", text)
		end
		refused(Recorded.handle('{"keys": {}}'), "the physical-key registry names no Karabiner key", "no key")
		with_rules({ ["core.fs.engine.paths"] = { shared = function() return nil end } }, function(rules)
			refuses("script chord rules: cannot read nil", "no shared tree", rules.apply_sequence, {}, HOLDER)
		end)
	end)

	helpers.it("ends a sequence on every named key, once, but the holder and fn", function()
		local text = Json.encode({ keys = {
			A = { karabiner = { key_code = "tab" } }, B = { karabiner = { key_code = "tab" } },
			C = { karabiner = { key_code = "a" } }, D = { karabiner = { key_code = "fn" } },
			E = { karabiner = { key_code = "right_command" } }, F = { karabiner = { key_code = "undefined" } },
			G = { karabiner = { key_code = "Not A Key" } }, H = { karabiner = { pointing_button = "button4" } },
			I = { karabiner = { key_code = 5 } }, J = { karabiner = "tab" }, K = "tab", L = {},
		} })
		with_rules({}, function(rules)
			Recorded.with_shipped_file(REGISTRY, Recorded.handle(text), function(opens)
				helpers.assert_eq(ending_keys(rules), { "a", "tab" })
				helpers.assert_eq(ending_keys(rules), { "a", "tab" })
				helpers.assert_eq(opens.count, 1, "the registry is read once")
			end)
		end)
		with_rules({}, function(rules)
			Recorded.with_shipped_file(REGISTRY, Recorded.handle(registry_of({ "escape" })), function()
				helpers.assert_eq(ending_keys(rules), { "escape" }, "one key is enough")
			end)
		end)
	end)

	helpers.it("starts the sequence right after the holder's own event", function()
		with_rules({}, function(rules)
			local function set(name, value) return { set_variable = { name = name, value = value } } end
			local holder = { type = "basic", from = { key_code = "right_command" },
				to = { { key_code = "right_option" }, set("other", 1), set(HOLDER, 0), set(HOLDER, 1), { key_code = "x" } } }
			local bare, sequence = { description = "no manipulator" }, HOLDER .. "_sequence"
			local deployed = { { manipulators = { holder } }, bare }
			helpers.assert_true(rules.apply_sequence(deployed, HOLDER) == deployed, "the deployed list is the answer")
			helpers.assert_eq(holder.to, { { key_code = "right_option" }, set("other", 1), set(HOLDER, 0),
				set(HOLDER, 1), set(sequence, 1), { key_code = "x" } })
			helpers.assert_eq(holder.to_after_key_up, { set(sequence, 0) })
			helpers.assert_eq(#deployed, 3)
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ What makes a rule =======
-- ====================================
-- ====================================

helpers.describe("Script chord rule inputs", function()
	helpers.it("refuses a plan that is no plan and a slot nobody declares", function()
		with_rules({}, function(rules)
			for _, plan in ipairs({ "plan", {}, { normal = {} }, { paused = {} }, { normal = "x", paused = {} },
				{ normal = {}, paused = "x" } }) do
				refuses("script chord rules need a plan with normal and paused slots", "plan", rules.running, plan, HOLDER)
			end
			for _, plan in ipairs({ { normal = { no_such_slot = true }, paused = {} },
				{ normal = {}, paused = { no_such_slot = true } } }) do
				refuses("unknown slot no_such_slot", "slot", rules.plan_or_default, plan)
			end
			refuses("unknown slot script_altgr_enter", "a slot is on or absent", rules.plan_or_default,
				{ normal = { script_altgr_enter = false }, paused = {} })
		end)
	end)

	helpers.it("refuses a running chord without its holder variable", function()
		with_rules({}, function(rules)
			for _, holder in ipairs({ false, 5, "" }) do
				refuses("script chord rules need the holder variable", tostring(holder), rules.sequence_var, holder or nil)
			end
			helpers.assert_eq(rules.sequence_var(HOLDER), HOLDER .. "_sequence")
		end)
	end)

	helpers.it("names a slot no sentinel stands for", function()
		local slot = { id = "script_altgr_extra", karabiner = "page_up" }
		local catalogue = { slots = { slot }, by_id = { [slot.id] = slot }, paused_actions = {} }
		with_rules({ [CATALOGUE_MODULE] = { get = function() return catalogue end } }, function(rules)
			refuses("script chord rules: no sentinel for script_altgr_extra", "running", rules.running,
				{ normal = { script_altgr_extra = true }, paused = {} }, HOLDER)
			refuses("script chord rules: no sentinel for script_altgr_extra", "paused", rules.paused,
				{ normal = {}, paused = { script_altgr_extra = true } })
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 4/ The catalogue =======
-- ================================
-- ================================

helpers.describe("Script chord catalogue source", function()
	helpers.it("names the catalogue it cannot read, complete or decode, and recovers", function()
		local path = helpers.shared(CATALOGUE)
		local valid = Recorded.read_file(path)
		with_catalogue({}, function(catalogue)
			local function refused(handle, expected, why)
				Recorded.with_shipped_file(CATALOGUE, handle, function()
					refuses("script chords: " .. expected, why, catalogue.get)
				end)
			end
			refused(nil, "cannot read " .. path, "a missing file")
			for why, handle in pairs(Recorded.broken_handles(valid)) do
				refused(handle, "cannot complete read of " .. path, why)
			end
			for _, text in ipairs({ "{", "5" }) do refused(Recorded.handle(text), path .. " is malformed", text) end
			refused(Recorded.handle("{}"), "the catalogue declares no slot", "an empty catalogue")
			-- « __ » separates the parts of a stored binding: such an id could not be read back.
			refuses("invalid published slot set", "an ambiguous slot id", function()
				Recorded.with_shipped_file(CATALOGUE, Recorded.handle(Json.encode({ paused_actions = { "script_pause" },
					slots = { { id = "script__enter", karabiner = "return_or_enter" } } })), function() catalogue.get() end)
			end)
			helpers.assert_eq(#catalogue.get().slots, 4, "a refused file is not kept")
		end)
		Recorded.with(CATALOGUE_MODULE, { ["core.fs.engine.paths"] = { shared = function() return nil end } },
			function(catalogue) refuses("script chords: cannot read nil", "no shared tree", catalogue.get) end)
	end)

	helpers.it("reads the catalogue once until it is reset", function()
		local valid = Recorded.read_file(helpers.shared(CATALOGUE))
		with_catalogue({}, function(catalogue)
			Recorded.with_shipped_file(CATALOGUE, Recorded.handle(valid), function(opens)
				local first = catalogue.get()
				helpers.assert_true(catalogue.get() == first)
				helpers.assert_eq(opens.count, 1)
				catalogue._reset()
				catalogue.get()
				helpers.assert_eq(opens.count, 2)
			end)
		end)
	end)

	helpers.it("publishes the slots it read, and none before a read or after a reset", function()
		with_catalogue({}, function(catalogue)
			local slots = {}
			for _, id in ipairs({ "enter", "backspace", "delete", "escape" }) do slots["script_altgr_" .. id] = true end
			helpers.assert_nil(catalogue.published_binding_catalogue(), "publishing reads no file")
			catalogue.get()
			local published = catalogue.published_binding_catalogue()
			helpers.assert_eq(published, { prefix = "script__", slots = slots })
			published.slots.script_altgr_enter = nil
			local Publication = require("settings.engine.publication.binding_publication")
			helpers.assert_eq(Publication.current("script", CATALOGUE_MODULE, catalogue), { prefix = "script__", slots = slots })
			catalogue._reset()
			helpers.assert_nil(catalogue.published_binding_catalogue())
		end)
	end)

	helpers.it("plans the manifest defaults, and refuses a switch that is neither on nor off", function()
		local defaults = { chords_enabled = true, script_altgr_enter = "script_pause", script_altgr_escape = "none",
			script_altgr_delete = "open_url" }
		with_catalogue(defaults, function(catalogue)
			local assignments, on = catalogue.defaults()
			helpers.assert_eq(assignments, { script_altgr_enter = "script_pause", script_altgr_escape = "none",
				script_altgr_delete = "open_url" })
			helpers.assert_eq(on, true)
			helpers.assert_eq(catalogue.default_plan().normal, { script_altgr_enter = true, script_altgr_delete = true })
			helpers.assert_nil(catalogue.default_plan().paused.script_altgr_delete)
			defaults.chords_enabled = false
			helpers.assert_eq(catalogue.default_plan(), { normal = {}, paused = {} })
			defaults.chords_enabled = "yes"
			refuses("script chords: the switch default must be a boolean", "switch", catalogue.default_plan)
		end)
	end)
end)
