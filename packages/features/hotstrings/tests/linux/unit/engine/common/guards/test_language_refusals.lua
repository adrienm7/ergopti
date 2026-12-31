--- tests/unit/hotstrings/engine/common/guards/test_language_refusals.lua

--- ==============================================================================
--- MODULE: Typed Language Refusals
--- DESCRIPTION:
--- What the user and the log are told about an outdated or malformed language
--- setting, and what the module refuses outright.
--- ==============================================================================

local helpers = require("tests.helpers")
local Conflicts = require("hotstrings.engine.language_conflicts")

local MANIFEST = "settings.engine.features.manifest_data"
local MODULE = "hotstrings.engine.language_conflicts"

--- Loads a private copy of the module over another manifest.
--- @return boolean ok, table|string module_or_error
local function load_over(features)
	local manifest, module = package.loaded[MANIFEST], package.loaded[MODULE]
	package.loaded[MANIFEST], package.loaded[MODULE] = { features = features }, nil
	local ok, result = pcall(require, MODULE)
	package.loaded[MANIFEST], package.loaded[MODULE] = manifest, module
	return ok, result
end

local function defaults() return {} end

--- The details resolve() reports for one outdated [hotstrings] leaf.
local function detail_of(leaf, value)
	local seen = {}
	Conflicts.resolve({ hotstrings = { [leaf] = value } }, defaults,
		function(_, detail) seen[#seen + 1] = detail end)
	helpers.assert_eq(#seen, 1, leaf)
	return seen[1]
end

helpers.describe("common language refusals: the manifest", function()
	helpers.it("does not load without the languages", function()
		local path = "hotstrings.typed_languages"
		for _, features in ipairs({ {}, { { path = path } }, { { path = path, enum_values = {} } } }) do
			local ok, err = load_over(features)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "declares no hotstrings.typed_languages languages")
		end
		local ok, module = load_over({ { path = path, enum_values = { "en" } } })
		helpers.assert_eq(ok, true)
		helpers.assert_eq(module.LANGUAGES, { "en" })
	end)
end)

helpers.describe("common language refusals: values", function()
	helpers.it("says why a list is refused", function()
		for _, case in ipairs({
			{ "en", "the value is not a list" },
			{ { en = true }, "the value is not a list" },
			{ { "xx" }, "the list holds something other than a language code" },
			{ { "en", "en" }, "the list names a language twice" },
		}) do
			helpers.assert_eq({ Conflicts.valid_languages(case[1]) }, { false, case[2] })
		end
	end)

	helpers.it("says which id a disabled entry lacks", function()
		for _, case in ipairs({ { "", "s", "t", "group id" }, { "/g", "s", "t", "group id" },
			{ "g", "", "t", "section id" }, { "g", "/s", "t", "section id" }, { "g", "s", "", "a trigger" } }) do
			local ok, err = pcall(Conflicts.entry_key, case[1], case[2], case[3])
			helpers.assert_eq(ok, false, case[4])
			helpers.assert_contains(err, case[4])
		end
	end)

	helpers.it("names what it was given instead of a language or a key", function()
		local ok, err = pcall(Conflicts.toggled, {}, "xx")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "Not a typed language: xx")
		ok, err = pcall(Conflicts.disabled_with, { disabled = {} }, "a/b", true)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "Not a disabled-entry key: a/b")
	end)
end)

helpers.describe("common language refusals: stored settings", function()
	helpers.it("tells the user how to repair unquoted application identifiers", function()
		local detail = detail_of("typed_languages_apps", { com = { apple = { "en" } } })
		helpers.assert_contains(detail, "nested tables; accept the cleanup, then choose each application's languages")
	end)

	helpers.it("says what a list of disabled entries may hold", function()
		helpers.assert_eq(detail_of("disabled_entries", { "nope" }),
			"the list holds something other than group/section/trigger")
	end)

	helpers.it("drops outdated values when nobody listens for them", function()
		local settings = Conflicts.resolve({ hotstrings = { typed_languages = "en",
			typed_languages_apps = 1, disabled_entries = 1 } }, defaults)
		helpers.assert_eq(settings, { languages = {}, apps = {}, disabled = {}, disabled_set = {} })
	end)
end)
