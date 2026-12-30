--- tests/unit/menu/linux_menu_mut/test_menu_command_mut.lua

--- ==============================================================================
--- MODULE: Menu Command Reader And Prompts (Linux)
--- DESCRIPTION:
--- The published-tree reader ownership, the menu_command value picker and the
--- ports the row runner hands to the shared menu item reference.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")
local Fixture = require("tests.support.menu.menu_command_mut_fixture")
local with_command = Fixture.with_command
local picker = Fixture.picker
local ROWS = Fixture.ROWS

helpers.describe("menu command: the published tree reader", function()
	helpers.it("answers nil until a reader is set, then what it reads (menu-mut)", function()
		with_command({}, function(Command, _, lines)
			rawset(_G, "_tree_source", nil)
			helpers.assert_eq(Command.tree(), nil)
			local tree = { "rows" }
			Command.set_tree_source(function() return tree end)
			helpers.assert_eq(rawget(_G, "_tree_source"), nil, "the reader is private")
			helpers.assert_true(rawequal(Command.tree(), tree))
			helpers.assert_eq(lines[1], "debug|menu.ui.command|Published-tree reader set.")
			Command.set_tree_source(function() return nil end)
			helpers.assert_eq(lines[2], "info|menu.ui.command|A new tray owner takes over the published-tree reader.")
			helpers.assert_eq(#lines, 2)
			helpers.assert_eq(Command.tree(), nil)
		end)
	end)

	helpers.it("refuses a reader that is not a function or is set twice (menu-mut)", function()
		with_command({}, function(Command)
			local ok, err = pcall(Command.set_tree_source, "tree")
			helpers.assert_eq(ok, false)
			local needs = "the menu command needs a published-tree reader"
			helpers.assert_eq(tostring(err):sub(-#needs), needs)
			local reader = function() return 1 end
			Command.set_tree_source(reader)
			local twice, why = pcall(function() Command.set_tree_source(reader) end)
			helpers.assert_eq(twice, false)
			local already = "menu/ui/menu_command: this reader is already set"
			helpers.assert_eq(tostring(why):sub(-#already), already)
			helpers.assert_true(tostring(why):find("test_menu_command_mut", 1, true) ~= nil, "blames the caller")
		end)
	end)

	helpers.it("lists rows from the given reader, else from the published one (menu-mut)", function()
		with_command({ rows = ROWS }, function(Command, seen)
			Command.set_tree_source(function() return "published" end)
			helpers.assert_true(rawequal(Command.rows(), ROWS))
			helpers.assert_eq(seen.picker.tree, "published")
			helpers.assert_true(rawequal(seen.picker.tag_of, seen.manifest.row_ref))
			helpers.assert_true(rawequal(seen.picker.resolve, seen.manifest.resolve_menu_ref))
			helpers.assert_eq(seen.flatten_of, "picker-nodes")
			Command.rows(function() return "given" end)
			helpers.assert_eq(seen.picker.tree, "given")
		end)
	end)
end)


helpers.describe("menu command: asking for a value", function()
	helpers.it("warns and asks nothing while the tray has no row (menu-mut)", function()
		with_command({ rows = {} }, function(Command, seen, lines)
			helpers.assert_eq(Command.ask("T", "P", nil, { pick = picker(seen, {}) }), nil)
			helpers.assert_eq(#seen.picks, 0)
			helpers.assert_eq(lines[1], "warn|menu.ui.command|No menu row to assign: the tray menu is not published.")
		end)
	end)

	helpers.it("lists rows by label and returns a command row as is (menu-mut)", function()
		with_command({ rows = ROWS }, function(Command, seen)
			local value = Command.ask("Title", "Prompt", "top/dark:off", {
				pick = picker(seen, { "top/open" }), tree = function() return "given" end,
			})
			helpers.assert_eq(value, "top/open")
			helpers.assert_eq(seen.picker.tree, "given")
			helpers.assert_eq(#seen.picks, 1)
			local first = seen.picks[1]
			helpers.assert_eq(first.title, "Title")
			helpers.assert_eq(first.text, "Prompt")
			helpers.assert_eq(first.current, "top/dark", "the stored mode is stripped")
			helpers.assert_eq(#first.choices, 2)
			helpers.assert_eq(first.choices[1].value .. "|" .. first.choices[1].label, "top/open|Open")
			helpers.assert_eq(first.choices[2].value .. "|" .. first.choices[2].label, "top/dark|Look › Dark")
		end)
	end)

	helpers.it("preselects nothing without a prior string and cancels with it (menu-mut)", function()
		with_command({ rows = ROWS }, function(Command, seen)
			helpers.assert_eq(Command.ask("T", "P", 12, { pick = picker(seen, {}) }), nil)
			helpers.assert_eq(seen.picks[1].current, nil)
			helpers.assert_eq(#seen.picks, 1)
		end)
	end)

	helpers.it("asks on, off or toggle for a switch row, preselecting the stored mode (menu-mut)", function()
		with_command({ rows = ROWS, template = "Set {1} to?" }, function(Command, seen)
			local value = Command.ask("Title", "Prompt", "top/dark:off", { pick = picker(seen, { "top/dark", "on" }) })
			helpers.assert_eq(value, "top/dark:on")
			local second = seen.picks[2]
			helpers.assert_eq(second.title, "Title")
			helpers.assert_eq(second.text, "Set Look › Dark to?")
			helpers.assert_eq(second.current, "off")
			local listed = {}
			for i, mode in ipairs(second.choices) do listed[i] = mode.value .. "=" .. mode.label end
			helpers.assert_eq(table.concat(listed, ","), "on=[menu_command.mode.on],off=[menu_command.mode.off],"
				.. "toggle=[menu_command.mode.toggle]")
		end)
	end)

	helpers.it("preselects toggle and keeps a template without a slot (menu-mut)", function()
		with_command({ rows = ROWS, template = "Which state?" }, function(Command, seen)
			helpers.assert_eq(Command.ask("T", "P", "top/dark", { pick = picker(seen, { "top/dark" }) }), nil)
			helpers.assert_eq(seen.picks[2].text, "Which state?")
			helpers.assert_eq(seen.picks[2].current, "toggle")
		end)
		with_command({ rows = ROWS }, function(Command, seen)
			Command.ask("T", "P", nil, { pick = picker(seen, { "top/dark" }) })
			helpers.assert_eq(seen.picks[2].current, "toggle")
		end)
	end)

	helpers.it("fills a slot that opens the template (menu-mut)", function()
		with_command({ rows = ROWS, template = "{1}?" }, function(Command, seen)
			Command.ask("T", "P", nil, { pick = picker(seen, { "top/dark" }) })
			helpers.assert_eq(seen.picks[2].text, "Look › Dark?")
		end)
	end)
end)


helpers.describe("menu command: asking for a value", function()
	helpers.it("uses the native choice prompt without injected ports (menu-mut)", function()
		with_command({ rows = ROWS }, function(Command, seen)
			local asked
			doubles.with_modules({ ["core.ui.ui.choice_prompt"] = { pick = function(title) asked = title end } }, function()
				Command.set_tree_source(function() return "published" end)
				helpers.assert_eq(Command.ask("Native", "P", nil), nil)
			end)
			helpers.assert_eq(asked, "Native")
			helpers.assert_eq(seen.picker.tree, "published")
		end)
	end)
end)


helpers.describe("menu command: running a reference", function()
	helpers.it("hands the shared runner the tray's own resolution and notices (menu-mut)", function()
		with_command({ notice_result = true }, function(Command, seen, lines)
			helpers.assert_eq(Command.run("top/open"), "executed")
			local ports = seen.executed.ports
			helpers.assert_eq(seen.executed.reference, "top/open")
			helpers.assert_true(rawequal(ports.resolve, seen.manifest.resolve_menu_ref))
			helpers.assert_true(rawequal(ports.tag_of, seen.manifest.row_ref))
			helpers.assert_true(rawequal(ports.tree, Command.tree))
			helpers.assert_eq(ports.translate("x.y"), "[x.y]")
			helpers.assert_eq(ports.log, "menu.ui.command")
			helpers.assert_eq(type(ports.logger.start), "function")
			ports.notify("refused here")
			helpers.assert_eq(seen.sent[1][1], "refused here")
			helpers.assert_eq(seen.sent[1][2].level, "warning")
			helpers.assert_eq(#lines, 0)
		end)
	end)

	helpers.it("warns when the refusal notice is not shown (menu-mut)", function()
		with_command({ notice_result = "shown" }, function(Command, seen, lines)
			Command.run("top/open")
			seen.executed.ports.notify("x")
			helpers.assert_eq(lines[1], "warn|menu.ui.command|A menu command notice could not be shown.")
		end)
	end)
end)
