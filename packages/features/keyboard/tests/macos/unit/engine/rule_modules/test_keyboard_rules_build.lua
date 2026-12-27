--- tests/unit/keyboard/engine/rule_modules/test_keyboard_rules_build.lua

--- ==============================================================================
--- MODULE: The Rules Of One Keyboard, Built And Placed
--- DESCRIPTION:
--- A key set apart carries the condition of its keyboard and stands before the
--- general rule, which stands down there. The generator's parts are small doubles
--- that show what they were asked for, so each rule is compared whole.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rules = require("keyboard.engine.runtime.keyboard_rules")

local PAD, INNER = "046d_c31c", "built_in"
local IS_PAD = { is_keyboard = true, vendor_id = 0x046d, product_id = 0xc31c }
local IS_INNER = { is_keyboard = true, is_built_in_keyboard = true }

--- The generator's parts, each telling what it received.
local function ports(actions)
	return {
		action = function(id) return actions[id] end,
		ledger = function(name, release) return { ledger = name, release = release } end,
		marked_tap = function(events, marked)
			local out = { { marked = marked } }
			for _, event in ipairs(events) do out[#out + 1] = event end
			return out
		end,
		build_key = function(key_def, binding, rank)
			return { rule = { description = key_def.id .. "=" .. binding.tap .. "#" .. rank,
				manipulators = { { conditions = { { type = "own" } } }, {} } },
				dance = binding.dance, held = "held by " .. binding.tap, timeout_ms = rank * 100, wait_ms = rank * 200 }
		end,
		build_combination = function(build, first_held, held)
			return { { description = build.name .. ":" .. tostring(first_held) .. ":" .. tostring(held.tab), manipulators = { {} } } }
		end,
	}
end

--- One key of the catalogue.
local function key(id) return { id = id, from = { key_code = id } } end

--- One general rule.
local function general_rule(id) return { description = id, manipulators = { { conditions = { { type = "general" } } }, {} } } end

local function naming_cases()
	helpers.it("identifies the built-in keyboard and any other by its two numbers", function()
		helpers.assert_eq({ Rules.identifiers("built_in"), Rules.identifiers(PAD), Rules.identifiers("5ac_24F") },
			{ IS_INNER, IS_PAD, { is_keyboard = true, vendor_id = 0x5ac, product_id = 0x24f } })
	end)

	helpers.it("runs an action once a press, but lets one bare key repeat", function()
		local bare, empty, none = { karabiner_to = { { key_code = "a" } } }, { karabiner_to = {} }, { id = "none" }
		local variable = { karabiner_to = { { key_code = "a" }, { set_variable = {} } } }
		local media = { karabiner_to = { { consumer_key_code = "play" } } }
		for _, action in ipairs({ bare, empty, none, variable, media }) do
			helpers.assert_true(Rules.once(action) == action, helpers.inspect(action))
		end
		local chord = { id = "copy", label = "Copy", karabiner_to = { { key_code = "x" }, { key_code = "c", modifiers = { "left_command" } } } }
		local once = Rules.once(chord)
		helpers.assert_eq(once, { id = "copy", label = "Copy",
			karabiner_to = { { key_code = "x" }, { key_code = "c", modifiers = { "left_command" }, ["repeat"] = false } } })
		helpers.assert_eq(chord.karabiner_to, { { key_code = "x" }, { key_code = "c", modifiers = { "left_command" } } },
			"the catalogue's action stays as it was")
		helpers.assert_eq(Rules.once({ karabiner_to = { { key_code = "a", modifiers = { "left_shift" } } } }).karabiner_to[1]["repeat"], false)
		helpers.assert_eq(Rules.once({ karabiner_to = { { key_code = "a" }, { consumer_key_code = "play" } } }).karabiner_to[2]["repeat"], false)
	end)

	helpers.it("builds a key set apart with the general context, the relayed actions added", function()
		local name = "keyboard.engine.runtime.relayed_actions"
		local kept = package.loaded[name]
		package.loaded[name] = { complete = function(index) return { completed = index } end }
		local general = { action_index = { copy = 1 }, state = "s" }
		local ok, context = pcall(Rules.context, general)
		package.loaded[name] = kept
		helpers.assert_eq(ok, true)
		helpers.assert_eq({ context.action_index, context.state, context.other }, { { completed = { copy = 1 } }, "s" })
		helpers.assert_eq(general.action_index, { copy = 1 })
	end)
end

local function build_cases()
	helpers.it("builds nothing when no keyboard is set apart", function()
		local rule = general_rule("tab")
		for _, keyboards in ipairs({ false, {} }) do
			local keys, combinations = Rules.build(keyboards or nil, { key("tab") }, { rules = { tab = rule }, held = {}, combinations = {} }, ports({}))
			helpers.assert_eq({ keys, combinations }, { {}, {} })
		end
		helpers.assert_eq(rule, general_rule("tab"))
	end)

	helpers.it("limits a chord to its keyboard and to its modifiers", function()
		local copy = { label = "Copy", karabiner_to = { { key_code = "c", modifiers = { "left_command" } } }, karabiner_to_after_key_up = { { up = 1 } } }
		local keys = Rules.build({ [PAD] = { keys = {}, definitions = {}, chords = {
			{ name = "ctrl_alt_KeyA", tap = "copy", from = { key_code = "a" }, key_id = "x", mods = { ctrl = true, alt = true } },
			{ name = "shift_super_Play", tap = "none", from = { consumer_key_code = "play" }, mods = { shift = true, super = true } },
		} } }, {}, { rules = {}, held = {}, combinations = {} }, ports({ copy = copy, none = {} }))
		local condition = { type = "device_if", identifiers = { IS_PAD } }
		helpers.assert_eq(keys, {
			{ chord = true, first = true, rule = { description = "ctrl_alt_KeyA: Copy [" .. PAD .. "]", manipulators = { { type = "basic",
				from = { key_code = "a", modifiers = { mandatory = { "control", "option" }, optional = { "caps_lock" } } },
				to = { { ledger = "a", release = false }, { marked = true }, { key_code = "c", modifiers = { "left_command" }, ["repeat"] = false } },
				to_after_key_up = { { ledger = "a", release = true }, { up = 1 } }, conditions = { condition } } } } },
			{ chord = true, first = false, rule = { description = "shift_super_Play: nil [" .. PAD .. "]", manipulators = { { type = "basic",
				from = { consumer_key_code = "play", modifiers = { mandatory = { "shift", "command" }, optional = { "caps_lock" } } },
				to = { { ledger = "play", release = false }, { marked = true } }, to_after_key_up = { { ledger = "play", release = true } },
				conditions = { condition } } } } },
		})
	end)

	helpers.it("builds each key of each keyboard, and makes the general rule stand down on them", function()
		local general = { rules = { tab = general_rule("tab"), escape = general_rule("escape") }, held = {}, combinations = {} }
		local keys, combinations = Rules.build({
			[INNER] = { keys = { tab = { tap = "cut" } }, definitions = {}, chords = {} },
			[PAD] = { keys = { tab = { tap = "copy", dance = true }, KeyA = { tap = "paste" } }, definitions = { key("KeyA") }, chords = {} },
		}, { key("escape"), key("tab") }, general, ports({}))
		local function built(name, rank, identifiers, id, dance)
			local condition = { type = "device_if", identifiers = { identifiers } }
			return { key_id = name:match("^(%w+)="), dance = dance, timeout_ms = rank * 100, wait_ms = rank * 200, rule = {
				description = name .. "#" .. rank .. " [" .. id .. "]",
				manipulators = { { conditions = { condition, { type = "own" } } }, { conditions = { condition } } } } }
		end
		helpers.assert_eq(keys, { built("tab=copy", 1, IS_PAD, PAD, true), built("KeyA=paste", 1, IS_PAD, PAD), built("tab=cut", 2, IS_INNER, INNER) })
		helpers.assert_eq(combinations, {})
		local unless = { type = "device_unless", identifiers = { IS_PAD, IS_INNER } }
		helpers.assert_eq(general.rules, { escape = general_rule("escape"), tab = { description = "tab",
			manipulators = { { conditions = { unless, { type = "general" } } }, { conditions = { unless } } } } })
	end)

end

local function combination_cases()
	--- The general build of one combination.
	local function combination(name, first, second, rules)
		return { name = name, rules = rules, combo_def = { from = { simultaneous = { { key_code = first }, { key_code = second } } } } }
	end

	helpers.it("rebuilds a combination only where one of its keys holds something else", function()
		local same = { { description = "same:held by copy:held by copy", manipulators = { {} } } }
		local first, second = combination("first", "tab", "a", { { description = "first" } }), combination("second", "a", "tab", { { description = "second" } })
		local general = { rules = { tab = general_rule("tab") }, held = { tab = "general", a = "a held" }, combinations = {
			first, second, combination("same", "tab", "a", same), combination("empty", "tab", "a", {}),
			combination("other", "a", "b", { {} }), { name = "none", rules = { {} }, combo_def = {} },
			{ name = "one", rules = { {} }, combo_def = { from = { simultaneous = {} } } } } }
		local _, combinations = Rules.build({ [PAD] = { keys = { tab = { tap = "copy" } }, definitions = {}, chords = {} } },
			{ key("tab") }, general, ports({}))
		local condition = { type = "device_if", identifiers = { IS_PAD } }
		local function rebuilt(text) return { description = text .. " [" .. PAD .. "]", manipulators = { { conditions = { condition } } } } end
		helpers.assert_eq(combinations, { { rule = rebuilt("first:held by copy:held by copy"), before = first.rules[1] },
			{ rule = rebuilt("second:a held:held by copy"), before = second.rules[1] } })
		helpers.assert_true(combinations[1].before == first.rules[1])
		helpers.assert_eq(general.held, { tab = "general", a = "a held" }, "another keyboard starts from the general holds")
	end)

	helpers.it("rebuilds a combination of one key like any other", function()
		local alone = { name = "alone", rules = { { description = "alone" } }, combo_def = { from = { simultaneous = { { key_code = "tab" } } } } }
		local _, combinations = Rules.build({ [PAD] = { keys = { tab = { tap = "copy" } }, definitions = {}, chords = {} } }, { key("tab") },
			{ rules = { tab = general_rule("tab") }, held = {}, combinations = { alone } }, ports({}))
		helpers.assert_eq({ #combinations, combinations[1].rule.description },
			{ 1, "alone:held by copy:held by copy [" .. PAD .. "]" })
	end)

	helpers.it("leaves the combinations to a key only that keyboard has", function()
		local general = { rules = {}, held = {}, combinations = { combination("first", "KeyA", "a", { {} }) } }
		local keys, combinations = Rules.build({ [PAD] = { keys = { KeyA = { tap = "copy" } }, definitions = { key("KeyA") }, chords = {} } },
			{}, general, ports({}))
		helpers.assert_eq({ #keys, combinations }, { 1, {} })
	end)
end

local function placing_cases()
	local a, b, c = { "a" }, { "b" }, { "c" }

	--- Whether a list holds exactly these tables, in this order.
	local function is_list(list, expected)
		helpers.assert_eq(#list, #expected)
		for index, rule in ipairs(expected) do helpers.assert_true(list[index] == rule, "place " .. index) end
	end

	helpers.it("puts a combination of one keyboard before the general one", function()
		local one, two, rules = { "one" }, { "two" }, { a, b, c }
		is_list(Rules.place_combinations(rules, { { rule = one, before = b }, { rule = two, before = b } }), { a, one, two, b, c })
		helpers.assert_true(Rules.place_combinations(rules, {}) == rules)
	end)

	helpers.it("puts the keys of one keyboard before the first tap-hold rule, once", function()
		local one, two, rules = { "one" }, { "two" }, { a, b, c }
		is_list(Rules.place_keys(rules, { { rule = one }, { rule = two } }, { [b] = true, [c] = true }), { a, one, two, b, c })
		helpers.assert_true(Rules.place_keys(rules, {}, { [b] = true }) == rules)
	end)

	helpers.it("puts first the chords that end with a tap-hold key", function()
		local rules = { a, b, c }
		is_list(Rules.chords_first(rules, { { rule = a }, { rule = c, first = true }, { rule = b, first = true } }), { c, b, a })
		helpers.assert_true(Rules.chords_first(rules, { { rule = a, first = false } }) == rules)
	end)
end

helpers.describe("Keyboard rules: naming (keyboard-rules-build)", naming_cases)
helpers.describe("Keyboard rules: building (keyboard-rules-build)", build_cases)
helpers.describe("Keyboard rules: combinations (keyboard-rules-build)", combination_cases)
helpers.describe("Keyboard rules: placing (keyboard-rules-build)", placing_cases)
