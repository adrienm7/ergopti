--- tests/unit/hotstrings/engine/template/parsing/test_html_to_text.lua

--- ==============================================================================
--- MODULE: Template HTML To Text
--- DESCRIPTION:
--- What `strip_html` types from a copied page fragment: lines where a browser
--- would break them, table cells, entities, and nothing of the tags or scripts.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.template.parsing.parsing_world")

--- The text typed from an HTML clipboard.
local function read(html)
	return World.typed("{clipboard|strip_html}", html)
end

helpers.describe("strip_html: tags (hotstring-templates)", function()
	helpers.it("drops inline tags and keeps the spacing of the text", function()
		helpers.assert_eq(read("<b>a</b> <i>b</i>c"), "a bc")
	end)

	helpers.it("reads past a closing bracket inside a quoted attribute", function()
		helpers.assert_eq(read("<a title=\"x>y\">t</a>"), "t")
		helpers.assert_eq(read("<a title='x>y'>t</a>"), "t")
		helpers.assert_eq(read("<a title=\"it's>\">t</a>"), "t")
		helpers.assert_eq(read("<a title='a\">'>t</a>"), "t")
	end)

	helpers.it("keeps a tag that never ends as text", function()
		helpers.assert_eq(read("<i>a</i>x<b"), "ax<b")
	end)

	helpers.it("removes scripts and styles, not the elements named alike", function()
		helpers.assert_eq(read("<script>var s = \"<script>\";</script>ok"), "ok")
		helpers.assert_eq(read("<head><title>t</title></head>ok"), "ok")
		helpers.assert_eq(read("<header>Title</header>"), "Title")
	end)
end)

helpers.describe("strip_html: lines and cells (hotstring-templates)", function()
	helpers.it("breaks a line between blocks and leaves a blank one around paragraphs", function()
		helpers.assert_eq(read("<div>a</div><div>b</div>"), "a\nb")
		helpers.assert_eq(read("a<p>b"), "a\n\nb")
		helpers.assert_eq(read("<p>a</p><p>b</p>"), "a\n\nb")
	end)

	helpers.it("breaks at most twice for a run of <br>", function()
		helpers.assert_eq(read("a<br>b"), "a\nb")
		helpers.assert_eq(read("a<br><br><br>b"), "a\n\nb")
	end)

	helpers.it("separates the cells of a row with a tab", function()
		helpers.assert_eq(read("<table><tr><td>a</td><td>b</td></tr></table>"), "a\tb")
		helpers.assert_eq(read("<tr><th>a</th><th>b</th></tr>"), "a\tb")
		helpers.assert_eq(read("<td>a</td>b"), "a\tb")
	end)

	helpers.it("treats control characters of the source as nothing", function()
		helpers.assert_eq(read("a\1b\2c\3d"), "abcd")
	end)
end)

helpers.describe("strip_html: entities (hotstring-templates)", function()
	helpers.it("types the character of a numeric entity", function()
		helpers.assert_eq(read("&#65;&#x42;"), "AB")
		helpers.assert_eq(read("a&#160;b"), "a b")
		helpers.assert_eq(read("&#161;"), "\194\161")
	end)

	helpers.it("leaves an entity it does not know as written", function()
		helpers.assert_eq(read("&x65; &nope;"), "&x65; &nope;")
	end)
end)
