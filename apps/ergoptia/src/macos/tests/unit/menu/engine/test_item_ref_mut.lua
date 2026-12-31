--- tests/unit/menu/engine/test_item_ref_mut.lua

--- ==============================================================================
--- MODULE: Menu Item Reference Behaviour
--- DESCRIPTION:
--- Parsing limits, manifest resolution over a small hand-written manifest,
--- tree search, run outcomes, the picker tree and the end-to-end execution
--- with its exact log lines and notices.
--- ==============================================================================

local helpers = require("tests.helpers")

local Ref = require("menu.engine.item_ref")

-- The macOS harness installs the real timing registry on demand; Linux loads it itself.
if helpers.provide_timings then helpers.provide_timings() end

-- =================================
-- =================================
-- ======= 1/ Grammar ==============
-- =================================
-- =================================

helpers.describe("menu item ref: tables and parsing", function()

	helpers.it("publishes its closed vocabularies", function()
		helpers.assert_eq(Ref.BINDABLE_TYPES, { command = true, check = true, toggle = true, choice = true, feature = true })
		helpers.assert_eq(Ref.SWITCH_TYPES, { check = true, toggle = true, feature = true })
		helpers.assert_eq(Ref.MODES, { on = true, off = true, toggle = true })
		helpers.assert_eq(Ref.ERRORS, { "syntax", "unknown_item", "not_bindable", "mode_required",
			"mode_forbidden", "value_required", "value_forbidden", "unknown_value", "click_only" })
		helpers.assert_eq(Ref.REFUSALS, { "hidden", "not_shown", "per_entry", "entry_gone", "greyed" })
	end)

	helpers.it("accepts a reference of exactly the byte limit and refuses one more", function()
		local limit = Ref.max_ref_bytes()
		helpers.assert_eq(limit, require("core.timing.engine.timings").count("limits", "menu_item_ref_bytes"))
		local fit = "m/" .. string.rep("a", limit - 2)
		helpers.assert_eq(Ref.parse(fit).row, string.rep("a", limit - 2))
		local ref, code = Ref.parse(fit .. "a")
		helpers.assert_nil(ref)
		helpers.assert_eq(code, "syntax")
	end)

	helpers.it("splits menu key, row, mode and value", function()
		helpers.assert_eq(Ref.parse("menu_2/row.a_B"), { menu_key = "menu_2", row = "row.a_B" })
		helpers.assert_eq(Ref.parse("m/r:on"), { menu_key = "m", row = "r", mode = "on" })
		helpers.assert_eq(Ref.parse("m/r:off"), { menu_key = "m", row = "r", mode = "off" })
		helpers.assert_eq(Ref.parse("m/r:toggle"), { menu_key = "m", row = "r", mode = "toggle" })
		helpers.assert_eq(Ref.parse("m/r=a=b:c"), { menu_key = "m", row = "r", value = "a=b:c" })
		helpers.assert_eq(Ref.parse("m/9r"), { menu_key = "m", row = "9r" })
		helpers.assert_eq(Ref.parse("m/_r"), { menu_key = "m", row = "_r" })
	end)

	helpers.it("refuses every other shape", function()
		for _, text in ipairs({ "", "m", "/r", "m/", "M/r", "1m/r", "m-x/r", "m/r=", "m/=v", "m/r:maybe",
			"m/r:", "m/r:ON", "m/.r", "m/r r", "m/r-x", "m/r\n", "m/r=a\tb", "m/a:on:off" }) do
			local ref, code = Ref.parse(text)
			helpers.assert_nil(ref, "accepted " .. text)
			helpers.assert_eq(code, "syntax", text)
		end
		helpers.assert_eq({ Ref.parse(nil) }, { nil, "syntax" })
		helpers.assert_eq({ Ref.parse(5) }, { nil, "syntax" })
	end)

	helpers.it("builds the tag of a row and of one choice", function()
		helpers.assert_eq(Ref.row_key({ menu_key = "m", row = "r" }), "m/r")
		helpers.assert_eq(Ref.row_key({ menu_key = "m", row = "r", value = "v" }), "m/r=v")
		helpers.assert_eq(Ref.row_key({ menu_key = "m", row = "r", mode = "on" }), "m/r")
	end)
end)

-- ===================================
-- ===================================
-- ======= 2/ Manifest ===============
-- ===================================
-- ===================================

local ROOT = {
	m = {
		{ type = "command", id = "go", i18n = "go.title" },
		{ type = "check", id = "flag" },
		{ type = "toggle", id = "tog" },
		{ type = "feature", path = "a.b" },
		{ type = "choice", id = "pick", choices = { { value = 1 }, { value = "x" } } },
		{ type = "choice", id = "nochoices" },
		{ type = "group", id = "grp" },
		{ type = "command", id = "only_hs", platforms = { "hs" } },
		{ type = "command", id = "grey_here", platforms = { "ahk" }, unavailable = "grey", reason_key = "why.grey" },
		{ type = "command", id = "grey_noreason", platforms = { "ahk" }, unavailable = "grey" },
		{ type = "command", id = "hide_here", platforms = { "ahk" }, unavailable = "hide", reason_key = "why.hide" },
		{ type = "check", id = "twin", platforms = { "ahk" }, unavailable = "grey", reason_key = "why.twin" },
		{ type = "command", id = "twin", platforms = { "hs" } },
		{ type = "command", id = "twin2", platforms = { "ahk" }, unavailable = "grey", reason_key = "why.grey2" },
		{ type = "check", id = "twin2", platforms = { "ahk" } },
		{ type = "command", id = "twin3", platforms = { "ahk" } },
		{ type = "check", id = "twin3", platforms = { "ahk" }, unavailable = "grey", reason_key = "why.grey3" },
		"junk",
	},
	wrapped = { rows = { { type = "command", id = "inner" } } },
	z = { { type = "command", id = "zz" }, { type = "group", id = "no" }, { type = "command" } },
	a = { { type = "check", id = "aa" } },
	meta = { version = "1" },
	text = "hello",
}

local function resolve(text, platform)
	local resolved, code = Ref.resolve(ROOT, platform or "linux", text)
	return resolved, code
end

helpers.describe("menu item ref: manifest rows", function()
	helpers.it("knows the platforms a row is drawn on", function()
		helpers.assert_eq(Ref.for_platform({}, "hs"), true)
		helpers.assert_eq(Ref.for_platform({ platforms = "hs" }, "linux"), true)
		helpers.assert_eq(Ref.for_platform({ platforms = { "ahk", "hs" } }, "hs"), true)
		helpers.assert_eq(Ref.for_platform({ platforms = { "ahk", "hs" } }, "linux"), false)
		helpers.assert_eq(Ref.for_platform({ platforms = {} }, "hs"), false)
	end)

	helpers.it("names a row by id, or by path for a feature", function()
		helpers.assert_eq(Ref.row_name({ type = "command", id = "x", path = "p" }), "x")
		helpers.assert_eq(Ref.row_name({ type = "feature", id = "x", path = "p" }), "p")
		helpers.assert_nil(Ref.row_name({ type = "feature", id = "x" }))
		helpers.assert_nil(Ref.row_name({ type = "command", path = "p" }))
		helpers.assert_nil(Ref.row_name({ type = "feature", path = 3 }))
		helpers.assert_nil(Ref.row_name({ type = "command", id = 3 }))
		helpers.assert_nil(Ref.row_name("x"))
		helpers.assert_nil(Ref.row_name(5))
	end)

	helpers.it("resolves a command with every field", function()
		local resolved, code = resolve("m/go")
		helpers.assert_nil(code)
		helpers.assert_true(resolved.item == ROOT.m[1])
		helpers.assert_eq(resolved.ref, { menu_key = "m", row = "go" })
		helpers.assert_eq(resolved.key, "m/go")
		helpers.assert_eq(resolved.type, "command")
		helpers.assert_eq(resolved.available, true)
		helpers.assert_nil(resolved.reason_key)
		helpers.assert_nil(resolved.mode)
		helpers.assert_nil(resolved.value)
	end)

	helpers.it("keeps mode and value and reads a feature by path", function()
		local resolved = resolve("m/a.b:off")
		helpers.assert_eq({ resolved.type, resolved.mode, resolved.key }, { "feature", "off", "m/a.b" })
		resolved = resolve("m/pick=1")
		helpers.assert_eq({ resolved.type, resolved.value, resolved.key }, { "choice", "1", "m/pick=1" })
		helpers.assert_eq(resolve("m/pick=x").value, "x")
		helpers.assert_eq(resolve("m/flag:on").type, "check")
		helpers.assert_eq(resolve("m/tog:toggle").type, "toggle")
	end)

	helpers.it("answers each closed refusal code", function()
		for text, code in pairs({
			["bad"] = "syntax", ["m/nothing"] = "unknown_item", ["other/go"] = "unknown_item",
			["text/go"] = "unknown_item", ["meta/go"] = "unknown_item", ["m/grp"] = "not_bindable",
			["m/flag"] = "mode_required", ["m/flag=1"] = "value_forbidden", ["m/a.b"] = "mode_required",
			["m/pick:on"] = "mode_forbidden", ["m/pick"] = "value_required", ["m/pick=2"] = "unknown_value",
			["m/nochoices=1"] = "unknown_value", ["m/go:on"] = "mode_forbidden", ["m/go=1"] = "value_forbidden",
		}) do
			local resolved, got = resolve(text)
			helpers.assert_nil(resolved, text)
			helpers.assert_eq(got, code, text)
		end
		helpers.assert_eq({ Ref.resolve(nil, "linux", "m/go") }, { nil, "unknown_item" })
	end)

	helpers.it("reads rows held under a rows field", function()
		helpers.assert_eq(resolve("wrapped/inner").key, "wrapped/inner")
	end)

	helpers.it("marks a row of another platform unavailable with its reason", function()
		local resolved = resolve("m/only_hs")
		helpers.assert_eq({ resolved.available, resolved.reason_key }, { false, "menu_command.refused.hidden" })
		helpers.assert_eq(resolve("m/only_hs", "hs").available, true)
		helpers.assert_eq(resolve("m/grey_here").reason_key, "why.grey")
		helpers.assert_eq(resolve("m/grey_noreason").reason_key, "menu_command.refused.hidden")
		helpers.assert_eq(resolve("m/hide_here").reason_key, "menu_command.refused.hidden")
	end)
end)

helpers.describe("menu item ref: manifest rows", function()
	helpers.it("takes the twin drawn on this platform, else the greyed twin", function()
		local resolved = resolve("m/twin", "hs")
		helpers.assert_eq({ resolved.type, resolved.available }, { "command", true })
		resolved = resolve("m/twin:on", "ahk")
		helpers.assert_eq({ resolved.type, resolved.available }, { "check", true })
		local greyed = resolve("m/twin:on", "linux")
		helpers.assert_eq({ greyed.type, greyed.available, greyed.reason_key }, { "check", false, "why.twin" })
		greyed = resolve("m/twin2", "linux")
		helpers.assert_eq({ greyed.type, greyed.reason_key }, { "command", "why.grey2" })
		helpers.assert_eq(resolve("m/twin2:on", "ahk").type, "check")
		greyed = resolve("m/twin3:on", "linux")
		helpers.assert_eq({ greyed.type, greyed.reason_key }, { "check", "why.grey3" })
	end)

	helpers.it("lists bindable rows by sorted menu key, in row order", function()
		local root = {
			z = ROOT.z, a = ROOT.a, meta = ROOT.meta, text = "hello", wrapped = ROOT.wrapped, size = 4,
			b = { { type = "feature", path = "p.q" }, "junk" },
		}
		-- Enough keys that an unsorted walk cannot come out in order by chance.
		for _, key in ipairs({ "c", "d", "e", "f", "g", "h", "i", "j", "k" }) do
			root[key] = { { type = "command", id = "x" } }
		end
		local rows = Ref.bindable_rows(root)
		local seen = {}
		for _, row in ipairs(rows) do seen[#seen + 1] = row.menu_key .. "/" .. row.row end
		helpers.assert_eq(seen, { "a/aa", "b/p.q", "c/x", "d/x", "e/x", "f/x", "g/x", "h/x", "i/x", "j/x", "k/x", "z/zz" })
		helpers.assert_true(rows[1].item == ROOT.a[1])
		helpers.assert_eq(Ref.bindable_rows(nil), {})
	end)
end)
