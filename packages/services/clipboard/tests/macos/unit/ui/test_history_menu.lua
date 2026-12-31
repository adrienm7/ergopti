--- tests/unit/clipboard/ui/test_history_menu.lua

--- ==============================================================================
--- MODULE: Clipboard History Menu (macOS)
--- DESCRIPTION:
--- The submenu through the real manifest renderer: every switch and limit applies
--- to the running history and is saved, a refused save changes nothing (above all,
--- it forgets nothing), and forgetting asks first.
--- ==============================================================================

local helpers = require("tests.helpers")
local i18n = require("core.i18n.engine.i18n")
local World = require("tests.unit.clipboard.history_world")

local function index_items(items, out)
	for _, item in ipairs(items or {}) do
		if type(item.title) == "string" then out[#out + 1] = item end
		if type(item.menu) == "table" then index_items(item.menu, out) end
	end
	return out
end

--- Renders the submenu over a history that holds "kept".
local function with_menu(run)
	local dialog = { asked = {} }
	World.with({ stubs = { ["core.ui.engine.dialog_util"] = { block_alert = function(...)
		dialog.asked[#dialog.asked + 1] = { ... }
		return dialog.answer
	end } } }, function(world)
		local Owner = require("clipboard.engine.history_owner")
		Owner.start(world.ports)
		world.see("kept")
		world.tick()
		world.dialog, world.saves, world.save_result = dialog, 0, true
		world.state = Owner.current_values()
		local function rows()
			return index_items(require("clipboard.ui.menu_history").build({
				state = world.state, state_getters = {},
				save_prefs = function() world.saves = world.saves + 1; return world.save_result end,
				updateMenu = function() end,
			}), {})
		end
		--- The row of a locale key, or whose title begins with its text.
		local function row(key)
			local label = i18n.get(key)
			for _, item in ipairs(rows()) do
				if item.title:sub(1, #label) == label then return item end
			end
			error("no row « " .. label .. " »")
		end
		run(world, row, Owner)
	end)
end

helpers.describe("the clipboard history menu on macOS", function()
	helpers.it("applies and saves a switch and a limit", function()
		with_menu(function(world, row, Owner)
			helpers.assert_eq(row("menu.clipboard_history.enable").checked, true)
			row("menu.clipboard_history.private_windows").fn()
			helpers.assert_eq(world.state.clipboard_private_windows, false)
			helpers.assert_eq(Owner.service().history.settings.private, false, "the running history follows")
			helpers.assert_eq(row("menu.clipboard_history.private_windows").checked ~= true, true)
			local other
			for _, choice in ipairs(row("menu.clipboard_history.days").menu) do
				if choice.fn and choice.checked ~= true then other = other or choice end
			end
			other.fn()
			helpers.assert_eq(Owner.service().history.settings.days, world.state.clipboard_days)
			helpers.assert_true(world.state.clipboard_days ~= Owner.DEFAULT_STATE.clipboard_days)
			helpers.assert_eq(world.saves, 2)
		end)
	end)

	helpers.it("forgets everything when turned off, and nothing when that is not saved", function()
		with_menu(function(world, row)
			world.save_result = false
			row("menu.clipboard_history.enable").fn()
			helpers.assert_eq(world.texts(), { "kept" })
			helpers.assert_eq(world.state.clipboard_history_enabled, true)
			world.save_result = true
			row("menu.clipboard_history.enable").fn()
			helpers.assert_eq(world.texts(), {})
			helpers.assert_eq(World.files_under(world.home), {})
		end)
	end)

	helpers.it("asks before it forgets", function()
		with_menu(function(world, row)
			world.dialog.answer = i18n.get("button.cancel")
			row("clipboard_history.action.forget").fn()
			helpers.assert_eq(world.texts(), { "kept" })
			helpers.assert_eq(world.dialog.asked[1][2], i18n.get("clipboard_history.forget_question"))
			world.dialog.answer = i18n.get("clipboard_history.action.forget")
			row("clipboard_history.action.forget").fn()
			helpers.assert_eq(world.texts(), {})
		end)
	end)

	helpers.it("says how much room the history takes, and has it redrawn once for many copies", function()
		with_menu(function(world, _, Owner)
			local function usage()
				for _, item in ipairs(index_items(require("clipboard.ui.menu_history").build({ state = world.state }), {})) do
					if item.title == i18n.format("menu.clipboard_history.usage", "1", "4", "0") then return item end
				end
			end
			helpers.assert_true(usage() ~= nil and usage().disabled == true)
			local redrawn = 0
			Owner.on_usage(function() redrawn = redrawn + 1 end)
			for index = 1, 5 do world.see("copy " .. index) end
			helpers.assert_eq(redrawn, 0)
			world.tick(61)
			helpers.assert_eq(redrawn, 1)
		end)
	end)
end)
