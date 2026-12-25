--- tests/unit/ai/engine/remote/test_url_template_mutation.lua

--- ==============================================================================
--- MODULE: API URL Template Pins
--- DESCRIPTION:
--- Pins the bounds, the refusal texts and the return shapes of
--- _shared/ai/engine/api/url_template.lua beyond the shared vectors.
--- ==============================================================================

local helpers = require("tests.helpers")

local Template = require("ai.engine.api.url_template")

--- @return table block A usable optional_address block, with the given overrides.
local function block(overrides)
	local out = { field = "f_1", template = "https://{f_1}/v1", host_suffix = ".ex-1.com" }
	for key, value in pairs(overrides or {}) do out[key] = value end
	return out
end





-- ============================================
-- ============================================
-- ======= 1/ Placeholders and values =========
-- ============================================
-- ============================================

helpers.describe("url_template placeholders and values", function()
	helpers.it("publishes the value bound", function()
		helpers.assert_eq(Template.MAX_VALUE_LENGTH, 253)
	end)

	helpers.it("answers a boolean about a remaining placeholder", function()
		helpers.assert_eq(Template.has_placeholder("a{"), true)
		helpers.assert_eq(Template.has_placeholder("{a}"), true)
		helpers.assert_eq(Template.has_placeholder("a}"), false)
		helpers.assert_eq(Template.has_placeholder(""), false)
		helpers.assert_eq(Template.has_placeholder(nil), false)
		helpers.assert_eq(Template.has_placeholder({}), false)
	end)

	helpers.it("lists names with digits and underscores, in order, each once", function()
		local fields, reason = Template.fields("{b_2}/{a}/{b_2}/{_}")
		helpers.assert_eq(fields, { "b_2", "a", "_" })
		helpers.assert_nil(reason)
	end)

	helpers.it("gives no field and no reason for a value that is not a template", function()
		for _, value in ipairs({ 5, {}, false }) do
			local fields, reason = Template.fields(value)
			helpers.assert_eq(fields, {})
			helpers.assert_nil(reason)
		end
	end)

	helpers.it("says why a stray brace is malformed", function()
		for _, template in ipairs({ "{}", "{a}{", "{a}}", "{a-b}", "{A}", "{ a }" }) do
			local fields, reason = Template.fields(template)
			helpers.assert_eq(fields, {}, template)
			helpers.assert_eq(reason, "a brace outside a {name} placeholder", template)
		end
	end)

	helpers.it("bounds a value and its alphabet", function()
		helpers.assert_eq(Template.valid_value("a"), true)
		helpers.assert_eq(Template.valid_value("7"), true)
		helpers.assert_eq(Template.valid_value("A.b_c-9"), true)
		helpers.assert_eq(Template.valid_value(string.rep("a", 253)), true)
		helpers.assert_eq(Template.valid_value(string.rep("a", 254)), false)
		for _, value in ipairs({ "", "_a", "-a", ".a", "a\n", "a/b", "a:1", "a+b", "a{b" }) do
			helpers.assert_eq(Template.valid_value(value), false, string.format("%q", value))
		end
		helpers.assert_eq(Template.valid_value(12), false)
		helpers.assert_eq(Template.valid_value(nil), false)
	end)
end)





-- ============================================
-- ============================================
-- ======= 2/ Expansion =======================
-- ============================================
-- ============================================

helpers.describe("url_template.expand", function()
	helpers.it("returns the filled address alone, ignoring extra values", function()
		local url, field = Template.expand("https://{a}.x/{b}/{a}", { a = "one", b = "two", c = "no" })
		helpers.assert_eq(url, "https://one.x/two/one")
		helpers.assert_nil(field)
		helpers.assert_eq(select("#", Template.expand("https://{a}.x", { a = "v" })), 2)
	end)

	helpers.it("names the first placeholder, in template order, without a usable value", function()
		local url, field = Template.expand("{z}.{y}.{x}", { z = "ok", y = "no way" })
		helpers.assert_nil(url)
		helpers.assert_eq(field, "y")
	end)

	helpers.it("requires a template, values and well-formed braces", function()
		local cases = {
			{ nil, {}, "api_url_template.expand requires a template" },
			{ 3, {}, "api_url_template.expand requires a template" },
			{ "https://x", nil, "api_url_template.expand requires values" },
			{ "https://x", "v", "api_url_template.expand requires values" },
			{ "https://{a}/}", { a = "v" }, "api_url_template.expand: a brace outside a {name} placeholder" },
		}
		for _, case in ipairs(cases) do
			local err = helpers.assert_throws(function() Template.expand(case[1], case[2]) end)
			helpers.assert_contains(tostring(err), case[3])
		end
	end)
end)





-- ============================================
-- ============================================
-- ======= 3/ Optional address ================
-- ============================================
-- ============================================

helpers.describe("url_template optional address", function()
	helpers.it("accepts an absent or well-formed block", function()
		helpers.assert_nil(Template.optional_problem(nil))
		helpers.assert_nil(Template.optional_problem(block()))
	end)

	local problems = {
		{ "a boolean", false, "not an object" },
		{ "a string", "block", "not an object" },
		{ "a numeric field", block({ field = 1 }), "no field name" },
		{ "an empty field", block({ field = "" }), "no field name" },
		{ "an upper-case field", block({ field = "F" }), "no field name" },
		{ "a hyphenated field", block({ field = "f-1" }), "no field name" },
		{ "a numeric template", block({ template = 1 }), "no https template" },
		{ "a plain http template", block({ template = "http://{f_1}" }), "no https template" },
		{ "a bare scheme", block({ template = "https://" }), "no https template" },
		{ "a spaced template", block({ template = "https://{f_1} x" }), "no https template" },
		{ "a prefixed template", block({ template = "xhttps://{f_1}" }), "no https template" },
		{ "no placeholder", block({ template = "https://x/v1" }), "the template must hold its field once" },
		{ "another placeholder", block({ template = "https://{g}" }), "the template must hold its field once" },
		{ "two placeholders", block({ template = "https://{f_1}/{g}" }), "the template must hold its field once" },
		{ "a stray brace", block({ template = "https://{f_1}/}" }), "the template must hold its field once" },
		{ "a numeric suffix", block({ host_suffix = 1 }), "no host suffix" },
		{ "a suffix without a leading dot", block({ host_suffix = "ex.com" }), "no host suffix" },
		{ "a lone dot", block({ host_suffix = "." }), "no host suffix" },
		{ "a suffix with a slash", block({ host_suffix = ".ex.com/" }), "no host suffix" },
		{ "a suffix with a double dot", block({ host_suffix = ".ex..com" }), "no host suffix" },
	}
	for _, case in ipairs(problems) do
		helpers.it("refuses " .. case[1], function()
			helpers.assert_eq(Template.optional_problem(case[2]), case[3])
		end)
	end

	helpers.it("keeps the catalogue address for an empty value", function()
		helpers.assert_eq(Template.optional_url(block(), ""), "")
	end)

	helpers.it("returns one address for a host under the suffix, without case", function()
		local optional = block({ host_suffix = ".Ex-1.com" })
		helpers.assert_eq(Template.optional_url(optional, "ws.eX-1.COM"), "https://ws.eX-1.COM/v1")
		helpers.assert_eq(Template.optional_url(block(), "a.ex-1.com"), "https://a.ex-1.com/v1")
		helpers.assert_eq(select("#", Template.optional_url(block(), "a.ex-1.com")), 1)
	end)

	for _, value in ipairs({ "ex-1.com", ".ex-1.com", "a..b.ex-1.com", "a b.ex-1.com", "a.ex-1.org",
		"a.ex-1.com.evil", "a/.ex-1.com", "x" }) do
		helpers.it("refuses the value " .. value, function()
			helpers.assert_nil(Template.optional_url(block(), value))
		end)
	end
end)
