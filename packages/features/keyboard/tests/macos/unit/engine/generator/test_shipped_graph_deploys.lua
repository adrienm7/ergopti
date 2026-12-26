--- tests/unit/keyboard/engine/generator/test_shipped_graph_deploys.lua

--- ==============================================================================
--- MODULE: The Shipped Rule Graph Deploys
--- DESCRIPTION:
--- Builds the Karabiner configuration from the shipped catalogues and rule
--- files, as the app does at boot, and hands it to the merge that deploys it:
--- every preset and switch position must pass the merge's own validation, and
--- merging into an existing karabiner.json edits the selected profile only.
--- The JSON files are decoded by the hs stub, which shares equal JSON values
--- the way Hammerspoon's LuaSkin does.
---
--- ROOT CAUSES ENCODED:
--- 1. dev.148 refused every deploy on a Mac with « generated rule 1
---    manipulator 3 has inconsistent managed conditions ». hs.json.decode
---    returned CapsWord's 30 identical conditions lists as one table, and the
---    generation gate appended its two conditions to it once per manipulator
---    (json-shared-tables).
--- 2. No test built the shipped graph and merged it: the generator tests
---    stopped at the build, whose output the merge alone validates.
--- 3. A graph where two manipulators share a table reached the merge and
---    failed there with no hint of the cause; the gate now refuses it where
---    the graph is built.
--- ==============================================================================

local helpers    = require("tests.helpers")
local SourceFile = require("tests.support.source_file")

local TOKEN        = "0123456789abcdef0123456789abcdef"
local DATA_DIR     = helpers.driver_root() .. "keyboard/data/"
local KARABINER_OUT = "/ergopti-test/karabiner/karabiner.json"

-- A user's own rule, present in two profiles: hs.json.decode returns the two
-- equal rules lists as one table.
local EXISTING_WITH_TWIN_PROFILES = [[{
	"profiles": [
		{ "name": "Work", "selected": false, "complex_modifications": { "rules": [
			{ "description": "User rule", "manipulators": [
				{ "type": "basic", "from": { "key_code": "f18" }, "to": [ { "key_code": "f19" } ] } ] } ] } },
		{ "name": "Default", "selected": true, "complex_modifications": { "rules": [
			{ "description": "User rule", "manipulators": [
				{ "type": "basic", "from": { "key_code": "f18" }, "to": [ { "key_code": "f19" } ] } ] } ] } }
	]
}]]

--- Loads the generator and the shipped catalogues with an existing file.
--- @param existing string|nil Content of karabiner.json; nil when absent.
--- @param json_codec table|nil Replacement adapters.json_codec.
--- @param run function Receives the actual generator, catalogues and owned private source.
--- @param locale_code string|nil Use the actual locale owner instead of unresolved test labels.
--- @param layout_id string|nil Explicit registered input source; fixtures normally select Ergopti.
local function with_generator(existing, json_codec, run, locale_code, layout_id)
	helpers.with_fresh_modules({
		"core.fs.adapters.file_system",
		"core.fs.adapters.json_codec",
		"settings.engine.paths",
		"platform.input.keycodes",
		"core.logger.engine.logger",
		"core.text.engine.toml.codec",
		"keyboard.engine.runtime.config",
		"keyboard.engine.runtime.generator",
		"layouts.engine.registry.registry",
		"core.i18n.engine.i18n",
		"core.i18n.engine.locale",
		"core.i18n.engine.core",
		"core.text.engine.toml_codec",
	}, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["settings.engine.paths"] = {
			get_config_dir = function() return "/tmp/ergopti_test" end,
		}
		package.loaded["platform.input.keycodes"] = {
			to_name                 = function(code) return "key_" .. tostring(code) end,
			F13_KARABINER_RETURN    = 105,
			F14_KARABINER_BACKSPACE = 107,
			F15_KARABINER_ESCAPE    = 113,
			F20_LAYER_NAV_ENTERED   = 90,
			F19_LAYER_NAV_EXITED    = 80,
		}
		local toml_stub = { encode = function() return "" end, decode = function() return {} end }
		package.loaded["core.text.engine.toml_codec"] = toml_stub
		package.loaded["core.text.engine.toml.codec"] = toml_stub
		local file_state = { content = existing, writes = 0 }
		package.loaded["core.fs.adapters.file_system"] = {
			read = SourceFile.read,
			read_with_status = function(path)
				if path == KARABINER_OUT then
					if file_state.content == nil then return nil, "absent" end
					return file_state.content, "ok"
				end
				return SourceFile.read(path), "ok"
			end,
			prepare_parent_for_create = function() return true end,
			write_if_unchanged = function(path, content, expected)
				assert(path == KARABINER_OUT, "only the owned private output is writable")
				if expected.status ~= "ok" or expected.content ~= file_state.content then
					return false, "source changed before publication"
				end
				file_state.content = content
				file_state.writes = file_state.writes + 1
				return true
			end,
		}
		if json_codec then package.loaded["core.fs.adapters.json_codec"] = json_codec end

		package.loaded["layouts.engine.registry.registry"] = require("tests.support.active_layout_registry_fixture").new(
			layout_id or "ergopti", layout_id == "ergol" and "ansi" or "iso")

		local Config    = helpers.load_with_stubs("keyboard.engine.runtime.config")
		local config_i18n = require("core.i18n.engine.i18n")
		local Generator = helpers.load_with_stubs("keyboard.engine.runtime.generator")
		if locale_code then
			-- Exercise the same lazy locale owner as the standalone native probe,
			-- rather than the baseline helper's unresolved-key i18n double.
			package.loaded["core.i18n.engine.i18n"] = nil
			package.loaded["core.i18n.engine.locale"] = nil
			local actual_i18n = require("core.i18n.engine.i18n")
			require("core.i18n.engine.locale").set_locale(locale_code)
			config_i18n.get = actual_i18n.get
			config_i18n.has = actual_i18n.has
		end
		local keys      = assert(Config.load_tap_hold_keys(DATA_DIR .. "tap_hold_keys.json"))
		local combos    = assert(Config.load_mod_combos(DATA_DIR .. "mod_combos.json"))
		run({
			Generator     = Generator,
			Config        = Config,
			file_state    = file_state,
			actions       = assert(Config.load_available_actions(DATA_DIR .. "actions.json")),
			keys          = keys,
			combos        = combos,
			non_canonical = Config.compute_non_canonical_combos(combos),
		})
	end)
end

--- Builds the configuration of one shipped preset.
--- @param env table with_generator environment.
--- @param preset string "default" or "recommended".
--- @param tap_holds boolean Tap-Holds switch.
--- @param combinations boolean Key-combinations switch.
--- @return table|nil config, string|nil err, table legacy_rules, table legacy_context
local function build(env, preset, tap_holds, combinations)
	local state = preset == "recommended"
		and env.Config.build_recommended_state(env.keys, env.combos)
		or env.Config.build_default_state(env.keys, env.combos)
	state.tap_holds_enabled = tap_holds
	state.key_combinations_enabled = combinations
	return env.Generator.build_karabiner_json(
		state, env.actions, env.keys, env.combos, env.non_canonical, DATA_DIR, TOKEN)
end

helpers.describe("the shipped rule graph deploys (json-shared-tables)", function()
	for _, preset in ipairs({ "default", "recommended" }) do
		for _, tap_holds in ipairs({ false, true }) do
			for _, combinations in ipairs({ false, true }) do
				local name = string.format(
					"localized canonical %s graph keeps personal profiles with unused action ambiguity (%s/%s)",
					preset, tostring(tap_holds), tostring(combinations))
				helpers.it(name, function()
					with_generator(EXISTING_WITH_TWIN_PROFILES, nil, function(env)
						local by_id = {}
						for _, action in ipairs(env.actions) do by_id[action.id] = action end
						helpers.assert_eq(by_id.cmd_tab.label, by_id.alt_tab_apps.label,
							"the actual French registry aliases reproduce the native label collision")
						helpers.assert_eq(by_id.cmd_tab.karabiner_to[1].key_code, "tab")
						helpers.assert_eq(by_id.alt_tab_apps.karabiner_to[1].key_code, "f17")
						local generated, detail, legacy, context = build(env, preset, tap_holds, combinations)
						helpers.assert_not_nil(generated, detail)
						local source = require("core.fs.adapters.json_codec").decode(EXISTING_WITH_TWIN_PROFILES)
						local merged, merge_error, snapshot = env.Generator.merge_into_existing_config(
							generated, KARABINER_OUT, legacy, context)
						helpers.assert_not_nil(merged, merge_error)
						helpers.assert_eq(snapshot.content, EXISTING_WITH_TWIN_PROFILES)
						helpers.assert_true(helpers.deep_equal(merged.profiles[1], source.profiles[1]),
							"the inactive personal profile must remain structurally exact")
						helpers.assert_true(helpers.deep_equal(
							merged.profiles[2].complex_modifications.rules[1],
							source.profiles[2].complex_modifications.rules[1]),
							"the selected personal rule must remain structurally exact")
						local deployed, deploy_error = env.Generator.merge_and_deploy_config(
							generated, KARABINER_OUT, legacy, context)
						helpers.assert_true(deployed, deploy_error)
						helpers.assert_eq(env.file_state.writes, 1, "the exact source receipt owns one publication")
						local repeated, repeat_detail, attempts = env.Generator.merge_and_deploy_config(
							generated, KARABINER_OUT, legacy, context)
						helpers.assert_true(repeated, repeat_detail)
						helpers.assert_eq(repeat_detail, "unchanged")
						helpers.assert_eq(attempts, 0)
						helpers.assert_eq(env.file_state.writes, 1, "confirmation cannot rewrite the source")
					end, "fr")
				end)
			end
		end
	end

	for _, preset in ipairs({ "default", "recommended" }) do
		for _, tap_holds in ipairs({ true, false }) do
			for _, combinations in ipairs({ true, false }) do
				local name = string.format(
					"%s preset, Tap-Holds %s, key combinations %s: the merge accepts the build (json-shared-tables)",
					preset, tap_holds and "on" or "off", combinations and "on" or "off")
				helpers.it(name, function()
					with_generator(nil, nil, function(env)
						local config, err, legacy_rules, legacy_context = build(env, preset, tap_holds, combinations)
						helpers.assert_true(config ~= nil, "build: " .. tostring(err))
						local merged, merge_err = env.Generator.merge_into_existing_config(
							config, KARABINER_OUT, legacy_rules, legacy_context)
						helpers.assert_true(merged ~= nil, "merge: " .. tostring(merge_err))
					end)
				end)
			end
		end
	end

	-- (owned-revision-config-keys) The owned runtime loads this document with the
	-- 9312593e configuration reader, the shared one with 16.0.0's. Between them a
	-- rule's `enabled` moved to the unresolved JSON, `description_notes` became a
	-- strictly typed array, `available_since` lost its type check, the global
	-- update and quit keys were renamed or dropped and profiles gained
	-- `ignore_pointing_device_events_by_default`, and a device's `ignore` default
	-- is resolved from its identifiers before loading (a keyboard is still not
	-- ignored and still drives the Caps Lock LED). Keys outside these lists would
	-- be read differently by the two runtimes, so a new one needs that comparison
	-- first (tests/support/karabiner_model.lua, OWNED RUNTIME REVISION).
	helpers.it("(owned-revision-config-keys) emits only keys both runtime revisions read alike", function()
		local DOCUMENT_KEYS = { profiles = true }
		local PROFILE_KEYS = { name = true, selected = true, complex_modifications = true,
			virtual_hid_keyboard = true, devices = true }
		local DEVICE_KEYS = { identifiers = true, simple_modifications = true }
		local VIRTUAL_KEYBOARD_KEYS = { country_code = true, keyboard_type_v2 = true }
		local RULE_KEYS = { description = true, manipulators = true }
		local function only(keys, value, where)
			for key in pairs(value) do
				helpers.assert_true(keys[key] == true, where .. " carries the key " .. tostring(key))
			end
		end
		with_generator(nil, nil, function(env)
			for _, preset in ipairs({ "default", "recommended" }) do
				local config, err = build(env, preset, true, true)
				helpers.assert_not_nil(config, err)
				only(DOCUMENT_KEYS, config, preset .. " document")
				for index, profile in ipairs(config.profiles) do
					only(PROFILE_KEYS, profile, preset .. " profile " .. index)
					only({ rules = true }, profile.complex_modifications, preset .. " complex_modifications")
					only(VIRTUAL_KEYBOARD_KEYS, profile.virtual_hid_keyboard, preset .. " virtual_hid_keyboard")
					for device_index, device in ipairs(profile.devices) do
						only(DEVICE_KEYS, device, preset .. " device " .. device_index)
						helpers.assert_eq(device.identifiers, { is_keyboard = true },
							"a keyboard is the one device whose defaults both revisions resolve alike")
						helpers.assert_eq(#device.simple_modifications, 0)
					end
					helpers.assert_true(#profile.complex_modifications.rules > 0, preset .. " emits rules")
					for rule_index, rule in ipairs(profile.complex_modifications.rules) do
						only(RULE_KEYS, rule, preset .. " rule " .. rule_index)
					end
				end
			end
		end)
	end)

	helpers.it("merging edits the selected profile only, even when another one is equal (json-shared-tables)", function()
		with_generator(EXISTING_WITH_TWIN_PROFILES, nil, function(env)
			local config, err, legacy_rules, legacy_context = build(env, "recommended", true, true)
			helpers.assert_true(config ~= nil, "build: " .. tostring(err))
			local merged, merge_err = env.Generator.merge_into_existing_config(
				config, KARABINER_OUT, legacy_rules, legacy_context)
			helpers.assert_true(merged ~= nil, "merge: " .. tostring(merge_err))
			local work_rules = merged.profiles[1].complex_modifications.rules
			helpers.assert_eq(#work_rules, 1, "the unselected profile keeps its one rule")
			helpers.assert_eq(work_rules[1].description, "User rule")
			helpers.assert_true(#merged.profiles[2].complex_modifications.rules > 1,
				"the selected profile receives the managed rules")
		end)
	end)

	helpers.it("a graph whose manipulators share a table is refused where it is built (json-shared-tables)", function()
		-- A codec whose graph shares a table: two of capsword.json's Caps Lock exits.
		local sharing_codec = {
			decode = function(raw)
				local graph = hs.json.decode(raw)
				local exit = nil
				for _, manipulator in ipairs(type(graph) == "table" and graph.manipulators or {}) do
					if manipulator.from.key_code == "caps_lock" then exit = manipulator end
				end
				if exit then table.insert(graph.manipulators, exit) end
				return graph, nil
			end,
			encode = function(value) return hs.json.encode(value), nil end,
		}
		with_generator(nil, sharing_codec, function(env)
			local config, err = build(env, "default", true, true)
			helpers.assert_eq(config, nil, "the build is refused")
			helpers.assert_true(tostring(err):find("shares a table with an earlier manipulator", 1, true) ~= nil,
				"the error names the shared table: " .. tostring(err))
		end)
	end)
end)

--- Reads the actual base character of one of the two independently expected
--- Carbon positions. This receiving model does not exercise native HID/Quartz.
--- @param xml string Actual installed-source producer input.
--- @param code integer Carbon virtual code.
--- @return string character
local function base_character(xml, code)
	local base = assert(xml:match('<keyMap%s+index="0"[^>]*>(.-)</keyMap>'))
	local key = assert(base:match('<key%s+code="' .. code .. '"%s+(.-)/>'))
	local output = key:match('output="([^"]*)"')
	if output == nil then
		local action = assert(key:match('action="([^"]+)"'))
		local body = assert(xml:match('<action%s+id="' .. action .. '"%s*>(.-)</action>'))
		output = assert(body:match('<when%s+state="none"%s+output="([^"]*)"'))
	end
	return output:gsub("&#x003c;", "<")
end

helpers.describe("Shipped graph declared input-source convention (iso-consumer-metadata)", function()
	for _, scenario in ipairs({
		{ id = "ergopti", form = "iso", extra = "ê", top = "$" },
		{ id = "ergol", form = "ansi", extra = "<", top = "`" },
	}) do
		helpers.it("(iso-consumer-metadata) receives actual shipped characters with " .. scenario.id, function()
			with_generator(nil, nil, function(env)
				local graph, err = build(env, "recommended", true, true)
				helpers.assert_not_nil(graph, err)
				local virtual = graph.profiles[1].virtual_hid_keyboard.keyboard_type_v2
				-- Issue #99: the ANSI product passes the ISO pair through; the ISO
				-- product swapped it on the maintainer's Apple ISO keyboard.
				helpers.assert_eq(virtual, "ansi")
				local snapshot = require("layouts.engine.registry.registry").snapshot()
				local entry = assert(require("layouts.engine.registry.registry_core").find_entry(snapshot.index, scenario.id))
				local xml = SourceFile.read(helpers.shared(require("core.text.engine.repo_root").id_from_tree("layouts.registry") .. "/" .. entry.file))
				-- Independently authored, never the production tables: the usage the
				-- keyboard of the layout's form reports (an ISO keyboard sends 0x64 left
				-- of 1 and 0x35 left of Z), and what each product types for a usage.
				local reported = {
					iso = { extra = "grave_accent_and_tilde", top = "non_us_backslash" },
					ansi = { extra = "non_us_backslash", top = "grave_accent_and_tilde" },
				}
				local product = {
					ansi = { grave_accent_and_tilde = 50, non_us_backslash = 10 },
					iso = { grave_accent_and_tilde = 10, non_us_backslash = 50 },
				}
				local keys = reported[scenario.form]
				helpers.assert_eq(base_character(xml, product[virtual][keys.extra]), scenario.extra)
				helpers.assert_eq(base_character(xml, product[virtual][keys.top]), scenario.top)
				helpers.assert_true(base_character(xml, product.iso[keys.extra]) ~= scenario.extra,
					"the ISO-product control must actually change the character")
			end, nil, scenario.id)
		end)
	end
	helpers.it("(iso-consumer-metadata) refuses undeclared or contradictory source fixtures", function()
		local fixture = require("tests.support.active_layout_registry_fixture")
		helpers.assert_throws(function() fixture.new("missing-source", "ansi") end)
		helpers.assert_throws(function() fixture.new("ergopti", "ansi") end)
	end)
end)
