--- tests/unit/hotstrings/engine/common/language/test_magic_key_character.lua

--- The magic key's default for the layout that types, and how every text shows
--- the configured character beside the marker.
local helpers = require("tests.helpers")
local Rules = require("hotstrings.engine.magic_key_rules")

local function data()
	return { marker = "★", display_format = "★ ({char})", literal_marker_keys = { "keep.me" },
		layout_families = { { id = "az", base = { KeyQ = "a", KeyW = "z" }, default_char = "ù" },
			{ id = "qw", base = { KeyQ = "q" }, default_char = ";" } } }
end

helpers.describe("common magic key: the shared data", function()
	helpers.it("refuses incomplete data, naming what is missing", function()
		helpers.assert_contains(helpers.assert_throws(function() Rules.new(nil) end), "shared data")
		local cases = {
			{ "marker is missing", function(d) d.marker = nil end },
			{ "marker is missing", function(d) d.marker = "" end },
			{ "placeholder", function(d) d.display_format = 3 end },
			{ "placeholder", function(d) d.display_format = "★" end },
			{ "families are missing", function(d) d.layout_families = nil end },
			{ "id or base", function(d) d.layout_families[1].id = nil end },
			{ "id or base", function(d) d.layout_families[1].base = "a" end },
			{ "id or base", function(d) d.layout_families[1].base = {} end },
			{ "default character", function(d) d.layout_families[2].default_char = nil end },
			{ "default character", function(d) d.layout_families[2].default_char = "" end },
			{ "literal marker keys", function(d) d.literal_marker_keys = nil end },
			{ "not a key", function(d) d.literal_marker_keys = { 1 } end },
			{ "not a key", function(d) d.literal_marker_keys = { "" } end },
		}
		for index, case in ipairs(cases) do
			local broken = data()
			case[2](broken)
			helpers.assert_contains(helpers.assert_throws(function() Rules.new(broken) end), case[1], tostring(index))
		end
	end)

	helpers.it("takes a family only when every key it names types its character", function()
		local rules = Rules.new(data())
		local function typing(map) return function(code) return map[code] end end
		helpers.assert_eq({ rules:layout_default(typing({ KeyQ = "a", KeyW = "z" }), "★") }, { "ù", "az" })
		helpers.assert_eq({ rules:layout_default(typing({ KeyQ = "q", KeyW = "z" }), "★") }, { ";", "qw" })
		helpers.assert_eq({ rules:layout_default(typing({ KeyQ = "a" }), "★") }, { "★" })
		helpers.assert_contains(helpers.assert_throws(function() rules:layout_default(nil, "★") end), "probe")
		for _, fallback in ipairs({ 1, "" }) do
			helpers.assert_contains(helpers.assert_throws(function()
				rules:layout_default(typing({}), fallback)
			end), "manifest default")
		end
	end)

	helpers.it("shows the marker alone, or followed by the character", function()
		local rules = Rules.new(data())
		helpers.assert_eq(rules:display("★"), "★")
		helpers.assert_eq(rules:display("ù"), "★ (ù)")
		helpers.assert_throws(function() rules:display("") end)
		helpers.assert_throws(function() rules:display(nil) end)
	end)

	helpers.it("replaces every marker of a text, but keeps a literal one", function()
		local rules = Rules.new(data())
		helpers.assert_eq(rules:display_text("★a★b", ";"), "★ (;)a★ (;)b")
		helpers.assert_eq(rules:display_text("x ★", ";", "other.key"), "x ★ (;)")
		helpers.assert_eq(rules:display_text("x ★", ";", "keep.me"), "x ★")
		helpers.assert_eq(rules:display_text("no marker", ";"), "no marker")
		helpers.assert_eq(rules:display_text("x ★", "★"), "x ★")
		helpers.assert_eq(rules:display_text(12, ";"), 12)
		helpers.assert_nil(rules:display_text(nil, ";"))
	end)
end)
