--- tests/unit/apps/test_apps_menu_rows_mutation.lua

--- ==============================================================================
--- MODULE: Applications Submenu and Exclusion Rows Tests (Linux)
--- DESCRIPTION:
--- Pins apps/ui/menu/apps.lua (the manifest calls that render the bundled apps)
--- and apps/ui/menu/exclusion_rows.lua (captions, rows, choices and every list
--- change) with whole expected values.
--- ==============================================================================

local helpers = require("tests.helpers")
local AppRows = require("apps.ui.menu.exclusion_rows")
local with_modules = require("tests.support.apps.module_overrides").with_modules

local MANIFEST = "menu.engine.manifest_menu"
local I18N = "core.i18n.engine.i18n"
local WINDOWS = "platform.focus.window_info"





-- ==============================================================================
--- MODULE: Applications Submenu and Exclusion Rows Tests (Linux)
--- DESCRIPTION:
--- Pins apps/ui/menu/apps.lua (the manifest calls that render the bundled apps)
--- and apps/ui/menu/exclusion_rows.lua (captions, rows, choices and every list
--- change) with whole expected values.
--- ==============================================================================

local helpers = require("tests.helpers")
local AppRows = require("apps.ui.menu.exclusion_rows")
local with_modules = require("tests.support.apps.module_overrides").with_modules

local MANIFEST = "menu.engine.manifest_menu"
local I18N = "core.i18n.engine.i18n"
local WINDOWS = "platform.focus.window_info"

--- Runs the body with package.loaded / preload entries replaced.
--- @param modules table name -> value; false refuses the require.
local function with_modules(modules, body)
	local loaded, preload = {}, {}
	for name, value in pairs(modules) do
		loaded[name], preload[name] = package.loaded[name], package.preload[name]
		if value == false then
			package.loaded[name] = nil
			package.preload[name] = function() error("unavailable: " .. name) end
		else
			package.loaded[name] = value
		end
	end
	local ok, err = pcall(body)
	for name in pairs(modules) do package.loaded[name], package.preload[name] = loaded[name], preload[name] end
	if not ok then error(err, 0) end
end





-- =======================================
-- =======================================
-- ======= 1/ Applications submenu =======
-- =======================================
-- =======================================

helpers.describe("Applications submenu", function()
	helpers.it("renders the bundled apps through the manifest and groups them", function()
		local calls, admitted, rendered, group = {}, {}, {}, {}
		local app_rows = {}
		local manifest = {
			template_rows = function(...)
				calls[#calls + 1] = { "template_rows", ... }
				return admitted
			end,
			render_rows = function(...)
				calls[#calls + 1] = { "render_rows", ... }
				return rendered
			end,
			group_row = function(...)
				calls[#calls + 1] = { "group_row", ... }
				return group
			end,
		}
		with_modules({ [MANIFEST] = manifest, ["apps.ui.bundled_apps"] = { rows = function() return app_rows end } },
			function()
				local module = helpers.fresh_module("apps.ui.menu.apps")
				helpers.assert_true(module.build() == group)
				helpers.assert_eq(#calls, 3)
				local first = calls[1]
				helpers.assert_eq({ first[2], first[3], first[4] }, { "apps_menu", {}, {} })
				helpers.assert_true(first[5].apps_installed() == app_rows)
				helpers.assert_true(calls[2][2] == admitted)
				helpers.assert_eq(calls[2][3], "apps_menu")
				helpers.assert_eq({ calls[3][2], calls[3][3], calls[3][5] }, { "top_level", "apps", {} })
				helpers.assert_true(calls[3][4] == rendered)
			end)
	end)

	helpers.it("builds nothing when the manifest admits no row", function()
		with_modules({ [MANIFEST] = {
			template_rows = function() return nil end,
			render_rows = function() error("nothing to render") end,
			group_row = function() error("nothing to group") end,
		} }, function()
			helpers.assert_nil(helpers.fresh_module("apps.ui.menu.apps").build())
		end)
	end)

	helpers.it("builds nothing without the manifest renderer", function()
		for _, manifest in ipairs({ false, "not a table" }) do
			with_modules({ [MANIFEST] = manifest }, function()
				helpers.assert_nil(helpers.fresh_module("apps.ui.menu.apps").build())
			end)
		end
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Exclusion rows =======
-- =================================
-- =================================

local CATALOGUE = {
	["app_picker.agent_remove_marker"] = "X",
	["app_picker.agent_exclude_current_caption"] = "Exclude %s",
	["app_picker.add_another_app"] = "Add",
	["app_picker.search_placeholder"] = "Search",
	["menu.metrics.exclude_apps"] = "Exclude apps",
	["menu.metrics.disabled_in_label"] = "Disabled in %d application%s",
	["k.none"] = "Nothing",
	["k.counted"] = "%d item%s",
	["k.empty"] = "",
}
local i18n = { get = function(key) return CATALOGUE[key] end }

--- A list owner with recorded writes.
local function owner(list, overrides)
	local state = { list = list, sets = {}, changes = 0, prompts = {} }
	local options = {
		get = function()
			local copy = {}
			for index, value in ipairs(state.list) do copy[index] = value end
			return copy
		end,
		set = function(next_list) state.sets[#state.sets + 1] = next_list; state.list = next_list; return true end,
		current = function() return nil end,
		prompt = function(...) state.prompts[#state.prompts + 1] = { ... }; return true end,
		title = "Title",
		changed = function() state.changes = state.changes + 1 end,
	}
	for key, value in pairs(overrides or {}) do options[key] = value end
	return options, state
end

local function labels(rows)
	local all = {}
	for index, row in ipairs(rows) do all[index] = row.label end
	return all
end

local function list_cases()
	helpers.it("captions an empty list, one application and several", function()
		with_modules({ [I18N] = i18n }, function()
			helpers.assert_eq(AppRows.caption(0), "Exclude apps")
			helpers.assert_eq(AppRows.caption(-1), "Exclude apps")
			helpers.assert_eq(AppRows.caption(1), "Disabled in 1 application")
			helpers.assert_eq(AppRows.caption(2), "Disabled in 2 applications")
			local keys = { none = "k.none", counted = "k.counted" }
			helpers.assert_eq(AppRows.caption(0, keys), "Nothing")
			helpers.assert_eq(AppRows.caption(3, keys), "3 items")
		end)
	end)

	helpers.it("shows the key when the catalogue cannot answer", function()
		local keys = { none = "k.empty", counted = "k.counted" }
		for _, catalogue in ipairs({ false, {}, { get = function() return nil end },
			{ get = function() return 4 end }, { get = function() return "" end } }) do
			with_modules({ [I18N] = catalogue }, function()
				helpers.assert_eq(AppRows.caption(0, keys), "k.empty")
			end)
		end
	end)

	helpers.it("lists the excluded applications, the last one typed in and the other choice", function()
		with_modules({ [I18N] = i18n }, function()
			local options = owner({ "b", "a" }, { current = function() return "c" end })
			helpers.assert_eq(labels(AppRows.rows(options)), { "X  b", "X  a", "Exclude c", "Add" })
			for _, current in ipairs({ "a", "", 7, false }) do
				options = owner({ "a" }, { current = function() return current or nil end })
				helpers.assert_eq(labels(AppRows.rows(options)), { "X  a", "Add" }, tostring(current))
			end
		end)
	end)

	helpers.it("removes only the clicked application from the list as it is at click time", function()
		with_modules({ [I18N] = i18n }, function()
			local options, state = owner({ "a", "b" })
			local rows = AppRows.rows(options)
			state.list = { "a", "b", "later" }
			rows[1].action()
			helpers.assert_eq(state.sets, { { "b", "later" } })
			helpers.assert_eq(state.changes, 1)
		end)
	end)

	helpers.it("adds the last application once, keeping the current list", function()
		with_modules({ [I18N] = i18n }, function()
			local options, state = owner({ "a" }, { current = function() return "c" end })
			local rows = AppRows.rows(options)
			state.list = { "a", "d" }
			rows[2].action()
			helpers.assert_eq(state.sets, { { "a", "d", "c" } })
			helpers.assert_eq(state.changes, 1)
			rows[2].action()
			helpers.assert_eq(#state.sets, 1, "already excluded: nothing is written")
			helpers.assert_eq(state.changes, 1)
		end)
	end)

	helpers.it("announces no change when the owner refuses the list", function()
		with_modules({ [I18N] = i18n }, function()
			local options, state = owner({ "a" }, { set = function() return false end })
			AppRows.rows(options)[1].action()
			helpers.assert_eq(state.changes, 0)
		end)
	end)
end

local function prompt_cases()
	helpers.it("offers each window's application once, sorted, without the excluded ones", function()
		local windows = { getAll = function()
			return { { appId = "zed" }, "junk", {}, { appId = 3 }, { appId = "" }, { appId = "gone" },
				{ appId = "abc" }, { appId = "zed" } }
		end }
		with_modules({ [I18N] = i18n, [WINDOWS] = windows }, function()
			local options, state = owner({ "gone" })
			local rows = AppRows.rows(options)
			helpers.assert_eq(rows[#rows].action(), true)
			local call = state.prompts[1]
			helpers.assert_eq({ call[1], call[2], call[3], call[4], call[5] },
				{ "Title", "Search", "", false, { "abc", "zed" } })
		end)
	end)

	helpers.it("offers no choice when the session cannot list windows", function()
		with_modules({ [I18N] = i18n, [WINDOWS] = false }, function()
			local options, state = owner({})
			AppRows.rows(options)[1].action()
			helpers.assert_eq(state.prompts[1][5], {})
		end)
	end)

	helpers.it("reports whether the prompt opened and adds only a non-blank answer", function()
		with_modules({ [I18N] = i18n, [WINDOWS] = false }, function()
			for _, opened in ipairs({ false, "yes" }) do
				local options = owner({}, { prompt = function() return opened end })
				helpers.assert_eq(AppRows.rows(options)[1].action(), false)
			end
			local options, state = owner({ "a" })
			local rows = AppRows.rows(options)
			rows[#rows].action()
			local answer = state.prompts[1][6]
			answer(nil)
			answer("   ")
			answer("")
			helpers.assert_eq(state.sets, {})
			answer("  new app ")
			helpers.assert_eq(state.sets, { { "a", "new app" } })
			helpers.assert_eq(state.changes, 1)
		end)
	end)
end

helpers.describe("Excluded applications rows", function()
	list_cases()
	prompt_cases()
end)
