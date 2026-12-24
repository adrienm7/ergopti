--- tests/support/menu/menu_command_mut_fixture.lua

--- ==============================================================================
--- MODULE: Menu Command Reader And Prompts (Linux) Fixtures
--- DESCRIPTION:
--- Doubles shared by the menu command mutation tests.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")

--- Loads menu.ui.command over recording doubles and runs the body.
--- @param world table Fields: rows (flattened), template, notice_result.
--- @param body function (Command, seen, lines)
local function with_command(world, body)
	local logger, lines = doubles.logger()
	local seen = { picks = {}, flattened = 0, sent = {} }
	local manifest = { row_ref = function() end, resolve_menu_ref = function() end }
	seen.manifest = manifest
	doubles.with_modules({
		["core.logger.engine.shim"] = logger,
		["menu.engine.manifest_menu"] = manifest,
		["menu.engine.item_ref"] = {
			SWITCH_TYPES = { check = true, toggle = true, feature = true },
			picker_tree = function(tree, tag_of, resolve)
				seen.picker = { tree = tree, tag_of = tag_of, resolve = resolve }
				return "picker-nodes"
			end,
			flatten = function(nodes)
				seen.flatten_of = nodes
				return world.rows or {}
			end,
			execute = function(reference, ports)
				seen.executed = { reference = reference, ports = ports }
				return "executed"
			end,
		},
		["core.i18n.engine.i18n"] = { get = function(key)
			if key == "dialog.gestures.param_menu_mode" then return world.template or "Set {1} to?" end
			return "[" .. key .. "]"
		end },
		["platform.system.notifier"] = { send = function(text, opts)
			seen.sent[#seen.sent + 1] = { text, opts }
			return world.notice_result
		end },
		["core.ui.ui.choice_prompt"] = { pick = function() error("the injected picker must be used when given", 0) end },
	}, function()
		body(helpers.fresh_module("menu.ui.command"), seen, lines)
	end)
end

--- A picker answering each call from a list, recording its arguments.
--- @param seen table
--- @param answers table
--- @return function
local function picker(seen, answers)
	return function(title, text, choices, current)
		seen.picks[#seen.picks + 1] = { title = title, text = text, choices = choices, current = current }
		return answers[#seen.picks]
	end
end

local ROWS = {
	{ value = "top/open", label = "Open", type = "command" },
	{ value = "top/dark", label = "Look › Dark", type = "check" },
}

local M = {}
M.with_command = with_command
M.picker = picker
M.ROWS = ROWS

return M
