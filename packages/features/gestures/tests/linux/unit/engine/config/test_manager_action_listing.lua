--- tests/unit/gestures/engine/config/test_manager_action_listing.lua

--- ==============================================================================
--- MODULE: Gesture Action Listing
--- DESCRIPTION:
--- Labels, picker rows and runnable ids list what can be assigned and run, and
--- a row this machine cannot run is grayed with its reason.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

-- Each translation is its own key, so a row shows which text it asked for.
local function keys_as_text(overrides)
	return { get = function(key) return (overrides or {})[key] or ("<" .. key .. ">") end }
end

--- Doubles for every probe the picker makes, all answering "available".
local function machine(over)
	local state = {
		tools = {}, display = "x11", workspaces = { "wmctrl" }, folder = true,
		ai_off = false, programs = true, switch = { true }, probes = {},
	}
	for key, value in pairs(over or {}) do state[key] = value end
	local stubs = {
		["core.i18n.engine.i18n"] = keys_as_text(state.texts),
		["core.process.adapters.shell_runner"] = {
			has_command = function(tool)
				state.probes[tool] = (state.probes[tool] or 0) + 1
				return state.tools[tool] ~= false
			end,
		},
		["core.ui.engine.display_server"] = {
			X11 = "x11", WAYLAND = "wayland", kind = function() return state.display end,
		},
		["gestures.adapters.workspace_switcher"] = {
			detect = function() return state.workspaces[1], state.workspaces[2] end,
		},
		["core.fs.adapters.file_manager_folder"] = { supported_installed = function() return state.folder end },
		["shortcuts.engine.ai_actions"] = { off = function() return state.ai_off end },
		["gestures.engine.program_owner"] = {
			available = function() return state.programs end,
			new = function() return { stop = function() return true end } end,
		},
		["shortcuts.adapters.window_switch"] = {
			available = function() return state.switch[1], state.switch[2], state.switch[3] end,
			new = function() return { stop = function() return true end, has_pending = function() return false end } end,
		},
	}
	return stubs, state
end

local function rows(items)
	local by_id = {}
	for _, item in ipairs(items) do
		if item.type == "action" then by_id[item.id] = item end
	end
	return by_id
end

--- Runs a body against the picker rows of one machine.
local function with_picker(over, body)
	local stubs, state = machine(over)
	Fixture.with_manager({ stubs = stubs }, function(manager)
		body(rows(manager.get_picker_items()), state, manager)
	end)
end

--- Asserts a row is grayed with the given reason.
local function assert_grayed(row, hint)
	helpers.assert_eq(row.disabled, true, row.id .. " must be grayed")
	helpers.assert_eq(row.hint, hint)
end

local function assert_offered(row)
	helpers.assert_nil(row.disabled, row.id .. " must be offered")
	helpers.assert_nil(row.hint)
end

helpers.describe("gestures: a row this machine cannot run is grayed with its reason", function()
	helpers.it("offers every row on a capable machine, probing each tool once", function()
		with_picker({}, function(by_id, state)
			for _, id in ipairs({ "alt_tab_monitor", "run_program", "desktop_next_wrap", "open_downloads",
				"new_text_file_here", "llm_agent_command", "speak_selection" }) do
				assert_offered(by_id[id])
			end
			helpers.assert_eq(state.probes.xdotool, 1, "a token shared by rows is probed once")
		end)
	end)

	helpers.it("names a missing tool", function()
		local texts = { ["dialog.action_picker.requires_tool"] = "needs {1}" }
		with_picker({ texts = texts, tools = { ["spd-say"] = false } }, function(by_id)
			assert_grayed(by_id.speak_selection, "needs spd-say")
			assert_offered(by_id.open_downloads)
		end)
	end)

	helpers.it("grays X11 rows under Wayland only, never on an unknown display", function()
		with_picker({ display = "wayland" }, function(by_id)
			assert_grayed(by_id.always_on_top_toggle, "<dialog.action_picker.requires_x11>")
		end)
		with_picker({ display = "tty" }, function(by_id) assert_offered(by_id.always_on_top_toggle) end)
	end)

	helpers.it("keeps the rows when the display or the tools cannot be probed", function()
		local stubs = machine({ tools = { ["spd-say"] = false } })
		stubs["core.process.adapters.shell_runner"] = {}
		stubs["core.ui.engine.display_server"] = {}
		Fixture.with_manager({ stubs = stubs }, function(manager)
			local by_id = rows(manager.get_picker_items())
			assert_offered(by_id.speak_selection)
			assert_offered(by_id.always_on_top_toggle)
		end)
	end)

	helpers.it("says why workspaces cannot be picked", function()
		local texts = { ["dialog.action_picker.requires_tool"] = "needs {1}" }
		with_picker({ workspaces = { nil, "tool:wmctrl" }, texts = texts }, function(by_id)
			assert_grayed(by_id.desktop_next_wrap, "needs wmctrl")
		end)
		with_picker({ workspaces = { nil, "unsupported" } }, function(by_id)
			assert_grayed(by_id.desktop_prev_wrap, "<dialog.action_picker.requires_workspaces>")
		end)
		with_picker({ workspaces = { nil, "probe failed" } }, function(by_id)
			assert_offered(by_id.desktop_prev_wrap)
		end)
	end)

	helpers.it("grays folder, AI and program rows with their own reason", function()
		with_picker({ folder = false }, function(by_id)
			assert_grayed(by_id.new_text_file_here,
				"<platform_reason.action_file_manager_folder_is_unreadable_on_linux>")
		end)
		with_picker({ ai_off = true }, function(by_id)
			assert_grayed(by_id.llm_agent_command, "<dialog.action_picker.requires_ai>")
		end)
		with_picker({ programs = false }, function(by_id)
			assert_grayed(by_id.run_program, "<platform_reason.program_runner_unavailable>")
		end)
	end)

	helpers.it("grays the window switch with the owner's reason and its tool", function()
		with_picker({ switch = { false, "why", "xprop" }, texts = { why = "no {1}" } }, function(by_id)
			assert_grayed(by_id.alt_tab_monitor, "no xprop")
		end)
		with_picker({ switch = { false, "why" }, texts = { why = "no {1}" } }, function(by_id)
			assert_grayed(by_id.alt_tab_monitor, "no {1}")
		end)
	end)
end)

helpers.describe("gestures: what the picker and the labels list", function()
	helpers.it("lays headings, actions and modifier groups out without the none row", function()
		local texts = { ["sg_actions.sg_order.header.grp_input"] = "##Input",
			["sg_actions.sg_order.header.modifier_chord_group"] = "Keys with {1}" }
		local stubs = machine({ texts = texts })
		Fixture.with_manager({ stubs = stubs }, function(manager)
			local items = manager.get_picker_items()
			helpers.assert_eq(items[1], { type = "heading", level = 1, text = "Input" })
			local chord_heading, ids = nil, {}
			for index, item in ipairs(items) do
				if item.type == "action" then ids[#ids + 1] = item.id end
				if not chord_heading and item.type == "heading" and item.text:find("^Keys with ") then
					chord_heading = index
				end
			end
			helpers.assert_true(chord_heading ~= nil, "a modifier group heading names its modifiers")
			helpers.assert_eq(items[chord_heading].level, 2)
			helpers.assert_eq(items[chord_heading].text:find("{1}", 1, true), nil)
			helpers.assert_eq(items[chord_heading + 1].type, "action")
			local names = manager.get_action_names()
			helpers.assert_eq(names[1], "none")
			table.remove(names, 1)
			helpers.assert_eq(ids, names, "the picker lists every assignable action, in order")
			table.sort(names)
			helpers.assert_eq(manager.get_executable_action_names(), names)
		end)
	end)

	helpers.it("offers hotstrings only the available actions that take no value", function()
		local stubs = machine({ tools = { ["spd-say"] = false } })
		Fixture.with_manager({ stubs = stubs }, function(manager)
			local offered = {}
			for _, choice in ipairs(manager.get_hotstring_action_choices()) do
				offered[choice.value] = choice.label
			end
			helpers.assert_eq(offered.left_click, manager.get_action_label("left_click"))
			helpers.assert_nil(offered.open_url, "a value is needed")
			helpers.assert_nil(offered.speak_selection, "this machine cannot run it")
		end)
	end)

	helpers.it("labels slots, chords, actions, unknown ids and the empty binding", function()
		local stubs = machine()
		Fixture.with_manager({ stubs = stubs }, function(manager)
			helpers.assert_eq(manager.slot_label("tap_3"), "<gesture.slots.tap_3>")
			helpers.assert_eq(manager.get_action_label(nil), "∅")
			helpers.assert_eq(manager.get_action_label(""), "∅")
			helpers.assert_eq(manager.get_action_label("no_such_action"), "no_such_action")
			local label = manager.get_action_label("ctrl_enter")
			helpers.assert_true(label ~= "ctrl_enter" and label:find("<", 1, true) ~= nil, label)
		end)
	end)
end)

-- One id from each table the executor walks: a table left out of either
-- answer would hide or gray a whole family of actions.
local ONE_PER_FAMILY = { "ctrl_enter", "app_switcher", "open_changelog", "open_config", "open_logs_folder",
	"desktop_prev", "vol_up", "screen_capture_instant", "lock_screen", "run_command", "show_desktop",
	"take_note", "left_click" }

helpers.describe("gestures: what a binding accepts and the executor runs", function()
	helpers.it("accepts for a binding exactly what it lists", function()
		Fixture.with_manager({}, function(manager)
			for _, name in ipairs(manager.get_action_names()) do
				helpers.assert_eq(manager.is_assignable(name), true, name)
			end
			for _, name in ipairs(ONE_PER_FAMILY) do helpers.assert_eq(manager.is_runnable(name), true, name) end
			helpers.assert_eq(manager.is_assignable("none"), true)
			helpers.assert_eq(manager.is_runnable("none"), true)
			helpers.assert_eq(manager.is_assignable("no_such_action"), false)
			helpers.assert_eq(manager.is_assignable(nil), false)
			helpers.assert_eq(manager.is_runnable("no_such_action"), false)
		end)
	end)

	helpers.it("lists as runnable the ids it runs, the daemon's handlers once, sorted", function()
		Fixture.with_manager({}, function(manager)
			helpers.assert_eq(manager.is_runnable("paste_plain"), false, "the daemon owns it")
		end)
		Fixture.with_manager({ init = { action_handlers = { paste_plain = function() end,
			left_click = function() end } } }, function(manager)
			local ids = manager.runnable_action_ids()
			local seen, sorted = {}, {}
			for index, id in ipairs(ids) do
				helpers.assert_nil(seen[id], id .. " is listed once")
				seen[id], sorted[index] = true, id
				helpers.assert_eq(manager.is_runnable(id), true, id)
			end
			table.sort(sorted)
			helpers.assert_eq(ids, sorted)
			helpers.assert_eq(seen.none, true)
			helpers.assert_eq(seen.paste_plain, true)
			for _, name in ipairs(ONE_PER_FAMILY) do helpers.assert_eq(seen[name], true, name) end
		end)
	end)
end)
