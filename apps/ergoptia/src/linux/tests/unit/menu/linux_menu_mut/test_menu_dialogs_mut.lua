--- tests/unit/menu/linux_menu_mut/test_menu_dialogs_mut.lua

--- ==============================================================================
--- MODULE: Menu Dialog Commands And Parameterized Bindings (Linux)
--- DESCRIPTION:
--- The exact dialog command lines, how each exit reads, the collection of an
--- action parameter by kind and the action picker and slot rows.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")
local Fixture = require("tests.support.menu.menu_dialogs_mut_fixture")
local ABSENT = Fixture.ABSENT
local LOG = Fixture.LOG
local with_dialogs = Fixture.with_dialogs
local gestures = Fixture.gestures
local with_assign = Fixture.with_assign
local assign = Fixture.assign
local with_picker = Fixture.with_picker

helpers.describe("menu dialogs: text helpers", function()
	helpers.it("fills one placeholder literally, or appends the value (menu-mut)", function()
		with_dialogs({}, function(Dialogs)
			helpers.assert_eq(Dialogs._fill("Get {tag} now {tag}", "{tag}", "v%1"), "Get v%1 now {tag}")
			helpers.assert_eq(Dialogs._fill("{tag}", "{tag}", 5), "5")
			helpers.assert_eq(Dialogs._fill("No slot", "{tag}", 7), "No slot 7")
			helpers.assert_eq(Dialogs._fill("a (x) b", "(x)", "v"), "a v b", "the placeholder is literal text")
			helpers.assert_eq(Dialogs.shell_quote("it's"), "'it'\\''s'")
			helpers.assert_eq(Dialogs.shell_quote(nil), "''")
			helpers.assert_eq(Dialogs.plain_markup("<a>"), "m(<a>)")
		end)
	end)

	helpers.it("reads an exit status of either interpreter (menu-mut)", function()
		with_dialogs({}, function(Dialogs)
			helpers.assert_eq(Dialogs.succeeded(true), true)
			helpers.assert_eq(Dialogs.succeeded(0), true)
			for _, status in ipairs({ false, 1, 256, "0", "true" }) do
				helpers.assert_eq(Dialogs.succeeded(status), false, tostring(status))
			end
			helpers.assert_eq(Dialogs.succeeded(nil), false)
		end)
	end)

	helpers.it("asks for a line without blocking, as a visible field (menu-mut)", function()
		with_dialogs({}, function(Dialogs, world)
			local answer = function() end
			helpers.assert_eq(Dialogs.prompt_text_async("T", "P", "I", answer), "opened")
			helpers.assert_eq(world.ask_async.n, 6)
			helpers.assert_eq(table.concat(world.ask_async, "|", 1, 3), "T|P|I")
			helpers.assert_eq(world.ask_async[4], false)
			helpers.assert_eq(world.ask_async[5], nil)
			helpers.assert_true(rawequal(world.ask_async[6], answer))
		end)
	end)
end)


helpers.describe("menu dialogs: messages and questions", function()
	helpers.it("shows an error with its title, under the released keyboard (menu-mut)", function()
		with_dialogs({ status = { 0 }, texts = { ["common.error_title"] = "Erreur" } }, function(Dialogs, world, lines)
			Dialogs.show_error("It's <bad>", "Title")
			Dialogs.show_error("plain")
			helpers.assert_eq(world.commands[1], "HOST --error --title='W Title' --text='It'\\''s <bad>' 2>/dev/null")
			helpers.assert_eq(world.commands[2], "HOST --error --title='W Erreur' --text='plain' 2>/dev/null")
			helpers.assert_eq(world.modals, 2)
			helpers.assert_eq(world.executed_in_modal, true)
			helpers.assert_eq(#lines, 0)
		end)
	end)

	helpers.it("logs a refusal nobody could be shown (menu-mut)", function()
		with_dialogs({ status = { 256 } }, function(Dialogs, _, lines)
			Dialogs.show_error("secret text", "T", "safe diagnostic")
			Dialogs.show_error("message", "T")
			helpers.assert_eq(lines[1], "error|" .. LOG .. "|safe diagnostic")
			helpers.assert_eq(lines[2], "error|" .. LOG .. "|message")
		end)
	end)

	helpers.it("shows information and records it when no dialog opened (menu-mut)", function()
		with_dialogs({ status = { true } }, function(Dialogs, world, lines)
			Dialogs.show_info("Title", "Done")
			helpers.assert_eq(world.commands[1], "HOST --info --title='W Title' --text='Done' 2>/dev/null")
			helpers.assert_eq(#lines, 0)
			world.status = { nil, "exit", 69 }
			Dialogs.show_info("Title", "Done", "fallback")
			Dialogs.show_info("Title", "Done")
			helpers.assert_eq(world.modals, 3)
			helpers.assert_eq(lines[1], "info|" .. LOG .. "|fallback")
			helpers.assert_eq(lines[2], "info|" .. LOG .. "|Done")
		end)
	end)

	helpers.it("answers yes, no or nobody from the dialog's exit (menu-mut)", function()
		with_dialogs({ status = { 0 } }, function(Dialogs, world, lines)
			helpers.assert_eq(Dialogs.ask_yes_no("T", "Q?", "Yes", "No"), true)
			helpers.assert_eq(world.commands[1], "HOST --question --title='W T' --text='Q?' --ok-label='Yes'"
				.. " --cancel-label='No' 2>/dev/null")
			helpers.assert_eq(Dialogs.ask_yes_no("T", "Q?", "Yes", "No", true), true)
			helpers.assert_eq(world.commands[2], "HOST --question --title='W T' --text='Q?' --ok-label='Yes'"
				.. " --cancel-label='No' --default-cancel 2>/dev/null")
			world.status, world.exit_code = { nil, "exit", 1 }, 1
			helpers.assert_eq(Dialogs.ask_yes_no("T", "Q?", "Yes", "No"), false)
			helpers.assert_eq(world.exit_args[2], "exit")
			helpers.assert_eq(world.exit_args[3], 1)
			helpers.assert_eq(#lines, 0)
			world.status, world.exit_code = { nil, "exit", 69 }, 69
			helpers.assert_eq(Dialogs.ask_yes_no("T", "Q?", "Yes", "No"), nil)
			helpers.assert_eq(lines[1], "error|" .. LOG .. "|No dialog could ask 'T' (status 69).")
			world.status, world.exit_code = { 512 }, nil
			helpers.assert_eq(Dialogs.ask_yes_no("T", "Q?", "Yes", "No"), nil)
			helpers.assert_eq(lines[2], "error|" .. LOG .. "|No dialog could ask 'T' (status 512).")
		end)
	end)
end)


helpers.describe("menu dialogs: messages and questions", function()
	helpers.it("tells the three answers of a choice apart (menu-mut)", function()
		with_dialogs({ exec = { true } }, function(Dialogs, world, lines)
			helpers.assert_eq(Dialogs.ask_choice("T", "Q", "Ok", "More", "Stop"), "ok")
			helpers.assert_eq(world.commands[1], "HOST --question --title='W T' --text='Q' --ok-label='Ok'"
				.. " --extra-button='More' --cancel-label='Stop' 2>/dev/null")
			helpers.assert_eq(world.modals, 1)
			world.exec = { false, "More\r\n", "msg", "nonzero", 1 }
			helpers.assert_eq(Dialogs.ask_choice("T", "Q", "Ok", "More", "Stop"), "extra")
			world.exec = { false, "", "msg", "nonzero", 1 }
			helpers.assert_eq(Dialogs.ask_choice("T", "Q", "Ok", "More", "Stop"), "cancel")
			world.exec = { false, nil, "msg", "nonzero", 1 }
			helpers.assert_eq(Dialogs.ask_choice("T", "Q", "Ok", "More", "Stop"), "cancel")
			for _, label in ipairs({ "~", "nil", "mutated" }) do
				world.exec = { false, nil, "msg", "nonzero", 1 }
				helpers.assert_eq(Dialogs.ask_choice("T", "Q", "Ok", label, "Stop"), "cancel", "no output is no label")
			end
			helpers.assert_eq(#lines, 0)
			world.exec = { false, "More", "no display", "nonzero", 69 }
			helpers.assert_eq(Dialogs.ask_choice("T", "Q", "Ok", "More", "Stop"), nil)
			world.exec = { false, "More", nil, "spawn", 1 }
			helpers.assert_eq(Dialogs.ask_choice("T", "Q", "Ok", "More", "Stop"), nil)
			helpers.assert_eq(lines[1], "error|" .. LOG .. "|No dialog could ask 'T' (no display).")
			helpers.assert_eq(lines[2], "error|" .. LOG .. "|No dialog could ask 'T' (1).")
		end)
	end)

	helpers.it("refuses a three way question without its extra label (menu-mut)", function()
		with_dialogs({ exec = { true } }, function(Dialogs, world)
			for _, label in ipairs({ "", 3 }) do
				local ok, err = pcall(Dialogs.ask_choice, "T", "Q", "Ok", label, "Stop")
				helpers.assert_eq(ok, false)
				local needs = "a three-way question needs its extra label"
				helpers.assert_eq(tostring(err):sub(-#needs), needs)
			end
			helpers.assert_eq(#world.commands, 0)
		end)
	end)
end)


helpers.describe("menu dialogs: actions without a typed parameter", function()
	helpers.it("assigns directly and reports only an exact true (menu-mut)", function()
		with_assign({}, function(Dialogs)
			local catalogue = gestures(nil)
			local result, assigned = assign(Dialogs, catalogue, nil, { assign_result = true })
			helpers.assert_eq(result, true)
			helpers.assert_eq(assigned, 1)
			helpers.assert_eq(assign(Dialogs, catalogue, nil, { assign_result = "yes" }), false)
			catalogue.api.get_action_parameter_spec = nil
			helpers.assert_eq(assign(Dialogs, catalogue, nil, { assign_result = true }), true)
		end)
	end)

	helpers.it("refuses while a program binding compensation is pending (menu-mut)", function()
		with_assign({ pending = true }, function(Dialogs, _, lines)
			local result, assigned = assign(Dialogs, gestures(nil), nil, { assign_result = true })
			helpers.assert_eq(result, false)
			helpers.assert_eq(assigned, 0)
			helpers.assert_eq(lines[1],
				"error|" .. LOG .. "|Binding edit refused while private user program compensation remains pending.")
			local program = gestures("program")
			result = assign(Dialogs, program, {}, { picked = "p" })
			helpers.assert_eq(result, true, "the program editor itself may run its compensation")
		end)
	end)
end)


helpers.describe("menu dialogs: validating and publishing a parameter", function()
	helpers.it("publishes a picked value through the transaction (menu-mut)", function()
		with_assign({}, function(Dialogs, world)
			local catalogue = gestures("url")
			local result, assigned = assign(Dialogs, catalogue, { is_paused = "paused" }, { picked = "v" })
			helpers.assert_eq(result, true)
			helpers.assert_eq(assigned, 0)
			local call = world.applied[1]
			helpers.assert_eq(call.n, 4)
			helpers.assert_eq(table.concat(call, "|", 1, 4), "swipe|v|paused|act")
			helpers.assert_eq(catalogue.validated[1], "act=v")
			world.apply_result = false
			helpers.assert_eq(assign(Dialogs, catalogue, {}, { picked = "v" }), false)
		end)
	end)

	helpers.it("refuses an invalid value with its error dialog (menu-mut)", function()
		with_assign({ status = { 0 } }, function(Dialogs, world, lines)
			helpers.assert_eq(assign(Dialogs, gestures("url"), {}, { picked = "bad" }), false)
			helpers.assert_eq(#world.applied, 0)
			helpers.assert_eq(lines[1], "warn|" .. LOG .. "|Invalid parameter for binding 'swipe' action 'act'.")
			helpers.assert_eq(world.commands[1],
				"HOST --error --title='W common.error_title' --text='m(wrong act)' 2>/dev/null")
			local catalogue = gestures("url")
			catalogue.api.validate_action_parameter = nil
			helpers.assert_eq(assign(Dialogs, catalogue, {}, { picked = "v" }), false)
			helpers.assert_eq(#world.applied, 0)
		end)
	end)

	helpers.it("treats only an empty language as nothing chosen (menu-mut)", function()
		with_assign({ status = { 0 } }, function(Dialogs, world, lines)
			helpers.assert_eq(assign(Dialogs, gestures("llm_language"), {}, { picked = "" }), false)
			helpers.assert_eq(#lines, 0)
			helpers.assert_eq(#world.applied, 0)
			helpers.assert_eq(assign(Dialogs, gestures("url"), {}, { picked = "" }), true)
			helpers.assert_eq(assign(Dialogs, gestures("llm_language"), {}, { picked = "fr" }), true)
		end)
	end)

	helpers.it("uses the context's prompt with the stored value (menu-mut)", function()
		with_assign({}, function(Dialogs, world)
			local asked
			local ctx = { prompt_action_parameter = function(...) asked = { n = select("#", ...), ... }; return "typed" end }
			helpers.assert_eq(assign(Dialogs, gestures("url"), ctx), true)
			helpers.assert_eq(asked.n, 4)
			helpers.assert_eq(table.concat(asked, "|", 1, 4), "swipe|act|url|swipe/act")
			helpers.assert_eq(world.applied[1][2], "typed")
			local catalogue = gestures("url")
			catalogue.api.get_action_parameter = nil
			assign(Dialogs, catalogue, ctx)
			helpers.assert_eq(asked[4], "")
			ctx.prompt_action_parameter = function() return nil end
			helpers.assert_eq(assign(Dialogs, catalogue, ctx), false)
			helpers.assert_eq(#world.applied, 2)
		end)
	end)
end)


helpers.describe("menu dialogs: collecting by parameter kind", function()
	helpers.it("types a plain parameter in the escaped prompt, titled by the action (menu-mut)", function()
		with_assign({ typed = "word", texts = { ["dialog.gestures.param_title"] = "For {1}" } }, function(Dialogs, world)
			helpers.assert_eq(assign(Dialogs, gestures("url")), true)
			helpers.assert_eq(table.concat(world.prompted[1], "|"), "For L:act|m(say act)|swipe/act")
			helpers.assert_eq(world.applied[1][2], "word")
			local catalogue = gestures("url")
			catalogue.api.get_action_label = nil
			assign(Dialogs, catalogue)
			helpers.assert_eq(world.prompted[2][1], "For act")
		end)
	end)

	helpers.it("picks an application and says when none was (menu-mut)", function()
		with_assign({ app = "editor.desktop" }, function(Dialogs, world, lines)
			helpers.assert_eq(assign(Dialogs, gestures("app")), true)
			helpers.assert_eq(world.chooser[1], package.loaded["core.process.adapters.shell_runner"])
			helpers.assert_eq(world.chooser[2], "say act")
			helpers.assert_eq(world.applied[1][2], "editor.desktop")
			helpers.assert_eq(#lines, 0)
			world.app, world.app_why = nil, "closed"
			helpers.assert_eq(assign(Dialogs, gestures("app")), false)
			helpers.assert_eq(lines[1], "info|" .. Fixture.EDITOR_LOG .. "|No application chosen for 'act': closed.")
		end)
	end)

	helpers.it("sends commands, vision models and menu rows to their own editors (menu-mut)", function()
		with_assign({ texts = { ["dialog.gestures.param_title"] = "For {1}" } }, function(Dialogs, world)
			helpers.assert_eq(assign(Dialogs, gestures("command")), true)
			helpers.assert_eq(world.editor.n, 4)
			helpers.assert_eq(table.concat(world.editor, "|", 1, 4), "command|For L:act|say act|swipe/act")
			helpers.assert_eq(world.applied[1][2], "edited")
			helpers.assert_eq(assign(Dialogs, gestures("llm_vision")), true)
			helpers.assert_eq(table.concat(world.vision, "|"), "For L:act|swipe/act")
			helpers.assert_eq(world.applied[2][2], "model-x")
			helpers.assert_eq(assign(Dialogs, gestures("menu_item")), true)
			helpers.assert_eq(table.concat(world.menu_ask, "|"), "For L:act|say act|swipe/act")
			helpers.assert_eq(world.applied[3][2], "top/open")
			helpers.assert_eq(#world.prompted, 0)
		end)
	end)

	helpers.it("reports the dialog opened, then the outcome when it answers (menu-mut)", function()
		with_assign({ suspend = true }, function(Dialogs, world)
			local done = {}
			local result = assign(Dialogs, gestures("url"), {}, nil, function(outcome) done[#done + 1] = outcome end)
			helpers.assert_eq(result, true)
			helpers.assert_eq(#done, 0)
			helpers.assert_eq(#world.applied, 0)
			helpers.assert_true(coroutine.resume(world.co, "later"))
			helpers.assert_eq(#done, 1)
			helpers.assert_eq(done[1], true)
			helpers.assert_eq(world.applied[1][2], "later")
			world.apply_result = false
			assign(Dialogs, gestures("url"), {}, nil, function(outcome) done[#done + 1] = outcome end)
			helpers.assert_true(coroutine.resume(world.co, "later"))
			helpers.assert_eq(done[2], false)
			assign(Dialogs, gestures("url"))
			helpers.assert_true(coroutine.resume(world.co, "x"), "no callback is needed")
		end)
	end)

	helpers.it("answers the immediate outcome without calling back, and a failed sequence (menu-mut)", function()
		with_assign({ typed = "now", apply_result = false }, function(Dialogs, world)
			local done = 0
			helpers.assert_eq(assign(Dialogs, gestures("url"), {}, nil, function() done = done + 1 end), false)
			helpers.assert_eq(done, 0)
			world.apply_result = true
			helpers.assert_eq(assign(Dialogs, gestures("url"), {}, nil, function() done = done + 1 end), true)
			helpers.assert_eq(done, 0)
			world.run_fails = true
			helpers.assert_eq(assign(Dialogs, gestures("url")), false)
		end)
	end)
end)


helpers.describe("menu dialogs: the action picker", function()
	helpers.it("opens the shared picker with the binding's editor fields (menu-mut)", function()
		with_picker({}, function(Dialogs, world)
			local confirmed
			helpers.assert_eq(Dialogs.open_action_picker("Slot", nil, "tap", function(option, picked)
				confirmed = { option, picked }
				return "committed"
			end), "picker-opened")
			local options = world.opened[1].options
			helpers.assert_eq(world.asked_config, "config.toml")
			helpers.assert_eq(options.title, "Slot")
			helpers.assert_eq(options.current, "none")
			helpers.assert_eq(options.items[1], "all")
			helpers.assert_true(rawequal(world.fields[1], options.items))
			helpers.assert_eq(world.fields[2], "tap")
			local fields = { options.send_vocabulary, options.parameter_strings, options.prompt_choices,
				options.vision_choices, options.language_choices, options.default_count, options.edit_current_label }
			helpers.assert_eq(table.concat(fields, ","), "sv,ps,pc,vc,lc,4,edit")
			helpers.assert_eq(world.opened[1].confirm("act", {}, "value"), "committed")
			helpers.assert_eq(world.asked_config, "config.toml")
			helpers.assert_eq(table.concat(confirmed, ","), "act,value")
			local selected = { "chosen" }
			Dialogs.open_action_picker("Slot", "copy", "tap", function() end, selected)
			helpers.assert_true(rawequal(world.opened[2].options.items, selected))
			helpers.assert_eq(world.opened[2].options.current, "copy")
		end)
	end)

	helpers.it("refuses a confirmation once the configuration folder changed (menu-mut)", function()
		with_picker({}, function(Dialogs, world, lines)
			local confirmed = 0
			Dialogs.open_action_picker("Slot", "x", "tap", function() confirmed = confirmed + 1; return true end)
			world.path = "/other/config.toml"
			helpers.assert_eq(world.opened[1].confirm("act", {}, nil), false)
			helpers.assert_eq(confirmed, 0)
			helpers.assert_eq(lines[1],
				"warn|" .. LOG .. "|Action picker confirmation refused after its configuration folder changed.")
		end)
	end)

	helpers.it("says when the picker or the catalogue is unavailable (menu-mut)", function()
		with_picker({ picker = { open = "no" } }, function(Dialogs, _, lines)
			helpers.assert_eq(Dialogs.open_action_picker("Slot", "x", "tap", function() end), false)
			helpers.assert_eq(lines[1], "error|" .. LOG .. "|Action picker is unavailable for 'Slot'.")
		end)
		for _, missing in ipairs({ "shortcuts.ui.action_picker.bridge", "gestures.engine.manager" }) do
			with_picker({}, function(Dialogs, world, lines)
				local preload = package.preload[missing]
				package.preload[missing] = function() error("unavailable") end
				local ok, result = pcall(function()
					return doubles.with_modules({ [missing] = ABSENT }, function()
						return Dialogs.open_action_picker("Slot", "x", "tap", function() end)
					end)
				end)
				package.preload[missing] = preload
				helpers.assert_true(ok, tostring(result))
				helpers.assert_eq(result, false, missing)
				helpers.assert_eq(#world.opened, 0)
				helpers.assert_eq(#lines, 1)
			end)
		end
	end)
end)
