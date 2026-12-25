--- tests/unit/keyboard/tap_hold/test_capability_fix.lua

--- ==============================================================================
--- MODULE: The Way Out of a Greyed Linux Tap-Holds Submenu
--- DESCRIPTION:
--- While the keyboard capture cannot remap, the renderer greys the Tap-Holds
--- submenu; the tray's Reload stays as its one clickable row and asks the
--- daemon to reload. With the capture working, no Reload row is added.
---
--- ROOT CAUSE ENCODED: a greyed submenu with no way out left the user stuck.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The tray builder defines the i18n_safe global every menu module reads.
helpers.load_module("menu.ui.builder.builder")

local RELOAD = "menu.global.reload"

--- A tap-hold manager double with one switched-on feature and no keys.
--- @return table manager
local function manager()
	local noop = function() end
	return {
		is_enabled = function() return true end,
		file_enabled = function() return true end,
		feature_enabled = function() return true end,
		set_enabled = noop,
		keys = function() return {} end,
		hold_options = function() return require("tap_hold.engine.hold_options").build({}) end,
		tap_actions = function() return {} end,
		key_catalog = function()
			return require("tap_hold.engine.key_catalog").load(
				require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml"), "linux", require("core.fs.engine.file_head").read)
		end,
		global_seconds = function() return 0.2 end,
		one_shot_timeout_ms = function() return 1000 end,
		lone_tap_max_ms = function() return 1000 end,
	}
end

--- Builds the Tap-Holds submenu with the capture answering `available`.
--- @param available boolean
--- @param reloads table Counter of the reloads asked.
--- @return table rows The submenu rows.
local function build(available, reloads)
	local Capabilities = require("menu.engine.capabilities")
	Capabilities._reset_for_test()
	Capabilities.register("remap_runtime", "test_capability_fix", function() return available end)
	local ok, built = pcall(require("tap_hold.ui.menu_tap_holds").build, {
		tap_holds = manager(),
		on_reload = function() reloads.count = reloads.count + 1; return true end,
	})
	Capabilities._reset_for_test()
	if not ok then error(built, 0) end
	-- The group receiver hands the finished rows over as `submenu`.
	helpers.assert_true(type(built) == "table" and type(built.submenu) == "table", "the Tap-Holds submenu must build")
	return built.submenu
end

--- The rows whose title starts with `label`.
--- @param rows table
--- @param label string
--- @return table found
local function titled(rows, label)
	local found = {}
	for _, row in ipairs(rows) do
		if type(row.title) == "string" and row.title:sub(1, #label) == label then found[#found + 1] = row end
	end
	return found
end

helpers.describe("tap_hold (linux): the way out of a greyed submenu", function()
	helpers.it("keeps Reload clickable while every other row is greyed (menu-capability-gating)", function()
		local reloads = { count = 0 }
		local rows = build(false, reloads)
		local reload_label = require("core.i18n.engine.i18n").get(RELOAD)
		local reload = titled(rows, reload_label)
		helpers.assert_eq(#reload, 1, "one Reload row")
		helpers.assert_true(reload[1].disabled ~= true and type(reload[1].fn) == "function", "Reload stays clickable")
		local live = 0
		for _, row in ipairs(rows) do
			if row.title ~= "-" and row.disabled ~= true then live = live + 1 end
		end
		helpers.assert_eq(live, 1, "Reload is the one live row")
		reload[1].fn()
		helpers.assert_eq(reloads.count, 1, "the row asks the daemon to reload")
	end)

	helpers.it("adds no Reload row while the capture remaps", function()
		local rows = build(true, { count = 0 })
		helpers.assert_eq(#titled(rows, require("core.i18n.engine.i18n").get(RELOAD)), 0)
	end)
end)
