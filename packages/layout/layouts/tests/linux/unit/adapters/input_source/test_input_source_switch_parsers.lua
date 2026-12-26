--- tests/unit/layouts/adapters/input_source/test_input_source_switch_parsers.lua

--- ==============================================================================
--- MODULE: Input Source Switch — what each desktop's text means
--- DESCRIPTION:
--- The texts of gsettings, the KDE keyboard daemon, kxkbrc and setxkbmap, in
--- every shape the module reads or refuses. A list read wrong would name one
--- layout and activate another, so a text that is not understood whole is
--- refused whole.
--- ==============================================================================

local helpers = require("tests.helpers")
local Switch = require("layouts.adapters.input_source_switch")

local function no_text()
	helpers.it("reads nothing out of a missing text", function()
		for _, parser in ipairs({ "parse_gnome_sources", "parse_kde_layouts", "parse_kde_index", "parse_setxkbmap_query" }) do
			helpers.assert_eq(Switch[parser](nil), nil, parser)
			helpers.assert_eq(Switch[parser](false), nil, parser)
		end
	end)
end

local function kde_layouts()
	helpers.it("reads escaped names and any spacing of the KDE layouts", function()
		local cases = {
			{ [[([('fr', 'l\'\\', 'it\'s')],)]], { { layout = "fr", label = "l'\\", name = "it's" } } },
			{ "([ ( 'fr' , '' , 'x' ) , ('us','','y'),('de','','z')],)", {
				{ layout = "fr", label = "", name = "x" }, { layout = "us", label = "", name = "y" },
				{ layout = "de", label = "", name = "z" },
			} },
		}
		for _, case in ipairs(cases) do helpers.assert_eq(Switch.parse_kde_layouts(case[1]), case[2], case[1]) end
	end)

	helpers.it("refuses a KDE reply cut or malformed at any point", function()
		for _, text in ipairs({
			"([xfrx, '', 'n')],)", "([(xfrx, '', 'n')],)", "([x'fr', '', 'n')],)", "([(],)", "([('fr'],)", "([('fr',],)",
			"([('fr'; '', 'n')],)", "([('fr', ''; 'n')],)", "([('fr', '', 'n';],)", "([('fr', '', 'n')('us', '', 'n')],)",
			"([('fr', '', 'n');('us', '', 'n')],)", "([('fr', '', 'n)],)", "([('fr', '', 'n\\],)",
		}) do
			helpers.assert_eq(Switch.parse_kde_layouts(text), nil, text)
		end
	end)
end

local function kxkbrc()
	helpers.it("aligns the variants of kxkbrc with its layouts", function()
		local cases = {
			{ "[Layout]\nLayoutList=fr,us\nVariantList=bepo", { layouts = { "fr", "us" }, variants = { "bepo", "" } },
				"a last line without a line feed, and fewer variants than layouts" },
			{ "[Layout]\r\nLayoutList = fr \r\n", { layouts = { "fr" }, variants = { "" } }, "no variant list" },
			{ "[Other]\nLayoutList=de\n[Layout]\nLayoutList=fr\nVariantList=\n[Hotkeys]\nLayoutList=es\nVariantList=nodeadkeys\n",
				{ layouts = { "fr" }, variants = { "" } }, "only the Layout group speaks of layouts" },
		}
		for _, case in ipairs(cases) do
			local config, reason = Switch.parse_kxkbrc(case[1])
			helpers.assert_eq(config, case[2], case[3])
			helpers.assert_eq(reason, nil, case[3])
		end
	end)

	helpers.it("tells a session without a configured list from a file it cannot use", function()
		for _, text in ipairs({ "", "[Layout]\nUse=false\n", "[Layout]\nLayoutList=\n" }) do
			local config, reason = Switch.parse_kxkbrc(text)
			helpers.assert_eq(config, nil, text)
			helpers.assert_eq(reason, nil, "no list is not an error: the daemon serves the session default")
		end
		helpers.assert_eq(select(2, Switch.parse_kxkbrc(nil)), nil, "a missing file is not an error")
		for _, case in ipairs({
			{ false, "unreadable" }, { "[Layout]\nLayoutList=fr;rm\n", "outside XKB's alphabet" },
			{ "[Layout]\nLayoutList=fr\nVariantList=a b\n", "outside XKB's alphabet" },
			{ "[Layout]\nLayoutList=fr\nVariantList=bepo,neo\n", "more variants than layouts" },
		}) do
			local config, reason = Switch.parse_kxkbrc(case[1])
			helpers.assert_eq(config, nil, case[2])
			helpers.assert_contains(reason, case[2])
		end
	end)

	helpers.it("refuses a kxkbrc that names other layouts than the daemon", function()
		local daemon = { { layout = "us" }, { layout = "fr" } }
		for _, layouts in ipairs({ { "us" }, { "us", "fr", "de" }, { "us", "de" }, { "fr", "us" } }) do
			local variants, reason = Switch.kde_variants(daemon, { layouts = layouts, variants = { "", "", "" } })
			helpers.assert_eq(variants, nil, table.concat(layouts, ","))
			helpers.assert_contains(reason, "different layouts")
		end
		helpers.assert_eq(Switch.kde_variants(daemon, { layouts = { "us", "fr" }, variants = { "", "bepo" } }), { "", "bepo" })
		helpers.assert_eq(Switch.kde_variants(daemon, nil), { "", "" })
	end)
end

local function setxkbmap()
	helpers.it("aligns the variants of setxkbmap with its layouts", function()
		for _, case in ipairs({
			{ "variant: bepo\nlayout: fr\n", { layouts = { "fr" }, variants = { "bepo" } }, "the variant line first" },
			{ "layout: fr,us  \nvariant: bepo,intl \t\n", { layouts = { "fr", "us" }, variants = { "bepo", "intl" } }, "trailing blanks" },
			{ "layout: fr,us,de\nvariant: bepo\n", { layouts = { "fr", "us", "de" }, variants = { "bepo", "", "" } }, "fewer variants" },
			{ "layout: fr\nvariant: bepo,intl,neo\n", { layouts = { "fr" }, variants = { "bepo" } }, "more variants" },
		}) do
			helpers.assert_eq(Switch.parse_setxkbmap_query(case[1]), case[2], case[3])
		end
		for _, text in ipairs({ "layout: ", "layout: fr\nvariant: be;po\n", "layout: fr,,us\n" }) do
			helpers.assert_eq(Switch.parse_setxkbmap_query(text), nil, text)
		end
	end)
end

local function plans()
	helpers.it("says which layout is not configured, and where", function()
		for _, case in ipairs({
			{ { backend = Switch.GNOME, sources = {}, mru = {} }, "the input source 'it' is not configured on this desktop" },
			{ { backend = Switch.KDE, layouts = {}, variants = {} }, "the layout 'it' is not configured in this KDE session" },
			{ { backend = Switch.X11, query = { layouts = {}, variants = {} } }, "the layout 'it' is not configured in this X11 session" },
		}) do
			local steps, reason = Switch.plan(case[1], "it")
			helpers.assert_eq(steps, nil)
			helpers.assert_eq(reason, case[2])
		end
	end)
end

helpers.describe("input source switch: missing text", no_text)
helpers.describe("input source switch: KDE layout list", kde_layouts)
helpers.describe("input source switch: kxkbrc", kxkbrc)
helpers.describe("input source switch: setxkbmap", setxkbmap)
helpers.describe("input source switch: unknown target", plans)

return true
