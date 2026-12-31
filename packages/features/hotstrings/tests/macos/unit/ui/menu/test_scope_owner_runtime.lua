--- hotstrings/tests/macos/unit/ui/menu/test_scope_owner_runtime.lua

--- ==============================================================================
--- MODULE: Hotstrings Scope — Runtime Values and Inverse
--- DESCRIPTION:
--- Every scalar the scope captures comes back from a restore through its own
--- native owner, and an applied candidate reaches the engine, the menu state
--- and the delimiter choices it names.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.scope")

local SCALARS = {
	dynamichotstrings_enabled = true, dynamichotstrings_date = true, dictionary_correct = "auto",
	dictionary_correct_send = false, dictionary_learn_times = 3, dictionary_completion = true, dictionary_languages = { "fr" }, dictionary_disabled_apps = { "app" },
	preview_star_enabled = true,
}

local function assign(state, values)
	for key, value in pairs(values) do state[key] = value end
end

helpers.describe("hotstrings scope: restoring a capture", function()
	helpers.it("gives every scalar back to the menu state and the engine", function()
		World.run(function(world)
			assign(world.state, SCALARS)
			local snapshot = World.prepare(world)
			for key in pairs(SCALARS) do world.state[key] = nil end
			helpers.assert_eq(world.ports.runtime.restore(snapshot), true)
			for key, value in pairs(SCALARS) do helpers.assert_eq(world.state[key], value, key) end
			local published = world.keymap.published.set_dictionary_settings
			helpers.assert_eq(published.languages, { "fr" })
			local Keys = require("settings._generated.keys").LEAF
			helpers.assert_eq({ published.correct, published.correct_send, published.learn_times, published[Keys.COMPLETION],
				published[Keys.DISABLED_APPS] }, { "auto", false, 3, true, { "app" } })
		end)
	end)

	helpers.it("touches no dynamic or programmable owner that did not change", function()
		World.run(function(world)
			local snapshot = World.prepare(world)
			world.dynamic.time, world.keymap.values.idle_reset = 9, 77
			world.dynamic.calls = {}
			helpers.assert_eq(world.ports.runtime.restore(snapshot), true)
			local names = {}
			for _, call in ipairs(world.dynamic.calls) do names[#names + 1] = call[1] end
			helpers.assert_eq(names, { "programmable_restore" }, "no magic key and no adoption")
			helpers.assert_eq(world.keymap.values.idle_reset, 5)
		end)
	end)

	helpers.it("hands the captured groups and delays back to the engine", function()
		World.run(function(world)
			world.keymap.add_group("demo", { { name = "one" } })
			local snapshot = World.prepare(world)
			world.keymap.set_delay = function(key, value)
				world.keymap.delays[key] = value
				return true
			end
			helpers.assert_eq(world.ports.runtime.restore(snapshot), true)
			helpers.assert_eq(world.keymap.applied.hotstrings, { demo = true })
			helpers.assert_eq(world.keymap.delays, { autocorrection = 3, rolls = 0.4 })
			helpers.assert_eq(world.state.delays, { autocorrection = 3, other = 2 })
		end)
	end)
end)

helpers.describe("hotstrings scope: applying a candidate", function()
	local function apply(world, rows) return world.ports.runtime.apply({}, rows) end

	helpers.it("adopts each engine group, clears the built-in delimiter choices and keeps the others", function()
		World.run(function(world)
			world.keymap.add_group("demo", { { name = "one" } }, false)
			world.state.terminator_states = { space = false, custom_1 = true }
			world.state.terminator_consume = { space = true, custom_1 = true }
			World.prepare(world)
			helpers.assert_eq(apply(world, {}), true)
			helpers.assert_eq(world.state.hotstrings, { demo = false })
			helpers.assert_eq(world.state.terminator_states, { custom_1 = true })
			helpers.assert_eq(world.state.terminator_consume, { custom_1 = true })
		end)
	end)

	helpers.it("publishes the rows' values, and the default for a removed one", function()
		World.run(function(world)
			World.prepare(world)
			world.keymap.values.cascade = 9
			local Manifest = require("menu.engine.manifest_reader")
			helpers.assert_eq(apply(world, {
				{ section = "hotstrings.dynamic.user_code", key = "enabled", value = true },
				{ section = "hotstrings.dynamic.user_code", key = "time_activation_seconds", value = 3 },
				{ section = "hotstrings", key = "cascade_max_arrows", delete = true },
				{ section = "section_states", key = "ignored", value = true },
			}), true)
			local adopted
			for _, call in ipairs(world.dynamic.calls) do
				if call[1] == "programmable_adopt" then adopted = call end
			end
			helpers.assert_eq({ adopted[3], adopted[4] }, { 3, true })
			helpers.assert_eq(world.keymap.values.cascade, Manifest.default_for("hotstrings.cascade_max_arrows"))
		end)
	end)

	helpers.it("refuses a preference no runtime owner holds", function()
		World.run(function(world)
			World.prepare(world)
			local ok, err = pcall(apply, world, { { section = "llm", key = "enabled", value = true } })
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("no runtime owner: llm.enabled", 1, true) ~= nil, tostring(err))
		end)
	end)

	helpers.it("logs a refused override backup and adopts nothing", function()
		World.run(function(world)
			World.prepare(world)
			world.refuse.backup = true
			local Logger = require("core.logger.engine.logger")
			local original, logged = Logger.error, nil
			Logger.error = function(_, format, ...) logged = string.format(format, ...) end
			local answer = apply(world, {})
			Logger.error = original
			helpers.assert_eq({ answer, #world.adopted }, { false, 0 })
			helpers.assert_eq(logged, "Override backup refused: no room.")
		end)
	end)
end)
