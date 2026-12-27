--- tests/unit/menu/shortcuts/test_key_combination_ports.lua

--- ==============================================================================
--- MODULE: Key-Combination Ports Of The Shortcuts Submenu — Unit Tests (Linux)
--- DESCRIPTION:
--- What the shortcuts submenu lends the key-combination rows: key names, the
--- delay question, the hold picker and the parameter of a picked action, asked
--- without blocking the daemon.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.menu.shortcuts.shortcuts_menu_world")
local T = World.T


local PICKER = "shortcuts.ui.action_picker.bridge"

--- An action registry holding a prior value.
local function gestures(prior)
	return { get_action_parameter = function(binding, action) return prior or (binding .. "/" .. action) end }
end

helpers.describe("key-combination ports (Linux)", function()
	helpers.it("hand the rows the daemon's context, the renderer and the names they draw", function()
		World.open(nil, function(w)
			helpers.assert_eq(w.pair_ctx, w.ctx)
			local ui = w.pair_ui
			helpers.assert_eq(ui.manifest, w.modules["menu.engine.manifest_menu"])
			helpers.assert_eq(ui.get("a.key"), T("a.key"))
			helpers.assert_eq(ui.key_label({ key = "tab" }),
				require("platform.input.keycodes.key_names").label("tab", "linux", World.T))
			helpers.assert_eq(ui.action_label("copy", w.modules["gestures.engine.manager"]), "Action copy")
			helpers.assert_eq(ui.open_picker, w.modules["menu.ui.builder.dialogs"].open_action_picker)
			helpers.assert_eq(ui.error, w.modules["menu.ui.builder.dialogs"].show_error)
			helpers.assert_eq(w.titles(w.find(T("menu.shortcuts.key_combinations") .. " (7)").menu), "Pairs")
		end)
	end)

	helpers.it("ask the simultaneous delay with the current value and hand the answer over", function()
		World.open(nil, function(w)
			local answered
			helpers.assert_eq(w.pair_ui.prompt_delay(40, 50, function(text) answered = text end), true)
			local asked = w.asked[1]
			helpers.assert_eq({ asked.title, asked.prompt, asked.initial, asked.hidden }, {
				T("menu.tapholds.simultaneous_dialog_title"), "plain(" .. T("menu.tapholds.simultaneous_dialog_prompt") .. ")",
				"40", false })
			asked.answer("60")
			helpers.assert_eq(answered, "60")
			w.prompt_opens = false
			helpers.assert_eq(w.pair_ui.prompt_delay(40, 50, function() end), false)
		end)
	end)

	helpers.it("open the hold picker titled by its pair and confirm the pick", function()
		local opened
		local picker = { open = function(options, confirm) opened = { options = options, confirm = confirm }; return true end }
		World.open({ modules = { [PICKER] = picker } }, function(w)
			local items = { { id = "none" } }
			helpers.assert_eq(w.pair_ui.open_hold_picker("Tab + A", "ctrl", items, function(picked) return "took " .. picked end), true)
			helpers.assert_eq(opened.options, { presentation_id = "key_combination_hold_action", presentation_suffix = "Tab + A",
				current = "ctrl", items = items })
			helpers.assert_eq(opened.confirm("shift"), "took shift")
			picker.open = function() return nil end
			helpers.assert_eq(w.pair_ui.open_hold_picker("Tab + A", "ctrl", items, function() end), false)
		end)
	end)

	helpers.it("refuse a hold pick when the picker is unavailable", function()
		for _, picker in ipairs({ World.BROKEN, {} }) do
			World.open({ modules = { [PICKER] = picker } }, function(w)
				helpers.assert_eq(w.pair_ui.open_hold_picker("Tab + A", "ctrl", {}, function() end), false)
				helpers.assert_contains(w.logged("error"), "Action picker is unavailable for the hold of 'Tab + A'.")
			end)
		end
	end)
end)

helpers.describe("the parameter of a pair's action (Linux)", function()
	helpers.it("comes from the context's own prompt when there is one", function()
		World.open(nil, function(w)
			local context = { prompt_action_parameter = function(...) return table.concat({ ... }, ",") end }
			local result = w.pair_ui.parameter(context, gestures(), "pair__a", "open_url", "url", function(value) return "got " .. value end)
			helpers.assert_eq(result, "got pair__a,open_url,url,pair__a/open_url")
		end)
	end)

	helpers.it("is canceled for a program, which only the picker can choose", function()
		World.open(nil, function(w)
			local received = "untouched"
			local result = w.pair_ui.parameter({}, gestures(), "b", "run", "program", function(value) received = value; return "refused" end)
			helpers.assert_eq({ received, result }, { nil, "refused" })
			helpers.assert_nil(received)
			helpers.assert_nil(w.sequence, "no prompt sequence starts")
		end)
	end)

	helpers.it("is collected from its prior value and reports the outcome of an immediate answer", function()
		local asked
		local editor = { collect = function(_, action, spec, prior) asked = { action, spec, prior }; return "typed" end }
		World.open({ modules = { ["shortcuts.ui.user_action_editor"] = editor } }, function(w)
			for _, outcome in ipairs({ "stored", false }) do
				local result = w.pair_ui.parameter({}, gestures("old"), "b", "open_url", "url", function(value)
					helpers.assert_eq(value, "typed")
					return outcome
				end)
				helpers.assert_eq(result, outcome)
			end
			helpers.assert_eq(asked, { "open_url", "url", "old" })
		end)
	end)

	helpers.it("reports that it waits while the dialog is open, then hands the value over", function()
		local editor = { collect = function() return coroutine.yield() end }
		World.open({ modules = { ["shortcuts.ui.user_action_editor"] = editor } }, function(w)
			local received
			local function store(value) received = value; return false end
			helpers.assert_eq(w.pair_ui.parameter({}, gestures(), "b", "open_url", "url", store), true)
			helpers.assert_nil(received)
			local _, outcome = coroutine.resume(w.sequence, "typed later")
			helpers.assert_eq({ received, outcome }, { "typed later", false })
			w.sequence_raises = true
			helpers.assert_eq(w.pair_ui.parameter({}, gestures(), "b", "open_url", "url", store), false, "a sequence that raised")
		end)
	end)
end)
