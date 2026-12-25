--- tests/unit/hotstrings/engine/common/language/test_language_rows.lua

--- The typed-languages and never-corrected rows of the hotstrings menu: what is
--- ticked, what each row is called and what a click writes.
local helpers = require("tests.helpers")
local Menu = require("hotstrings.engine.language_menu")
local LabelValue = require("core.i18n.engine.label_value")

local TEXTS = {
	["menu.hotstrings.typed_languages_app"] = "In {1}",
	["menu.hotstrings.disable_last_entry"] = "Never {1}",
	["menu.hotstrings.disabled_entry_enable"] = "Again {1}",
}
local function t(key) return TEXTS[key] or key end

--- The rows for one set of settings, and what their clicks write.
local function typed(settings, app, app_name)
	local writes = {}
	local rows = Menu.typed_languages_rows({ t = t, settings = settings, platform = "linux",
		label = function(code) return "row " .. code end, name = function(code) return "name " .. code end,
		app = app, app_name = app_name,
		set_languages = function(list) writes[#writes + 1] = list; return "global" end,
		set_app_languages = function(list) writes[#writes + 1] = list or "follow"; return "app" end })
	return rows, writes
end

local function labels(items)
	local out = {}
	for _, item in ipairs(items) do out[#out + 1] = item.label .. (item.checked and " *" or "") end
	return out
end

helpers.describe("common language menu: typed languages", function()
	helpers.it("offers one checkbox per language and summarises the list", function()
		local rows, writes = typed({ languages = { "en", "it" }, apps = {} })
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq(rows[1].label,
			LabelValue.compose(t, "menu.hotstrings.typed_languages", "name en, name it"))
		helpers.assert_eq(labels(rows[1].items), { "row de", "row en *", "row es", "row fr", "row it *" })
		helpers.assert_eq(rows[1].items[4].action(), "global")
		helpers.assert_eq(rows[1].items[2].action(), "global")
		helpers.assert_eq(writes, { { "en", "fr", "it" }, { "it" } })
	end)

	helpers.it("says that no other language is typed", function()
		local rows = typed({ languages = {}, apps = {} })
		helpers.assert_eq(rows[1].label, LabelValue.compose(t, "menu.hotstrings.typed_languages",
			"menu.hotstrings.typed_languages_none"))
		helpers.assert_eq(#rows[1].items, 5)
	end)

	helpers.it("lets the front application follow the global list", function()
		local rows, writes = typed({ languages = { "en" }, apps = {} }, "editor", "100% Editor")
		local app = rows[1].items[6]
		helpers.assert_eq(app.label, LabelValue.compose(t, "In 100% Editor",
			"menu.hotstrings.typed_languages_app_default"))
		helpers.assert_eq(labels(app.items), { "menu.hotstrings.typed_languages_app_default *",
			"row de", "row en", "row es", "row fr", "row it" })
		helpers.assert_eq(app.items[1].radio, true)
		helpers.assert_eq(app.items[1].action(), "app")
		app.items[2].action()
		helpers.assert_eq(writes, { "follow", { "de", "en" } })
	end)

	helpers.it("shows the front application's own list", function()
		local rows, writes = typed({ languages = { "en" }, apps = { editor = { "fr" } } }, "editor")
		local app = rows[1].items[6]
		helpers.assert_eq(app.label, LabelValue.compose(t, "In editor", "name fr"))
		helpers.assert_eq(labels(app.items), { "menu.hotstrings.typed_languages_app_default",
			"row de", "row en", "row es", "row fr *", "row it" })
		app.items[5].action()
		helpers.assert_eq(writes, { {} })
	end)

	helpers.it("requires its ports", function()
		local function f() end
		local complete = { set_languages = f, set_app_languages = f, label = f, name = f }
		for port in pairs(complete) do
			local opts = { t = t, settings = { languages = {}, apps = {} }, platform = "linux" }
			for key, value in pairs(complete) do opts[key] = value end
			opts[port] = nil
			helpers.assert_contains(helpers.assert_throws(function() Menu.typed_languages_rows(opts) end),
				"ports", port)
		end
	end)
end)

helpers.describe("common language menu: never corrected", function()
	local writes = {}
	local function rows(disabled, last)
		local set = {}
		for _, key in ipairs(disabled) do set[key] = true end
		return Menu.disabled_entries_rows({ t = t, last = last,
			settings = { disabled = disabled, disabled_set = set },
			set_disabled = function(key, off) writes[#writes + 1] = { key, off }; return "done" end })
	end

	helpers.it("shows nothing without a last correction or a disabled entry", function()
		helpers.assert_eq(rows({}, nil), {})
		helpers.assert_contains(helpers.assert_throws(function()
			Menu.disabled_entries_rows({ t = t, settings = {} })
		end), "set_disabled")
	end)

	helpers.it("offers the last correction unless it is already off", function()
		writes = {}
		local offered = rows({}, { key = "g/s/x", trigger = "x%y" })
		helpers.assert_eq(#offered, 1)
		helpers.assert_eq(offered[1].label, "Never x%y")
		helpers.assert_eq(offered[1].action(), "done")
		helpers.assert_eq(writes, { { "g/s/x", true } })
		helpers.assert_eq(#rows({ "g/s/x" }, { key = "g/s/x", trigger = "x" }), 1)
	end)

	helpers.it("lists the disabled entries, telling equal triggers apart", function()
		writes = {}
		local list = rows({ "a/s/same", "b/t/same", "c/u/alone" })
		helpers.assert_eq(list[1].label, "menu.hotstrings.disabled_entries (3)")
		helpers.assert_eq(labels(list[1].items), { "Again same (a/s)", "Again same (b/t)", "Again alone" })
		helpers.assert_eq(list[1].items[2].action(), "done")
		helpers.assert_eq(writes, { { "b/t/same", false } })
		helpers.assert_eq(Menu.disabled_entries_view(t, { disabled = { "c/u/alone" } }), {
			title = "menu.hotstrings.disabled_entries", none = "menu.hotstrings.disabled_entries_none",
			entries = { { key = "c/u/alone", label = "Again alone" } } })
	end)
end)
