--- tests/unit/shortcuts/actions/test_picker_sections_and_identities.lua

--- ==============================================================================
--- MODULE: Picker Sections And Assignable Identities Tests
--- DESCRIPTION:
--- The « Workflows » and « Tray menu » sections the picker adds after the
--- catalogue, and the set of actions a binding may name, modifier chords
--- included.
--- ==============================================================================

local helpers = require("tests.helpers")

local Sections = require("shortcuts.engine.actions.picker_sections")
local Assignable = require("shortcuts.engine.actions.assignable")

local function translate(key)
	if key == "common.label_value" then return "{1} = {2}" end
	return "(" .. key .. ")"
end

local function catalogue_items(extra)
	local items = {
		{ type = "heading", id = "run_workflow", level = 1 },
		{ type = "action", id = "run_workflow" },
		{ type = "action", id = "menu_command" },
	}
	for _, item in ipairs(extra or {}) do items[#items + 1] = item end
	return items
end

local function ports(workflows, nodes)
	return { translate = translate,
		workflows = function() return workflows end,
		menu_nodes = function() return nodes or {} end }
end

--- Every entry after the first `count`, at its own position, so that a gap in
--- the list is seen rather than closed up.
local function tail(items, count)
	local out = {}
	for index, item in pairs(items) do
		if index > count then out[index - count] = item end
	end
	return out
end

helpers.describe("action picker sections", function()

	helpers.it("picker-sections: the switch modes are listed on, off, toggle", function()
		helpers.assert_eq(Sections.MODES, { "on", "off", "toggle" })
	end)

	helpers.it("picker-sections: workflows then the tray tree follow the catalogue", function()
		local items = catalogue_items()
		local nodes = {
			{ label = "Section", children = {
				{ label = "Inner", children = { { label = "Deep", type = "action", value = "deep" } } },
				{ label = "Plain", type = "action", value = "plain", disabled = true, hint = "why" },
			} },
		}
		local out = Sections.append(items, ports({ { value = "w1", label = "First" }, { value = "w2", label = "Two" } }, nodes))
		helpers.assert_eq(#items, 3, "the given items are left as they were")
		helpers.assert_eq(tail(out, 3), {
			{ type = "heading", level = 1, text = "(dialog.action_picker.workflows_section)" },
			{ type = "preset", action = "run_workflow", value = "w1", label = "First" },
			{ type = "preset", action = "run_workflow", value = "w2", label = "Two" },
			{ type = "new_workflow", label = "(dialog.action_picker.new_workflow)" },
			{ type = "heading", level = 1, text = "(dialog.action_picker.menu_section)" },
			{ type = "heading", level = 2, text = "Section" },
			{ type = "heading", level = 3, text = "Inner" },
			{ type = "preset", action = "menu_command", value = "deep", label = "Deep", disabled = false },
			{ type = "preset", action = "menu_command", value = "plain", label = "Plain", disabled = true, hint = "why" },
		})
		helpers.assert_eq(out[1], items[1])
		helpers.assert_eq(out[3], items[3])
	end)

	helpers.it("picker-sections: a switch row is listed once per mode", function()
		local nodes = {}
		for _, kind in ipairs({ "check", "toggle", "feature" }) do
			nodes[#nodes + 1] = { label = kind, type = kind, value = "v_" .. kind, disabled = kind == "toggle", hint = "h" }
		end
		local out = Sections.append(catalogue_items(), ports(nil, nodes))
		local rows = tail(out, 3 + 3)
		helpers.assert_eq(#rows, 9)
		local index = 0
		for _, kind in ipairs({ "check", "toggle", "feature" }) do
			for _, mode in ipairs({ "on", "off", "toggle" }) do
				index = index + 1
				helpers.assert_eq(rows[index], { type = "preset", action = "menu_command",
					value = "v_" .. kind .. ":" .. mode, label = kind .. " = (menu_command.mode." .. mode .. ")",
					disabled = kind == "toggle", hint = "h" })
			end
		end
	end)

	helpers.it("picker-sections: an unreadable workflow file still offers a new one", function()
		local out = Sections.append(catalogue_items(), ports(nil))
		helpers.assert_eq(tail(out, 3), {
			{ type = "heading", level = 1, text = "(dialog.action_picker.workflows_section)" },
			{ type = "new_workflow", label = "(dialog.action_picker.new_workflow)" },
		}, "no tray section without a tray row")
	end)

	helpers.it("picker-sections: a section appears only when its action is offered enabled", function()
		local asked = {}
		local unused = { translate = translate,
			workflows = function() asked[#asked + 1] = "workflows" end,
			menu_nodes = function() asked[#asked + 1] = "menu"; return {} end }
		for _, items in ipairs({
			{ { type = "action", id = "run_workflow", disabled = true }, { type = "action", id = "menu_command", disabled = true } },
			{ { type = "heading", id = "run_workflow" }, { type = "heading", id = "menu_command" } },
			{},
		}) do
			helpers.assert_eq(Sections.append(items, unused), items)
		end
		helpers.assert_eq(asked, {}, "nothing is read for a section that is not shown")
	end)

end)

helpers.describe("assignable actions", function()

	local CATALOGUE = {
		sg_items = { { kind = "action", id = "copy" }, { kind = "heading", id = "section" } },
		ax_items = { "scroll" },
	}

	local function chords(modifiers, keys)
		return { platforms = { demo = { modifiers = modifiers } }, keys = keys }
	end

	helpers.it("assignable: actions, axes and every modifier chord of the platform", function()
		local set = Assignable.build(CATALOGUE,
			chords({ { id = "ctrl" }, { id = "alt" }, { id = "shift" } }, { { id = "a" }, { id = "b" } }), "demo")
		local expected = { copy = true, scroll = true }
		for _, prefix in ipairs({ "ctrl", "alt", "ctrl_alt", "shift", "ctrl_shift", "alt_shift", "ctrl_alt_shift" }) do
			expected[prefix .. "_a"] = true
			expected[prefix .. "_b"] = true
		end
		helpers.assert_eq(set, expected)
	end)

	helpers.it("assignable: without a usable modifier catalogue the static actions remain", function()
		local static = { copy = true, scroll = true }
		for name, data in pairs({
			absent = false,
			no_platforms = {},
			other_platform = { platforms = {}, keys = {} },
			platform_not_table = { platforms = { demo = "x" }, keys = {} },
			modifiers_not_table = chords("ctrl", { { id = "a" } }),
			keys_not_table = chords({ { id = "ctrl" } }, "a"),
		}) do
			helpers.assert_eq(Assignable.build(CATALOGUE, data or nil, "demo"), static, name)
		end
	end)

	helpers.it("assignable: an invalid action catalogue is refused", function()
		for _, catalogue in ipairs({ false, { sg_items = {} }, { ax_items = {} }, { sg_items = 1, ax_items = {} },
			{ sg_items = {}, ax_items = 1 } }) do
			local ok, err = pcall(Assignable.build, catalogue or nil, nil, "demo")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "assignable: invalid action catalogue")
		end
	end)

end)
