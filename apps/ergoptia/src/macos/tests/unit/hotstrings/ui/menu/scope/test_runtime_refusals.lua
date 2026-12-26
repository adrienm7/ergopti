--- tests/unit/hotstrings/ui/menu/scope/test_runtime_refusals.lua

--- ==============================================================================
--- MODULE: Hotstrings Scope Refusals
--- DESCRIPTION:
--- Every native step of a restore or clear: when an owner refuses, the step
--- answers false so the transaction puts everything back, and when all accept,
--- what each owner was given.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.scope")

local function row(key, value) return { section = "hotstrings", key = key, value = value } end

local function apply(world, rows)
	World.prepare(world)
	return world.ports.runtime.apply({}, rows or {})
end

local function calls(world, name) return world.keymap.count(name) end

helpers.describe("applying a scope", function()
	helpers.it("answers true when every owner accepts", function()
		World.run(function(world)
			helpers.assert_eq(apply(world, {}), true)
			helpers.assert_eq(world.published_files, 1)
			helpers.assert_eq(calls(world, "set_delay"), 2)
			helpers.assert_eq(world.state.delays, { other = 2 }, "the delays the override file owns are dropped")
		end)
	end)

	local REFUSALS = {
		{ "the override backup", function(w) w.refuse.backup = true end },
		{ "the override adoption", function(w) w.refuse.adopt = true end },
		{ "a legacy delay", function(w) w.keymap.refuse.set_delay = true end },
		{ "the section choices", function(w) w.keymap.refuse.apply_hotstring_preferences = true end },
		{ "the delimiter ticks", function(w) w.keymap.refuse.set_terminators_enabled = true end },
		{ "the delimiter consumption", function(w) w.keymap.refuse.set_terminators_consume = true end },
		{ "a scalar setting", function(w) w.keymap.refuse.set_idle_reset_seconds = true end,
			{ row("idle_reset_seconds", 9) } },
		{ "the magic key of the dynamic engines", function(w) w.refuse.set_trigger_char = true end,
			{ row("trigger_char", "%") } },
		{ "the programmable source", function(w) w.refuse.programmable_adopt = true end },
		{ "the typography settings", function(w) w.keymap.refuse.set_typography_settings = true end,
			{ { section = "hotstrings.typography", key = "quotes", value = false } } },
		{ "the dictionary settings", function(w) w.keymap.refuse.set_dictionary_settings = true end,
			{ { section = "hotstrings.dictionary", key = "languages", value = {} } } },
	}
	helpers.it("answers false as soon as one owner refuses", function()
		for _, case in ipairs(REFUSALS) do
			World.run(function(world)
				World.prepare(world)
				case[2](world)
				helpers.assert_eq(world.ports.runtime.apply({}, case[3] or {}), false, case[1])
			end)
		end
	end)

	helpers.it("hands a new magic key to the dynamic engines and the editor", function()
		World.run(function(world)
			helpers.assert_eq(apply(world, { row("trigger_char", "%") }), true)
			helpers.assert_eq(world.keymap.values.trigger, "%")
			helpers.assert_eq(world.editor, { "%" })
			helpers.assert_eq(world.state.trigger_char, "%")
		end)
		World.run(function(world)
			world.options.editor = nil
			World.prepare(world)
			world.ports.runtime.apply({}, { row("trigger_char", "%") })
			helpers.assert_eq(world.state.trigger_char, "%")
		end)
	end)

	helpers.it("leaves a setting already at its value alone", function()
		World.run(function(world)
			apply(world, { row("idle_reset_seconds", 5) })
			helpers.assert_eq(calls(world, "set_idle_reset_seconds"), 0)
		end)
	end)
end)

helpers.describe("the dynamic settings and the engine switch", function()
	helpers.it("adopts the programmable source with the chosen or current settings", function()
		World.run(function(world)
			world.dynamic.time, world.dynamic.enabled = 0.25, true
			apply(world, {})
			local adopted = {}
			for _, call in ipairs(world.dynamic.calls) do
				if call[1] == "programmable_adopt" then adopted = call end
			end
			helpers.assert_eq({ adopted[3], adopted[4] }, { 0.25, true })
		end)
	end)

	helpers.it("starts or stops the engine only when the switch changes", function()
		World.run(function(world)
			helpers.assert_eq(apply(world, { row("enabled", false) }), true)
			helpers.assert_eq({ world.starts, world.stops, world.state.keymap }, { 0, 1, false })
			apply(world, { row("enabled", false) })
			helpers.assert_eq(world.stops, 1)
			apply(world, { row("enabled", true) })
			helpers.assert_eq({ world.starts, world.state.keymap }, { 1, true })
		end)
		for _, refused in ipairs({ { "stop", false }, { "start", true } }) do
			World.run(function(world)
				world.state.keymap = not refused[2]
				World.prepare(world)
				world.refuse[refused[1]] = true
				helpers.assert_eq(world.ports.runtime.apply({}, { row("enabled", refused[2]) }), false, refused[1])
				helpers.assert_eq(world.state.keymap, not refused[2], refused[1])
			end)
		end
	end)
end)

helpers.describe("publishing the grouped settings", function()
	helpers.it("publishes the language settings together, and only when they change", function()
		World.run(function(world)
			apply(world, { row("idle_reset_seconds", 9) })
			helpers.assert_eq({ calls(world, "set_language_settings"), calls(world, "set_dictionary_settings"),
				calls(world, "set_typography_settings") }, { 0, 0, 0 })
		end)
		local keys = { "typed_languages", "typed_languages_apps", "disabled_entries", "disabled_apps",
			"personal_only_apps" }
		for _, key in ipairs(keys) do
			World.run(function(world)
				apply(world, { row(key, {}) })
				helpers.assert_eq(calls(world, "set_language_settings"), 1, key)
			end)
		end
	end)

	helpers.it("answers false when the engine refuses them", function()
		World.run(function(world)
			World.prepare(world)
			world.keymap.refuse.set_language_settings = true
			helpers.assert_eq(world.ports.runtime.apply({}, { row("disabled_apps", { "com.a" }) }), false)
		end)
	end)

	local function reloaded(before, after)
		local seen = {}
		World.run(function(world)
			world.state.disabled_entries = before
			World.prepare(world)
			for _, name in ipairs({ "french", "german" }) do world.keymap.add_group(name, {}) end
			apply(world, { row("disabled_entries", after) })
			for _, call in ipairs(world.keymap.log) do
				if call[1] == "disable_group" then seen[#seen + 1] = call[2] end
			end
		end)
		return seen
	end

	helpers.it("reloads the groups whose disabled words changed, and no other", function()
		local french, german = "french/s/a", "german/s/b"
		helpers.assert_eq(reloaded({ french }, { french }), {})
		helpers.assert_eq(reloaded({ french, german }, { french }), { "german" })
		helpers.assert_eq(reloaded({ french }, { french, german }), { "german" })
		helpers.assert_eq(reloaded(nil, { french }), { "french" })
	end)

	helpers.it("answers false when a reload is refused", function()
		World.run(function(world)
			world.keymap.add_group("french", {})
			World.prepare(world)
			world.keymap.refuse.enable_group = true
			helpers.assert_eq(world.ports.runtime.apply({}, { row("disabled_entries", { "french/s/a" }) }), false)
		end)
	end)
end)

local function snapshot(world)
	world.keymap.add_group("french", { { name = "a" }, { name = "-" }, { name = "m", is_module_placeholder = true } })
	world.state.hotstrings = { french = true }
	world.state.terminator_states, world.state.terminator_consume = { space = false }, { comma = true }
	return World.prepare(world)
end

helpers.describe("undoing a scope", function()
	helpers.it("captures the real sections and the built-in consumption", function()
		World.run(function(world)
			local taken = snapshot(world)
			helpers.assert_eq(taken.sections.french, { a = true })
			helpers.assert_eq(taken.consumption.comma, false)
			world.keymap.add_custom_terminator("custom_1", "¤", "¤", true)
			taken = world.ports.runtime.capture()
			helpers.assert_eq(taken.consumption.custom_1, nil)
			helpers.assert_eq(taken.terminators.custom_1, true)
		end)
	end)

	helpers.it("puts the saved state back and answers true", function()
		World.run(function(world)
			local taken = snapshot(world)
			world.state.hotstrings, world.state.terminator_states, world.state.terminator_consume = {}, {}, {}
			helpers.assert_eq(world.ports.runtime.restore(taken), true)
			helpers.assert_eq(world.state.hotstrings, { french = true })
			helpers.assert_eq(world.state.terminator_states, { space = false })
			helpers.assert_eq(world.state.terminator_consume, { comma = true })
			helpers.assert_eq(world.restored_files, 0, "nothing was adopted")
		end)
	end)

	helpers.it("puts the override file back once it was adopted or is still pending", function()
		World.run(function(world)
			local taken = snapshot(world)
			world.ports.runtime.apply({}, {})
			helpers.assert_eq(world.ports.runtime.restore(taken), true)
			helpers.assert_eq(world.restored_files, 1)
			helpers.assert_eq(taken.adopted, false)
			world.file_pending = true
			world.ports.runtime.restore(taken)
			helpers.assert_eq(world.restored_files, 2)
		end)
	end)
end)

helpers.describe("an undo an owner refuses", function()
	local REFUSALS = {
		{ "the programmable source", function(w) w.refuse.programmable_restore = true end },
		{ "the override adoption", function(w) w.refuse.adopt = true end, true },
		{ "a delay", function(w) w.keymap.refuse.set_delay = true end },
		{ "the section choices", function(w) w.keymap.refuse.apply_hotstring_preferences = true end },
		{ "the delimiter ticks", function(w) w.keymap.refuse.set_terminators_enabled = true end },
		{ "the delimiter consumption", function(w) w.keymap.refuse.set_terminators_consume = true end },
		{ "a scalar setting", function(w) w.keymap.refuse.set_idle_reset_seconds = true
			w.keymap.values.idle_reset = 99 end },
	}
	helpers.it("answers false as soon as one owner refuses", function()
		for _, case in ipairs(REFUSALS) do
			World.run(function(world)
				local taken = snapshot(world)
				taken.adopted = case[3]
				case[2](world)
				helpers.assert_eq(world.ports.runtime.restore(taken), false, case[1])
			end)
		end
	end)

	helpers.it("answers false when a group cannot be reloaded", function()
		World.run(function(world)
			local taken = snapshot(world)
			taken.reloaded = { "french" }
			world.keymap.refuse.disable_group = true
			helpers.assert_eq(world.ports.runtime.restore(taken), false)
		end)
	end)

	helpers.it("captures nothing over an unreadable owner", function()
		for _, break_it in ipairs({ function(w) w.snapshot = nil end, function(w) w.programmable = nil end,
			function(w) w.state.hotstrings = nil end, function(w) w.state.delays = nil end }) do
			World.run(function(world)
				World.prepare(world)
				break_it(world)
				helpers.assert_eq(world.ports.runtime.capture(), nil)
			end)
		end
	end)
end)
