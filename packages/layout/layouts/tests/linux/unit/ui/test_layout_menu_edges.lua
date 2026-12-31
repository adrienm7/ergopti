--- tests/unit/layouts/ui/test_layout_menu_edges.lua

--- ==============================================================================
--- MODULE: Layout Submenu Behavior (Linux)
--- DESCRIPTION:
--- The commands, providers and group builders layouts/ui/menu/layouts.lua hands
--- the manifest renderer: what each writes, when it says a failure and when it
--- redraws the tray.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.layout_menu_fixture")
local build, recording, with_menu = Fixture.build, Fixture.recording, Fixture.with_menu

local COMMAND = require("settings._generated.keys").COMMAND

helpers.describe("layout submenu: root and commands", function()
	helpers.it("answers nothing without the layout group, else the received rows", function()
		with_menu({ no_group = true }, function(world)
			local _, result = build(world)
			helpers.assert_nil(result)
		end)
		with_menu(nil, function(world)
			local _, result = build(world)
			helpers.assert_eq(result.rows, { "root rows" })
			helpers.assert_nil(result.options.layout_enabled())
		end)
	end)

	helpers.it("opens the layout manager window through the menu's webview", function()
		with_menu(nil, function(world)
			local shown = {}
			local other = function() end
			local commands = build(world, { webview = { show = recording(shown, "shown") }, commands = { other = other } })
			helpers.assert_eq(commands[COMMAND.LAYOUT_MANAGER](), "shown")
			helpers.assert_eq(shown, { { COMMAND.LAYOUT_MANAGER } })
			helpers.assert_eq(commands.other, other, "the context's own commands stay")
			for _, webview in ipairs({ false, {} }) do
				commands = build(world, { webview = webview or nil })
				helpers.assert_eq(commands[COMMAND.LAYOUT_MANAGER](), false)
			end
			helpers.assert_eq(world.errors, 2)
			helpers.assert_eq(commands[COMMAND.NUMBER_ROW_MODE](), false)
			helpers.assert_eq(commands[COMMAND.NUMBER_ROW_EDGES](), false)
		end)
	end)

	helpers.it("applies the layout scope, saying a refusal and redrawing", function()
		local requests = {}
		local scope = { request = function(mode, done) requests[#requests + 1] = { mode, done } end }
		with_menu({ stubs = { ["layouts.engine.keyboard_layout_scope"] = scope } }, function(world)
			local commands = build(world)
			helpers.assert_eq(commands[COMMAND.SCOPE_RESTORE](), true, "a dispatched request is accepted")
			requests[1][2](true)
			helpers.assert_eq({ world.redraws, #world.shown }, { 1, 0 })
			helpers.assert_eq(commands[COMMAND.SCOPE_CLEAR](), true)
			requests[2][2](false, "disk full")
			helpers.assert_eq({ world.redraws, world.shown[1] }, { 2, { "layouts.linux_rows_not_applied" } })
			helpers.assert_eq({ requests[1][1], requests[2][1] }, { "recommended", "clear" })
			helpers.assert_eq(world.errors, 1)
			for _, committed in ipairs({ true, false }) do
				scope.request = function(_, done) done(committed) end
				helpers.assert_eq(commands[COMMAND.SCOPE_CLEAR](), committed, "a synchronous answer is returned")
			end
		end)
	end)
end)

helpers.describe("layout submenu: layouts and pickers", function()
	helpers.it("lists the decoder's layouts in order with the current one ticked", function()
		local reader = { get_layouts = function() return { qwerty = {}, azerty = {}, bepo = {} } end }
		with_menu({ stubs = { ["hotstrings.engine.input_reader"] = reader } }, function(world)
			local chosen = {}
			build(world, { layout = "bepo", on_layout_change = recording(chosen) })
			local rows = world.providers.base_layouts()
			helpers.assert_eq({ rows[1].label, rows[2].label, rows[3].label }, { "azerty", "bepo", "qwerty" })
			helpers.assert_eq({ rows[1].checked, rows[2].checked, rows[3].checked, rows[2].radio },
				{ false, true, false, true })
			rows[3].action()
			helpers.assert_eq(chosen, { { "qwerty" } })
			build(world)
			local bare = world.providers.base_layouts()
			helpers.assert_eq(bare[3].checked, true, "qwerty is the default")
			bare[1].action()
			helpers.assert_eq(world.errors, 1)
		end)
	end)

	helpers.it("offers no layout when the decoder has no table", function()
		for _, reader in ipairs({ {}, { get_layouts = function() return "qwerty" end } }) do
			with_menu({ stubs = { ["hotstrings.engine.input_reader"] = reader } }, function(world)
				build(world)
				helpers.assert_eq(world.providers.base_layouts(), {})
				helpers.assert_eq(world.errors, 1)
			end)
		end
	end)

	helpers.it("lists input sources and pause rows only with a layout switch", function()
		local asked = {}
		local rows_of = function(name)
			return { rows = function(ctx) asked[#asked + 1] = { name, ctx }; return { name } end }
		end
		local stubs = { ["layouts.ui.menu.active_layout_rows"] = rows_of("active"),
			["layouts.ui.menu.pause_layout_rows"] = rows_of("pause"),
			["layouts.engine.emulation.pause_layout_preferences"] = { "preferences" } }
		with_menu({ stubs = stubs }, function(world)
			build(world)
			helpers.assert_eq({ world.providers.active_layouts(), world.providers.layout_switching() }, { {}, {} })
			helpers.assert_eq(world.errors, 2)
			local switch = { "switch" }
			build(world, { pause_layout = switch })
			helpers.assert_eq(world.providers.active_layouts(), { "active" })
			helpers.assert_eq(world.providers.layout_switching(), { "pause" })
			helpers.assert_eq(asked[2][2].preferences, stubs["layouts.engine.emulation.pause_layout_preferences"])
			for _, call in ipairs(asked) do
				helpers.assert_eq(call[2].switch, switch, call[1])
				call[2].on_changed()
				call[2].show_error("m", "title")
			end
			helpers.assert_eq({ world.redraws, #world.shown }, { 2, 2 })
		end)
	end)
end)

helpers.describe("layout submenu: group builders", function()
	helpers.it("builds the emulated rows group from rendered rows, or leaves it out", function()
		with_menu(nil, function(world)
			build(world)
			helpers.assert_eq(world.builders.layout_emulated_rows(), { items = { "converted", "layout_emulated_rows_group" } })
			helpers.assert_eq(world.categories, { layout_menu = "Layout", layout_emulated_rows_group = "Layout" })
			world.unconvertible = true
			helpers.assert_nil(world.builders.layout_emulated_rows())
			helpers.assert_eq(world.errors, 1)
		end)
	end)

	helpers.it("registers a feature row for each emulated row, keeping the context's own", function()
		with_menu(nil, function(world)
			build(world, { feature_rows = { mine = "kept" } })
			local rows = world.ctx.feature_rows
			helpers.assert_eq(rows.mine, "kept")
			for _, row in ipairs({ "number_row", "top_row", "home_row", "bottom_row" }) do
				helpers.assert_type(rows["layout.emulate_" .. row], "function", row)
			end
		end)
	end)
end)

--- An accented shortcuts double.
--- @param settings table|false
--- @param sets table Records each write.
local function accented(settings, sets)
	return { IDS = { "e_grave" }, LETTERS = { e_grave = "è" },
		settings = function() return settings or nil end,
		set = function(id, letter)
			sets[#sets + 1] = { id, letter or "default" }
			return letter ~= "z"
		end }
end

helpers.describe("layout submenu: accented letter shortcuts", function()
	helpers.it("offers the default and the 26 letters, and writes the choice", function()
		local sets, presented = {}, {}
		local stubs = { ["shortcuts.engine.accented_shortcuts"] = accented({ e_grave = { letter = "c" } }, sets),
			["layouts.engine.registry.emulation"] = { accented_layout_letter = function() return "w" end },
			["settings.engine.publication.save_failure"] = { present = function(_, show) presented[#presented + 1] = show end } }
		with_menu({ stubs = stubs }, function(world)
			build(world)
			local item = world.builders.accented_letters().items[1]
			helpers.assert_eq({ item.label, item.checked, item.tooltip },
				{ "shortcuts.accented_row", true, "shortcuts.egraveC" })
			local lists = item.items.lists
			local default, choices = lists.accented_letter_default(), lists.accented_letter_choices()
			helpers.assert_eq(default[1].checked, false)
			helpers.assert_eq({ #choices, choices[1].label, choices[26].label }, { 26, "A", "Z" })
			helpers.assert_eq({ choices[3].checked, choices[4].checked }, { true, false })
			choices[2].action()
			default[1].action()
			helpers.assert_eq(sets, { { "e_grave", "b" }, { "e_grave", "default" } })
			helpers.assert_eq({ world.redraws, #presented }, { 2, 0 })
			choices[26].action()
			helpers.assert_eq({ world.redraws, #presented }, { 3, 1 })
			presented[1]("not saved")
			helpers.assert_eq(world.shown, { { "not saved", "common.error_title" } })
		end)
	end)

	helpers.it("names the letter the chord sends now, from the pick, the layout or the key", function()
		local cases = {
			{ entry = {}, layout = "w", tooltip = "shortcuts.egraveW", checked = false,
				default = "uses W" },
			{ entry = {}, layout = nil, tooltip = "shortcuts.egraveÈ", checked = false,
				default = "menu.shortcuts.accented_layout_default" },
		}
		for _, case in ipairs(cases) do
			local stubs = { ["shortcuts.engine.accented_shortcuts"] = accented({ e_grave = case.entry }, {}),
				["layouts.engine.registry.emulation"] = { accented_layout_letter = function() return case.layout end } }
			with_menu({ stubs = stubs, texts = { ["menu.shortcuts.accented_layout_default_letter"] = "uses {1}",
				["shortcuts.accented_row"] = "{1}>{2}" } }, function(world)
				build(world)
				local item = world.builders.accented_letters().items[1]
				helpers.assert_eq({ item.tooltip, item.checked }, { case.tooltip, case.checked })
				helpers.assert_eq(item.label, "È>" .. (case.layout and "W" or "È"))
				helpers.assert_eq(item.items.lists.accented_letter_default()[1].label, case.default)
				helpers.assert_eq(item.items.lists.accented_letter_default()[1].checked, true)
			end)
		end
	end)

	helpers.it("leaves the submenu empty when the settings cannot be read", function()
		with_menu({ stubs = { ["shortcuts.engine.accented_shortcuts"] = accented(false, {}) } }, function(world)
			build(world)
			helpers.assert_nil(world.builders.accented_letters())
			helpers.assert_eq(world.errors, 1)
		end)
	end)
end)

return true
