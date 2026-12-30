--- tests/unit/hotstrings/engine/common/language/test_typed_languages.lua

--- « Je tape aussi en » and « Ne plus jamais corriger »: which stored values are
--- accepted, what each change writes and which entries stop firing.
local helpers = require("tests.helpers")
local Conflicts = require("hotstrings.engine.language_conflicts")

local function none() return {} end

helpers.describe("common typed languages: values", function()
	helpers.it("accepts a list of distinct language codes only", function()
		helpers.assert_eq(Conflicts.LANGUAGES, { "de", "en", "es", "fr", "it" })
		helpers.assert_eq({ Conflicts.valid_languages({}) }, { true })
		helpers.assert_eq({ Conflicts.valid_languages({ "it", "en" }) }, { true })
		for _, value in ipairs({ "en", { "en", "en" }, { "xx" }, { "en", name = "fr" } }) do
			local valid, detail = Conflicts.valid_languages(value)
			helpers.assert_eq(valid, false)
			helpers.assert_eq(type(detail), "string")
		end
		helpers.assert_eq(Conflicts.is_language("en"), true)
		helpers.assert_eq(Conflicts.is_language("xx"), false)
		helpers.assert_eq(Conflicts.is_language(nil), false)
		local list = { "it", "en" }
		helpers.assert_eq(Conflicts.sorted(list), { "en", "it" })
		helpers.assert_eq(list, { "it", "en" })
	end)

	helpers.it("keeps the known codes of a catalogue tag and names the others", function()
		helpers.assert_eq({ Conflicts.check_tag(nil) }, { nil, {} })
		helpers.assert_eq({ Conflicts.check_tag("en") }, { nil, { "en" } })
		helpers.assert_eq({ Conflicts.check_tag({ "en", "zz", "fr" }) }, { { "en", "fr" }, { "zz" } })
		helpers.assert_eq({ Conflicts.check_tag({ 7 }) }, { nil, { "7" } })
		helpers.assert_eq({ Conflicts.check_tag({}) }, { nil, {} })
	end)

	helpers.it("builds, offers and reads back an entry key", function()
		helpers.assert_eq(Conflicts.entry_key("g", "s", "a/b"), "g/s/a/b")
		helpers.assert_eq({ Conflicts.parse_entry_key("g_1/s_2/a/b") }, { "g_1", "s_2", "a/b" })
		for _, key in ipairs({ 5, "g/s", "g/s/", "G/s/x", "g//x" }) do
			helpers.assert_nil((Conflicts.parse_entry_key(key)), tostring(key))
		end
		for _, bad in ipairs({ { 1, "s", "t" }, { "", "s", "t" }, { "a/b", "s", "t" }, { "g", 1, "t" },
			{ "g", "", "t" }, { "g", "a/b", "t" }, { "g", "s", 1 }, { "g", "s", "" } }) do
			helpers.assert_throws(function() Conflicts.entry_key(bad[1], bad[2], bad[3]) end)
		end
		helpers.assert_eq(Conflicts.fired_entry("g_1", "s2", "tr"), { key = "g_1/s2/tr", trigger = "tr" })
		for _, bad in ipairs({ { 1, "s", "t" }, { "ext:a", "s", "t" }, { "g", 1, "t" }, { "g", "S", "t" },
			{ "g", "s", 1 }, { "g", "s", "" } }) do
			helpers.assert_nil(Conflicts.fired_entry(bad[1], bad[2], bad[3]))
		end
	end)
end)

helpers.describe("common typed languages: settings of a configuration", function()
	local function resolve(section, defaults)
		local reports = {}
		local settings = Conflicts.resolve({ hotstrings = section }, function(path)
			return (defaults or {})[path] or {}
		end, function(segments, detail)
			reports[#reports + 1] = { table.concat(segments, "."), detail }
		end)
		return settings, reports
	end

	helpers.it("requires a configuration and the defaults", function()
		helpers.assert_contains(helpers.assert_throws(function() Conflicts.resolve(nil, none) end), "configuration")
		helpers.assert_contains(helpers.assert_throws(function() Conflicts.resolve({}) end), "defaults")
		helpers.assert_eq(Conflicts.resolve({ hotstrings = 3 }, none).languages, {})
	end)

	helpers.it("takes each default when nothing is stored", function()
		local settings, reports = resolve(nil, {
			["hotstrings.typed_languages"] = { "fr", "en" },
			["hotstrings.typed_languages_apps"] = { a = { "it", "de" } },
			["hotstrings.disabled_entries"] = { "g/s/b", "g/s/a", "g/s/b" },
		})
		helpers.assert_eq(settings.languages, { "en", "fr" })
		helpers.assert_eq(settings.apps, { a = { "de", "it" } })
		helpers.assert_eq(settings.disabled, { "g/s/a", "g/s/b" })
		helpers.assert_eq(settings.disabled_set, { ["g/s/a"] = true, ["g/s/b"] = true })
		helpers.assert_eq(#reports, 0)
	end)

	helpers.it("reports an invalid stored value and keeps the default", function()
		local settings, reports = resolve({ typed_languages = { "xx" }, typed_languages_apps = 4,
			disabled_entries = { "g/s/a", "bad" } }, { ["hotstrings.typed_languages"] = { "it" } })
		helpers.assert_eq(settings.languages, { "it" })
		helpers.assert_eq(settings.apps, {})
		helpers.assert_eq(settings.disabled, {})
		helpers.assert_eq({ reports[1][1], reports[2][1], reports[3][1] }, { "hotstrings.typed_languages",
			"hotstrings.typed_languages_apps", "hotstrings.disabled_entries" })
		helpers.assert_contains(reports[2][2], "something other than an application")
		helpers.assert_eq(resolve({ disabled_entries = "g/s/a" }).disabled, {})
	end)

	helpers.it("names the unquoted identifiers of an earlier version apart", function()
		local function detail(apps)
			local _, reports = resolve({ typed_languages_apps = apps })
			return reports[1][2]
		end
		helpers.assert_contains(detail({ com = { apple = { "en" } } }), "without quotes")
		for _, apps in ipairs({ { a = {}, [""] = {} }, { a = { "xx" } }, { [1] = { "en" } }, { a = 3 } }) do
			helpers.assert_contains(detail(apps), "something other than an application")
		end
		helpers.assert_eq(Conflicts.resolve({ hotstrings = { typed_languages_apps = 1 } }, none).apps, {})
	end)
end)

helpers.describe("common typed languages: the application in front", function()
	local settings = { languages = { "en" }, apps = { ["Code.Exe"] = { "fr" }, term = { "it" } },
		disabled = { "g/s/b" }, disabled_set = { ["g/s/b"] = true } }

	helpers.it("uses the application's own list, ignoring case except on macOS", function()
		helpers.assert_eq({ Conflicts.languages_for(settings, "linux", "code.exe") }, { { "fr" }, true })
		helpers.assert_eq({ Conflicts.languages_for(settings, "linux", "TERM") }, { { "it" }, true })
		helpers.assert_eq({ Conflicts.languages_for(settings, "macos", "Code.Exe") }, { { "fr" }, true })
		helpers.assert_eq({ Conflicts.languages_for(settings, "macos", "code.exe") }, { { "en" }, false })
		helpers.assert_eq({ Conflicts.languages_for(settings, "linux", "other") }, { { "en" }, false })
		helpers.assert_eq({ Conflicts.languages_for(settings, "linux", nil) }, { { "en" }, false })
	end)

	helpers.it("replaces or removes one application's list", function()
		helpers.assert_eq(Conflicts.apps_with(settings, "linux", "CODE.EXE", { "it", "de" }),
			{ ["code.exe"] = { "de", "it" }, term = { "it" } })
		helpers.assert_eq(Conflicts.apps_with(settings, "linux", "code.exe", nil), { term = { "it" } })
		helpers.assert_eq(settings.apps["Code.Exe"], { "fr" })
		helpers.assert_contains(helpers.assert_throws(function()
			Conflicts.apps_with(settings, "linux", " ", {})
		end), "identity")
		helpers.assert_contains(helpers.assert_throws(function()
			Conflicts.apps_with(settings, "linux", "a", { "xx" })
		end), "Not a list")
	end)

	helpers.it("switches one language and one disabled entry", function()
		helpers.assert_eq(Conflicts.toggled({ "en", "it" }, "fr"), { "en", "fr", "it" })
		helpers.assert_eq(Conflicts.toggled({ "en", "it" }, "en"), { "it" })
		helpers.assert_contains(helpers.assert_throws(function() Conflicts.toggled({}, "xx") end), "xx")
		helpers.assert_eq(Conflicts.disabled_with(settings, "g/s/a", true), { "g/s/a", "g/s/b" })
		helpers.assert_eq(Conflicts.disabled_with(settings, "g/s/b", true), { "g/s/b" })
		helpers.assert_eq(Conflicts.disabled_with(settings, "g/s/b", false), {})
		helpers.assert_contains(helpers.assert_throws(function()
			Conflicts.disabled_with(settings, "bad", true)
		end), "bad")
	end)

	helpers.it("blocks a tagged entry that meets a typed language, and a disabled one", function()
		helpers.assert_nil(Conflicts.blocked_set({}))
		helpers.assert_nil(Conflicts.blocked_set(nil))
		local set = Conflicts.blocked_set({ "en", "fr" })
		helpers.assert_eq(set, { en = true, fr = true })
		helpers.assert_eq(Conflicts.blocked({ "it", "fr" }, set), true)
		helpers.assert_eq(Conflicts.blocked({ "it" }, set), false)
		helpers.assert_eq(Conflicts.blocked(nil, set), false)
		helpers.assert_eq(Conflicts.blocked({ "en" }, nil), false)
		helpers.assert_eq(Conflicts.is_disabled(settings, "g", "s", "b"), true)
		helpers.assert_eq(Conflicts.is_disabled(settings, "g", "s", "c"), false)
		helpers.assert_eq(Conflicts.is_disabled({ disabled_set = {} }, "g", "s", "b"), false)
	end)
end)
