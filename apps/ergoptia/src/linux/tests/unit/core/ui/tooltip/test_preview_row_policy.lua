--- tests/unit/core/ui/tooltip/test_preview_row_policy.lua

--- ==============================================================================
--- MODULE: Preview Rows, Toggles And Policy (Linux)
--- DESCRIPTION:
--- What a preview says: the text of a row and its masking, the key that
--- validates it, its colour and glyph, how many rows fit, and which candidate's
--- category decides whether the bubble may appear at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.ui.preview_fixture")

local candidate = Fixture.candidate
local FIELDS = "hotstrings.engine.catalogue.personal_info_fields"
local MAGIC_KEY = "hotstrings.engine.magic_key"
local BULLETS = ("•"):rep(8)

--- Runs a body while requiring a module raises a given value.
--- @param name string
--- @param failure any
--- @param body function
local function while_missing(name, failure, body)
	local loaded, preload = package.loaded[name], package.preload[name]
	package.loaded[name] = nil
	package.preload[name] = function() error(failure, 0) end
	local ok, err = pcall(body)
	package.loaded[name], package.preload[name] = loaded, preload
	if not ok then error(err, 0) end
end

--- A callable table: not a function, though a call to it would work.
--- @param result any What a call answers.
--- @return table value
--- @return table calls One entry per call.
local function callable(result)
	local calls = {}
	return setmetatable({}, { __call = function() calls[#calls + 1] = true; return result end }), calls
end





-- =============================
-- =============================
-- ======= 1/ Row Fields =======
-- =============================
-- =============================

helpers.describe("preview rows: what a row holds", function()
	helpers.it("carries the text, the validating key, the state, the colour and the glyph", function()
		Fixture.run(nil, function(preview, state)
			state.answer = function() return { color = "#ff0000", glyph = "✎", glyph_name_key = "glyph.name" } end
			local rows = preview.build_rows({ candidate("one"), candidate("two", { fires = false, blocked = true }),
				candidate("three", { fires = false }) }, { kind = "star" })
			local red = { red = 1, green = 0, blue = 0 }
			--- The row expected for a text and its state.
			local function row(text, dimmed, struck)
				return { text = text, label = "★ (ù)", dimmed = dimmed, struck = struck, accent = red,
					glyph = "✎", glyph_name_key = "glyph.name" }
			end
			helpers.assert_eq(rows, { row("one", false, false), row("two", true, true), row("three", true, false) })
			helpers.assert_eq(preview.build_rows({ candidate("one") }, { kind = "autocorrect" })[1].label, "↵")
		end)
	end)

	helpers.it("dims only what is known not to fire and strikes only what is known to be blocked", function()
		Fixture.run(nil, function(preview)
			local unknown = candidate("one", { blocked = true })
			unknown.fires = nil
			local rows = preview.build_rows({ unknown, candidate("two", { blocked = true }),
				candidate("three", { fires = false, blocked = 1 }) })
			helpers.assert_eq({ rows[1].dimmed, rows[1].struck }, { false, false })
			helpers.assert_eq({ rows[2].dimmed, rows[2].struck }, { false, false })
			helpers.assert_eq({ rows[3].dimmed, rows[3].struck }, { true, false })
		end)
	end)

	helpers.it("lists six rows, or the number asked for, in the engine's order", function()
		Fixture.run(nil, function(preview)
			local many = {}
			for index = 1, 8 do many[index] = candidate("row " .. index) end
			local rows = preview.build_rows(many)
			helpers.assert_eq({ #rows, rows[1].text, rows[6].text }, { 6, "row 1", "row 6" })
			helpers.assert_eq(#preview.build_rows(many, { max_rows = 2 }), 2)
			helpers.assert_eq(#preview.build_rows(many, { max_rows = 7 }), 7)
			helpers.assert_eq(preview.build_rows(nil), {})
		end)
	end)

	helpers.it("falls back to the terminator label when the magic key cannot be read", function()
		Fixture.run(nil, function(preview)
			--- The label of a row the magic key validates.
			local function label() return preview.build_rows({ candidate("one") }, { kind = "star" })[1].label end
			while_missing(MAGIC_KEY, { display = function() return "wrong" end }, function()
				helpers.assert_eq(label(), "↵", "a module that failed to load is not asked")
			end)
			package.loaded[MAGIC_KEY] = {}
			helpers.assert_eq(label(), "↵")
			package.loaded[MAGIC_KEY] = { display = (callable("wrong")) }
			helpers.assert_eq(label(), "↵")
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Masking =======
-- ==========================
-- ==========================

helpers.describe("preview rows: the text shown for a value", function()
	helpers.it("shows what an output with keys types, and an output without as it is written", function()
		Fixture.run(nil, function(preview)
			local rows = preview.build_rows({ candidate("a{Left}b", { has_key_tokens = true }), candidate("a{Left}b"),
				{ has_key_tokens = true, group = "autocorrection", fires = true } })
			helpers.assert_eq(rows[1].text, "ab")
			helpers.assert_eq(rows[2].text, "a{Left}b")
			helpers.assert_nil(rows[3].text, "a candidate without an output has no text to parse")
		end)
	end)

	helpers.it("asks the classifier for each declared field, one by one", function()
		Fixture.run(nil, function(preview)
			local asked = {}
			package.loaded[FIELDS] = { for_preview = function(value, field)
				asked[#asked + 1] = { value, field }
				return "<" .. value .. ">"
			end }
			--- The text of the row of one candidate.
			local function text(fields) return preview.build_rows({ candidate("whole", fields) })[1].text end
			helpers.assert_eq(text({ parts = { "12", "34" }, fields = { "iban", "phone" } }), "<12> ⇥ <34>")
			helpers.assert_eq(text({ parts = { "56" }, fields = { "bic" } }), "<56>", "one part is a row of parts too")
			helpers.assert_eq(text({ field = "iban" }), "<whole>")
			helpers.assert_eq(text({ field = "bic", parts = {}, fields = {} }), "<whole>", "no part: the value is masked whole")
			helpers.assert_eq(text({ field = "bic", parts = { "12" } }), "<whole>", "parts without their fields are not a row")
			helpers.assert_eq(text({ field = "bic", fields = { "iban" } }), "<whole>")
			helpers.assert_eq(asked, { { "12", "iban" }, { "34", "phone" }, { "56", "bic" }, { "whole", "iban" }, { "whole", "bic" },
				{ "whole", "bic" }, { "whole", "bic" } })
		end)
	end)

	helpers.it("asks nothing for a value without a field or a field without a text", function()
		Fixture.run(nil, function(preview)
			local asked = 0
			package.loaded[FIELDS] = { for_preview = function() asked = asked + 1; return "masked" end }
			local rows = preview.build_rows({ candidate("plain"), candidate("x", { replacement = 42, field = "iban" }) })
			helpers.assert_eq({ rows[1].text, rows[2].text, asked }, { "plain", 42, 0 })
		end)
	end)

	helpers.it("withholds a personal value when the classifier cannot be used, and says so", function()
		Fixture.run(nil, function(preview, state)
			--- The text of a personal value.
			local function text() return preview.build_rows({ candidate("FR76 1234", { field = "iban" }) })[1].text end
			while_missing(FIELDS, { for_preview = function(value) return value end }, function()
				helpers.assert_eq(text(), BULLETS, "a classifier that failed to load is not asked")
			end)
			package.loaded[FIELDS] = {}
			helpers.assert_eq(text(), BULLETS)
			package.loaded[FIELDS] = { for_preview = (callable("FR76 1234")) }
			helpers.assert_eq(text(), BULLETS)
			helpers.assert_eq(Fixture.logged(state, "error"), 3)
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Colours And Glyph =======
-- ====================================
-- ====================================

helpers.describe("preview rows: colour and glyph", function()
	helpers.it("reads them from the family's category, and the user's own pack from itself", function()
		Fixture.run(nil, function(preview, state)
			for _, case in ipairs({ { "star", "words", "magickey" }, { "autocorrect", "words", "autocorrection" },
				{ "ai", "words", "personal" }, { "star", "personal", "personal" }, { nil, "personal", "personal" } }) do
				state.resolved = {}
				preview.build_rows({ candidate("one", { group = case[2] }) }, { kind = case[1] })
				helpers.assert_eq(state.resolved, { { group = case[3] } }, tostring(case[1]) .. " / " .. case[2])
			end
			state.resolved = {}
			local row = preview.build_rows({ candidate("one") }, {})[1]
			helpers.assert_nil(row.accent)
			helpers.assert_eq(#state.resolved, 0, "a row of no family has no category to read")
		end)
	end)

	helpers.it("shows each of the two only while its own toggle is on", function()
		for _, case in ipairs({ { true, true }, { true, false }, { false, true }, { false, false } }) do
			Fixture.run(nil, function(preview, state)
				state.answer = function() return { color = "#0000ff", glyph = "✎", glyph_name_key = "glyph.name" } end
				preview.set_enabled("colored", case[1])
				preview.set_enabled("glyphs", case[2])
				local row = preview.build_rows({ candidate("one") }, { kind = "star" })[1]
				local name = tostring(case[1]) .. " / " .. tostring(case[2])
				helpers.assert_eq(row.accent, case[1] and { red = 0, green = 0, blue = 1 } or nil, name)
				helpers.assert_eq(row.glyph, case[2] and "✎" or nil, name)
				helpers.assert_eq(row.glyph_name_key, case[2] and "glyph.name" or nil, name)
				helpers.assert_eq(#state.resolved, (case[1] or case[2]) and 1 or 0, name .. ": lookups")
			end)
		end
	end)

	helpers.it("leaves a row plain when the category's style cannot be read", function()
		Fixture.run(nil, function(preview, state)
			--- The accent and the glyph of one row.
			local function style()
				local row = preview.build_rows({ candidate("one") }, { kind = "star" })[1]
				return { accent = row.accent, glyph = row.glyph, name = row.glyph_name_key }
			end
			state.answer = function() error({ color = "#ff0000", glyph = "✎" }, 0) end
			helpers.assert_eq(style(), {}, "a lookup that raised")
			state.answer = function() return 5 end
			helpers.assert_eq(style(), {}, "a result that is no table")
			state.answer = function() return { color = 5, glyph = 5, glyph_name_key = "glyph.name" } end
			helpers.assert_eq(style(), {}, "fields of the wrong type")
			state.answer = function() return { color = "#ff0000" } end
			helpers.assert_eq(style(), { accent = { red = 1, green = 0, blue = 0 } }, "a category without a glyph")
			local resolve, calls = callable({ color = "#ff0000", glyph = "✎" })
			preview.init({ style = Fixture.STYLE, config = { resolve = resolve } })
			helpers.assert_eq({ style(), #calls }, { {}, 0 }, "a resolver that is no function")
			preview.init({ style = Fixture.STYLE })
			helpers.assert_eq(style(), {}, "no configuration")
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 4/ Toggles And Policy =======
-- =====================================
-- =====================================

helpers.describe("preview toggles", function()
	helpers.it("start on, take any truthy value as on and refuse an unknown name", function()
		Fixture.run(nil, function(preview, state)
			for _, name in ipairs({ "star", "autocorrect", "ai", "colored", "glyphs", "announce" }) do
				helpers.assert_eq(preview.is_enabled(name), true, name)
				preview.set_enabled(name, nil)
				helpers.assert_eq(preview.is_enabled(name), false, name)
				preview.set_enabled(name, 1)
				helpers.assert_eq(preview.is_enabled(name), true, name)
			end
			helpers.assert_eq(state.announced, { false, true }, "the renderer is told of the announcements alone")
			helpers.assert_eq({ Fixture.logged(state, "debug"), Fixture.logged(state, "error") }, { 12, 0 })
			preview.set_enabled("unknown", true)
			helpers.assert_eq(preview.is_enabled("unknown"), false)
			helpers.assert_eq({ Fixture.logged(state, "debug"), Fixture.logged(state, "error") }, { 12, 1 })
			helpers.assert_eq(state.logs[1].source, "core.ui.ui.tooltip.preview", "a message names the module it comes from")
		end)
	end)

	helpers.it("gate the preview of their own kind only", function()
		Fixture.run(nil, function(preview, state)
			preview.set_enabled("star", false)
			helpers.assert_eq(preview.show({ candidate("one") }, "star"), false)
			helpers.assert_eq(preview.request({ candidate("one") }, "star"), false)
			helpers.assert_eq(#state.shows, 0)
			helpers.assert_eq(preview.show({ candidate("one") }, "autocorrect"), true)
			helpers.assert_eq(preview.show({ candidate("one") }), true, "a preview of no kind has no toggle")
			helpers.assert_eq(preview.request({ candidate("one") }), true)
		end)
	end)
end)

helpers.describe("preview policy", function()
	helpers.it("is asked for the candidate that will fire first, else for the first one", function()
		Fixture.run(nil, function(preview, state)
			preview.set_enabled("colored", false)
			preview.set_enabled("glyphs", false)
			local silent = { fires = false, group = "a", section = "a1" }
			for _, case in ipairs({
				{ { candidate("1", silent), candidate("2", { group = "b", section = "b1" }), candidate("3", { group = "c" }) }, "b", "b1" },
				{ { candidate("1", silent), candidate("2", { fires = false, group = "b" }) }, "a", "a1" },
			}) do
				state.resolved = {}
				helpers.assert_eq(preview.show(case[1], "star"), true)
				helpers.assert_eq(state.resolved, { { group = case[2], section = case[3] }, { group = case[2], section = case[3] } },
					"the policy, then the lifetime, are those of the leading candidate")
			end
		end)
	end)

	helpers.it("hides what no valid answer allows, and reports it", function()
		Fixture.run(nil, function(preview, state)
			preview.set_enabled("colored", false)
			preview.set_enabled("glyphs", false)
			--- Shows one candidate and checks that it is refused.
			local function refused(name, errors, fields)
				state.logs = {}
				helpers.assert_eq(preview.show({ candidate("one", fields) }, "star"), false, name)
				helpers.assert_eq(#state.shows, 0, name)
				helpers.assert_eq(Fixture.logged(state, "error"), errors, name)
			end
			state.answer = function() return { show_tooltip = false } end
			refused("a silenced section", 0)
			helpers.assert_eq({ preview.show({}, "star"), #state.logs }, { false, 0 }, "no candidate is no fault of the policy")
			state.answer = function() error("cascade lost", 0) end
			refused("a policy that raised a text", 1)
			helpers.assert_contains(state.logs[1].text, "cascade lost", "the report gives the cause")
			state.answer = function() error({ show_tooltip = true }, 0) end
			refused("a policy that raised", 1)
			state.answer = function() return 5 end
			refused("a policy that is no table", 1)
			state.answer = function() return { show_tooltip = "yes" } end
			refused("an answer that is no boolean", 1)
			state.answer = function() return { show_tooltip = true } end
			state.resolved = {}
			refused("a candidate of no category", 1, { group = false })
			helpers.assert_eq(state.resolved, {}, "no category, no question")
			local resolve, calls = callable({ show_tooltip = true })
			preview.init({ style = Fixture.STYLE, config = { resolve = resolve } })
			refused("a resolver that is no function", 1)
			helpers.assert_eq(#calls, 0)
			preview.init({ style = Fixture.STYLE })
			refused("no configuration", 1)
		end)
	end)
end)
