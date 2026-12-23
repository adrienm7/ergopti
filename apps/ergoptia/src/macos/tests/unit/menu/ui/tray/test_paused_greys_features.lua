--- tests/unit/menu/ui/tray/test_paused_greys_features.lua

--- ==============================================================================
--- MODULE: Regression — a pause keeps every feature row of the real macOS tray
--- DESCRIPTION:
--- Builds the tray from the REAL menu modules while the script is paused and
--- checks what hs.menubar would receive at the top level.
---
--- WHY IT EXISTS: a pause stops typing, not configuration (EDD-1, maintainer
--- decision 2026-11-12), so every feature row stays reachable while paused;
--- the meta rows and the title row that resumes the script stay usable too.
--- ==============================================================================

local helpers = require("tests.helpers")
local CaptionFixture = require("tests.support.hotstrings.parent_caption_fixture")
local EngineDoubles = require("tests.support.menu.tray_engine_doubles")
local LayoutFixture = require("tests.support.layouts.legacy_caption_fixture")

local MENU_MODULES = {
	keyboard_layout = "layouts.ui.menu.keyboard_layout",
	hotstrings      = "hotstrings.ui.menu.hotstrings",
	keystats       = "metrics.ui.menu.metrics",
	shortcuts       = "shortcuts.ui.menu.shortcuts",
	tap_holds       = "tap_hold.ui.menu_tap_holds",
	gestures        = "gestures.ui.menu.gestures",
	apps            = "apps.ui.menu.apps",
	about           = "updater.ui.menu_about",
}

local FEATURE_ROWS = {
	"menu.layout.title", "menu.hotstrings.title", "menu.llm.title", "menu.metrics.title",
	"menu.shortcuts.title", "menu.tapholds.title", "menu.gestures.title", "menu.apps.title",
}

local META_ROWS = {
	"menu.configuration.title", "menu.global.language",
	"menu.about.title", "menu.global.reload", "menu.global.quit", "menu.debug.title",
}





-- ============================
-- ============================
-- ======= 1/ Real Tray =======
-- ============================
-- ============================

--- Builds the real tray with the requested pause state.
--- @param paused boolean Published script pause state.
--- @return table|nil menu
--- @return string|nil build_error
local function build_tray(paused)
	local llm_item = nil
	require("tests.support.ai.count_menu_fixture")(function(llm_menu)
		llm_item = llm_menu.build_item()
	end)
	helpers.load_with_stubs("menu.ui.builder.builder")
	local i18n = require("core.i18n.engine.i18n")
	CaptionFixture.install(i18n)
	LayoutFixture.install(i18n)
	package.loaded["menu.ui.builder.builder"] = nil
	local builder = require("menu.ui.builder.builder")
	i18n.build_language_menu_items = function()
		return { { label = "Français", checked = true, action = function() end } }
	end
	local mods = {}
	for key, name in pairs(MENU_MODULES) do
		package.loaded[name] = nil
		mods[key] = require(name)
	end
	local ctx = {
		paused     = paused,
		config     = { log_level = 2 },
		base_dir   = helpers.driver_root(),
		state      = { shortcuts = true, gestures = true, keystats_enabled = true, hotstrings = {} },
		hotfiles   = {},
		save_prefs = function() return true end,
		updateMenu = function() end,
		do_reload  = function() end,
		notify_feature = function() end,
		applyTriggerChar = function(text) return text end,
		karabiner  = EngineDoubles.remap(),
		gestures   = EngineDoubles.gestures(),
		shortcuts  = EngineDoubles.shortcuts({ is_paused = function() return paused end }),
		script_control = { toggle = function() return true end },
		llm_handler = { build_item = function() return llm_item end },
	}
	local actions = setmetatable({}, { __index = function() return function() end end })
	local ok, menu = pcall(builder.generate, ctx, mods, actions)
	if not ok then return nil, tostring(menu) end
	return menu, nil
end

--- Indexes top-level rows by the i18n key their title starts with.
--- @param menu table Rendered tray rows.
--- @param keys string[] i18n keys to find.
--- @return table rows Key → row.
local function index_rows(menu, keys)
	local i18n = require("core.i18n.engine.i18n")
	local rows = {}
	for _, key in ipairs(keys) do
		local text = i18n.get(key):gsub("^%S+ ", "")
		for _, row in ipairs(menu or {}) do
			if type(row.title) == "string" and row.title:find(text, 1, true) then
				rows[key] = row
				break
			end
		end
	end
	return rows
end





-- ============================
-- ============================
-- ======= 2/ Scenarios =======
-- ============================
-- ============================

helpers.describe("the real macOS tray while paused", LayoutFixture.scoped(function()
	local menu, build_error = build_tray(true)

	-- A pause stops typing, not configuration (EDD-1, maintainer decision 2026-11-12).
	helpers.it("keeps every feature row live while paused (edd1-paused-writes)", function()
		helpers.assert_nil(build_error, "Builder.generate raised while paused")
		local rows = index_rows(menu, FEATURE_ROWS)
		local greyed = {}
		for _, key in ipairs(FEATURE_ROWS) do
			local row = rows[key]
			helpers.assert_true(row ~= nil, "the paused tray lost its '" .. key .. "' row")
			if row.disabled == true then greyed[#greyed + 1] = key end
		end
		helpers.assert_eq(table.concat(greyed, ", "), "", "no feature row greys while paused")
	end)

	helpers.it("keeps the meta rows and the resume title row usable while paused", function()
		local rows = index_rows(menu, META_ROWS)
		for _, key in ipairs(META_ROWS) do
			local row = rows[key]
			helpers.assert_true(row ~= nil, "the paused tray lost its '" .. key .. "' row")
			helpers.assert_true(row.disabled ~= true, "'" .. key .. "' must stay enabled while paused")
		end
		helpers.assert_true(type(menu[1].fn) == "function",
			"the title row must stay clickable so the script can be resumed")
		helpers.assert_true(menu[1].disabled ~= true, "the title row must not be greyed")
	end)

	helpers.it("leaves feature rows enabled when the script runs", function()
		local running = build_tray(false)
		local rows = index_rows(running, FEATURE_ROWS)
		for _, key in ipairs(FEATURE_ROWS) do
			helpers.assert_true(rows[key] ~= nil and rows[key].disabled ~= true,
				"'" .. key .. "' must be enabled while running")
		end
	end)
end))
