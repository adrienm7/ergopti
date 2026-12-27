--- tests/unit/keyboard/engine/generator_legacy/legacy_profile.lua

--- ==============================================================================
--- MODULE: Generator Legacy Profile
--- DESCRIPTION:
--- A karabiner.json left by a release older than the managed tags: the catalogue
--- that release knew, the block it wrote, and what the merge makes of it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.generator_deploy.world")
local Schemas = World.support.LegacyReleaseSchemas

local M = { World = World }

M.V1 = "v0.0.0-dev.1-v0.0.0-dev.44"
M.V65 = "v0.0.0-dev.65"
M.V69 = "v0.0.0-dev.69-v0.0.0-dev.70"
M.V107 = "v0.0.0-dev.75-v0.0.0-dev.107"

M.TAP_TIMEOUT = "basic.to_if_alone_timeout_milliseconds"
M.SIMULTANEOUS = "basic.simultaneous_threshold_milliseconds"

--- One always-on rule of a release.
local function anchor(title, from, to)
	return { description = title, manipulators = {
		{ type = "basic", from = { key_code = from }, to = { { key_code = to } } },
	} }
end

--- An action of the catalogue.
function M.action(id, label, output)
	return { id = id, label = label, karabiner_to = output and { { key_code = output } } or {} }
end

--- A pair of the catalogue.
function M.pair(id, label, first, second)
	return { id = id, label = label, from = {
		simultaneous = { { key_code = first }, { key_code = second } },
		simultaneous_options = { key_down_order = "strict" },
	} }
end

--- The context build_karabiner_json hands to the merge, with a small catalogue.
--- @return table context
function M.context()
	return {
		available_actions = {
			M.action("none", "None"), M.action("shift", "Shift", "left_shift"),
			M.action("escape", "Escape", "escape"), M.action("output", "Output", "f16"),
		},
		tap_hold_keys = {
			{ id = "left_shift", label = "Left Shift", from = { key_code = "left_shift" } },
			{ id = "caps_lock", label = "Caps Lock", from = { key_code = "caps_lock" } },
		},
		mod_combos = { M.pair("ab", "Pair AB", "a", "b"), M.pair("ba", "Pair BA", "b", "a") },
		non_canonical = { ba = true },
		shared_dir = "/managed/",
		script_control_slots = {
			{ from_key = "delete_or_backspace", sentinel = "key_107" },
			{ from_key = "return_or_enter", sentinel = "key_105" },
			{ from_key = "escape", sentinel = "key_113" },
		},
		physical_log_path = "/config/metrics/karabiner_kc.log",
		static_anchors = {
			capsword = anchor("CapsWord", "caps_lock", "caps_lock"),
			layer_keys = anchor("Layer", "h", "left_arrow"),
			combos = anchor("Combos", "j", "right_arrow"),
		},
	}
end

--- The normal block one release wrote for the given settings.
--- @param release string Release identifier.
--- @param context table Catalogue of that release.
--- @param taps table|nil Tap-hold settings by key id.
--- @param pairs_config table|nil Pair settings by pair id.
--- @param symmetric boolean|nil Whether pairs fired in both orders.
--- @return table rules
function M.block(release, context, taps, pairs_config, symmetric)
	local proof = World.support.deep_copy(context)
	for name, rule in pairs(context.static_anchors) do proof[name] = rule end
	return World.support.deep_copy(assert(Schemas.build_normal_candidate(release,
		{ tap_hold_config = taps or {}, mod_combos_config = pairs_config or {} }, symmetric == true, proof)))
end

--- The three rules a paused dev.71 left.
function M.paused_block()
	return World.support.LegacyReleaseFixtures.v71_paused_rules()
end

--- The parameters every normal block came with.
function M.timings()
	return { [M.TAP_TIMEOUT] = 200, [M.SIMULTANEOUS] = 100 }
end

--- One selected profile holding the given rules.
function M.profile(rules, parameters)
	return { profiles = { { name = "Personal", selected = true,
		complex_modifications = { parameters = parameters, rules = rules } } } }
end

--- Joins rules and lists of rules into one list.
function M.rules(...)
	local joined = {}
	for _, part in ipairs({ ... }) do
		if part.description ~= nil or part.manipulators ~= nil then joined[#joined + 1] = part
		else for _, rule in ipairs(part) do joined[#joined + 1] = rule end end
	end
	return joined
end

--- Merges the current generation into a document.
--- @return table|nil merged, string|nil reason, table|nil refusal
function M.merge(fixture, document, context)
	World.install(fixture, document)
	fixture.log = {}
	local merged, reason, _, _, refusal = fixture.Generator.merge_into_existing_config(
		World.incoming(), World.PATH, {}, context)
	return merged, reason, refusal
end

--- The descriptions a merged profile holds, the managed rule as "managed".
function M.names(merged, index)
	local names = {}
	for position, rule in ipairs(merged.profiles[index or 1].complex_modifications.rules) do
		names[position] = rule.description:find(World.MANAGED_TAG, 1, true) == 1 and "managed" or rule.description
	end
	return names
end

--- Asserts that the block between two personal rules is replaced as a whole.
function M.migrates(fixture, block, context, parameters, message)
	local mine = World.support.personal_rule
	local merged, reason = M.merge(fixture,
		M.profile(M.rules(mine("before"), block, mine("after")), parameters), context)
	helpers.assert_nil(reason, message)
	helpers.assert_eq(M.names(merged), { "before", "managed", "after" }, message)
end

--- Asserts that a block is not taken for ours: the merge refuses and names it.
function M.stays_ambiguous(fixture, block, context, parameters, message)
	local mine = World.support.personal_rule
	local merged, reason, refusal = M.merge(fixture,
		M.profile(M.rules(mine("before"), block, mine("after")), parameters), context)
	helpers.assert_nil(merged, message)
	helpers.assert_contains(reason, "ambiguous legacy " .. World.PRODUCT)
	helpers.assert_eq(refusal.kind, fixture.Generator.REFUSAL_LEGACY_CONFLICTS)
end

return M
