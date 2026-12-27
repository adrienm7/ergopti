--- tests/unit/keyboard/engine/generator_build/test_generator_build_games.lua

--- ==============================================================================
--- MODULE: Keys Left Native in a Game, and the Layout's Level on Caps Lock
--- DESCRIPTION:
--- In a listed game every tap-hold key is the keyboard's own, right Option
--- excepted, and Caps Lock is macOS's; elsewhere Caps Lock is relayed to an
--- emulated layout that holds a modifier there, unless the user gave it a tap
--- or a hold.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

local KEYS = { World.key("caps_lock", "Caps"), World.key("tab", "Tab key"), World.key("right_command", "Right Option") }

--- Builds the three keys above and one pair.
--- @param fields table State fields.
--- @param logs table|nil Receives the log lines that name games or Caps Lock.
--- @return table lines
local function built(fields, logs)
	local lines
	World.with(function(world)
		local state = World.state({ mod_combos_config = { Pair = { tap = "escape" } } })
		for field, value in pairs(fields) do state[field] = value end
		lines = World.lines(world.build({ keys = fields.no_keys and {} or KEYS, state = state,
			pairs = { World.pair("Pair", "tab", "a") } }).rules)
		for _, line in ipairs(world.logs) do
			if line:find("game", 1, true) or line:find("Caps Lock", 1, true) then table.insert(logs or {}, line) end
		end
	end)
	return lines
end

helpers.describe("the tap-holds in a listed game", function()
	helpers.it("stand down in each game, but for right Option and the pairs", function()
		local logs = {}
		World.expect(built({ game_apps = { "com.b", "com.a" } }, logs), {
			"Pair (tab→a): Escape (tap) / Nothing (hold) [var-based]",
			"  a [any?] if @tab=1 -> escape",
			"CapsWord",
			"  caps_lock if capsword=1 -> capsword=0",
			"Remaps",
			"  z [left_option!] -> o",
			"Caps: passthrough (variable tracked)",
			'  caps_lock [any?] if {bundle_identifiers={"^com\\\\.a$","^com\\\\.b$"},type="frontmost_application_unless"} -> @caps_lock=1, caps_lock | up: @caps_lock=0',
			"Tab key: passthrough (variable tracked)",
			'  tab [any?] if {bundle_identifiers={"^com\\\\.a$","^com\\\\.b$"},type="frontmost_application_unless"} -> @tab=1, tab | up: @tab=0',
			"Right Option: passthrough (variable tracked)",
			"  right_command [any?] -> @right_command=1, right_command | up: @right_command=0",
		})
		World.expect(logs, {
			"info karabiner: Tap-holds skipped in 2 game(s): 2 rule(s) narrowed.",
		})
	end)

	helpers.it("are never narrowed without a game", function()
		local logs = {}
		local lines = table.concat(built({ game_apps = {} }, logs), "\n")
		helpers.assert_contains(lines, "Tab key")
		helpers.assert_nil(lines:find("frontmost", 1, true))
		helpers.assert_eq(#logs, 0)
	end)

	helpers.it("count only the rules that are there", function()
		local logs = {}
		built({ game_apps = { "com.a" }, tap_holds_enabled = false }, logs)
		World.expect(logs, { "info karabiner: Tap-holds skipped in 1 game(s): 0 rule(s) narrowed." })
	end)
end)

helpers.describe("the patterns that name the games", function()
	helpers.it("match each identifier exactly, once, in order", function()
		World.with(function(world)
			World.expect(world.Generator.game_bundle_patterns({ "com.game.app", "a+b", "com.game.app", "A(1)[x]{y}|z*?^$\\" }), {
				"^A\\(1\\)\\[x\\]\\{y\\}\\|z\\*\\?\\^\\$\\\\$", "^a\\+b$", "^com\\.game\\.app$",
			})
			helpers.assert_eq(#world.Generator.game_bundle_patterns(nil), 0)
		end)
	end)

	helpers.it("refuse a list that names no application", function()
		World.with(function(world)
			for _, apps in ipairs({ { "" }, { 3 }, "com.game.app", { "com.a", false } }) do
				local ok, err = pcall(function() return (world.Generator.game_bundle_patterns(apps)) end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "game apps must be a list of bundle identifiers")
				helpers.assert_contains(err, "test_generator_build_games", "the caller is named")
			end
		end)
	end)
end)

helpers.describe("the layout's level on Caps Lock", function()
	helpers.it("takes the place of the native Caps Lock, in front of it", function()
		local logs = {}
		World.expect(built({ caps_lock_level = true }, logs), {
			"Pair (tab→a): Escape (tap) / Nothing (hold) [var-based]",
			"  a [any?] if @tab=1 -> escape",
			"CapsWord",
			"  caps_lock if capsword=1 -> capsword=0",
			"Remaps",
			"  z [left_option!] -> o",
			"Emulated layout: Caps Lock holds its custom modifier (relayed as keypad =)",
			"  caps_lock [any?] -> log(caps_lock), keypad_equal_sign | up: log(U:caps_lock)",
			"Caps: passthrough (variable tracked)",
			"  caps_lock [any?] -> @caps_lock=1, caps_lock | up: @caps_lock=0",
			"Tab key: passthrough (variable tracked)",
			"  tab [any?] -> @tab=1, tab | up: @tab=0",
			"Right Option: passthrough (variable tracked)",
			"  right_command [any?] -> @right_command=1, right_command | up: @right_command=0",
		})
		World.expect(logs, {
			"info karabiner: Caps Lock relays the emulated layout's custom modifier (keypad =).",
		})
	end)

	helpers.it("leaves Caps Lock to macOS in the listed games", function()
		local relay = {}
		for _, line in ipairs(built({ caps_lock_level = true, game_apps = { "com.b", "com.a" } })) do
			if line:find("^Emulated") then relay[#relay + 1] = line end
		end
		World.expect(relay, {
				"Emulated layout: Caps Lock holds its custom modifier (relayed as keypad =)",
				'  caps_lock [any?] if {bundle_identifiers={"^com\\\\.a$","^com\\\\.b$"},type="frontmost_application_unless"} -> log(caps_lock), keypad_equal_sign | up: log(U:caps_lock)',
		})
	end)

	helpers.it("leaves it to macOS for one game as for several", function()
		helpers.assert_contains(table.concat(built({ caps_lock_level = true, game_apps = { "com.a" }, no_keys = true }), "\n"),
			'(relayed as keypad =)\n  caps_lock [any?] if {bundle_identifiers={"^com\\\\.a$"}')
	end)

	helpers.it("comes last when no Caps Lock rule is there", function()
		local names = {}
		for _, line in ipairs(built({ caps_lock_level = true, no_keys = true })) do names[#names + 1] = line:gsub("\n.*", "") end
		World.expect(names, {
			"Pair (tab→a): Escape (tap) / Nothing (hold) [var-based]",
			"CapsWord",
			"Remaps",
			"Emulated layout: Caps Lock holds its custom modifier (relayed as keypad =)",
		})
	end)

	-- Caps Lock's binding, whether the Tap-Holds run, whether the level is relayed.
	for _, case in ipairs({
		{ { tap = "escape" }, nil, false }, { { hold = "cmd" }, nil, false }, { { tap = "none", hold = "none" }, nil, true },
		{ { tap = "escape" }, false, true }, { nil, nil, true },
	}) do
		helpers.it("yields to a tap or a hold of the user's: " .. tostring(case[1] and (case[1].tap or case[1].hold))
			.. ", Tap-Holds " .. tostring(case[2] ~= false), function()
			local logs = {}
			local lines = table.concat(built({ caps_lock_level = true, tap_holds_enabled = case[2],
				tap_hold_config = { caps_lock = case[1] } }, logs), "\n")
			helpers.assert_eq(lines:find("Emulated layout", 1, true) ~= nil, case[3])
			helpers.assert_eq(logs[1], case[3] and "info karabiner: Caps Lock relays the emulated layout's custom modifier (keypad =)."
				or "info karabiner: Caps Lock keeps its tap-hold: the emulated layout's level there is not relayed.")
			helpers.assert_eq(#logs, 1)
		end)
	end

	helpers.it("is not relayed to a layout that holds nothing there", function()
		for _, level in ipairs({ false, "yes" }) do
			helpers.assert_nil(table.concat(built({ caps_lock_level = level }), "\n"):find("Emulated", 1, true))
		end
	end)
end)
