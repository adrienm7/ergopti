--- tests/unit/core/i18n/test_engine_label_products_scope.lua

--- ==============================================================================
--- MODULE: Label Value, Product Names and Locale Scope (Linux)
--- DESCRIPTION:
--- Pins the three small shared i18n helpers: the label and value template, the
--- product placeholders and the locale scope's readiness and publication.
--- ==============================================================================

local helpers = require("tests.helpers")

local engine = helpers.driver_root() .. "/../common/core/i18n/engine/"
local LabelValue = dofile(engine .. "label_value.lua")
local Products = dofile(engine .. "product_names.lua")
local Scope = dofile(engine .. "scope.lua")

local Names = require("core.text._generated.identifiers").product_names

local BACKEND = "core.i18n.engine.locale"

--- Asserts that fn raises with `text`, blamed on this file.
local function raises_at_caller(fn, text)
	local ok, err = pcall(fn)
	helpers.assert_true(not ok, "must raise")
	helpers.assert_true(tostring(err):find("test_engine_label_products_scope.lua", 1, true) ~= nil,
		"blamed on the caller: " .. tostring(err))
	helpers.assert_true(tostring(err):find(text, 1, true) ~= nil, "message: " .. tostring(err))
end





-- ==================================
-- ==================================
-- ======= 1/ Label and Value =======
-- ==================================
-- ==================================

helpers.describe("label and value", function()
	local function with(template)
		return function(key)
			helpers.assert_eq(key, "common.label_value")
			return template
		end
	end

	helpers.it("fills the locale's template with literal texts", function()
		helpers.assert_eq(LabelValue.compose(with("{1} : {2}"), "Niveau", "DEBUG"), "Niveau : DEBUG")
		helpers.assert_eq(LabelValue.compose(with("{2}｜{1}"), "a", 5), "5｜a")
		helpers.assert_eq({ LabelValue.compose(with("{1}:{2}"), "{2} %1", "%2 {1}") }, { "{2} %1:%2 {1}" })
		helpers.assert_eq(LabelValue.compose(with("{1} {2} {3}"), "a", "b"), "a b {3}")
		helpers.assert_eq(LabelValue.KEY, "common.label_value")
	end)

	helpers.it("uses a plain colon when no catalogue answers", function()
		helpers.assert_eq(LabelValue.compose(function(key) return key end, "L", "v"), "L: v")
	end)

	helpers.it("refuses a template without both slots", function()
		for _, template in ipairs({ "{1}", "{2}", "", 5 }) do
			raises_at_caller(function() LabelValue.compose(with(template), "a", "b") end,
				"locale key common.label_value does not hold {1} and {2}: " .. tostring(template))
		end
		raises_at_caller(function() LabelValue.compose(function() return nil end, "a", "b") end,
			"does not hold {1} and {2}: nil")
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Product Names =======
-- ================================
-- ================================

helpers.describe("product names", function()
	helpers.it("fills every placeholder of a text", function()
		helpers.assert_eq(Products.fill("{@app}|{@layout}|{@layout_plus}|{@lab}|{@trainer}|{@app}"),
			table.concat({ Names.app, Names.layout, Names.layout_plus, Names.lab, Names.trainer, Names.app }, "|"))
	end)

	helpers.it("leaves runtime slots and non-placeholders alone", function()
		for _, text in ipairs({ "{name} {1} @app", "{@App}", "{@1}", "{@}", "plain" }) do
			helpers.assert_eq(Products.fill(text), text)
		end
		helpers.assert_eq({ Products.fill("{@app} {@") }, { Names.app .. " {@" })
	end)

	helpers.it("raises on a placeholder the manifest does not define", function()
		helpers.assert_true(not pcall(Products.fill, "{@x}"), "a one-letter name is a placeholder too")
		local ok, err = pcall(Products.fill, "{@app_2}")
		helpers.assert_true(not ok)
		helpers.assert_true(tostring(err):find("unknown product placeholder {@app_2}", 1, true) ~= nil, err)
	end)

	helpers.it("fills the string values of a catalogue in place", function()
		local catalogue = { a = "{@app}", b = 3, c = false }
		helpers.assert_true(Products.fill_catalogue(catalogue) == catalogue)
		helpers.assert_eq(catalogue, { a = Names.app, b = 3, c = false })
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Locale Scope =======
-- ===============================
-- ===============================

--- Runs body with `registered` as the loaded backend, then restores it.
local function registered_as(registered, body)
	local saved = package.loaded[BACKEND]
	package.loaded[BACKEND] = registered
	local ok, err = pcall(body)
	package.loaded[BACKEND] = saved
	if not ok then error(err, 0) end
end

--- A backend double with the core's current_locale() and all() shape.
local function backend(locale, strings)
	return { current_locale = function() return locale end, all = function() return strings end }
end

helpers.describe("locale scope", function()
	helpers.it("is ready only for the registered backend, admitted, on the locale, with strings", function()
		local good = backend("de", { k = "v" })
		registered_as(good, function()
			helpers.assert_eq(Scope.ready(good, "de", true), true)
			helpers.assert_eq(Scope.ready(good, "de", false), false)
			helpers.assert_eq(Scope.ready(good, "fr", true), false)
		end)
		for _, strings in ipairs({ {}, "text" }) do
			local empty = backend("de", strings)
			registered_as(empty, function() helpers.assert_eq(Scope.ready(empty, "de", true), false) end)
		end
		registered_as(nil, function() helpers.assert_eq(Scope.ready(good, "de", true), false) end)
	end)

	helpers.it("compares the backend by identity, not by __eq", function()
		local same = { __eq = function() return true end }
		local mine = setmetatable(backend("de", { k = "v" }), same)
		local other = setmetatable(backend("de", { k = "v" }), same)
		registered_as(other, function() helpers.assert_eq(Scope.ready(mine, "de", true), false) end)
	end)

	helpers.it("publishes through the setter and reads the strings back", function()
		local got
		Scope.publish(function(locale) got = locale end, backend("de", { k = "v" }), "de", "refused")
		helpers.assert_eq(got, "de")
		Scope.publish(function() return true end, backend("de", { k = "v" }), "de", "refused")
	end)

	helpers.it("raises on a refusal or a backend without strings", function()
		raises_at_caller(function()
			Scope.publish(function() return false end, backend("de", { k = "v" }), "de", "locale refused")
		end, "locale refused")
		for _, strings in ipairs({ {}, "text" }) do
			raises_at_caller(function()
				Scope.publish(function() end, backend("de", strings), "de", "refused")
			end, "native locale strings are unavailable")
		end
	end)
end)
