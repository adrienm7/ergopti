--- tests/unit/shortcuts/manager/test_line_actions.lua

--- ==============================================================================
--- MODULE: Line, Word And Paste Actions (Linux shortcuts)
--- DESCRIPTION:
--- Each action presses its keys in order, stops at the first refusal, counts
--- itself once in the metrics, and does nothing without a text field or while
--- the configuration is held.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")

local ACTIONS = {
	{ method = "select_word", id = "select_word", record = "select_word", keys = { "ctrl+Right", "ctrl+shift+Left" } },
	{ method = "select_line", id = "select_line", record = "select_line", keys = { "Home", "shift+End" } },
	{ method = "delete_to_line_start", id = "cmd_backspace", record = "cmd_backspace",
		keys = { "shift+Home", "BackSpace" } },
	{ method = "delete_to_line_end", id = "delete_line_end", record = "delete_line_end",
		keys = { "shift+End", "Delete" } },
	{ method = "surround_line_with_parens", id = "surround_parens", record = "surround_parens",
		keys = { "Home", "type (", "End", "type )", "Home" } },
	{ method = "paste_plain", id = "paste_plain", record = "paste_plain", keys = { "type pasted" } },
}

--- Runs body over a manager whose configuration is held by a transaction.
local function held(body)
	Fixture.with_config(nil, function(path)
		Fixture.with({ init = { persist = true, config_path = path } }, function(world, manager)
			helpers.assert_true(manager.acquire_configuration({}))
			body(world, manager)
		end)
	end)
end

helpers.describe("shortcuts manager: line, word and paste actions", function()
	for _, action in ipairs(ACTIONS) do
		helpers.it(action.id .. " presses its keys in order and is counted", function()
			Fixture.with(nil, function(world, manager)
				helpers.assert_eq(manager[action.method](), true)
				helpers.assert_eq(world.combos, action.keys)
				helpers.assert_eq(world.records, { { app = "editor", key = action.record } })
			end)
		end)

		helpers.it(action.id .. " is the action of its catalogue id", function()
			Fixture.with(nil, function(world, manager)
				helpers.assert_eq(manager.action_handlers()[action.id](), true)
				helpers.assert_eq(world.combos, action.keys)
			end)
		end)

		for stop = 1, #action.keys do
			helpers.it(action.id .. " stops at a refusal of step " .. stop, function()
				Fixture.with(nil, function(world, manager)
					world.refuse_at = stop
					helpers.assert_eq(manager[action.method](), false)
					helpers.assert_eq(#world.combos, stop)
				end)
			end)
		end

		helpers.it(action.id .. " does nothing without a text field", function()
			Fixture.with(nil, function(world, manager)
				world.current = false
				helpers.assert_eq(manager[action.method](), false)
				helpers.assert_eq(world.combos, {})
				helpers.assert_eq(world.records, {})
				helpers.assert_true(world.logged("warn", "no retained text destination"))
			end)
		end)

		helpers.it(action.id .. " is silently refused while the configuration is held", function()
			held(function(world, manager)
				helpers.assert_eq(manager[action.method](), false)
				helpers.assert_eq(world.combos, {})
				helpers.assert_eq(world.records, {})
				helpers.assert_true(not world.logged("warn", "no retained text destination"))
			end)
		end)
	end
end)

helpers.describe("shortcuts manager: the retained field and plain paste", function()
	helpers.it("keys carry the retained field", function()
		Fixture.with(nil, function(world, manager)
			manager.select_line()
			helpers.assert_eq(world.combo_publication.current(), true)
		end)
	end)

	helpers.it("parentheses typed by the injector must be acknowledged", function()
		Fixture.with(nil, function(world, manager)
			world.inject_result = nil
			helpers.assert_eq(manager.surround_line_with_parens(), false)
			helpers.assert_eq(world.combos, { "Home", "type (" })
		end)
	end)

	helpers.it("plain paste types the clipboard as text and reports the answer", function()
		Fixture.with(nil, function(world, manager)
			helpers.assert_eq(manager.paste_plain(), true)
			helpers.assert_eq(world.injected[1].backspaces, 0)
			helpers.assert_eq(world.injected[1].flag, true)
			world.inject_result = { ok = false }
			helpers.assert_eq(manager.paste_plain(), false)
			world.inject_result = "sent"
			helpers.assert_eq(manager.paste_plain(), false)
		end)
	end)

	helpers.it("plain paste refuses an empty clipboard and says so", function()
		Fixture.with(nil, function(world, manager)
			world.clipboard = ""
			helpers.assert_eq(manager.paste_plain(), false)
			helpers.assert_eq(world.injected, {})
			helpers.assert_true(world.logged("warn", "clipboard is empty"))
		end)
	end)

	helpers.it("plain paste refuses an unreadable clipboard and names why", function()
		Fixture.with(nil, function(world, manager)
			world.read_ok, world.read_reason, world.clipboard = false, "no clipboard tool", "partial"
			helpers.assert_eq(manager.paste_plain(), false)
			helpers.assert_eq(world.injected, {})
			helpers.assert_true(world.logged("warn", "no clipboard tool"))
		end)
	end)
end)

helpers.describe("shortcuts manager: the application a shortcut is counted for", function()
	local unnamed = {
		["the window has no id"] = function() return nil end,
		["the id is empty"] = function() return "" end,
		["the id is not text"] = function() return 7 end,
		["the window query raises"] = function() error("no display") end,
	}
	for name, focused in pairs(unnamed) do
		helpers.it("is unknown when " .. name, function()
			Fixture.with(nil, function(world, manager)
				package.loaded["platform.focus.window_info"] = { focused_app_id = focused }
				manager.select_line()
				helpers.assert_eq(world.records, { { app = "unknown", key = "select_line" } })
			end)
		end)
	end

	helpers.it("is unknown without a window adapter", function()
		Fixture.with(nil, function(world, manager)
			package.loaded["platform.focus.window_info"] = {}
			manager.select_line()
			helpers.assert_eq(world.records[1].app, "unknown")
		end)
	end)

	helpers.it("runs the action when the metrics cannot record", function()
		Fixture.with(nil, function(world, manager)
			package.loaded["metrics.engine.keystats"] = {}
			helpers.assert_eq(manager.select_line(), true)
			package.loaded["metrics.engine.keystats"] = nil
			package.preload["metrics.engine.keystats"] = function() error("metrics missing") end
			helpers.assert_eq(manager.select_line(), true)
			helpers.assert_eq(world.records, {})
		end)
	end)
end)
