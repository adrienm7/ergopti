--- tests/unit/hotstrings/engine/template/test_documents_and_lines.lua

--- ==============================================================================
--- MODULE: Hotstring Template HTML, JSON And Lines
--- DESCRIPTION:
--- What the HTML, JSON and line filters type: comments and character references
--- at their limits, hidden elements, table cells, and the order and the final
--- line break of a list of lines.
--- ==============================================================================

local helpers = require("tests.helpers")

local Filters = require("hotstrings.engine.template.filters")

local engine = require("hotstrings.engine.template.entry")
	.load_engine(require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"))

local function apply(name, value, node)
	local filter = { name = name }
	for key, field in pairs(node or {}) do filter[key] = field end
	return Filters.apply(engine.registry, filter, value, { lang = "en" })
end

local function each(name, cases)
	for _, case in ipairs(cases) do helpers.assert_eq(apply(name, case[1]), case[2], name .. " of " .. case[1]) end
end

helpers.describe("template filters: HTML and JSON (hotstring-templates)", function()
	helpers.it("ends a comment at its first closing mark", function()
		each("strip_html", { { "a<!---->b", "ab" }, { "x<!--->a-->b", "xb" }, { "a<!--x>y-->b", "ab" } })
	end)

	helpers.it("decodes a character reference up to its limits and keeps any other", function()
		each("strip_html", {
			{ "&#x000041;", "A" }, { "&#x0000041;", "&#x0000041;" }, { "&#0000065;", "A" }, { "&#00000065;", "&#00000065;" },
			{ "&#x10FFFF;", "\244\143\191\191" }, { "&#x110000;", "&#x110000;" }, { "&#xD800;", "&#xD800;" },
			{ "&#xDFFF;", "&#xDFFF;" }, { "&#xE000;", "\238\128\128" }, { "&#0;", "&#0;" },
		})
	end)

	helpers.it("lays out cells, breaks and unfinished hidden elements", function()
		each("strip_html", {
			{ "<table><tr><th>a</th><th>b</th></tr></table>", "a\tb" }, { "a<BR>b", "a\nb" },
			{ "a<script>b", "a" }, { "a<style>x</style>b", "ab" },
		})
	end)

	helpers.it("escapes control characters for JSON and keeps the delete character", function()
		each("json_escape", { { "\31", "\\u001f" }, { "\1a", "\\u0001a" }, { "\127", "\127" }, { "a\"\\\n", "a\\\"\\\\\\n" } })
	end)
end)

helpers.describe("template filters: lines (hotstring-templates)", function()
	helpers.it("keeps the final line break and adds none", function()
		each("sort_lines", { { "b\na\n", "a\nb\n" }, { "a\n", "a\n" }, { "", "" } })
		each("unique_lines", { { "a\n", "a\n" }, { "", "" } })
		each("count_lines", { { "", "0" }, { "a\n", "1" }, { "a\nb", "2" } })
	end)

	helpers.it("sorts by letters first, then by code point, a shorter line before", function()
		each("sort_lines", {
			{ "ab\naa", "aa\nab" }, { "ab\na", "a\nab" }, { "a\nB", "a\nB" }, { "b\nB\na", "a\nB\nb" },
		})
		local same = string.rep("same\n", 40) .. "same"
		helpers.assert_eq(apply("sort_lines", same), same)
	end)
end)
