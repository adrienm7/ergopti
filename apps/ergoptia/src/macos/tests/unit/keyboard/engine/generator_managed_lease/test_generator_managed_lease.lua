--- tests/unit/keyboard/engine/generator_managed_lease/test_generator_managed_lease.lua

--- ==============================================================================
--- MODULE: Managed Lease Generator Generation Gates
--- DESCRIPTION:
--- Verifies exact ownership and non-destructive generation with isolated fixtures.
--- ==============================================================================

local helpers = require("tests.helpers")
local support = require("tests.support.generator_managed_lease_fixture")
local Sequence = require("tests.support.settings.script_chord_sequence")
local TOKEN = support.TOKEN
local OLD_TOKEN_A = support.OLD_TOKEN_A
local MODE_NAME = support.MODE_NAME
local REVOKED_NAME = support.REVOKED_NAME
local state = support.state
local condition_count = support.condition_count
local collect_variable_names = support.collect_variable_names
local with_fixture = support.with_fixture

helpers.describe("Karabiner generator managed lease gates", function()
	helpers.it("rejects missing and malformed generation tokens", function()
		with_fixture(function(fixture)
			local Generator = fixture.Generator
			local build = fixture.build
			local missing_result, missing_err = build(nil)
			helpers.assert_nil(missing_result, "an omitted lease token must fail closed")
			helpers.assert_true(type(missing_err) == "string" and missing_err ~= "")
			for _, token in ipairs({ false, "", "abc", string.rep("g", 32), string.rep("a", 31), string.rep("a", 33), string.rep("A", 32) }) do
				local result, err = build(token)
				helpers.assert_nil(result, "invalid token must fail closed: " .. tostring(token))
				helpers.assert_true(type(err) == "string" and err ~= "", "invalid token must explain the failure")
			end
			local paused_result, paused_err = Generator.build_paused_script_control_rules(nil)
			helpers.assert_nil(paused_result, "pause-only rules must also reject an omitted token")
			helpers.assert_true(type(paused_err) == "string" and paused_err ~= "")
		end)
	end)

	helpers.it("derives exact generation-scoped variable names", function()
		with_fixture(function(fixture)
			local Generator = fixture.Generator
			helpers.assert_eq(Generator.mode_variable_name(TOKEN), MODE_NAME)
			helpers.assert_eq(Generator.revoked_variable_name(TOKEN), REVOKED_NAME)
		end)
	end)

	helpers.it("scopes every runtime producer and consumer without mutating the cached catalogue", function()
		with_fixture(function(fixture)
			local Generator = fixture.Generator
			local build = fixture.build
			local token_b = "fedcba9876543210fedcba9876543210"
			local scoped = function(logical_name, token)
				return "ergopti_" .. logical_name .. "_" .. token
			end
			fixture.file_data["/managed/capsword.json"] = _G.hs.json.encode({
				description = "CapsWord runtime probe",
				manipulators = {
					{
						type = "basic",
						from = { key_code = "caps_lock" },
						conditions = {
							{ type = "variable_if", name = "capsword", value = 0 },
							{
								type = "variable_if",
								name = "system.use_fkeys_as_standard_function_keys",
								value = 1,
							},
						},
						to = { { set_variable = { name = "capsword", value = 0 } } },
					},
				},
			})
			-- The layer_active consumer is the generated navigation layer, built
			-- from layers.toml bindings (keyboard/engine/layers/nav_layer.lua).
			local nav_layer = {
				bindings = {
					KeyH = { kind = "keystroke", chords = { { mods = {}, key = "ArrowLeft" } },
						repeatable = true, action = "arrow_left" },
				},
				registry = { keys = {
					KeyH = { kind = "key", group = "alphanumeric", karabiner = { key_code = "h" } },
					ArrowLeft = { kind = "key", group = "navigation", karabiner = { key_code = "left_arrow" } },
				} },
			}

			local actions = {
				{ id = "none", label = "None", karabiner_to = {} },
				{
					id = "layer",
					label = "Layer",
					karabiner_to = { { set_variable = { name = "layer_active", value = 1 } } },
					karabiner_to_after_key_up = {
						{ set_variable = { name = "layer_active", value = 0 } },
					},
				},
			}
			local keys = {
				{ id = "right_command", label = "Right Command", from = { key_code = "right_command" } },
			}
			local runtime_state = state({
				tap_hold_config = { right_command = { tap = "none", hold = "layer" } },
				nav_layer = nav_layer,
			})
			local function build_runtime(token)
				return Generator.build_karabiner_json(
					runtime_state,
					actions,
					keys,
					{},
					{},
					"/managed/",
					token
				)
			end

			local generated_a, err_a = build_runtime(TOKEN)
			helpers.assert_not_nil(generated_a, err_a)
			local generated_b, err_b = build_runtime(token_b)
			helpers.assert_not_nil(generated_b, err_b)
			helpers.assert_eq(actions[2].karabiner_to[1].set_variable.name, "layer_active",
				"one build must not tokenize the cached catalogue used by the next regeneration")
			helpers.assert_eq(#actions[2].karabiner_to, 1,
				"F20 sentinel injection must also stay confined to the detached build graph")
			local names_a = collect_variable_names(generated_a)
			local names_b = collect_variable_names(generated_b)
			local expected_logical = {
				"layer_active",
				"capsword",
				"ke_held_right_command",
			}
			for _, logical_name in ipairs(expected_logical) do
				local name_a = scoped(logical_name, TOKEN)
				local name_b = scoped(logical_name, token_b)
				helpers.assert_true((names_a[name_a] or 0) > 0,
					"generation A must consume or produce " .. name_a)
				helpers.assert_true((names_b[name_b] or 0) > 0,
					"generation B must consume or produce " .. name_b)
				helpers.assert_nil(names_a[name_b], "generation A must not reference B runtime state")
				helpers.assert_nil(names_b[name_a], "generation B must not reference A runtime state")
				helpers.assert_nil(names_a[logical_name], "bare personal names must stay unclaimed")
				helpers.assert_nil(names_b[logical_name], "bare personal names must stay unclaimed")
			end
			-- The generated navigation layer is the layer_active consumer: its
			-- condition must read this generation's variable, never the bare one.
			local consumers = 0
			for _, rule in ipairs(generated_a.profiles[1].complex_modifications.rules) do
				-- The rule ending the script chord sequence takes every key.
				for _, manipulator in ipairs(Sequence.is_sequence_rule(rule) and {} or rule.manipulators or {}) do
					if manipulator.from and manipulator.from.key_code == "h" then
						helpers.assert_eq(condition_count(manipulator, scoped("layer_active", TOKEN), 1), 1,
							"the navigation layer must read the generation's own layer variable")
						consumers = consumers + 1
					end
				end
			end
			helpers.assert_eq(consumers, 1, "the generated navigation layer must be deployed once")
			helpers.assert_true((names_a["system.use_fkeys_as_standard_function_keys"] or 0) > 0,
				"the stock system preference must remain intentionally shared and unrenamed")
			fixture.file_data["/managed/capsword.json"] = nil
		end)
	end)

	helpers.it("gates every manipulator and preserves its existing conditions", function()
		with_fixture(function(fixture)
			local build = fixture.build
			fixture.file_data["/managed/capsword.json"] = _G.hs.json.encode({
				description = "Static multi-manipulator rule",
				manipulators = {
					{
						type = "basic",
						from = { key_code = "a" },
						conditions = { { type = "frontmost_application_if", bundle_identifiers = { "example" } } },
						to = { { key_code = "b" } },
					},
					{
						type = "basic",
						from = { key_code = "c" },
						to = { { key_code = "d" } },
					},
				},
			})

			local result, err = build(TOKEN)
			helpers.assert_not_nil(result, err)
			local rules = result.profiles[1].complex_modifications.rules
			local normal_count = 0
			local pause_count = 0
			local preserved_application_condition = false
			for _, rule in ipairs(rules) do
				local tagged_token, mode = rule.description:match(
					"^%[ErgoptiPlus managed:([0-9a-f]+):([a-z]+)%] "
				)
				helpers.assert_eq(tagged_token, TOKEN, "every emitted rule must carry the exact lease token")
				helpers.assert_true(mode == "normal" or mode == "pause", "every emitted rule must declare its pause mode")
				if mode == "normal" then normal_count = normal_count + 1 else pause_count = pause_count + 1 end
				for _, manipulator in ipairs(rule.manipulators) do
					local expected_mode = mode == "pause" and 2 or 1
					helpers.assert_eq(condition_count(manipulator, MODE_NAME, expected_mode), 1,
						"every manipulator must require its exact atomic mode")
					helpers.assert_eq(condition_count(manipulator, REVOKED_NAME, 0), 1,
						"every manipulator must reject a tombstoned generation")
					for _, condition in ipairs(manipulator.conditions or {}) do
						if condition.type == "frontmost_application_if" then preserved_application_condition = true end
					end
				end
			end
			helpers.assert_true(normal_count > 0, "full config must contain normal rules")
			helpers.assert_eq(pause_count, 4, "full config must contain the four pause-only script chords of an empty configuration")
			helpers.assert_true(preserved_application_condition, "central gating must preserve existing conditions")
		end)
	end)

	helpers.it("fails closed if raw rule data uses a reserved legacy lease namespace", function()
		with_fixture(function(fixture)
			local build = fixture.build
			fixture.file_data["/managed/capsword.json"] = _G.hs.json.encode({
				description = "Conflicting raw rule",
				manipulators = {
					{
						type = "basic",
						from = { key_code = "a" },
						conditions = {
							{ type = "variable_if", name = "ergopti_lease_" .. OLD_TOKEN_A, value = 1 },
						},
						to = { { key_code = "b" } },
					},
				},
			})
			local result, err = build(TOKEN)
			helpers.assert_nil(result, "a foreign lease condition could silently disable the generated rule")
			helpers.assert_true(type(err) == "string" and err:find("reserved generation variable", 1, true) ~= nil)
			fixture.file_data["/managed/capsword.json"] = nil
		end)
	end)

	helpers.it("builds pause-only script controls with atomic mode=2", function()
		with_fixture(function(fixture)
			local Generator = fixture.Generator
			local rules, err = Generator.build_paused_script_control_rules(TOKEN)
			helpers.assert_not_nil(rules, err)
			helpers.assert_eq(#rules, 4, "one per script chord of an empty configuration")
			for _, rule in ipairs(rules) do
				helpers.assert_true(rule.description:match(
					"^%[ErgoptiPlus managed:" .. TOKEN .. ":pause%] "
				) ~= nil, "pause-only rule must carry an exact managed tag")
				for _, manipulator in ipairs(rule.manipulators) do
					helpers.assert_eq(condition_count(manipulator, MODE_NAME, 2), 1)
					helpers.assert_eq(condition_count(manipulator, MODE_NAME, 1), 0)
					helpers.assert_eq(condition_count(manipulator, REVOKED_NAME, 0), 1)
				end
			end
		end)
	end)

	helpers.it("scopes configured timings to the generated manipulators", function()
		with_fixture(function(fixture)
			local build_with = fixture.build_with
			local tap_action = {
				id = "tap_action",
				label = "Tap action",
				karabiner_to = { { key_code = "f18" } },
			}
			local combo_action = {
				id = "combo_action",
				label = "Combo action",
				karabiner_to = { { key_code = "f19" } },
			}
			-- Only a key with a hold waits for its tap, so only it has a tap timeout.
			local hold_action = {
				id = "hold_action",
				label = "Hold action",
				karabiner_to = { { key_code = "left_shift" } },
			}
			local custom_state = state({
				tap_hold_timeout_ms = 345,
				simultaneous_threshold_ms = 67,
				tap_hold_config = {
					right_command = { tap = "tap_action", hold = "hold_action" },
				},
				mod_combos_config = {
					pair = { tap = "none", hold = "none", combo = "combo_action" },
				},
			})
			local generated, build_err = build_with(
				custom_state,
				{
					{ id = "none", label = "None", karabiner_to = {} },
					tap_action,
					combo_action,
					hold_action,
				},
				{
					{
						id = "right_command",
						label = "Right Command timing probe",
						from = { key_code = "right_command" },
					},
				},
				{
					{
						id = "pair",
						label = "Pair timing probe",
						from = {
							simultaneous = { { key_code = "a" }, { key_code = "b" } },
							simultaneous_options = { key_down_order = "strict" },
						},
					},
				}
			)
			helpers.assert_not_nil(generated, build_err)
			local complex = generated.profiles[1].complex_modifications
			helpers.assert_nil(complex.parameters, "no profile-wide timing is published beside the rules' own")

			local tap_timeout = nil
			local simultaneous_threshold = nil
			for _, rule in ipairs(complex.rules) do
				for _, manipulator in ipairs(rule.manipulators or {}) do
					if type(manipulator.to_if_alone) == "table" then
						tap_timeout = manipulator.parameters
							and manipulator.parameters["basic.to_if_alone_timeout_milliseconds"]
							or tap_timeout
					end
					if type(manipulator.from) == "table"
						and type(manipulator.from.simultaneous) == "table" then
						simultaneous_threshold = manipulator.parameters
							and manipulator.parameters["basic.simultaneous_threshold_milliseconds"]
							or simultaneous_threshold
					end
				end
			end
			helpers.assert_eq(tap_timeout, 345,
				"managed tap/hold rules must carry the configured timeout locally")
			helpers.assert_eq(simultaneous_threshold, 67,
				"managed simultaneous rules must carry the configured threshold locally")
		end)
	end)

	helpers.it("keeps the global simultaneous window authoritative over a rule file's own", function()
		with_fixture(function(fixture)
			fixture.file_data["/managed/combos.json"] = _G.hs.json.encode({
				description = "Managed simultaneous precedence probe",
				manipulators = {
					{
						type = "basic",
						from = {
							simultaneous = { { key_code = "a" }, { key_code = "b" } },
						},
						parameters = {
							["basic.simultaneous_threshold_milliseconds"] = 500,
						},
						to = { { key_code = "f19" } },
					},
				},
			})

			local generated, build_err = fixture.build_with(
				state({ simultaneous_threshold_ms = 67 }),
				{ { id = "none", label = "None", karabiner_to = {} } },
				{},
				{}
			)
			helpers.assert_not_nil(generated, build_err)

			local managed_threshold = nil
			for _, rule in ipairs(generated.profiles[1].complex_modifications.rules) do
				if rule.description:find("Managed simultaneous precedence probe", 1, true) then
					managed_threshold = rule.manipulators[1].parameters
						["basic.simultaneous_threshold_milliseconds"]
				end
			end
			helpers.assert_eq(managed_threshold, 67,
				"the user-visible global window must govern every managed simultaneous rule")
		end)
	end)
end)
