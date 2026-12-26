--- tests/unit/hotstrings/ui/test_submenu_preview.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu Preview and Repeat Test (Linux driver)
--- DESCRIPTION:
--- The preview-bubble switches and the repeat key: what each shows, saves and
--- announces, and how a setting that cannot be saved is reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local Owners = require("tests.support.hotstrings.submenu_owners")

local find, at = World.find, World.at

local SAVE_FAILED = { "dialog.personal_info.save_failed_title", "common.error_title" }

--- Each preview switch: its row, its setting and the notice it announces.
local SWITCHES = {
	{ "menu.hotstrings.tooltip_magic", "star", "menu.hotstrings.notify_bubble_star" },
	{ "menu.hotstrings.tooltip_autocorrect", "autocorrect", "menu.hotstrings.notify_bubble_autocorrect" },
	{ "menu.hotstrings.tooltip_ai", "ai", "menu.hotstrings.notify_bubble_ai" },
	{ "menu.hotstrings.tooltip_colored", "colored", "menu.hotstrings.notify_bubble_colored" },
	{ "menu.hotstrings.tooltip_glyphs", "glyphs", "menu.hotstrings.notify_bubble_glyphs" },
	{ "menu.hotstrings.tooltip_announcements", "announce", "menu.hotstrings.notify_bubble_announcements" },
}

--- The parameters submenu.
local function params(world) return at(world.rows(), "menu.hotstrings.params").menu end

--- The preview submenu.
local function bubbles(world) return at(params(world), "menu.hotstrings.preview_bubbles").menu end

helpers.describe("preview bubble rows (linux)", function()
	helpers.it("shows the six switches between their rules, all usable", function()
		World.run(nil, function(world)
			local rows = bubbles(world)
			helpers.assert_nil(at(params(world), "menu.hotstrings.preview_bubbles").disabled)
			helpers.assert_eq(World.titles(rows), { SWITCHES[1][1], SWITCHES[2][1], SWITCHES[3][1], "-",
				SWITCHES[4][1], SWITCHES[5][1], "-", SWITCHES[6][1] })
			for _, case in ipairs(SWITCHES) do
				local row = at(rows, case[1])
				helpers.assert_eq(row.checked, false, case[2])
				helpers.assert_nil(row.disabled, case[2])
			end
		end)
	end)

	helpers.it("says why bubbles cannot follow the caret on Wayland", function()
		World.run(function(world) world.wayland = true end, function(world)
			helpers.assert_true(find(bubbles(world), "menu.hotstrings.tooltip_caret_wayland") ~= nil)
		end)
		World.run(function(world)
			world.wayland = true
			world.manifest = function(root)
				for _, row in ipairs(root.hotstrings_params_group) do
					if row.id == "preview_bubbles" then row.status_rows = nil end
				end
			end
		end, function(world)
			helpers.assert_eq(#bubbles(world), 8, "the switches stay without the status")
		end)
	end)
end)

helpers.describe("preview bubble switches (linux)", function()
	for _, case in ipairs(SWITCHES) do
		helpers.it("saves, announces and repaints the " .. case[2] .. " switch", function()
			World.run(nil, function(world)
				helpers.assert_eq(at(bubbles(world), case[1]).fn(), true)
				helpers.assert_eq(Owners.calls(world, "toggle_preview"), { { case[2] } })
				helpers.assert_eq(world.features, { { case[3], true } })
				helpers.assert_eq(world.changes, 1)
				helpers.assert_eq(at(bubbles(world), case[1]).checked, true)
				at(bubbles(world), case[1]).fn()
				helpers.assert_eq(world.features[2], { case[3], false })
			end)
			World.run(function(world) world.ctx.on_menu_changed = nil end, function(world)
				helpers.assert_eq(at(bubbles(world), case[1]).fn(), true)
			end)
		end)

		helpers.it("reports the " .. case[2] .. " switch it cannot save, once", function()
			for _, noticed in ipairs({ true, false }) do
				World.run(function(world)
					world.answers.toggle_preview = false
					world.noticed = noticed
				end, function(world)
					helpers.assert_eq(at(bubbles(world), case[1]).fn(), false)
					helpers.assert_eq(world.errors, noticed and {} or { SAVE_FAILED })
					helpers.assert_eq(World.logged(world, "error"), { "Preview setting could not be saved." })
					helpers.assert_eq(world.features, {})
					helpers.assert_eq(world.changes, 0)
				end)
			end
		end)
	end

	helpers.it("leaves out a switch that is not declared, keeping the others", function()
		World.run(function(world)
			world.manifest = function(root)
				root.preview_magic_control, root.preview_colored_control = {}, {}
				root.preview_glyphs_control, root.preview_announcements_control = {}, {}
			end
		end, function(world)
			helpers.assert_eq(World.titles(bubbles(world)), { SWITCHES[2][1], SWITCHES[3][1] })
		end)
	end)

	helpers.it("draws no preview menu without its frame or parent", function()
		for _, key in ipairs({ "hotstrings_preview_frame", "hotstrings_preview_parent" }) do
			World.run(function(world) world.manifest = function(root) root[key] = {} end end, function(world)
				helpers.assert_nil((find(params(world), "menu.hotstrings.preview_bubbles")), key)
				helpers.assert_true(find(params(world), "menu.hotstrings.repeat_key_toggle") ~= nil)
				local errors = World.logged(world, "error")
				helpers.assert_eq(#errors, 2, table.concat(errors, "\n"))
			end)
		end
	end)
end)

helpers.describe("repeat key row (linux)", function()
	local ROW = "menu.hotstrings.repeat_key_toggle"

	helpers.it("shows the saved state and saves a click", function()
		World.run(function(world) world.repeat_on = true end, function(world)
			local row = at(params(world), ROW)
			helpers.assert_eq(row.checked, true)
			helpers.assert_eq(row.fn(), true)
			helpers.assert_eq(#Owners.calls(world, "toggle_repeat"), 1)
			helpers.assert_eq(world.changes, 1)
			helpers.assert_eq(world.errors, {})
		end)
		World.run(function(world) world.ctx.on_menu_changed = nil end, function(world)
			local row = at(params(world), ROW)
			helpers.assert_eq(row.checked, false)
			helpers.assert_eq(row.fn(), true)
		end)
	end)

	helpers.it("reports a repeat setting it cannot save, once", function()
		for _, noticed in ipairs({ true, false }) do
			World.run(function(world)
				world.answers.toggle_repeat = false
				world.noticed = noticed
			end, function(world)
				helpers.assert_eq(at(params(world), ROW).fn(), false)
				helpers.assert_eq(world.errors, noticed and {} or { SAVE_FAILED })
				helpers.assert_eq(World.logged(world, "error"), { "Repeat setting could not be saved." })
				helpers.assert_eq(world.changes, 0)
			end)
		end
	end)
end)
