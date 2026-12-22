--- tests/unit/menu/ui/shortcuts/test_keep_awake_independent.lua

--- ==============================================================================
--- MODULE: « Anti-veille » Stays Live While Shortcuts Is Off (macOS)
--- DESCRIPTION:
--- The anti-sleep submenu moved from Configuration to the « Actions et
--- automatisations » section of Shortcuts on 2026-12-20. Its mode does not
--- depend on the Shortcuts switch, so its manifest row declares
--- independent_of_category: the category-off rule greys every other row of the
--- menu and leaves this one live, as it was in Configuration.
---
--- ROOT CAUSE ENCODED:
--- After the move, switching Shortcuts off greyed « Anti-veille » and dropped
--- its submenu.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Renders the real Shortcuts submenu with its switch on or off.
--- @param enabled boolean What the Shortcuts switch reads.
--- @return table rows
local function render_shortcuts_submenu(enabled)
	local shortcuts = helpers.load_with_stubs("shortcuts.ui.menu.shortcuts")
	local ManifestMenu = require("menu.engine.manifest_menu")
	local item = shortcuts.build({
		state            = { shortcuts = enabled },
		save_prefs       = function() return true end,
		updateMenu       = function() end,
		applyTriggerChar = function(text) return text end,
		-- The tray builder hands the keep-awake module's rows in.
		keep_awake_rows  = function() return { { title = "keep_awake_row", fn = function() end } } end,
		shortcuts        = {
			list_shortcuts        = function() return {} end,
			is_enabled            = function() return enabled end,
			set_wrap_pairs_getter = function() end,
		},
	})
	local row = ManifestMenu.render_rows({ item }, "top_level")[1]
	helpers.assert_true(type(row) == "table" and type(row.menu) == "table", "Shortcuts must render a submenu")
	return row.menu
end

--- The rendered row whose title starts with the given text.
--- @param rows table
--- @param text string
--- @return table|nil
local function row_starting(rows, text)
	for _, entry in ipairs(rows) do
		if type(entry.title) == "string" and entry.title:sub(1, #text) == text then return entry end
	end
	return nil
end

helpers.describe("Shortcuts: « Anti-veille » ignores the Shortcuts switch (menu-category-independent)", function()
	helpers.it("keeps « Anti-veille » live and opening while Shortcuts is off", function()
		local rows = render_shortcuts_submenu(false)
		local keep_awake = row_starting(rows, "☕ Keep awake")
		helpers.assert_true(keep_awake ~= nil, "« Anti-veille » is drawn")
		-- Its title counts its presets (maintainer, 2026-12-21) and nothing else.
		helpers.assert_true(keep_awake.title:match("^☕ Keep awake %([%d ]+%)$") ~= nil,
			"no off reason is appended: " .. keep_awake.title)
		helpers.assert_true(keep_awake.disabled ~= true, "« Anti-veille » is not greyed")
		helpers.assert_true(type(keep_awake.menu) == "table" and #keep_awake.menu > 0, "it still opens")
		local workflows = row_starting(rows, "menu.shortcuts.user_workflows")
		helpers.assert_true(workflows ~= nil and workflows.disabled == true,
			"the workflows row still follows the Shortcuts switch")
	end)

	helpers.it("draws the same « Anti-veille » row while Shortcuts is on", function()
		local keep_awake = row_starting(render_shortcuts_submenu(true), "☕ Keep awake")
		helpers.assert_true(keep_awake ~= nil and keep_awake.disabled ~= true and type(keep_awake.menu) == "table",
			"« Anti-veille » is live with Shortcuts on")
	end)
end)
