--- common/tests/lua/i18n/helpers_mutation_contract.lua

--- ==============================================================================
--- MODULE: Locale Scope, Label And Product Name Contract
--- DESCRIPTION:
--- Exact behaviour of the three small shared i18n modules: the readiness and
--- publication checks of the locale scope, the localised « label: value » row,
--- and the product placeholders of a catalogue.
--- ==============================================================================

local Scope = require("core.i18n.engine.scope")
local LabelValue = require("core.i18n.engine.label_value")
local ProductNames = require("core.i18n.engine.product_names")
local Names = require("core.text._generated.identifiers").product_names

local BACKEND = "core.i18n.engine.locale"

--- Runs a case with a registered fake backend.
--- @param case function Receives the backend and its recorded state.
local function with_backend(case)
	local state = { locale = "de", strings = { a = "b" } }
	local backend = {
		current_locale = function() return state.locale end,
		all = function() return state.strings end,
	}
	local previous = package.loaded[BACKEND]
	package.loaded[BACKEND] = backend
	local ok, detail = xpcall(function() case(backend, state) end, debug.traceback)
	package.loaded[BACKEND] = previous
	if not ok then error(detail, 0) end
end

--- Captures the message a call raises.
local function raised(helpers, call)
	local ok, detail = pcall(call)
	helpers.assert_eq(ok, false, "the call must raise")
	return tostring(detail)
end

local function register_scope_cases(helpers)
	helpers.describe("locale scope: readiness", function()
		helpers.it("is ready on the registered backend, admitted, on the published locale, with strings", function()
			with_backend(function(backend)
				helpers.assert_eq(Scope.ready(backend, "de", true), true)
			end)
		end)

		helpers.it("is not ready when any one condition fails", function()
			with_backend(function(backend, state)
				helpers.assert_eq(Scope.ready(backend, "de", false), false)
				helpers.assert_eq(Scope.ready(backend, "de", nil), false)
				helpers.assert_eq(Scope.ready(backend, "en", true), false)
				state.strings = {}
				helpers.assert_eq(Scope.ready(backend, "de", true), false)
				state.strings = nil
				helpers.assert_eq(Scope.ready(backend, "de", true), false)
				state.strings = "de"
				helpers.assert_eq(Scope.ready(backend, "de", true), false)
			end)
		end)

		helpers.it("never reads a replaced backend as ready", function()
			with_backend(function(backend)
				package.loaded[BACKEND] = { current_locale = backend.current_locale, all = backend.all }
				helpers.assert_eq(Scope.ready(backend, "de", true), false)
			end)
		end)
	end)

	helpers.describe("locale scope: publication", function()
		helpers.it("hands the locale to the setter and accepts a nil or true answer", function()
			with_backend(function(backend)
				for _, answer in ipairs({ { nil }, { true } }) do
					local calls = {}
					Scope.publish(function(...) calls[#calls + 1] = { ... }; return answer[1] end, backend, "de", "refused")
					helpers.assert_eq(calls, { { "de" } })
				end
			end)
		end)

		helpers.it("raises the refusal at its caller when the setter answers false", function()
			with_backend(function(backend)
				local detail = raised(helpers, function()
					Scope.publish(function() return false end, backend, "de", "the driver refused")
				end)
				helpers.assert_contains(detail, "helpers_mutation_contract.lua")
				helpers.assert_contains(detail, ": the driver refused")
			end)
		end)

		helpers.it("raises when the published locale has no strings", function()
			with_backend(function(backend, state)
				local cases = { {}, "text", false }
				for _, strings in ipairs(cases) do
					state.strings = strings
					local detail = raised(helpers, function()
						Scope.publish(function() return true end, backend, "de", "refused")
					end)
					helpers.assert_contains(detail, "helpers_mutation_contract.lua")
					helpers.assert_contains(detail, ": native locale strings are unavailable")
				end
			end)
		end)
	end)
end

local function register_label_value_cases(helpers)
	helpers.describe("label and value row", function()
		local function template(text)
			local asked = {}
			return function(key) asked[#asked + 1] = key; return text end, asked
		end

		helpers.it("fills the locale's template from the one shared key", function()
			local get, asked = template("{1} : {2}")
			helpers.assert_eq(LabelValue.compose(get, "Délai", "5 ms"), "Délai : 5 ms")
			helpers.assert_eq(asked, { "common.label_value" })
			helpers.assert_eq(LabelValue.KEY, "common.label_value")
		end)

		helpers.it("follows the slot numbers, not their order, and returns one value", function()
			local get = template("{2} ← {1} ({1}) {3} {name}")
			helpers.assert_eq({ LabelValue.compose(get, "a", "b") }, { "b ← a (a) {3} {name}" })
		end)

		helpers.it("treats both texts as literal data", function()
			local get = template("{1}: {2}")
			helpers.assert_eq(LabelValue.compose(get, "{2} 50%", "%1 {1}"), "{2} 50%: %1 {1}")
			helpers.assert_eq(LabelValue.compose(get, 3, 250), "3: 250")
		end)

		helpers.it("keeps the value with a plain colon when no catalogue holds the key", function()
			local get = template("common.label_value")
			helpers.assert_eq(LabelValue.compose(get, "Delay", 5), "Delay: 5")
		end)

		helpers.it("refuses a template that lost a slot, naming the key and the template", function()
			for _, case in ipairs({ { "{1} only", "{1} only" }, { "{2} only", "{2} only" }, { "", "" },
				{ false, "false" }, { 12, "12" } }) do
				local get = template(case[1])
				local detail = raised(helpers, function()
					local text = LabelValue.compose(get, "a", "b")
					return text
				end)
				helpers.assert_contains(detail, "helpers_mutation_contract.lua")
				helpers.assert_contains(detail, ": locale key common.label_value does not hold {1} and {2}: " .. case[2])
			end
		end)
	end)
end

local function register_product_name_cases(helpers)
	helpers.describe("product placeholders", function()
		helpers.it("fills names with digits and underscores, returning one value", function()
			helpers.assert_eq({ ProductNames.fill("{@app}/{@layout_plus}/{@app}") },
				{ Names.app .. "/" .. Names.layout_plus .. "/" .. Names.app })
			helpers.assert_eq({ ProductNames.fill("plain {1}") }, { "plain {1}" })
		end)

		helpers.it("leaves what is not a placeholder as typed", function()
			for _, text in ipairs({ "{@App}", "{@}", "{@_app}", "{@1}", "{ @app}", "@app", "{app}", "{@app" }) do
				helpers.assert_eq(ProductNames.fill(text), text)
			end
		end)

		helpers.it("refuses every unknown name, digits included", function()
			for _, name in ipairs({ "nope", "app2", "app_x" }) do
				local detail = raised(helpers, function() ProductNames.fill("x {@" .. name .. "}") end)
				helpers.assert_contains(detail, ": unknown product placeholder {@" .. name .. "}")
			end
		end)

		helpers.it("raises the unknown name at the caller of fill", function()
			local detail = raised(helpers, function()
				local text = ProductNames.fill("{@nope}")
				return text
			end)
			helpers.assert_contains(detail, "helpers_mutation_contract.lua")
		end)

		helpers.it("fills a catalogue in place and keeps values that are not text", function()
			local nested = { "{@app}" }
			local catalogue = { a = "{@app}", b = 4, c = false, d = nested, e = "{@layout}" }
			local filled = ProductNames.fill_catalogue(catalogue)
			helpers.assert_true(rawequal(filled, catalogue))
			helpers.assert_eq(catalogue, { a = Names.app, b = 4, c = false, d = { "{@app}" }, e = Names.layout })
			helpers.assert_true(rawequal(catalogue.d, nested))
		end)
	end)
end

return function(helpers)
	register_scope_cases(helpers)
	register_label_value_cases(helpers)
	register_product_name_cases(helpers)
end
