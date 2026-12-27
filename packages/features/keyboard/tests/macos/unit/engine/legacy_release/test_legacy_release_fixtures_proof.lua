--- tests/unit/keyboard/engine/legacy_release/test_legacy_release_fixtures_proof.lua

--- ==============================================================================
--- MODULE: Proving That a Rule Is an Older Release's
--- DESCRIPTION:
--- Which releases are replayed, the script-control rules each had, how a rule of
--- karabiner.json is compared with them, and the letter a layout may have moved.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Releases = require("keyboard.engine.runtime.legacy_release_fixtures")
local World    = require("tests.unit.keyboard.engine.generator_build.world")

-- The generators the releases shipped: first and last tag, their commits, and
-- the Git blob of their generator, as the repository's history records them.
local SHIPPED = {
	{ "v0.0.0-dev.1-v0.0.0-dev.44", { "v0.0.0-dev.1", "v0.0.0-dev.44" },
		{ "dd6e196f75557c93e8c120e96547bf6938cd724c", "af8d50784b6820d688422fa060a1c05fa8309408" },
		"b5fc0ee90aa0577ea6ee75cd80708c5bccb95bf4" },
	{ "v0.0.0-dev.45-v0.0.0-dev.64", { "v0.0.0-dev.45", "v0.0.0-dev.64" },
		{ "b88a2e8c210ec1847aa7e43a02d9e86324fd5d68", "31e3a2f465456874fa437cbd8300dae5d85b3cf2" },
		"1845f742906e373867897c54f4fed4829bfbb70e" },
	{ "v0.0.0-dev.65", { "v0.0.0-dev.65" }, { "c9018de408c64476f57f354b97107d57d1446cdc" },
		"950a23058730a1269bcb2764b596978664387618" },
	{ "v0.0.0-dev.66-v0.0.0-dev.68", { "v0.0.0-dev.66", "v0.0.0-dev.68" },
		{ "0152651f0606c4562a7f658099b4270eb5d4d3a2", "5f3edebdf6ac59c594449b61d5e788149b64d33f" },
		"ee23c3b098e3121d8c026c36010aa46d514d8e9b" },
	{ "v0.0.0-dev.69-v0.0.0-dev.70", { "v0.0.0-dev.69", "v0.0.0-dev.70" },
		{ "cad2f8fce4916fd0369044ebfaca875034803322", "edda648a0da41e27b77810d8919f8c3494a89804" },
		"40e249cd41ba8194a0931c84f9aad91808d4caaa" },
	{ "v0.0.0-dev.71", { "v0.0.0-dev.71" }, { "56671dad9959616528ec0ece1ab660f0a5f5674f" },
		"6eecede1a8c6e413a78d18082002d2b69dd68301" },
	{ "v0.0.0-dev.72-v0.0.0-dev.74", { "v0.0.0-dev.72", "v0.0.0-dev.73", "v0.0.0-dev.74" },
		{ "038bb217c5f21ccec5af136f9d16fdd0eefdfbde", "354f4025bd729e0ce459b1f18f177ca583eea062",
			"867d8b1bc5ed0738371571c194c0050fc0efe01b" }, "c3056cd429144abb873170a0216c139f742cfa12" },
	{ "v0.0.0-dev.75-v0.0.0-dev.107", { "v0.0.0-dev.75", "v0.0.0-dev.107" },
		{ "a066eeae7ba4cb7710ebd1ae6c12acdf46614225", "afc73c374fdc5657e1addf9e7002d91e4e0d6a1d" },
		"213080366d7950e67665c4b0a2ae794ce6ec5502" },
}

local SLOTS = { script_control_slots = { { from_key = "return_or_enter", sentinel = "f13" },
	{ from_key = "escape", sentinel = "f15" } } }

--- The sets of a reader as lines: the releases, then their rules.
--- @param sets table
--- @return table lines
local function set_lines(sets)
	local lines = {}
	for _, set in ipairs(sets) do
		lines[#lines + 1] = table.concat(set.release_ids, " ")
		for _, line in ipairs(World.lines(set.rules, true)) do lines[#lines + 1] = line end
	end
	return lines
end

helpers.describe("the releases that are replayed", function()
	helpers.it("are the generators that shipped", function()
		local expected = {}
		for index, row in ipairs(SHIPPED) do
			expected[index] = { id = row[1], tags = row[2], commits = row[3], generator_blob = row[4] }
		end
		local metadata = Releases.release_metadata()
		helpers.assert_true(helpers.deep_equal(metadata, expected), helpers.inspect(metadata))
		metadata[1].tags[1], metadata[1].commits[1] = "changed", "changed"
		helpers.assert_true(helpers.deep_equal(Releases.release_metadata(), expected), "each reader has its own copy")
	end)
end)

helpers.describe("the script-control rules of the releases", function()
	helpers.it("carried no tag, one, then two", function()
		World.expect(set_lines(Releases.script_control_rule_sets(SLOTS)), {
			"v0.0.0-dev.1-v0.0.0-dev.44 v0.0.0-dev.45-v0.0.0-dev.64 v0.0.0-dev.65 v0.0.0-dev.66-v0.0.0-dev.68",
			"Script control: physical rcmd + return_or_enter → f13",
			"  return_or_enter [any?] if BARE @right_command=1 -> f13",
			"Script control: physical rcmd + escape → f15",
			"  escape [any?] if BARE @right_command=1 -> f15",
			"v0.0.0-dev.69-v0.0.0-dev.70 v0.0.0-dev.71",
			"Script control: physical rcmd + return_or_enter → f13",
			"  return_or_enter [any?] if BARE @right_command=1 -> left_control+f13",
			"Script control: physical rcmd + escape → f15",
			"  escape [any?] if BARE @right_command=1 -> left_control+f15",
			"v0.0.0-dev.72-v0.0.0-dev.74 v0.0.0-dev.75-v0.0.0-dev.107",
			"Script control: physical rcmd + return_or_enter → f13",
			"  return_or_enter [any?] if BARE @right_command=1 -> left_control+left_shift+f13",
			"Script control: physical rcmd + escape → f15",
			"  escape [any?] if BARE @right_command=1 -> left_control+left_shift+f15",
		})
	end)

	helpers.it("answered other keys while paused, none at first", function()
		World.expect(set_lines(Releases.paused_rule_sets(SLOTS)), {
			"v0.0.0-dev.45-v0.0.0-dev.64 v0.0.0-dev.65 v0.0.0-dev.66-v0.0.0-dev.68",
			"Paused script control: right_command + return_or_enter → f13",
			"  return_or_enter [right_command! any?] -> f13",
			"Paused script control: right_option + return_or_enter → f13",
			"  return_or_enter [right_option! any?] -> f13",
			"Paused script control: right_command + escape → f15",
			"  escape [right_command! any?] -> f15",
			"Paused script control: right_option + escape → f15",
			"  escape [right_option! any?] -> f15",
			"v0.0.0-dev.69-v0.0.0-dev.70",
			"Paused script control: right_command + return_or_enter → f13",
			"  return_or_enter [right_command! any?] -> left_control+f13",
			"Paused script control: option + return_or_enter → f13",
			"  return_or_enter [option! any?] -> left_control+f13",
			"Paused script control: right_command + escape → f15",
			"  escape [right_command! any?] -> left_control+f15",
			"Paused script control: option + escape → f15",
			"  escape [option! any?] -> left_control+f15",
			"v0.0.0-dev.71",
			"Paused script control: option + return_or_enter → f13",
			"  return_or_enter [option! any?] -> left_control+f13",
			"Paused script control: option + escape → f15",
			"  escape [option! any?] -> left_control+f15",
			"v0.0.0-dev.72-v0.0.0-dev.74 v0.0.0-dev.75-v0.0.0-dev.107",
			"Paused script control: option + return_or_enter → f13",
			"  return_or_enter [option! any?] -> left_control+left_shift+f13",
			"Paused script control: option + escape → f15",
			"  escape [option! any?] -> left_control+left_shift+f15",
		})
	end)

	helpers.it("are a set from a single rule on", function()
		local one = { script_control_slots = { SLOTS.script_control_slots[1] } }
		helpers.assert_eq(#Releases.paused_rule_sets(one), 4)
		helpers.assert_eq(#Releases.paused_rule_sets({ script_control_slots = {} }), 0)
	end)

	helpers.it("are recognized one by one, and nothing near them", function()
		for _, reader in ipairs({ "script_control_rule_sets", "paused_rule_sets" }) do
			for _, set in ipairs(Releases[reader](SLOTS)) do
				for _, rule in ipairs(set.rules) do
					helpers.assert_true(Releases.is_exact_release_control_rule(rule, SLOTS), rule.description)
					rule.manipulators[1].to[1].extra = true
					helpers.assert_eq(Releases.is_exact_release_control_rule(rule, SLOTS), false)
					rule.manipulators[1].to[1].extra = nil
					rule.description = rule.description .. "!"
					helpers.assert_eq(Releases.is_exact_release_control_rule(rule, SLOTS), false)
					rule.description = nil
					helpers.assert_eq(Releases.is_exact_release_control_rule(rule, SLOTS), false)
				end
			end
		end
		helpers.assert_eq(Releases.is_exact_release_control_rule("a rule", SLOTS), false)
	end)
end)

-- Each one-shot modifier and the plain one it was the companion of.
local ONE_SHOTS = {
	sticky_shift = "shift", sticky_ctrl = "ctrl", sticky_cmd = "cmd", sticky_option = "alt",
	sticky_cmd_shift = "cmd_shift", sticky_cmd_option = "cmd_option", sticky_cmd_ctrl = "cmd_ctrl",
	sticky_option_shift = "option_shift", sticky_option_ctrl = "option_ctrl", sticky_ctrl_shift = "ctrl_shift",
	sticky_cmd_option_shift = "cmd_option_shift", sticky_cmd_option_ctrl = "cmd_option_ctrl",
	sticky_cmd_shift_ctrl = "cmd_shift_ctrl", sticky_option_shift_ctrl = "option_shift_ctrl", sticky_hyper = "hyper",
}

--- The rule of one key bound to two actions, in the last release.
--- @param key_code string
--- @param tap string
--- @param hold string
--- @param actions table
--- @return table rule
local function key_rule(key_code, tap, hold, actions)
	local files = World.files()
	local built = assert(Releases.build_normal_candidate("v0.0.0-dev.75-v0.0.0-dev.107",
		{ tap_hold_config = { [key_code] = { tap = tap, hold = hold } }, mod_combos_config = {} }, false,
		{ available_actions = actions, tap_hold_keys = { World.key(key_code, "Key") }, mod_combos = {}, non_canonical = {},
			script_control_slots = {}, capsword = files["capsword.json"], layer_keys = files["legacy_layer_keys.json"],
			combos = files["combos.json"], physical_log_path = "/config/metrics/karabiner_kc.log" }))
	return built[#built]
end

helpers.describe("a one-shot modifier beside its plain one", function()
	--- The two actions of a one-shot, neither of them empty unless asked.
	local function actions_of(sticky, base, base_events)
		return { { id = sticky, label = "One-shot", karabiner_to = { { key_code = "f1" } } },
			{ id = base, label = "Plain", karabiner_to = base_events or { { key_code = "f2" } } },
			{ id = "other", label = "Other", karabiner_to = { { key_code = "f3" } } } }
	end

	helpers.it("held the plain one while another modifier was down", function()
		World.expect({ World.rule_lines(key_rule("tab", "sticky_shift", "shift", actions_of("sticky_shift", "shift")), true) },
			{
				"Key: One-shot (tap) / Plain (hold)",
				"  tab [any?] if BARE @left_command=1 -> BARE @tab=1, f2 | up: BARE @tab=0",
				"  tab [any?] if BARE @right_command=1 -> BARE @tab=1, f2 | up: BARE @tab=0",
				"  tab [any?] if BARE @left_control=1 -> BARE @tab=1, f2 | up: BARE @tab=0",
				"  tab [any?] if BARE @left_option=1 -> BARE @tab=1, f2 | up: BARE @tab=0",
				"  tab [any?] if BARE @left_shift=1 -> BARE @tab=1, f2 | up: BARE @tab=0",
				"  tab [any?] if BARE @right_shift=1 -> BARE @tab=1, f2 | up: BARE @tab=0",
				"  tab [any?] if BARE @fn=1 -> BARE @tab=1, f2 | up: BARE @tab=0",
				"  tab [any?] if BARE @caps_lock=1 -> BARE @tab=1, f2 | up: BARE @tab=0",
				"  tab [any?] -> BARE @tab=1, log(tab), f2 | alone: f1 | up: BARE @tab=0, log(U:tab)",
			})
	end)

	helpers.it("did so either way round, for each of them, but under itself", function()
		for sticky, base in pairs(ONE_SHOTS) do
			helpers.assert_eq(#key_rule("tab", sticky, base, actions_of(sticky, base)).manipulators, 9, sticky)
			helpers.assert_eq(#key_rule("tab", base, sticky, actions_of(sticky, base)).manipulators, 9, sticky)
			helpers.assert_eq(#key_rule("left_shift", sticky, base, actions_of(sticky, base)).manipulators, 8, sticky)
			helpers.assert_eq(#key_rule("tab", sticky, "other", actions_of(sticky, base)).manipulators, 1, sticky)
			helpers.assert_true(Releases.selects_sticky_companions(sticky), sticky)
			helpers.assert_true(Releases.selects_sticky_companions(base), base)
		end
		helpers.assert_eq(Releases.selects_sticky_companions("tab"), false)
		helpers.assert_eq(Releases.selects_sticky_companions(3), false)
	end)

	helpers.it("had no companion for a plain one that types nothing", function()
		helpers.assert_eq(#key_rule("tab", "sticky_shift", "shift", actions_of("sticky_shift", "shift", {})).manipulators, 1)
	end)
end)

--- The graph of a key typing letters of the layout, as the last release built it.
--- @param tap string Logical letter of the tap.
--- @param hold string Logical letter of the hold, which carries Command.
--- @return table rule
local function letters(tap, hold)
	return key_rule("tab", "tap", "hold", { { id = "tap", label = "Tap", logical_char = tap, karabiner_to = {} },
		{ id = "hold", label = "Hold", logical_char = hold, karabiner_to = {}, karabiner_modifiers = { "left_command" } } })
end

--- The same graph with the keys a layout put those letters on.
--- @param tap any Physical key of the tap.
--- @param hold any Physical key of the hold.
--- @return table rule
local function deployed(tap, hold)
	local rule = letters("x", "y")
	rule.manipulators[1].to_if_alone[1].key_code = tap
	rule.manipulators[1].to[3].key_code = hold
	return rule
end

helpers.describe("a graph compared with a release's", function()
	helpers.it("may have each letter on the key the layout gives it", function()
		helpers.assert_true(Releases.graph_equal(deployed("o", "slash"), letters("c", "é")))
		helpers.assert_true(Releases.graph_equal(deployed("o", "slash"), letters("c", "x")))
		helpers.assert_true(Releases.graph_equal(deployed("o", "o"), letters("c", "c")))
	end)

	helpers.it("has one key a letter and one letter a key", function()
		helpers.assert_eq(Releases.graph_equal(deployed("o", "slash"), letters("c", "c")), false)
		helpers.assert_eq(Releases.graph_equal(deployed("o", "o"), letters("c", "é")), false)
	end)

	helpers.it("has letters on the keys that type only", function()
		local typing = { "backslash", "close_bracket", "comma", "equal_sign", "grave_accent_and_tilde", "hyphen",
			"non_us_backslash", "open_bracket", "period", "quote", "semicolon", "slash", "spacebar", "tab" }
		for letter in ("abcdefghijklmnopqrstuvwxyz0123456789"):gmatch(".") do typing[#typing + 1] = letter end
		for _, key in ipairs(typing) do
			helpers.assert_true(Releases.graph_equal(deployed(key, key), letters("c", "c")), key)
		end
		for _, key in ipairs({ "return_or_enter", "left_shift", "f1", "keypad_1", "up_arrow", "é", 7, false }) do
			helpers.assert_eq(Releases.graph_equal(deployed(key, key), letters("c", "c")), false, tostring(key))
		end
	end)

	helpers.it("differs by one value, one more field or one less", function()
		local release = World.files()["combos.json"]
		helpers.assert_true(Releases.graph_equal(World.files()["combos.json"], release))
		for name, change in pairs({
			value = function(rule) rule.manipulators[1].to[1].key_code = "p" end,
			kind = function(rule) rule.manipulators[1].to = "o" end,
			more = function(rule) rule.manipulators[1].to[2] = { key_code = "p" } end,
			field = function(rule) rule.enabled = false end,
			less = function(rule) rule.description = nil end,
		}) do
			local rule = World.files()["combos.json"]
			change(rule)
			helpers.assert_eq(Releases.graph_equal(rule, release), false, name)
		end
		helpers.assert_eq(Releases.graph_equal(nil, release), false)
	end)
end)
