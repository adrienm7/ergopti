--- tests/unit/keyboard/test_pair_settings_instance.lua

--- ==============================================================================
--- MODULE: The Installed Pair Settings Owner (Linux)
--- DESCRIPTION:
--- One owner answers for the module: installed once, asked through the module's
--- own functions, and recognized only with the key list it was built from.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.key_combinations_owner_fixture")
local PAIR, REVERSE, BINDING, TEXT = Fixture.PAIR, Fixture.REVERSE, Fixture.BINDING, Fixture.TEXT
local SHARED = "tap_hold.engine.key_combinations"

helpers.describe("the installed pair settings owner", function()
	helpers.it("is installed once", function()
		Fixture.with({ build = false }, function(state)
			helpers.assert_eq(state.module.install(state.options()), true)
			helpers.assert_eq(state.module.get_action(PAIR), "copy")
			state.bytes = ""
			helpers.assert_eq(state.module.install(state.options()), false, "a second installation is refused")
			helpers.assert_eq(state.module.get_action(PAIR), "copy", "the first owner still answers")
		end)
	end)
	helpers.it("is replaced only by an owner", function()
		Fixture.with(nil, function(state)
			for _, wrong in ipairs({ false, "owner", {}, { capture_runtime = true } }) do
				helpers.assert_eq(state.module.set_instance(wrong), false)
			end
			helpers.assert_nil(state.module.get_hold(PAIR), "none was installed")
			helpers.assert_eq(state.module.set_instance(state.owner), true)
			helpers.assert_eq(state.module.get_hold(PAIR), "shift")
		end)
	end)
	helpers.it("answers nothing before it is installed", function()
		Fixture.with({ build = false }, function(state)
			helpers.assert_eq(state.module.get_action(PAIR), "none", "an unset tap reads as none")
			for _, name in ipairs({ "get_hold", "get_chord", "chord_pair", "configuration_domain", "engine_options" }) do
				helpers.assert_nil(state.module[name](PAIR), name)
			end
		end)
	end)
	helpers.it("answers every question of the module with its arguments", function()
		Fixture.with({ build = false }, function(state)
			local asked = {}
			local names = { "get_action", "get_hold", "get_chord", "chord_pair", "chord_settings", "configuration_entries", "is_enabled",
				"capture_edit_source", "has_bindings", "configuration_domain", "capture_action", "engine_options", "capture_runtime",
				"capture_chord", "capture_collision_inventory", "acquire_delivery_fence", "owns_delivery_fence", "release_delivery_fence",
				"configuration_pending", "owns_configuration", "validate_slot", "acquire_configuration", "release_configuration",
				"configuration_snapshot", "configuration_source", "configuration_source_matches", "configuration_candidate",
				"apply_configuration" }
			local owner = {}
			for _, name in ipairs(names) do owner[name] = function(...) asked[name] = { ... }; return name .. " answer" end end
			helpers.assert_eq(state.module.set_instance(owner), true)
			for _, name in ipairs(names) do
				helpers.assert_eq(state.module[name](1, 2, 3), name .. " answer")
				helpers.assert_eq(asked[name], { 1, 2, 3 }, name)
			end
		end)
	end)
	helpers.it("lets a retired owner go", function()
		Fixture.with({ build = false }, function(state)
			local retired = setmetatable({ state.new() }, { __mode = "v" })
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(retired[1], "the module must not keep the owner of an earlier configuration")
		end)
	end)
end)

helpers.describe("the conflict check's list of set pairs", function()
	--- Names of the claimed pairs of one configuration.
	local function claims(text)
		local result
		Fixture.with({ text = text }, function(state)
			state.module.set_instance(state.owner)
			local frame = state.owner.capture_collision_inventory()
			helpers.assert_eq({ frame.path, frame.status, frame.content }, { Fixture.PATH, "ok", text })
			result = frame.claims
		end)
		return result
	end
	local ONE = { { binding = BINDING, first = "caps_lock", second = "tab" } }
	helpers.it("names a pair with a tap, a hold or a chord", function()
		helpers.assert_eq(claims(TEXT), ONE)
		helpers.assert_eq(claims('[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "copy"\n'), ONE)
		helpers.assert_eq(claims('[shortcuts.key_combination_holds]\ncaps_lock_then_tab = "shift"\n'), ONE)
		helpers.assert_eq(claims('[mod_combos.config.caps_lock_then_tab]\ncombo = "copy"\n'), ONE)
		helpers.assert_eq(claims(""), {})
	end)
	helpers.it("names both orders of a symmetric chord, and no chord switched off", function()
		local chord = '[mod_combos.config.caps_lock_then_tab]\ncombo = "copy"\n'
		helpers.assert_eq(claims("[mod_combos]\nsymmetric = true\n" .. chord),
			{ ONE[1], { binding = "combination__" .. REVERSE, first = "tab", second = "caps_lock" } })
		helpers.assert_eq(claims("[mod_combos]\nenabled = false\n" .. chord), {})
		helpers.assert_eq(claims("[category_enabled]\nkey_combinations = false\n" .. TEXT), {})
	end)
	helpers.it("belongs to the installed owner only", function()
		Fixture.with(nil, function(state)
			Fixture.assert_unread(state, state.owner.capture_collision_inventory, "not installed")
			state.module.set_instance(state.owner)
			local frame, other = state.owner.capture_collision_inventory(), state.new()
			helpers.assert_eq({ frame.current(), frame.sealed() }, { true, true })
			Fixture.during(state, "read", 1, function() state.module.set_instance(other) end)
			helpers.assert_eq(frame.current(), false, "replaced while it is checked")
			helpers.assert_eq({ frame.current(), frame.sealed() }, { false, false })
			state.module.set_instance(state.owner)
			helpers.assert_eq(frame.sealed(), true)
			local token = {}
			state.owner.acquire_configuration(token)
			state.owner.release_configuration(token)
			helpers.assert_eq(frame.sealed(), false, "the settings changed since")
		end)
	end)
end)

--- Whether the installed owner is recognized with these keys.
local function recognized(state, keys) return state.module.instance_is_current(state.owner, keys) end

helpers.describe("recognizing the installed owner by its keys", function()
	helpers.it("accepts the keys it was built from, in their order", function()
		Fixture.with(nil, function(state)
			helpers.assert_eq(recognized(state, Fixture.keys()), false, "not installed")
			state.module.set_instance(state.owner)
			helpers.assert_eq(recognized(state, Fixture.keys()), true)
			helpers.assert_eq(state.module.instance_is_current(state.new(), Fixture.keys()), false, "another owner")
			helpers.assert_eq(state.module.instance_is_current(nil, Fixture.keys()), false)
			local keys = Fixture.keys()
			keys[4] = { id = "menu", combinations = false }
			keys[1].combinations = true
			helpers.assert_eq(recognized(state, keys), true, "a key out of the pairs changes no pair")
		end)
	end)
	helpers.it("tells one key from none, though neither makes a pair", function()
		Fixture.with({ build = false }, function(state)
			state.owner = state.new({ keys = { { id = "tab", key = "tab" } } })
			state.module.set_instance(state.owner)
			helpers.assert_eq(recognized(state, { { id = "tab" } }), true)
			helpers.assert_eq(recognized(state, {}), false)
		end)
	end)
	helpers.it("does not know an owner it did not build", function()
		Fixture.with(nil, function(state)
			local foreign = { capture_runtime = function() end }
			state.module.set_instance(foreign)
			helpers.assert_eq(state.module.instance_is_current(foreign, Fixture.keys()), false)
			helpers.assert_eq(state.module.instance_is_current("owner", Fixture.keys()), false)
		end)
	end)
	local changes = {
		{ "no list", function() return nil end },
		{ "a list with a metatable", function(keys) return setmetatable(keys, {}) end },
		{ "a missing key", function(keys) keys[3] = nil; return keys end },
		{ "one more key", function(keys) keys[4] = { id = "win" }; return keys end },
		{ "another order", function(keys) keys[1], keys[2] = keys[2], keys[1]; return keys end },
		{ "another key", function(keys) keys[3].id = "win"; return keys end },
		{ "a key left out of the pairs", function(keys) keys[3].combinations = false; return keys end },
		{ "a gap", function(keys) keys[5], keys[3] = keys[3], nil; return keys end },
		{ "a named entry", function(keys) keys.extra = { id = "menu", combinations = false }; return keys end },
		{ "an entry before the first", function(keys) keys[0] = { id = "menu", combinations = false }; return keys end },
		{ "an entry between two others", function(keys) keys[1.5] = { id = "menu", combinations = false }; return keys end },
		{ "a key that is not a table", function(keys) keys[4] = "menu"; return keys end },
		{ "a number for a key", function(keys) keys[4] = 5; return keys end },
		{ "a key with a metatable", function(keys) setmetatable(keys[1], {}); return keys end },
		{ "a key without a name", function(keys) keys[4] = { combinations = false }; return keys end },
		{ "a membership that is not a boolean", function(keys) keys[1].combinations = "yes"; return keys end },
	}
	for _, change in ipairs(changes) do
		helpers.it("refuses " .. change[1], function()
			Fixture.with(nil, function(state)
				state.module.set_instance(state.owner)
				helpers.assert_eq(recognized(state, change[2](Fixture.keys())), false)
			end)
		end)
	end
end)

helpers.describe("the pair policy an installed owner was built under", function()
	local policies = {
		{ "another pair policy", function(shared) package.loaded[SHARED] = setmetatable({}, { __index = shared }) end },
		{ "a policy with a metatable", function(shared) setmetatable(shared, {}) end },
		{ "another pair name", function(shared) local pair = shared.pair; shared.pair = function(...) return pair(...) end end },
		{ "another separator", function(shared) shared.PAIR_SEPARATOR = "_and_" end },
	}
	for _, policy in ipairs(policies) do
		helpers.it("refuses an owner checked or built under " .. policy[1], function()
			for _, built_under in ipairs({ false, true }) do
				Fixture.with({ build = false }, function(state)
					local shared = require(SHARED)
					local pair, separator = shared.pair, shared.PAIR_SEPARATOR
					local ok, reason = pcall(function()
						if not built_under then state.owner = state.new() end
						policy[2](shared)
						if built_under then
							state.owner = state.new()
							setmetatable(shared, nil)
							shared.pair, shared.PAIR_SEPARATOR, package.loaded[SHARED] = pair, separator, shared
						end
						state.module.set_instance(state.owner)
						helpers.assert_eq(recognized(state, Fixture.keys()), false, built_under and "built under it" or "checked under it")
					end)
					setmetatable(shared, nil)
					shared.pair, shared.PAIR_SEPARATOR = pair, separator
					if not ok then error(reason, 0) end
				end)
			end
		end)
	end
end)
