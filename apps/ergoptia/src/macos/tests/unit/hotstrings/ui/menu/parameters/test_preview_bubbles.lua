--- tests/unit/hotstrings/ui/menu/parameters/test_preview_bubbles.lua

--- ==============================================================================
--- MODULE: Preview Bubble Rows
--- DESCRIPTION:
--- The preview bubble switches: their ticks, what a click commits and announces,
--- and that nothing is announced when the commit is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local KEYS = "menu.hotstrings."

local BUBBLES = {
	{ caption = "tooltip_magic", state = "preview_star_enabled", notice = "notify_bubble_star" },
	{ caption = "tooltip_autocorrect", state = "preview_autocorrect_enabled", notice = "notify_bubble_autocorrect" },
	{ caption = "tooltip_ai", state = "preview_ai_enabled", notice = "notify_bubble_ai" },
	{ caption = "tooltip_colored", state = "preview_colored_tooltips", notice = "notify_bubble_colored" },
	{ caption = "tooltip_glyphs", state = "preview_category_glyphs", notice = "notify_bubble_glyphs" },
	{ caption = "tooltip_announcements", state = "preview_announcements", notice = "notify_bubble_announcements" },
}

local function row(ctx, caption)
	local Management = require("hotstrings.ui.menu.management")
	local bubbles = Rows.get(Management.build_management(ctx).menu, KEYS .. "preview_bubbles").menu
	for _, candidate in ipairs(bubbles) do
		if candidate.title == KEYS .. caption then return candidate end
	end
	error("no bubble row " .. caption)
end

-- The preview owner flips the state it saves, as the tray's own does.
local function committing(ctx, accepted)
	local committed = {}
	ctx.commit_preview = function(key)
		committed[#committed + 1] = key
		if accepted then ctx.state[key] = not ctx.state[key] end
		return accepted
	end
	return committed
end

helpers.describe("the preview bubble switches", function()
	helpers.it("tick the bubbles that are on", function()
		for _, case in ipairs(BUBBLES) do
			Desk.run(function(_, ctx)
				helpers.assert_eq(row(ctx, case.caption).checked, false, case.caption)
				ctx.state[case.state] = true
				helpers.assert_eq(row(ctx, case.caption).checked, true, case.caption)
			end)
		end
	end)

	helpers.it("commit their own setting, announce it and redraw", function()
		for _, case in ipairs(BUBBLES) do
			Desk.run(function(desk, ctx)
				local committed = committing(ctx, true)
				helpers.assert_eq(Rows.click(row(ctx, case.caption)), true, case.caption)
				helpers.assert_eq(committed, { case.state })
				helpers.assert_eq(desk.features, { { KEYS .. case.notice, true } })
				helpers.assert_eq(desk.redraws, 1, case.caption)
			end)
		end
	end)

	helpers.it("announce nothing when the change is refused or has no owner", function()
		for _, case in ipairs(BUBBLES) do
			Desk.run(function(desk, ctx)
				committing(ctx, false)
				helpers.assert_eq(Rows.click(row(ctx, case.caption)), false, case.caption)
				ctx.commit_preview = nil
				helpers.assert_eq(Rows.click(row(ctx, case.caption)), false, case.caption)
				helpers.assert_eq({ #desk.features, desk.redraws }, { 0, 0 }, case.caption)
			end)
		end
	end)

	helpers.it("group the bubbles under their separators", function()
		Desk.run(function(_, ctx)
			local Management = require("hotstrings.ui.menu.management")
			local bubbles = Rows.get(Management.build_management(ctx).menu, KEYS .. "preview_bubbles").menu
			helpers.assert_eq(Rows.titles(bubbles), { KEYS .. "tooltip_magic", KEYS .. "tooltip_autocorrect",
				KEYS .. "tooltip_ai", "-", KEYS .. "tooltip_colored", KEYS .. "tooltip_glyphs", "-",
				KEYS .. "tooltip_announcements" })
		end)
	end)
end)
