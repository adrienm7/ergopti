--- tests/unit/menu/engine/test_click_intent_mut.lua

--- ==============================================================================
--- MODULE: Menu Click Intent Contract
--- DESCRIPTION:
--- Title text, row paths, requested state and path lookup of a late click.
--- ==============================================================================

local helpers = require("tests.helpers")
local Intent = require("menu.engine.click_intent")

local function styled(text)
	return { getString = function() return text end }
end

helpers.describe("click intent: titles and paths", function()

	helpers.it("reads plain, absent, styled and other titles", function()
		helpers.assert_eq(Intent.title_text("Reload"), "Reload")
		helpers.assert_eq(Intent.title_text(nil), "")
		helpers.assert_eq(Intent.title_text(styled("Quit")), "Quit")
		helpers.assert_eq(Intent.title_text(42), "42")
		helpers.assert_eq(Intent.title_text(false), "false")
	end)

	helpers.it("falls back to tostring when a styled title gives no string", function()
		local numeric = setmetatable({ getString = function() return 5 end },
			{ __tostring = function() return "numeric-title" end })
		helpers.assert_eq(Intent.title_text(numeric), "numeric-title")
		local raising = setmetatable({ getString = function() error("boom") end },
			{ __tostring = function() return "raising-title" end })
		helpers.assert_eq(Intent.title_text(raising), "raising-title")
		local plain = setmetatable({}, { __tostring = function() return "no-method" end })
		helpers.assert_eq(Intent.title_text(plain), "no-method")
	end)

	helpers.it("reads a styled userdata title by its characters", function()
		local methods = getmetatable(io.stdout).__index
		local saved = rawget(methods, "getString")
		methods.getString = function() return "Styled userdata" end
		local ok, text = pcall(Intent.title_text, io.stdout)
		methods.getString = saved
		helpers.assert_eq(ok, true)
		helpers.assert_eq(text, "Styled userdata")
	end)

	helpers.it("builds a child path without touching the parent", function()
		local parent = { "A", "B" }
		local child = Intent.child_path(parent, styled("C"))
		helpers.assert_eq(child, { "A", "B", "C" })
		helpers.assert_eq(parent, { "A", "B" })
		helpers.assert_eq(Intent.child_path({}, nil), { "" })
	end)

	helpers.it("asks for the opposite of a checkmark only", function()
		helpers.assert_eq(Intent.desired(true), false)
		helpers.assert_eq(Intent.desired(false), true)
		helpers.assert_nil(Intent.desired(nil))
		helpers.assert_nil(Intent.desired("true"))
	end)

	helpers.it("knows when the state is already applied", function()
		helpers.assert_eq(Intent.already_applied({ checked = true }, true), true)
		helpers.assert_eq(Intent.already_applied({ checked = false }, false), true)
		helpers.assert_eq(Intent.already_applied({ checked = false }, true), false)
		helpers.assert_eq(Intent.already_applied({}, nil), false)
		helpers.assert_eq(Intent.already_applied({ checked = "x" }, "x"), false)
		helpers.assert_eq(Intent.already_applied(nil, true), false)
	end)

	helpers.it("describes a path with chevrons", function()
		helpers.assert_eq(Intent.describe({ "A", "B", "C" }), "A > B > C")
		helpers.assert_eq(Intent.describe({ "A" }), "A")
	end)

	helpers.it("validates decoded paths", function()
		helpers.assert_eq(Intent.valid_path({ "a" }), true)
		helpers.assert_eq(Intent.valid_path({ "a", "b" }), true)
		helpers.assert_eq(Intent.valid_path({}), false)
		helpers.assert_eq(Intent.valid_path("a"), false)
		helpers.assert_eq(Intent.valid_path(nil), false)
		helpers.assert_eq(Intent.valid_path({ 1 }), false)
		helpers.assert_eq(Intent.valid_path({ "a", 2 }), false)
		helpers.assert_eq(Intent.valid_path({ 1, "b" }), false)
	end)
end)

helpers.describe("click intent: finding a row", function()

	local leaf = { title = "Leaf", checked = true }
	local tree = {
		"not a row",
		{ title = "A", menu = { leaf, { title = styled("Styled") } } },
		{ title = "Twin", menu = { { title = "x" } } },
		{ title = "Twin" },
		{ title = "Solo" },
	}

	helpers.it("returns the row at a path", function()
		helpers.assert_true(Intent.find(tree, { "A", "Leaf" }) == leaf)
		helpers.assert_true(Intent.find(tree, { "Solo" }) == tree[5])
		helpers.assert_true(Intent.find(tree, { "A", "Styled" }) == tree[2].menu[2])
		helpers.assert_true(Intent.find(tree, { "A" }) == tree[2])
	end)

	helpers.it("matches nothing when absent or ambiguous at any level", function()
		helpers.assert_nil(Intent.find(tree, { "Twin" }))
		helpers.assert_nil(Intent.find(tree, { "Twin", "x" }))
		helpers.assert_nil(Intent.find(tree, { "Missing" }))
		helpers.assert_nil(Intent.find(tree, { "A", "Missing" }))
		helpers.assert_nil(Intent.find(tree, { "Solo", "Leaf" }))
		helpers.assert_nil(Intent.find(tree, { "Leaf" }))
		helpers.assert_nil(Intent.find({ { title = "A" }, { title = "A" } }, { "A" }))
	end)

	helpers.it("refuses a missing tree or path", function()
		helpers.assert_nil(Intent.find(nil, { "A" }))
		helpers.assert_nil(Intent.find("menu", { "A" }))
		helpers.assert_nil(Intent.find(tree, {}))
		helpers.assert_nil(Intent.find(tree, nil))
		helpers.assert_nil(Intent.find(tree, "A"))
	end)

	helpers.it("does not look for the missing title beyond the level that lacks it", function()
		local nested = { { title = "A", menu = { { title = "B" } } } }
		helpers.assert_nil(Intent.find(nested, { "Z", "B" }))
		helpers.assert_nil(Intent.find(nested, { "A", "B", "C" }))
	end)
end)
